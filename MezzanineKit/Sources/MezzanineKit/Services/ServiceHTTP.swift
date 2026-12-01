import Foundation

/// Why a service call failed, in the terms Settings shows.
public enum ServiceError: Error, Sendable, Equatable {
    case unreachable
    /// 401 or 403, or the service's own "invalid token" answer.
    case keyRefused
    /// An HTML page answered a JSON call: a forward-auth sign-in page (Authentik) sits in front.
    case signInPage
    case rateLimited(retryAfter: TimeInterval?)
    case status(Int)
    /// The service said no, with its own reason (never contains the key).
    case refused(String)
    case badAnswer

    /// Worth keeping a listen for a later try (the service or the network is away), as opposed
    /// to an answer that will never change.
    public var isTemporary: Bool {
        switch self {
        case .unreachable, .rateLimited, .signInPage: true
        case .status(let code): code >= 500 || code == 408
        case .keyRefused, .refused, .badAnswer: false
        }
    }
}

/// The shared transport for service clients: JSON, 5 s timeouts, no redirects (a redirect is
/// how a sign-in page in front of a service shows itself), 401/403 mapped to `keyRefused`, and
/// `Retry-After`. Secrets travel in headers or bodies, never in logged URLs.
public struct ServiceHTTP: Sendable {
    public struct Response: Sendable {
        public var data: Data
        public var status: Int
        public var headers: [String: String]

        public init(data: Data, status: Int, headers: [String: String] = [:]) {
            self.data = data
            self.status = status
            self.headers = headers
        }

        public func header(_ name: String) -> String? {
            headers.first { $0.key.caseInsensitiveCompare(name) == .orderedSame }?.value
        }
    }

    public typealias Transport = @Sendable (URLRequest) async throws -> Response

    public static let timeout: TimeInterval = 5
    public static let userAgent: String = {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
        return "Mezzanine/\(version) (https://github.com/ahamedzoha/mezzanine)"
    }()

    private let transport: Transport

    public init(transport: Transport? = nil) {
        self.transport = transport ?? Self.liveTransport
    }

    /// Sends the request; answers the response for any status the caller decides about
    /// (2xx and 4xx other than 401/403/429), throws the rest. `readsAuthErrors` hands 401/403
    /// back too, for services that explain them in the body (Last.fm).
    public func send(_ request: URLRequest, readsAuthErrors: Bool = false) async throws -> Response {
        let response: Response
        do {
            response = try await transport(request)
        } catch let error as ServiceError {
            throw error
        } catch {
            throw ServiceError.unreachable
        }
        if (300..<400).contains(response.status) { throw ServiceError.signInPage }
        if Self.isHTML(response), (200..<300).contains(response.status) || response.status == 401 || response.status == 403 {
            throw ServiceError.signInPage
        }
        switch response.status {
        case 401, 403 where !readsAuthErrors: throw ServiceError.keyRefused
        case 429: throw ServiceError.rateLimited(retryAfter: response.header("Retry-After").flatMap(TimeInterval.init))
        case 500...: throw ServiceError.status(response.status)
        default: return response
        }
    }

    /// Sends the request and hands back whatever answered, redirects included (no mapping, no
    /// throwing on status): for callers that read a redirect's `Location` themselves.
    public func raw(_ request: URLRequest) async throws -> Response {
        do { return try await transport(request) } catch { throw ServiceError.unreachable }
    }

    static func isHTML(_ response: Response) -> Bool {
        if let type = response.header("Content-Type"), type.lowercased().contains("text/html") { return true }
        let head = response.data.prefix(64)
        guard let text = String(data: head, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() else { return false }
        return text.hasPrefix("<!doctype html") || text.hasPrefix("<html")
    }

    /// A URL as it may appear in a log: query values of keys that look secret are replaced.
    public static func redacted(_ url: URL?) -> String {
        guard let url, var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return "" }
        let secret: Set<String> = ["api_key", "apikey", "token", "sk", "api_sig", "session", "password"]
        components.queryItems = components.queryItems?.map { item in
            secret.contains(item.name.lowercased()) ? URLQueryItem(name: item.name, value: "…") : item
        }
        return components.string ?? ""
    }

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = timeout
        config.timeoutIntervalForResource = timeout * 3
        config.httpAdditionalHeaders = ["User-Agent": userAgent]
        config.httpCookieStorage = nil
        return URLSession(configuration: config, delegate: NoRedirects(), delegateQueue: nil)
    }()

    private static let liveTransport: Transport = { request in
        let (data, response) = try await session.data(for: request)
        let http = response as? HTTPURLResponse
        var headers: [String: String] = [:]
        for (key, value) in http?.allHeaderFields ?? [:] {
            if let k = key as? String, let v = value as? String { headers[k] = v }
        }
        return Response(data: data, status: http?.statusCode ?? 0, headers: headers)
    }

    private final class NoRedirects: NSObject, URLSessionTaskDelegate, Sendable {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest) async -> URLRequest? { nil }
    }
}
