import Foundation
import Network
import Security

/// Pure-Swift, zero-dependency MQTT 3.1.1 over TLS client built on Apple's `Network.framework`.
/// Handles Bambu Cloud (`us.mqtt.bambulab.com:8883`) and local LAN Bambu printers (`<ip>:8883` self-signed TLS).
public final class MiniMQTTClient {
    public struct IncomingPublish: Equatable {
        public let topic: String
        public let payload: Data
    }

    public let host: String
    public let port: UInt16
    public let username: String
    public let password: String
    public let clientID: String
    public let useTLS: Bool
    public let allowInsecureTLS: Bool

    public var onConnect: (() -> Void)?
    public var onDisconnect: ((String) -> Void)?
    public var onMessage: ((IncomingPublish) -> Void)?

    private var connection: NWConnection?
    private let queue = DispatchQueue(label: "com.oscar.ultrawidelockwidgets.mqtt", qos: .utility)
    private var readBuffer = Data()
    private var pingTimer: DispatchSourceTimer?
    private var nextPacketID: UInt16 = 1
    private var isStopped = false

    public init(
        host: String,
        port: UInt16 = 8883,
        username: String = "",
        password: String = "",
        clientID: String = "lws_\(UUID().uuidString.prefix(10))",
        useTLS: Bool = true,
        allowInsecureTLS: Bool = false
    ) {
        self.host = host
        self.port = port
        self.username = username
        self.password = password
        self.clientID = clientID
        self.useTLS = useTLS
        self.allowInsecureTLS = allowInsecureTLS
    }

    public func connect() {
        isStopped = false
        readBuffer.removeAll(keepingCapacity: true)

        let params: NWParameters
        if useTLS {
            let tlsOptions = NWProtocolTLS.Options()
            if allowInsecureTLS {
                sec_protocol_options_set_verify_block(
                    tlsOptions.securityProtocolOptions,
                    { _, _, completion in completion(true) },
                    queue
                )
            }
            params = NWParameters(tls: tlsOptions, tcp: NWProtocolTCP.Options())
        } else {
            params = NWParameters(tls: nil, tcp: NWProtocolTCP.Options())
        }
        guard let nwPort = NWEndpoint.Port(rawValue: port) else { return }

        let conn = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: params)
        self.connection = conn

