import AppKit
import Foundation
import Network
import Security

/// Ultra-low-latency, non-blocking on-demand live camera streamer for Bambu Lab printers.
/// - X1C / X1E / H2D (Port 322 RTSPS): Hardware-accelerated VideoToolbox H.264 decode via `/opt/local/bin/ffmpeg`
///   with `-tls_verify 0 -probesize 32768 -analyzeduration 100000 -fps_mode passthrough -flush_packets 1`
///   and a latest-frame-only JPEG extractor (drops stale buffered frames -> true real-time ~20fps live feed!).
/// - A1 / A1 Mini / P1P / P1S (Port 6000): Pure-Swift `NWConnection` TLS JPEG frame decoder.
/// - Custom URL: Managed `ffmpeg` MJPEG pipe.
final class BambuCameraStream {
    var onFrame: ((NSImage) -> Void)?
    var onStatus: ((String) -> Void)?

    private var nwConnection: NWConnection?
    private var jpegBuffer = Data()
    private var ffmpegProcess: Process?
    private var activeOutHandle: FileHandle?
    private var activeErrHandle: FileHandle?
    private var isStopped = true
    private var hasSentLiveStatus = false
    private var lastEmitTime: CFAbsoluteTime = 0
    private let minEmitInterval: CFAbsoluteTime = 0.05 // ~20 FPS smooth live cap

    private let bufferQueue = DispatchQueue(label: "com.oscar.ultrawidelockwidgets.bambucam.buf", qos: .userInteractive)

    func start(printer: BambuPrinterConfig) {
        stop()
        bufferQueue.sync {
            self.isStopped = false
            self.hasSentLiveStatus = false
            self.lastEmitTime = 0
            self.jpegBuffer.removeAll(keepingCapacity: true)
        }

        let proto = printer.resolvedCameraProtocol
        let ip = printer.lanIP.trimmingCharacters(in: .whitespacesAndNewlines)
        let code = printer.accessCode.trimmingCharacters(in: .whitespacesAndNewlines)

        switch proto {
        case .customURL:
            let urlStr = printer.customCameraURL.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !urlStr.isEmpty else {
                postStatus("Set a Custom Camera URL in Settings.")
                return
            }
            startFFmpegStream(inputURL: urlStr, secretToScrub: code, isRTSPS: urlStr.lowercased().hasPrefix("rtsps://"))

        case .port6000JPEG, .auto:
            guard !ip.isEmpty, !code.isEmpty else {
                postStatus("Add LAN IP + Access Code in Settings for live camera.")
                return
            }
            startPort6000Stream(ip: ip, accessCode: code)

        case .rtsp322:
            guard !ip.isEmpty, !code.isEmpty else {
                postStatus("Add LAN IP + Access Code in Settings for live RTSPS camera.")
                return
            }
            let rtspURL = "rtsps://bblp:\(code)@\(ip):322/streaming/live/1"
            startFFmpegStream(inputURL: rtspURL, secretToScrub: code, isRTSPS: true)
        }
    }

    func stop() {
        bufferQueue.sync {
            self.isStopped = true
            self.jpegBuffer.removeAll(keepingCapacity: false)
        }
        nwConnection?.cancel()
        nwConnection = nil

        activeOutHandle?.readabilityHandler = nil
        activeOutHandle = nil
        activeErrHandle?.readabilityHandler = nil
        activeErrHandle = nil

        if let proc = ffmpegProcess {
            proc.terminationHandler = nil
            if proc.isRunning { proc.terminate() }
            ffmpegProcess = nil
        }
    }

    private func postStatus(_ text: String) {
        DispatchQueue.main.async { [weak self] in
            self?.onStatus?(text)
        }
    }

    // MARK: - A1 / P1 Series: Pure-Swift TLS Port 6000 JPEG Frame Protocol

