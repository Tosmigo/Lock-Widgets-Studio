import AppKit
import CryptoKit
import Foundation
import Network

/// Pure-Swift Spotify Web API OAuth 2.0 PKCE authenticator & real Spotify Liked Songs client
/// using Spotify's current unified `/v1/me/library` endpoints (`user-library-read`, `user-library-modify`).
@MainActor
final class SpotifyWebAPIAuth: ObservableObject {
    static let redirectURI = "http://127.0.0.1:43821/callback"
    static let callbackPort: UInt16 = 43821

    @Published var isSigningIn: Bool = false
    @Published var authStatus: String? = nil

    private var listener: NWListener?
    private var activeVerifier: String = ""

    struct TokenBundle {
        let accessToken: String
        let refreshToken: String
        let expiry: Date
    }

    struct APIResult {
        let ok: Bool
        let statusCode: Int
        let errorMessage: String?
    }

    func startSignIn(clientID: String, onSuccess: @escaping (TokenBundle) -> Void) {
        let cleanID = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanID.isEmpty else {
            authStatus = "Enter your Spotify Developer Client ID first."
            return
        }

        stopListener()
        isSigningIn = true
        authStatus = "Waiting for Spotify authorization in browser..."

        let verifier = Self.generateCodeVerifier()
        let challenge = Self.codeChallenge(for: verifier)
        activeVerifier = verifier

        do {
            let params = NWParameters.tcp
            let listener = try NWListener(using: params, on: NWEndpoint.Port(rawValue: Self.callbackPort)!)
            self.listener = listener

            listener.newConnectionHandler = { [weak self] conn in
                let authRef = self
                conn.start(queue: .global(qos: .userInitiated))
                conn.receive(minimumIncompleteLength: 1, maximumLength: 8192) { data, _, _, _ in
                    guard let data, let reqText = String(data: data, encoding: .utf8) else {
                        conn.cancel()
                        return
                    }

                    let code = Self.extractQueryParam("code", fromHTTPRequest: reqText)
                    let errParam = Self.extractQueryParam("error", fromHTTPRequest: reqText)

                    let html = code != nil
                        ? "<html><body style='font-family:-apple-system;background:#111;color:#fff;padding:40px'><h2>Spotify Connected!</h2><p>You can close this tab and return to Ultrawide Lock Widgets.</p></body></html>"
                        : "<html><body style='font-family:-apple-system;background:#111;color:#f87171;padding:40px'><h2>Authorization Cancelled</h2><p>\(errParam ?? "No code received")</p></body></html>"
                    let response = "HTTP/1.1 200 OK\r\nContent-Type: text/html\r\nConnection: close\r\nContent-Length: \(html.utf8.count)\r\n\r\n\(html)"
                    conn.send(content: response.data(using: .utf8), completion: .contentProcessed { _ in
                        conn.cancel()
                    })

                    guard let strongSelf = authRef else { return }
                    Task { @MainActor in
                        strongSelf.stopListener()
                        if let code {
                            await strongSelf.exchangeCode(code, clientID: cleanID, verifier: strongSelf.activeVerifier, onSuccess: onSuccess)
                        } else {
                            strongSelf.isSigningIn = false
                            strongSelf.authStatus = "Spotify sign-in cancelled (\(errParam ?? "unknown"))."
                        }
                    }
                }
            }
            listener.start(queue: .global(qos: .userInitiated))
        } catch {
            isSigningIn = false
            authStatus = "Could not start local callback server on port 43821: \(error.localizedDescription)"
            return
        }

        var comps = URLComponents(string: "https://accounts.spotify.com/authorize")!
        comps.queryItems = [
            URLQueryItem(name: "client_id", value: cleanID),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "redirect_uri", value: Self.redirectURI),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "scope", value: "user-library-read user-library-modify")
        ]

        if let url = comps.url {
            NSWorkspace.shared.open(url)
        }
    }

    func stopListener() {
        listener?.cancel()
        listener = nil
    }

    private func exchangeCode(_ code: String, clientID: String, verifier: String, onSuccess: @escaping (TokenBundle) -> Void) async {
        do {
            let bundle = try await Self.postTokenRequest(params: [
                "client_id": clientID,
                "grant_type": "authorization_code",
                "code": code,
                "redirect_uri": Self.redirectURI,
                "code_verifier": verifier
            ], fallbackRefresh: "")
            isSigningIn = false
            authStatus = "Connected to Spotify Web API!"
            onSuccess(bundle)
        } catch {
            isSigningIn = false
            authStatus = "Token exchange failed: \(error.localizedDescription)"
        }
    }

    static func refreshAccessToken(clientID: String, refreshToken: String) async throws -> TokenBundle {
        try await postTokenRequest(params: [
            "client_id": clientID,
            "grant_type": "refresh_token",
            "refresh_token": refreshToken
        ], fallbackRefresh: refreshToken)
    }

    private static func postTokenRequest(params: [String: String], fallbackRefresh: String) async throws -> TokenBundle {
        struct TokenResponse: Decodable {
            let access_token: String
            let refresh_token: String?
            let expires_in: Int
        }

        var req = URLRequest(url: URL(string: "https://accounts.spotify.com/api/token")!)
        req.httpMethod = "POST"
        req.timeoutInterval = 12
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var comps = URLComponents()
        comps.queryItems = params.map { URLQueryItem(name: $0.key, value: $0.value) }
        req.httpBody = (comps.percentEncodedQuery ?? "").data(using: .utf8)

        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw URLError(.userAuthenticationRequired)
        }
        let parsed = try JSONDecoder().decode(TokenResponse.self, from: data)
        return TokenBundle(
            accessToken: parsed.access_token,
            refreshToken: parsed.refresh_token ?? fallbackRefresh,
            expiry: Date().addingTimeInterval(TimeInterval(max(60, parsed.expires_in - 60)))
        )
    }

    /// Normalizes a Spotify URI (`spotify:track:...` or bare 22-char ID) to a full URI required by `/v1/me/library`.
    nonisolated static func normalizedSpotifyURI(_ rawURI: String) -> String? {
        let trimmed = rawURI.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("spotify:track:") || trimmed.hasPrefix("spotify:episode:") {
            return trimmed
        }
        if trimmed.count == 22 && !trimmed.contains(":") {
            return "spotify:track:\(trimmed)"
        }
        return nil
    }

    /// Checks whether a track is saved in the user's real Spotify Liked Songs via `GET /v1/me/library/contains?uris=...`.
    static func checkTrackLiked(trackURI: String, accessToken: String) async -> (liked: Bool?, statusCode: Int) {
        guard let uri = normalizedSpotifyURI(trackURI) else { return (nil, 0) }
        var comps = URLComponents(string: "https://api.spotify.com/v1/me/library/contains")!
        comps.queryItems = [URLQueryItem(name: "uris", value: uri)]
        guard let url = comps.url else { return (nil, 0) }

        var req = URLRequest(url: url)
        req.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        req.timeoutInterval = 8
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let http = resp as? HTTPURLResponse
        else { return (nil, 0) }

        if http.statusCode == 200, let flags = try? JSONDecoder().decode([Bool].self, from: data) {
            return (flags.first, 200)
        }
        NSLog("[SpotifyWebAPI] checkTrackLiked HTTP %d", http.statusCode)
        return (nil, http.statusCode)
    }

    /// Saves (`PUT`) or removes (`DELETE`) a track in the user's real Spotify Liked Songs via `/v1/me/library?uris=...`.
    static func setTrackLiked(_ liked: Bool, trackURI: String, accessToken: String) async -> APIResult {
        guard let uri = normalizedSpotifyURI(trackURI) else {
            return APIResult(ok: false, statusCode: 0, errorMessage: "Unsupported Spotify URI")
        }
        var comps = URLComponents(string: "https://api.spotify.com/v1/me/library")!
        comps.queryItems = [URLQueryItem(name: "uris", value: uri)]
        guard let url = comps.url else {
            return APIResult(ok: false, statusCode: 0, errorMessage: "Bad URL")
        }

        var req = URLRequest(url: url)
        req.httpMethod = liked ? "PUT" : "DELETE"
        req.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        req.timeoutInterval = 8

        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let http = resp as? HTTPURLResponse
        else {
            return APIResult(ok: false, statusCode: 0, errorMessage: "Network error")
        }

        if (200...299).contains(http.statusCode) {
            return APIResult(ok: true, statusCode: http.statusCode, errorMessage: nil)
        }

        var msg = "HTTP \(http.statusCode)"
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let errObj = json["error"] as? [String: Any],
           let m = errObj["message"] as? String {
            msg = "\(http.statusCode): \(m)"
        }
        NSLog("[SpotifyWebAPI] setTrackLiked(%d) failed: %@", liked ? 1 : 0, msg)
        return APIResult(ok: false, statusCode: http.statusCode, errorMessage: msg)
    }

    private static func generateCodeVerifier() -> String {
        let chars = Array("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        return String((0..<64).map { _ in chars.randomElement()! })
    }

    private static func codeChallenge(for verifier: String) -> String {
        let digest = SHA256.hash(data: Data(verifier.utf8))
        return Data(digest).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    nonisolated private static func extractQueryParam(_ name: String, fromHTTPRequest req: String) -> String? {
        guard let firstLine = req.components(separatedBy: "\r\n").first else { return nil }
        let parts = firstLine.components(separatedBy: " ")
        guard parts.count >= 2,
              let comps = URLComponents(string: "http://127.0.0.1\(parts[1])")
        else { return nil }
        return comps.queryItems?.first(where: { $0.name == name })?.value
    }
}
