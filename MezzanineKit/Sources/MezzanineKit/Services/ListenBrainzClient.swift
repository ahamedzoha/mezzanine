import Foundation

/// ListenBrainz (listenbrainz.org, or any server that speaks its API: Maloja, Koito). The user
/// token travels in the `Authorization` header only.
public struct ListenBrainzClient: ScrobbleProvider {
    public let base: URL
    private let token: String
    private let http: ServiceHTTP
    private let clientVersion: String

    public var batchLimit: Int { 100 }

    public init(base: URL, token: String, http: ServiceHTTP = ServiceHTTP(), clientVersion: String = ServiceHTTP.userAgent) {
        self.base = base
        self.token = token
        self.http = http
        self.clientVersion = clientVersion
    }

    /// Answers the user name the token belongs to.
    public func check() async throws -> String? {
        var request = URLRequest(url: endpoint("validate-token"))
        authorize(&request)
        let response = try await http.send(request)
        guard (200..<300).contains(response.status) || response.status == 400 else { throw ServiceError.status(response.status) }
        guard let answer = try? JSONDecoder().decode(Validation.self, from: response.data) else { throw ServiceError.badAnswer }
        guard answer.valid == true else { throw ServiceError.keyRefused }
        return answer.userName
    }

    public func nowPlaying(_ listen: Listen) async throws {
        try await post(type: "playing_now", [payload(listen, timestamped: false)])
    }

    public func submit(_ listens: [Listen]) async throws {
        guard !listens.isEmpty else { return }
        try await post(type: listens.count == 1 ? "single" : "import", listens.map { payload($0, timestamped: true) })
    }

    // MARK: Requests

    func endpoint(_ name: String) -> URL {
        base.appendingPathComponent("1").appendingPathComponent(name)
    }

    private func authorize(_ request: inout URLRequest) {
        request.setValue("Token \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
    }

    func submitRequest(type: String, _ payload: [[String: Any]]) throws -> URLRequest {
        var request = URLRequest(url: endpoint("submit-listens"))
        request.httpMethod = "POST"
        authorize(&request)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["listen_type": type, "payload": payload], options: [.sortedKeys])
        return request
    }

    private func post(type: String, _ payload: [[String: Any]]) async throws {
        let response = try await http.send(try submitRequest(type: type, payload))
        guard (200..<300).contains(response.status) else {
            let reason = (try? JSONDecoder().decode(Failure.self, from: response.data))?.error
            if response.status == 400 || response.status == 404 { throw ServiceError.refused(reason ?? "The listen was refused") }
            throw ServiceError.status(response.status)
        }
    }

    func payload(_ listen: Listen, timestamped: Bool) -> [String: Any] {
        var info: [String: Any] = [
            "media_player": "Mezzanine",
            "submission_client": "Mezzanine",
            "submission_client_version": clientVersion,
        ]
        if listen.duration > 0 { info["duration_ms"] = Int((listen.duration * 1000).rounded()) }
        if let number = listen.trackNumber { info["tracknumber"] = number }
        if let recording = listen.recordingMBID { info["recording_mbid"] = recording }
        var metadata: [String: Any] = [
            "artist_name": listen.artist,
            "track_name": listen.title,
            "additional_info": info,
        ]
        if !listen.album.isEmpty { metadata["release_name"] = listen.album }
        var out: [String: Any] = ["track_metadata": metadata]
        if timestamped { out["listened_at"] = Int(listen.startedAt.timeIntervalSince1970) }
        return out
    }

    private struct Validation: Decodable {
        var valid: Bool?
        var userName: String?
        enum CodingKeys: String, CodingKey { case valid, userName = "user_name" }
    }

    private struct Failure: Decodable { var error: String? }
}
