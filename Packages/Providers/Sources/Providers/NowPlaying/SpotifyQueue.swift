import AppKit
import CryptoKit
import Foundation
import IslandCore
import Network
import os
import Security

/// Spotify's "Up next" (ADR 0016). MediaRemote and Spotify's AppleScript don't expose the queue, so
/// this uses the Web API's `/me/player/queue`, signed in with OAuth PKCE (no client secret) through
/// the person's own Spotify developer app. Cost: one request when the track changes or the panel
/// opens while Spotify is the player; nothing runs otherwise.

// MARK: - Parsing (pure)

public enum SpotifyQueueParser {
    /// The next `limit` songs from a `/me/player/queue` response. Podcast episodes show their show's name.
    public static func parse(_ data: Data, limit: Int = 5) -> [UpNextTrack] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let queue = root["queue"] as? [[String: Any]] else { return [] }
        var out: [UpNextTrack] = []
        for (i, item) in queue.enumerated() {
            guard let name = item["name"] as? String, !name.isEmpty else { continue }
            let uri = item["uri"] as? String ?? "\(i)"
            let artists = (item["artists"] as? [[String: Any]])?.compactMap { $0["name"] as? String } ?? []
            let show = (item["show"] as? [String: Any])?["name"] as? String
            out.append(UpNextTrack(id: "\(out.count)-\(uri)", title: name,
                                   artist: artists.isEmpty ? (show ?? "") : artists.joined(separator: ", ")))
            if out.count == limit { break }
        }
        return out
    }
}

public enum PKCE {
    private static let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

    /// 64 random characters from RFC 7636's unreserved set.
    public static func makeVerifier() -> String {
        var rng = SystemRandomNumberGenerator()
        return String((0..<64).map { _ in alphabet.randomElement(using: &rng)! })
    }

    /// `BASE64URL(SHA256(verifier))`, no padding.
    public static func challenge(for verifier: String) -> String {
        base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
    }

    static func base64URL(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

public enum SpotifyError: LocalizedError, Equatable {
    case noClientID, busy, denied, timedOut, badResponse(Int), badCallback

    public var errorDescription: String? {
        switch self {
        case .noClientID: "Paste your Spotify Client ID first."
        case .busy: "Spotify sign-in is already open. Finish it in your browser, or wait a minute and try again."
        case .denied: "Spotify sign-in was cancelled."
        case .timedOut: "Spotify sign-in timed out. Try again."
        case .badResponse(let s): "Spotify answered \(s). Check the Client ID and the redirect URI."
        case .badCallback: "Spotify's reply couldn't be read. Try again."
        }
    }
}

// MARK: - Auth

public enum SpotifyAuthRules {
    public static let port: UInt16 = 47321
    /// Loopback IP literal, as Spotify requires for local apps. Register this exact string.
    public static let redirectURI = "http://127.0.0.1:47321/callback"
    public static let scopes = "user-read-playback-state user-read-currently-playing"

    /// `GET /callback?code=…&state=… HTTP/1.1` → its query values.
    public static func parseCallback(requestLine: String) -> (code: String?, state: String?, error: String?)? {
        let parts = requestLine.split(separator: " ")
        guard parts.count >= 2, parts[0] == "GET",
              let comps = URLComponents(string: "http://127.0.0.1" + parts[1]), comps.path == "/callback" else { return nil }
        func value(_ n: String) -> String? { comps.queryItems?.first { $0.name == n }?.value }
        return (value("code"), value("state"), value("error"))
    }

    public static func authorizeURL(clientID: String, challenge: String, state: String) -> URL? {
        var c = URLComponents(string: "https://accounts.spotify.com/authorize")
        c?.queryItems = [
            .init(name: "client_id", value: clientID), .init(name: "response_type", value: "code"),
            .init(name: "redirect_uri", value: redirectURI), .init(name: "scope", value: scopes),
            .init(name: "code_challenge_method", value: "S256"), .init(name: "code_challenge", value: challenge),
            .init(name: "state", value: state),
        ]
        return c?.url
    }
}

/// The refresh token lives in the Keychain, never in preferences.
enum SpotifyKeychain {
    private static let service = "dev.debz.zenith.spotify"
    private static let account = "refresh-token"

    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
    }

    static func read() -> String? {
        var q = query
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }

    static func write(_ token: String) {
        SecItemDelete(query as CFDictionary)
        var q = query
        q[kSecValueData as String] = Data(token.utf8)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlocked
        SecItemAdd(q as CFDictionary, nil)
    }

    static func delete() { SecItemDelete(query as CFDictionary) }
}

/// Listens on 127.0.0.1 for the one redirect Spotify sends back after sign-in, then answers the
/// browser with a short page. Loopback only; closes itself after the first `/callback` or a timeout.
private final class CallbackServer: @unchecked Sendable {
    private let listener: NWListener
    private let queue = DispatchQueue(label: "dev.debz.zenith.spotify.callback")
    private var continuation: CheckedContinuation<String, Error>?
    private var finished = false

