import CryptoKit
import Foundation

/// Last.fm's Scrobbling API 2.0 with the person's own API account (the app ships no key: the
/// repository is public). Every call is a signed POST, so the key, secret and session key never
/// appear in a URL. Sign-in is the desktop flow: a token, the browser approves it, then a session
/// key that doesn't expire.
public struct LastFMClient: ScrobbleProvider {
    public static let base = URL(string: "https://ws.audioscrobbler.com/2.0/")!
    public static let apiAccountPage = URL(string: "https://www.last.fm/api/account/create")!

    public let apiKey: String
    private let secret: String
    private let sessionKey: String?
    private let http: ServiceHTTP
    private let base: URL

    public var batchLimit: Int { 50 }

    public init(apiKey: String, secret: String, sessionKey: String? = nil, base: URL = LastFMClient.base,
                http: ServiceHTTP = ServiceHTTP()) {
        self.apiKey = apiKey
        self.secret = secret
        self.sessionKey = sessionKey
        self.base = base
        self.http = http
    }

    // MARK: Sign-in

    /// Step 1: a token to approve, and the page that approves it.
    public func requestToken() async throws -> (token: String, approvalPage: URL) {
        let answer = try await call("auth.getToken", [:], signedIn: false)
        guard let token = answer["token"] as? String, !token.isEmpty else { throw ServiceError.badAnswer }
        var page = URLComponents(string: "https://www.last.fm/api/auth/")!
        page.queryItems = [URLQueryItem(name: "api_key", value: apiKey), URLQueryItem(name: "token", value: token)]
        return (token, page.url!)
    }

    public enum SessionAnswer: Sendable, Equatable {
        case signedIn(user: String, sessionKey: String)
        /// Not approved in the browser yet.
        case waiting
        case expired
    }

    /// Step 2, after the person approved the token in the browser.
    public func session(for token: String) async throws -> SessionAnswer {
        do {
            let answer = try await call("auth.getSession", ["token": token], signedIn: false)
            guard let session = answer["session"] as? [String: Any], let key = session["key"] as? String,
                  let name = session["name"] as? String else { throw ServiceError.badAnswer }
            return .signedIn(user: name, sessionKey: key)
        } catch LastFMFailure.code(14, _) {
            return .waiting
        } catch LastFMFailure.code(15, _) {
            return .expired
        }
    }

    // MARK: Scrobbling

    public func check() async throws -> String? {
        let answer = try await call("user.getInfo", [:], signedIn: true)
        return (answer["user"] as? [String: Any])?["name"] as? String
    }

    public func nowPlaying(_ listen: Listen) async throws {
        var params = ["artist": listen.artist, "track": listen.title]
        if !listen.album.isEmpty { params["album"] = listen.album }
        if listen.duration > 0 { params["duration"] = String(Int(listen.duration.rounded())) }
        if let number = listen.trackNumber { params["trackNumber"] = String(number) }
        _ = try await call("track.updateNowPlaying", params, signedIn: true)
    }

    public func submit(_ listens: [Listen]) async throws {
        guard !listens.isEmpty else { return }
        _ = try await call("track.scrobble", Self.scrobbleParameters(listens), signedIn: true)
    }

    static func scrobbleParameters(_ listens: [Listen]) -> [String: String] {
        var params: [String: String] = [:]
        for (i, listen) in listens.prefix(50).enumerated() {
            params["artist[\(i)]"] = listen.artist
            params["track[\(i)]"] = listen.title
            params["timestamp[\(i)]"] = String(Int(listen.startedAt.timeIntervalSince1970))
            if !listen.album.isEmpty { params["album[\(i)]"] = listen.album }
            if listen.duration > 0 { params["duration[\(i)]"] = String(Int(listen.duration.rounded())) }
            if let number = listen.trackNumber { params["trackNumber[\(i)]"] = String(number) }
            if let recording = listen.recordingMBID { params["mbid[\(i)]"] = recording }
            params["chosenByUser[\(i)]"] = "1"
        }
        return params
    }

    // MARK: Transport

    /// `api_sig`: every parameter but `format` and `callback`, sorted by name, names and values
    /// run together, the secret appended, MD5 in hex.
    static func signature(_ params: [String: String], secret: String) -> String {
        let joined = params.filter { $0.key != "format" && $0.key != "callback" }
            .sorted { $0.key < $1.key }
            .map { $0.key + $0.value }
            .joined() + secret
        return Insecure.MD5.hash(data: Data(joined.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    func request(_ method: String, _ extra: [String: String], signedIn: Bool) throws -> URLRequest {
        var params = extra
        params["method"] = method
        params["api_key"] = apiKey
        if signedIn {
            guard let sessionKey else { throw ServiceError.keyRefused }
            params["sk"] = sessionKey
        }
        params["api_sig"] = Self.signature(params, secret: secret)
        params["format"] = "json"
        var request = URLRequest(url: base)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = Data(Self.formEncoded(params).utf8)
        return request
    }

    static func formEncoded(_ params: [String: String]) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return params.sorted { $0.key < $1.key }.map { key, value in
            (key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key) + "="
                + (value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value)
        }.joined(separator: "&")
    }

    private func call(_ method: String, _ params: [String: String], signedIn: Bool) async throws -> [String: Any] {
        // Last.fm answers its errors (an unapproved token included) with 403 and a code in the body.
        let response = try await http.send(try request(method, params, signedIn: signedIn), readsAuthErrors: true)
        guard let object = try? JSONSerialization.jsonObject(with: response.data) as? [String: Any] else {
            if response.status == 401 || response.status == 403 { throw ServiceError.keyRefused }
            throw (200..<300).contains(response.status) ? ServiceError.badAnswer : ServiceError.status(response.status)
        }
        if let code = object["error"] as? Int {
            let message = object["message"] as? String ?? "Last.fm said no"
            switch code {
            case 14, 15: throw LastFMFailure.code(code, message)
            case 4, 9, 10, 26: throw ServiceError.keyRefused
            case 11, 16: throw ServiceError.status(503)
            case 29: throw ServiceError.rateLimited(retryAfter: nil)
            default: throw ServiceError.refused(message)
            }
        }
        return object
    }
}

enum LastFMFailure: Error {
    case code(Int, String)
}