    private func startPort6000Stream(ip: String, accessCode: String) {
        postStatus("Connecting to \(ip):6000...")

        let tls = NWProtocolTLS.Options()
        sec_protocol_options_set_verify_block(
            tls.securityProtocolOptions,
            { _, _, completion in completion(true) },
            bufferQueue
        )
        let params = NWParameters(tls: tls, tcp: NWProtocolTCP.Options())
        let conn = NWConnection(host: NWEndpoint.Host(ip), port: NWEndpoint.Port(rawValue: 6000)!, using: params)
        nwConnection = conn

        conn.stateUpdateHandler = { [weak self] state in
            guard let self, !self.isStopped else { return }
            switch state {
            case .ready:
                let auth = Self.buildPort6000AuthPacket(accessCode: accessCode)
                conn.send(content: auth, completion: .contentProcessed { _ in })
                self.postStatus("LIVE")
                self.readPort6000Loop()
            case .failed(let err):
                self.postStatus("Camera offline (\(err.localizedDescription))")
            default:
                break
            }
        }
        conn.start(queue: bufferQueue)
    }

    static func buildPort6000AuthPacket(accessCode: String) -> Data {
        var packet = Data()
        var headerLen: UInt32 = 0x40
        var cmdType: UInt32 = 0x3000
        var zero: UInt32 = 0
        packet.append(Data(bytes: &headerLen, count: 4))
        packet.append(Data(bytes: &cmdType, count: 4))
        packet.append(Data(bytes: &zero, count: 4))
        packet.append(Data(bytes: &zero, count: 4))

        func fixed32(_ s: String) -> Data {
            var d = Data(s.utf8.prefix(32))
            if d.count < 32 { d.append(Data(repeating: 0, count: 32 - d.count)) }
            return d
        }
        packet.append(fixed32("bblp"))
        packet.append(fixed32(accessCode))
        return packet
    }