    init(port: UInt16) throws {
        let params = NWParameters.tcp
        params.requiredInterfaceType = .loopback
        guard let p = NWEndpoint.Port(rawValue: port) else { throw SpotifyError.badCallback }
        listener = try NWListener(using: params, on: p)
    }

    /// Resolves with the request line (`GET /callback?… HTTP/1.1`).
    func waitForCallback(timeout: TimeInterval) async throws -> String {
        try await withCheckedThrowingContinuation { c in
            queue.async {
                self.continuation = c
                self.listener.newConnectionHandler = { [weak self] conn in self?.handle(conn) }
                self.listener.stateUpdateHandler = { [weak self] state in
                    if case .failed = state { self?.finish(.failure(SpotifyError.busy)) }
                }
                self.listener.start(queue: self.queue)
                self.queue.asyncAfter(deadline: .now() + timeout) { [weak self] in self?.finish(.failure(SpotifyError.timedOut)) }
            }
        }
    }

    func cancel() { queue.async { self.finish(.failure(SpotifyError.denied)) } }

    private func handle(_ conn: NWConnection) {
        conn.start(queue: queue)
        conn.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] data, _, _, _ in
            let text = data.map { String(decoding: $0, as: UTF8.self) } ?? ""
            let line = text.components(separatedBy: "\r\n").first ?? ""
            let callback = SpotifyAuthRules.parseCallback(requestLine: line)
            let ok = callback?.code != nil
            let body = """
            <!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width">\
            <title>Zenith</title><body style="font:16px -apple-system,sans-serif;background:#000;color:#fff;\
            display:grid;place-items:center;height:100vh;margin:0"><p>\
            \(ok ? "Zenith is connected to Spotify. You can close this tab." : "Spotify didn’t connect. You can close this tab and try again in Zenith.")</p>
            """
            let head = "HTTP/1.1 \(callback == nil ? "404 Not Found" : "200 OK")\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n"
            conn.send(content: Data((head + body).utf8), completion: .contentProcessed { _ in conn.cancel() })
            if callback != nil { self?.finish(.success(line)) }
        }
    }

    private func finish(_ result: Result<String, Error>) {
        guard !finished else { return }
        finished = true
        listener.cancel()
        continuation?.resume(with: result)
        continuation = nil
    }
}

@MainActor
public final class SpotifyAuth {
    /// The Client ID from the person's Spotify developer app (a Settings field).
    public var clientID: () -> String = { "" }

    private var access: (token: String, expires: Date)?
    private var connecting: CallbackServer?
    private let session = URLSession(configuration: .ephemeral)

    public init() {}

    public var isConnected: Bool { SpotifyKeychain.read() != nil }

