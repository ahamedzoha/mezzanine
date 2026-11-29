import CryptoKit
import Foundation
import Testing
@testable import MezzanineKit

/// Invented songs, users and tokens only (public repo).
@Suite struct ServicesTests {
    final class Recorder: @unchecked Sendable {
        let lock = NSLock()
        var requests: [URLRequest] = []
        var answers: [ServiceHTTP.Response]
        init(_ answers: [ServiceHTTP.Response]) { self.answers = answers }
        func next(_ request: URLRequest) -> ServiceHTTP.Response {
            lock.lock(); defer { lock.unlock() }
            requests.append(request)
            return answers.isEmpty ? .init(data: Data(), status: 500) : answers.removeFirst()
        }
        var count: Int { lock.lock(); defer { lock.unlock() }; return requests.count }
    }

    static func json(_ object: Any, _ status: Int = 200) -> ServiceHTTP.Response {
        .init(data: try! JSONSerialization.data(withJSONObject: object), status: status, headers: ["Content-Type": "application/json"])
    }

    static func http(_ recorder: Recorder) -> ServiceHTTP { ServiceHTTP { recorder.next($0) } }

    static let start = Date(timeIntervalSince1970: 1_800_000_000)
    static let listen = Listen(title: "Paper Lanterns", artist: "The Harbour Lights", album: "Low Tide Hours",
                               duration: 239.4, trackNumber: 3, startedAt: start)

    // MARK: Transport

    @Test func htmlAnswerIsASignInPage() async {
        let recorder = Recorder([.init(data: Data("<!DOCTYPE html><html>".utf8), status: 200, headers: [:])])
        await #expect(throws: ServiceError.signInPage) { try await Self.http(recorder).send(URLRequest(url: URL(string: "https://lb.example/1/x")!)) }
        let redirect = Recorder([.init(data: Data(), status: 302, headers: ["Location": "https://auth.example"])])
        await #expect(throws: ServiceError.signInPage) { try await Self.http(redirect).send(URLRequest(url: URL(string: "https://lb.example/1/x")!)) }
    }

    @Test func statusMapping() async {
        for (status, error) in [(401, ServiceError.keyRefused), (403, .keyRefused), (429, .rateLimited(retryAfter: 30)), (502, .status(502))] {
            let recorder = Recorder([.init(data: Data("{}".utf8), status: status, headers: ["Retry-After": "30"])])
            await #expect(throws: error) { try await Self.http(recorder).send(URLRequest(url: URL(string: "https://lb.example")!)) }
        }
        #expect(ServiceError.status(503).isTemporary)
        #expect(!ServiceError.keyRefused.isTemporary)
        #expect(!ServiceError.refused("no").isTemporary)
    }

    @Test func redactsSecretsInURLs() {
        let url = URL(string: "https://lb.example/x?token=abc&api_key=def&page=2")!
        let text = ServiceHTTP.redacted(url)
        #expect(!text.contains("abc") && !text.contains("def"))
        #expect(text.contains("page=2"))
    }

    @Test func parsesTypedAddresses() {
        #expect(ServiceConfig.parseAddress("maloja.example.com/apis/listenbrainz")?.absoluteString == "https://maloja.example.com/apis/listenbrainz")
        #expect(ServiceConfig.parseAddress("http://192.168.1.50:42010")?.port == 42010)
        #expect(ServiceConfig.parseAddress("ftp://x.example") == nil)
        #expect(ServiceConfig.parseAddress("  ") == nil)
    }

    // MARK: Listening

    @Test func trackerCountsOnlyPlayedTime() {
        var tracker = ListenTracker(duration: 200)
        var t: TimeInterval = 0
        for _ in 0..<160 { tracker.sample(position: t, isPlaying: true); t += 0.25 }   // 40 s
        tracker.sample(position: 150, isPlaying: true)                                 // seek forward
        for _ in 0..<40 { tracker.sample(position: 150, isPlaying: false) }            // paused
        #expect(abs(tracker.listened - 39.75) < 0.01)
        #expect(!tracker.counts)
        var p: TimeInterval = 150
        for _ in 0..<240 { p += 0.25; tracker.sample(position: p, isPlaying: true) }   // 60 s more: 99.75 s
        #expect(!tracker.counts)
        p += 0.25; tracker.sample(position: p, isPlaying: true)                       // 100 s: half
        #expect(tracker.counts)
    }

    @Test func trackerIgnoresSeeksBack() {
        var tracker = ListenTracker(duration: 600)
        tracker.sample(position: 100, isPlaying: true)
        tracker.sample(position: 101, isPlaying: true)
        tracker.sample(position: 10, isPlaying: true)
        tracker.sample(position: 11, isPlaying: true)
        #expect(tracker.listened == 2)
    }