        conn.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                let pkt = Self.encodeConnect(
                    clientID: self.clientID,
                    username: self.username,
                    password: self.password,
                    keepAlive: 45
                )
                self.sendRaw(pkt)
                self.receiveLoop()
                self.startPingTimer()
            case .failed(let err):
                self.stopPingTimer()
                if !self.isStopped {
                    self.onDisconnect?("MQTT failed: \(err.localizedDescription)")
                }
            case .cancelled:
                self.stopPingTimer()
            default:
                break
            }
        }
        conn.start(queue: queue)
    }

    public func disconnect() {
        isStopped = true
        stopPingTimer()
        if let conn = connection {
            sendRaw(Data([0xE0, 0x00])) // DISCONNECT
            conn.cancel()
        }
        connection = nil
    }

    public func subscribe(topic: String) {
        queue.async { [weak self] in
            guard let self else { return }
            let pid = self.nextPacketID
            self.nextPacketID = self.nextPacketID == UInt16.max ? 1 : self.nextPacketID + 1
            let pkt = Self.encodeSubscribe(packetID: pid, topic: topic)
            self.sendRaw(pkt)
        }
    }

    public func publish(topic: String, payload: Data) {
        queue.async { [weak self] in
            guard let self else { return }
            let pkt = Self.encodePublish(topic: topic, payload: payload)
            self.sendRaw(pkt)
        }
    }

    private func sendRaw(_ data: Data) {
        connection?.send(content: data, completion: .contentProcessed { _ in })
    }

    private func receiveLoop() {
        connection?.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            guard let self, !self.isStopped else { return }
            if let data, !data.isEmpty {
                self.readBuffer.append(data)
                let packets = Self.drainPackets(from: &self.readBuffer)
                for p in packets {
                    switch p {
                    case .connAck(let returnCode):
                        if returnCode == 0 {
                            self.onConnect?()
                        } else {
                            self.onDisconnect?("MQTT CONNACK rejected (code \(returnCode))")
                            self.disconnect()
                        }
                    case .publish(let msg):
                        self.onMessage?(msg)
                    case .other:
                        break
                    }
                }
            }
            if isComplete || error != nil {
                if !self.isStopped {
                    self.onDisconnect?(error?.localizedDescription ?? "Connection closed")
                }
                return
            }
            self.receiveLoop()
        }
    }

    private func startPingTimer() {
        stopPingTimer()
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 25, repeating: 25)
        timer.setEventHandler { [weak self] in
            self?.sendRaw(Data([0xC0, 0x00])) // PINGREQ
        }
        timer.resume()
        pingTimer = timer
    }

    private func stopPingTimer() {
        pingTimer?.cancel()
        pingTimer = nil
    }

    // MARK: - Pure Packet Framing Helpers (Unit-Testable)

    public enum DecodedPacket: Equatable {
        case connAck(UInt8)
        case publish(IncomingPublish)
        case other(UInt8)
    }

    public static func encodeRemainingLength(_ length: Int) -> Data {
        var value = length
        var out = Data()
        repeat {
            var byte = UInt8(value % 128)
            value /= 128
            if value > 0 { byte |= 0x80 }
            out.append(byte)
        } while value > 0
        return out
    }

    public static func decodeRemainingLength(_ data: Data, startingAt offset: Int) -> (length: Int, bytesConsumed: Int)? {
        var multiplier = 1
        var value = 0
        var idx = offset
        var consumed = 0
        while idx < data.count && consumed < 4 {
            let encoded = Int(data[idx])
            value += (encoded & 0x7F) * multiplier
            consumed += 1
            idx += 1
            if (encoded & 0x80) == 0 {
                return (value, consumed)
            }
            multiplier *= 128
        }
        return nil
    }

    private static func encodeUTF8(_ str: String) -> Data {
        let utf8 = Data(str.utf8)
        var out = Data()
        out.append(UInt8((utf8.count >> 8) & 0xFF))
        out.append(UInt8(utf8.count & 0xFF))
        out.append(utf8)
        return out
    }

    public static func encodeConnect(clientID: String, username: String, password: String, keepAlive: UInt16 = 45) -> Data {
        var variable = Data()
        variable.append(encodeUTF8("MQTT"))
        variable.append(0x04) // MQTT 3.1.1
        var flags: UInt8 = 0x02 // Clean Session
        if !username.isEmpty { flags |= 0x80 }
        if !password.isEmpty { flags |= 0x40 }
        variable.append(flags)
        variable.append(UInt8((keepAlive >> 8) & 0xFF))
        variable.append(UInt8(keepAlive & 0xFF))

        var payload = encodeUTF8(clientID)
        if !username.isEmpty { payload.append(encodeUTF8(username)) }
        if !password.isEmpty { payload.append(encodeUTF8(password)) }

        let body = variable + payload
        var packet = Data([0x10]) // CONNECT
        packet.append(encodeRemainingLength(body.count))
        packet.append(body)
        return packet
    }

    public static func encodeSubscribe(packetID: UInt16, topic: String) -> Data {
        var body = Data()
        body.append(UInt8((packetID >> 8) & 0xFF))
        body.append(UInt8(packetID & 0xFF))
        body.append(encodeUTF8(topic))
        body.append(0x00) // QoS 0

        var packet = Data([0x82]) // SUBSCRIBE
        packet.append(encodeRemainingLength(body.count))
        packet.append(body)
        return packet
    }

    public static func encodePublish(topic: String, payload: Data) -> Data {
        let body = encodeUTF8(topic) + payload
        var packet = Data([0x30]) // PUBLISH QoS 0
        packet.append(encodeRemainingLength(body.count))
        packet.append(body)
        return packet
    }

    public static func drainPackets(from buffer: inout Data) -> [DecodedPacket] {
        var results: [DecodedPacket] = []

        while buffer.count >= 2 {
            let header = buffer[buffer.startIndex]
            let packetType = (header >> 4) & 0x0F
            guard let (remLen, lenBytes) = decodeRemainingLength(buffer, startingAt: buffer.startIndex + 1) else {
                break // Need more bytes for remaining length
            }
            let totalLen = 1 + lenBytes + remLen
            guard buffer.count >= totalLen else {
                break // Wait for rest of fragmented MQTT frame
            }

            let bodyStart = buffer.startIndex + 1 + lenBytes
            let bodyEnd = bodyStart + remLen
            let body = buffer.subdata(in: bodyStart..<bodyEnd)
            buffer.removeSubrange(buffer.startIndex..<(buffer.startIndex + totalLen))

            switch packetType {
            case 2: // CONNACK
                let rc = body.count >= 2 ? body[body.startIndex + 1] : 0xFF
                results.append(.connAck(rc))

            case 3: // PUBLISH
                guard body.count >= 2 else { continue }
                let topicLen = (Int(body[body.startIndex]) << 8) | Int(body[body.startIndex + 1])
                guard body.count >= 2 + topicLen else { continue }
                let topicStart = body.startIndex + 2
                let topicData = body.subdata(in: topicStart..<(topicStart + topicLen))
                let topic = String(data: topicData, encoding: .utf8) ?? ""

                let qos = (header >> 1) & 0x03
                let payloadOffset = topicStart + topicLen + (qos > 0 ? 2 : 0)
                let payload = payloadOffset <= body.endIndex ? body.subdata(in: payloadOffset..<body.endIndex) : Data()
                results.append(.publish(IncomingPublish(topic: topic, payload: payload)))

            default:
                results.append(.other(packetType))
            }
        }

        return results
    }
}