    /// Opens Spotify's sign-in in the browser and waits for it. Returns an error message, or nil on success.
    public func connect() async -> String? {
        let id = clientID().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty else { return SpotifyError.noClientID.errorDescription }
        guard connecting == nil else { return SpotifyError.busy.errorDescription }
        do {
            let verifier = PKCE.makeVerifier()
            let state = PKCE.makeVerifier()
            guard let url = SpotifyAuthRules.authorizeURL(clientID: id, challenge: PKCE.challenge(for: verifier), state: state) else {
                return SpotifyError.badCallback.errorDescription
            }
            let server = try CallbackServer(port: SpotifyAuthRules.port)
            connecting = server
            defer { connecting = nil }
            async let line = server.waitForCallback(timeout: 180)
            NSWorkspace.shared.open(url)
            guard let cb = SpotifyAuthRules.parseCallback(requestLine: try await line) else { throw SpotifyError.badCallback }
            if cb.error != nil { throw SpotifyError.denied }
            guard let code = cb.code, cb.state == state else { throw SpotifyError.badCallback }
            try await exchange(["grant_type": "authorization_code", "code": code, "redirect_uri": SpotifyAuthRules.redirectURI,
                                "client_id": id, "code_verifier": verifier])
            return nil
        } catch {
            connecting = nil
            return (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    public func disconnect() {
        connecting?.cancel()
        SpotifyKeychain.delete()
        access = nil
    }

    /// A valid access token, refreshed when it's within a minute of expiring.
    func validToken() async throws -> String {
        if let a = access, a.expires.timeIntervalSinceNow > 60 { return a.token }
        guard let refresh = SpotifyKeychain.read() else { throw SpotifyError.denied }
        do {
            try await exchange(["grant_type": "refresh_token", "refresh_token": refresh, "client_id": clientID()])
        } catch SpotifyError.badResponse(400) {
            disconnect() // revoked or the Client ID changed: sign in again
            throw SpotifyError.denied
        }
        guard let a = access else { throw SpotifyError.badCallback }
        return a.token
    }

    func invalidateAccessToken() { access = nil }

    private func exchange(_ params: [String: String]) async throws {
        var req = URLRequest(url: URL(string: "https://accounts.spotify.com/api/token")!)
        req.httpMethod = "POST"
        req.timeoutInterval = 15
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        req.httpBody = Data(params.map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")" }
            .joined(separator: "&").utf8)
        let (data, resp) = try await session.data(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200, let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let token = json["access_token"] as? String else { throw SpotifyError.badResponse(status) }
        access = (token, Date().addingTimeInterval((json["expires_in"] as? Double) ?? 3600))
        if let r = json["refresh_token"] as? String { SpotifyKeychain.write(r) }
    }
}

// MARK: - Queue

@MainActor
public final class SpotifyQueueProvider {
    public let auth = SpotifyAuth()
    public var onChange: (@MainActor ([UpNextTrack]) -> Void)?
    /// False while the "Up next" setting is off: nothing is fetched.
    public var enabled = true {
        didSet { if !enabled { clear() } }
    }
    public private(set) var tracks: [UpNextTrack] = [] {
        didSet { if tracks != oldValue { onChange?(tracks) } }
    }
    /// The last problem (Spotify refused, no network), for Settings.
    public private(set) var lastError: String?

    private var task: Task<Void, Never>?
    private var blockedUntil: Date?
    private let session = URLSession(configuration: .ephemeral)
    private let log = Logger(subsystem: "dev.debz.zenith", category: "spotify-queue")

    public init() {}

    public func clear() {
        task?.cancel()
        task = nil
        tracks = []
    }

    /// Fetch the queue soon (a moment after a track change, so Spotify has moved on).
    public func refresh() {
        guard enabled, auth.isConnected else { return }
        if let b = blockedUntil, b > .now { return }
        task?.cancel()
        task = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled, let self else { return }
            await self.fetch(retrying: true)
        }
    }

    private func fetch(retrying: Bool) async {
        do {
            let token = try await auth.validToken()
            var req = URLRequest(url: URL(string: "https://api.spotify.com/v1/me/player/queue")!)
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            req.timeoutInterval = 10
            let (data, resp) = try await session.data(for: req)
            guard !Task.isCancelled else { return }
            let http = resp as? HTTPURLResponse
            switch http?.statusCode ?? 0 {
            case 200:
                lastError = nil
                tracks = SpotifyQueueParser.parse(data)
            case 204:
                tracks = []
            case 401 where retrying:
                auth.invalidateAccessToken()
                await fetch(retrying: false)
            case 429:
                let wait = Double(http?.value(forHTTPHeaderField: "Retry-After") ?? "") ?? 30
                blockedUntil = .now.addingTimeInterval(min(max(wait, 1), 300))
                log.error("Spotify rate limit: backing off \(wait)s")
            case let s:
                lastError = "Spotify answered \(s)."
                log.error("Queue request failed: \(s)")
                tracks = []
            }
        } catch is CancellationError {
        } catch let e as URLError where e.code == .cancelled {
        } catch {
            lastError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            tracks = []
        }
    }
}