    @Test func queueKeepsListensAndBatches() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("queue.json")
        let now = Self.start.addingTimeInterval(3600)
        let queue = ScrobbleQueue(file: file, now: { now })
        for i in 0..<120 {
            var l = Self.listen
            l.startedAt = Self.start.addingTimeInterval(Double(i))
            await queue.append(l)
        }
        await queue.append(Self.listen)   // same play twice
        #expect(await queue.count == 120)
        // Survives a restart.
        #expect(await ScrobbleQueue(file: file, now: { now }).count == 120)

        let fake = FakeScrobbler(limit: 50)
        #expect(await queue.flush(to: fake) == .sent(120))
        #expect(fake.batches.map(\.count) == [50, 50, 20])
        #expect(await queue.count == 0)
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }

    @Test func queueKeepsWhenAwayAndDropsOld() async {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let now = Self.start.addingTimeInterval(15 * 86_400)
        let queue = ScrobbleQueue(file: dir.appendingPathComponent("q.json"), now: { now })
        await queue.append(Self.listen)  // older than 14 days
        #expect(await queue.count == 0)
        var fresh = Self.listen
        fresh.startedAt = now.addingTimeInterval(-60)
        await queue.append(fresh)
        let away = FakeScrobbler(limit: 50, error: .unreachable)
        #expect(await queue.flush(to: away) == .kept(sent: 0, error: .unreachable))
        #expect(await queue.count == 1)
        let refused = FakeScrobbler(limit: 50, error: .keyRefused)
        #expect(await queue.flush(to: refused) == .kept(sent: 0, error: .keyRefused))
        #expect(await queue.count == 1)
    }

    @Test func queueDropsAListenTheServiceRefuses() async {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let now = Self.start.addingTimeInterval(600)
        let queue = ScrobbleQueue(file: dir.appendingPathComponent("q.json"), now: { now })
        for i in 0..<3 {
            var l = Self.listen
            l.title = i == 1 ? "Bad Song" : "Song \(i)"
            l.startedAt = Self.start.addingTimeInterval(Double(i))
            await queue.append(l)
        }
        let picky = FakeScrobbler(limit: 50, refuses: "Bad Song")
        #expect(await queue.flush(to: picky) == .sent(2))
        #expect(await queue.count == 0)
    }

    final class FakeScrobbler: ScrobbleProvider, @unchecked Sendable {
        let batchLimit: Int
        let error: ServiceError?
        let refuses: String?
        var batches: [[Listen]] = []
        init(limit: Int, error: ServiceError? = nil, refuses: String? = nil) {
            batchLimit = limit; self.error = error; self.refuses = refuses
        }
        func check() async throws -> String? { "listener" }
        func nowPlaying(_ listen: Listen) async throws {}
        func submit(_ listens: [Listen]) async throws {
            if let error { throw error }
            if let refuses, listens.contains(where: { $0.title == refuses }) { throw ServiceError.refused("bad") }
            batches.append(listens)
        }
    }

    // MARK: ListenBrainz

    @Test func listenBrainzValidatesAndSubmits() async throws {
        let recorder = Recorder([
            Self.json(["code": 200, "message": "Token valid.", "valid": true, "user_name": "harbour_fan"]),
            Self.json(["status": "ok"]),
            Self.json(["status": "ok"]),
        ])
        let client = ListenBrainzClient(base: URL(string: "https://lb.example")!, token: "tok-123",
                                        http: Self.http(recorder), clientVersion: "9.9")
        #expect(try await client.check() == "harbour_fan")
        try await client.submit([Self.listen])
        try await client.nowPlaying(Self.listen)

        let check = recorder.requests[0]
        #expect(check.url?.path == "/1/validate-token")
        #expect(check.value(forHTTPHeaderField: "Authorization") == "Token tok-123")
        #expect(!(check.url?.absoluteString.contains("tok-123") ?? true))

        let submit = recorder.requests[1]
        #expect(submit.url?.path == "/1/submit-listens")
        let body = try #require(JSONSerialization.jsonObject(with: submit.httpBody!) as? [String: Any])
        #expect(body["listen_type"] as? String == "single")
        let item = try #require((body["payload"] as? [[String: Any]])?.first)
        #expect(item["listened_at"] as? Int == 1_800_000_000)
        let meta = try #require(item["track_metadata"] as? [String: Any])
        #expect(meta["track_name"] as? String == "Paper Lanterns")
        #expect(meta["release_name"] as? String == "Low Tide Hours")
        let info = try #require(meta["additional_info"] as? [String: Any])
        #expect(info["duration_ms"] as? Int == 239_400)
        #expect(info["tracknumber"] as? Int == 3)

        let playing = try #require(JSONSerialization.jsonObject(with: recorder.requests[2].httpBody!) as? [String: Any])
        #expect(playing["listen_type"] as? String == "playing_now")
        #expect((playing["payload"] as? [[String: Any]])?.first?["listened_at"] == nil)
    }

    @Test func listenBrainzSelfHostedPathAndRefusal() async throws {
        let recorder = Recorder([
            Self.json(["valid": false, "message": "Token invalid."]),
            Self.json(["code": 400, "error": "Value of listened_at too old"], 400),
        ])
        let client = ListenBrainzClient(base: URL(string: "https://maloja.example/apis/listenbrainz")!, token: "t",
                                        http: Self.http(recorder))
        await #expect(throws: ServiceError.keyRefused) { try await client.check() }
        await #expect(throws: ServiceError.refused("Value of listened_at too old")) { try await client.submit([Self.listen, Self.listen]) }
        #expect(recorder.requests[1].url?.path == "/apis/listenbrainz/1/submit-listens")
        let body = try #require(JSONSerialization.jsonObject(with: recorder.requests[1].httpBody!) as? [String: Any])
        #expect(body["listen_type"] as? String == "import")
    }

    // MARK: Last.fm

    @Test func lastFMSignature() {
        // md5("api_keyKmethodauth.getSessiontokenTsecret")
        let sig = LastFMClient.signature(["method": "auth.getSession", "api_key": "K", "token": "T", "format": "json"], secret: "secret")
        let expected = "api_keyKmethodauth.getSessiontokenTsecret"
        #expect(sig == md5(expected))
        #expect(sig.count == 32)
    }

    func md5(_ s: String) -> String {
        Insecure.MD5.hash(data: Data(s.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    @Test func md5KnownVector() {
        #expect(LastFMClient.signature([:], secret: "") == "d41d8cd98f00b204e9800998ecf8427e")
    }

    @Test func lastFMSignInFlow() async throws {
        let recorder = Recorder([
            Self.json(["token": "tok"]),
            Self.json(["error": 14, "message": "Unauthorized Token"], 403),
            Self.json(["session": ["name": "harbour_fan", "key": "sess", "subscriber": 0]]),
        ])
        let client = LastFMClient(apiKey: "key1", secret: "sec1", http: Self.http(recorder))
        let (token, page) = try await client.requestToken()
        #expect(token == "tok")
        #expect(page.absoluteString.contains("api_key=key1") && page.absoluteString.contains("token=tok"))
        #expect(try await client.session(for: token) == .waiting)
        #expect(try await client.session(for: token) == .signedIn(user: "harbour_fan", sessionKey: "sess"))
        for request in recorder.requests {
            #expect(request.httpMethod == "POST")
            #expect(request.url == LastFMClient.base)
            let body = String(data: request.httpBody!, encoding: .utf8)!
            #expect(body.contains("api_sig=") && body.contains("format=json"))
            #expect(!body.contains("sec1"))
        }
    }

    @Test func lastFMScrobbleAndErrors() async throws {
        let recorder = Recorder([
            Self.json(["scrobbles": ["@attr": ["accepted": 2, "ignored": 0]]]),
            Self.json(["error": 9, "message": "Invalid session key"], 403),
            Self.json(["error": 16, "message": "Temporarily unavailable"]),
        ])
        let client = LastFMClient(apiKey: "k", secret: "s", sessionKey: "sess", http: Self.http(recorder))
        var second = Self.listen
        second.title = "Salt & Rope"
        second.startedAt = Self.start.addingTimeInterval(240)
        try await client.submit([Self.listen, second])
        let body = String(data: recorder.requests[0].httpBody!, encoding: .utf8)!
        #expect(body.contains("method=track.scrobble"))
        #expect(body.contains("track%5B1%5D=Salt%20%26%20Rope"))
        #expect(body.contains("timestamp%5B0%5D=1800000000"))
        #expect(body.contains("sk=sess"))
        await #expect(throws: ServiceError.keyRefused) { try await client.nowPlaying(Self.listen) }
        await #expect(throws: ServiceError.status(503)) { try await client.submit([Self.listen]) }
        #expect(LastFMClient.scrobbleParameters(Array(repeating: Self.listen, count: 60)).keys.filter { $0.hasPrefix("track[") }.count == 50)
    }
}
