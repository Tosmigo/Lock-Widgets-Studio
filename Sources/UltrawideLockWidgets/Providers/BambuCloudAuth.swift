import Foundation

enum BambuCloudError: LocalizedError {
    case verificationCodeRequired(String)
    case httpError(Int, String)
    case missingToken

    var errorDescription: String? {
        switch self {
        case .verificationCodeRequired(let msg): return msg
        case .httpError(let code, let msg): return "Bambu Cloud HTTP \(code): \(msg)"
        case .missingToken: return "Not signed in to Bambu Cloud."
        }
    }
}

struct BambuCloudLoginResult {
    let accessToken: String
    let uid: String
}

/// Handles Bambu Lab Cloud REST API login (Email + Password + 2FA Email Verification Code),
/// automatic printer discovery (`/v1/iot-service/api/user/bind`), and print cover thumbnails.
enum BambuCloudAuth {
    static func apiBase(region: String) -> String {
        region.lowercased() == "china" ? "https://api.bambulab.cn" : "https://api.bambulab.com"
    }

    static func mqttBroker(region: String) -> String {
        region.lowercased() == "china" ? "cn.mqtt.bambulab.com" : "us.mqtt.bambulab.com"
    }

    static func login(region: String, email: String, password: String, verificationCode: String? = nil) async throws -> BambuCloudLoginResult {
        let base = apiBase(region: region)
        let url = URL(string: "\(base)/v1/user-service/user/login")!

        var body: [String: Any] = ["account": email.trimmingCharacters(in: .whitespacesAndNewlines)]
        if let code = verificationCode?.trimmingCharacters(in: .whitespacesAndNewlines), !code.isEmpty {
            body["code"] = code
        } else {
            body["password"] = password
        }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 15
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("bambu_network_agent/01.09.05.01", forHTTPHeaderField: "User-Agent")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse else {
            throw BambuCloudError.httpError(0, "No response")
        }

        let json = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]

        if let token = json["accessToken"] as? String, !token.isEmpty {
            let uid: String
            if let jwtUID = extractUID(fromJWT: token) {
                uid = jwtUID
            } else {
                uid = (await fetchProfileUID(region: region, token: token)) ?? ""
            }
            return BambuCloudLoginResult(accessToken: token, uid: uid)
        }

        let loginType = (json["loginType"] as? String ?? "").lowercased()
        if loginType.contains("verify") || loginType.contains("tfa") {
            // Trigger email verification code automatically if needed
            if verificationCode == nil {
                try? await requestVerificationCode(region: region, email: email)
            }
            throw BambuCloudError.verificationCodeRequired("Bambu sent a 6-digit verification code to \(email). Enter it below to complete sign-in.")
        }

        let message = (json["message"] as? String) ?? (json["error"] as? String) ?? HTTPURLResponse.localizedString(forStatusCode: http.statusCode)
        throw BambuCloudError.httpError(http.statusCode, message)
    }

    static func requestVerificationCode(region: String, email: String) async throws {
        let base = apiBase(region: region)
        let url = URL(string: "\(base)/v1/user-service/user/sendemail/code")!
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 12
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: [
            "email": email.trimmingCharacters(in: .whitespacesAndNewlines),
            "type": "codeLogin"
        ])
        _ = try await URLSession.shared.data(for: req)
    }

    static func fetchProfileUID(region: String, token: String) async -> String? {
        let base = apiBase(region: region)
        guard let url = URL(string: "\(base)/v1/design-user-service/my/preference") else { return nil }
        var req = URLRequest(url: url)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.timeoutInterval = 10
        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }
        if let uid = json["uid"] as? Int { return String(uid) }
        if let uidStr = json["uid"] as? String { return uidStr }
        return nil
    }

    /// Extracts numeric `username` / `uid` claim from Bambu Cloud JWT access token.
    static func extractUID(fromJWT jwt: String) -> String? {
        let parts = jwt.split(separator: ".")
        guard parts.count >= 2 else { return nil }
        var b64 = String(parts[1])
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let rem = b64.count % 4
        if rem > 0 { b64 += String(repeating: "=", count: 4 - rem) }
        guard let data = Data(base64Encoded: b64),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }
        if let u = obj["username"] as? String, !u.isEmpty {
            return u.hasPrefix("u_") ? String(u.dropFirst(2)) : u
        }
        if let uid = obj["uid"] as? Int { return String(uid) }
        if let uidStr = obj["uid"] as? String { return uidStr }
        return nil
    }

    static func discoverPrinters(region: String, token: String) async throws -> [BambuPrinterConfig] {
        guard !token.isEmpty else { throw BambuCloudError.missingToken }
        let base = apiBase(region: region)
        let url = URL(string: "\(base)/v1/iot-service/api/user/bind")!
        var req = URLRequest(url: url)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.timeoutInterval = 15

        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            throw BambuCloudError.httpError(code, "Could not fetch printers")
        }

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let devices = json["devices"] as? [[String: Any]]
        else { return [] }

        return devices.compactMap { dev in
            guard let serial = dev["dev_id"] as? String, !serial.isEmpty else { return nil }
            let name = (dev["name"] as? String)?.isEmpty == false ? (dev["name"] as! String) : serial
            let model = (dev["dev_product_name"] as? String) ?? (dev["dev_model_name"] as? String) ?? "Bambu Printer"
            let accessCode = (dev["dev_access_code"] as? String) ?? ""
            return BambuPrinterConfig(
                serial: serial,
                name: name,
                model: model,
                lanIP: "",
                accessCode: accessCode,
                cameraProtocol: .auto
            )
        }
    }

    /// Fetches the latest print task cover thumbnail URL for each printer serial from Bambu Cloud.
    /// Always bypasses local URL cache so newly started prints immediately return their fresh thumbnail URL.
    static func fetchLatestCoverURLs(region: String, token: String) async -> [String: String] {
        guard !token.isEmpty,
              let url = URL(string: "\(apiBase(region: region))/v1/user-service/my/tasks?limit=12")
        else { return [:] }

        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let hits = json["hits"] as? [[String: Any]]
        else { return [:] }

        var covers: [String: String] = [:]
        for hit in hits {
            if let devID = hit["deviceId"] as? String,
               let cover = hit["cover"] as? String,
               !cover.isEmpty,
               covers[devID] == nil {
                covers[devID] = cover
            }
        }
        return covers
    }
}