    private func readPort6000Loop() {
        nwConnection?.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            guard let self, !self.isStopped else { return }
            if let data, !data.isEmpty {
                self.jpegBuffer.append(data)
                self.extractPort6000Frames()
            }
            if isComplete || error != nil {
                if !self.isStopped {
                    self.postStatus("Camera stream closed")
                }
                return
            }
            self.readPort6000Loop()
        }
    }

    private func extractPort6000Frames() {
        var latestJPG: Data? = nil
        while jpegBuffer.count >= 16 {
            let payloadLen: UInt32 = jpegBuffer.withUnsafeBytes { raw in
                raw.loadUnaligned(as: UInt32.self)
            }.littleEndian

            if payloadLen == 0 || payloadLen > 4_000_000 {
                extractLatestRawJPEGFrame()
                return
            }

            let totalLen = 16 + Int(payloadLen)
            guard jpegBuffer.count >= totalLen else { break }

            let startIdx = jpegBuffer.startIndex
            latestJPG = jpegBuffer.subdata(in: (startIdx + 16)..<(startIdx + totalLen))
            jpegBuffer.removeSubrange(startIdx..<(startIdx + totalLen))
        }

        if let jpg = latestJPG {
            emitJPEGIfReady(jpg)
        }
    }

    // MARK: - X1C / H2D RTSPS (Port 322) & Custom URL via Non-Blocking VideoToolbox FFmpeg Pipe

    private func startFFmpegStream(inputURL: String, secretToScrub: String, isRTSPS: Bool) {
        let candidates = ["/opt/local/bin/ffmpeg", "/usr/local/bin/ffmpeg", "/opt/homebrew/bin/ffmpeg"]
        guard let ffmpegPath = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
            postStatus("ffmpeg not found (required for RTSPS port 322).")
            return
        }

        postStatus("Connecting live camera...")

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: ffmpegPath)

        var args: [String] = [
            "-hide_banner",
            "-loglevel", "error",
            "-probesize", "32768",
            "-analyzeduration", "100000",
            "-fflags", "nobuffer+discardcorrupt",
            "-flags", "low_delay",
            "-max_delay", "0",
            "-hwaccel", "videotoolbox"
        ]
        if isRTSPS {
            args.append(contentsOf: [
                "-tls_verify", "0",
                "-rtsp_transport", "tcp",
                "-allowed_media_types", "video"
            ])
        }
        args.append(contentsOf: [
            "-i", inputURL,
            "-an", "-sn", "-dn",
            "-vf", "scale=520:-2",
            "-fps_mode", "passthrough",
            "-flush_packets", "1",
            "-f", "image2pipe",
            "-vcodec", "mjpeg",
            "-q:v", "7",
            "-"
        ])
        proc.arguments = args

        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = errPipe

        let outHandle = outPipe.fileHandleForReading
        let errHandle = errPipe.fileHandleForReading
        self.activeOutHandle = outHandle
        self.activeErrHandle = errHandle
        self.ffmpegProcess = proc

        var stderrCollected = Data()
        let errLock = NSLock()

        errHandle.readabilityHandler = { fh in
            let d = fh.availableData
            if d.isEmpty {
                fh.readabilityHandler = nil
                return
            }
            errLock.lock()
            if stderrCollected.count < 4096 { stderrCollected.append(d) }
            errLock.unlock()
        }

        // Completely non-blocking! bufferQueue is NEVER blocked by waitUntilExit().
        outHandle.readabilityHandler = { [weak self] fh in
            let chunk = fh.availableData
            if chunk.isEmpty {
                fh.readabilityHandler = nil
                return
            }
            guard let self else { return }
            self.bufferQueue.async {
                guard !self.isStopped else { return }
                self.jpegBuffer.append(chunk)
                self.extractLatestRawJPEGFrame()
            }
        }

        proc.terminationHandler = { [weak self] finishedProc in
            outHandle.readabilityHandler = nil
            errHandle.readabilityHandler = nil
            guard let self else { return }
            self.bufferQueue.async {
                guard !self.isStopped else { return }
                errLock.lock()
                var errText = String(data: stderrCollected, encoding: .utf8)?
                    .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                errLock.unlock()
                if !secretToScrub.isEmpty {
                    errText = errText.replacingOccurrences(of: secretToScrub, with: "****")
                }
                let summary = errText.components(separatedBy: .newlines).last ?? "RTSPS stream closed"
                NSLog("[BambuCameraStream] ffmpeg exited (%d): %@", finishedProc.terminationStatus, summary)
                self.postStatus(summary.isEmpty ? "Camera offline" : summary)
            }
        }

        do {
            try proc.run()
        } catch {
            outHandle.readabilityHandler = nil
            errHandle.readabilityHandler = nil
            postStatus("Camera error: \(error.localizedDescription)")
        }
    }

    /// Scans all complete JPEG frames (`0xFF 0xD8 ... 0xFF 0xD9`) in the buffer,
    /// discards older queued frames, and emits ONLY the freshest frame for true zero-backlog live video.
    private func extractLatestRawJPEGFrame() {
        let soi = Data([0xFF, 0xD8])
        let eoi = Data([0xFF, 0xD9])
        var latestJPG: Data? = nil

        while let startRange = jpegBuffer.range(of: soi),
              let endRange = jpegBuffer.range(of: eoi, in: startRange.upperBound..<jpegBuffer.endIndex) {
            latestJPG = jpegBuffer.subdata(in: startRange.lowerBound..<endRange.upperBound)
            jpegBuffer.removeSubrange(jpegBuffer.startIndex..<endRange.upperBound)
        }

        if jpegBuffer.count > 1_500_000 {
            jpegBuffer.removeAll(keepingCapacity: true)
        }

        if let jpg = latestJPG {
            emitJPEGIfReady(jpg)
        }
    }

    private func emitJPEGIfReady(_ jpg: Data) {
        let now = CFAbsoluteTimeGetCurrent()
        guard (now - lastEmitTime) >= minEmitInterval else { return }
        guard let img = NSImage(data: jpg) else { return }
        lastEmitTime = now

        let notifyLive = !hasSentLiveStatus
        hasSentLiveStatus = true
        DispatchQueue.main.async { [weak self] in
            self?.onFrame?(img)
            if notifyLive { self?.onStatus?("LIVE") }
        }
    }
}
