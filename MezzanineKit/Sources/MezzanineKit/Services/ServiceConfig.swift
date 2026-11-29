import Foundation

/// One service as the person added it. The secret (token, session key) is not here: it lives
/// in the Keychain under `id`.
public struct ServiceConfig: Sendable, Hashable, Codable, Identifiable {
    public var id: UUID
    public var kind: ServiceKind
    /// Nil uses the kind's default address.
    public var baseURL: URL?
    public var enabled: Bool
    /// The Plex profile (account or Home member uuid) it was added under: scrobblers follow the
    /// profile, so a Home member's listens never reach the owner's history.
    public var plexUserID: String
    /// What the service calls the signed-in user ("zoha" on ListenBrainz), from the last check.
    public var userName: String?
    /// Last.fm only: the person's own API account (the key is public, the secret goes to the
    /// Keychain next to the session key).
    public var apiKey: String?

    public init(id: UUID = UUID(), kind: ServiceKind, baseURL: URL? = nil, enabled: Bool = true,
                plexUserID: String, userName: String? = nil, apiKey: String? = nil) {
        self.id = id
        self.kind = kind
        self.baseURL = baseURL
        self.enabled = enabled
        self.plexUserID = plexUserID
        self.userName = userName
        self.apiKey = apiKey
    }

    public var address: URL? { baseURL ?? kind.defaultBaseURL }

    /// The address as a person reads it (no scheme for the defaults).
    public var displayAddress: String {
        guard let address else { return "" }
        return (address.host() ?? address.absoluteString) + (address.port.map { ":\($0)" } ?? "")
    }

    /// Reads a typed address: adds `https://` when no scheme is given, rejects anything that
    /// isn't http(s) with a host.
    public static func parseAddress(_ text: String) -> URL? {
        var raw = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return nil }
        if !raw.contains("://") { raw = "https://" + raw }
        guard let url = URL(string: raw), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https", let host = url.host(), !host.isEmpty else { return nil }
        return url
    }
}

/// A service's state from its last check.
public enum ServiceHealth: Sendable, Hashable {
    case unknown
    case checking
    case connected(user: String?)
    case unreachable
    case keyRefused
    /// An HTML page answered (a sign-in page in front of the service, like Authentik).
    case behindSignInPage
    case failed(String)

    public var isConnected: Bool { if case .connected = self { true } else { false } }

    public var label: String {
        switch self {
        case .unknown: "Not checked"
        case .checking: "Checking…"
        case .connected(let user): user.map { "Connected as \($0)" } ?? "Connected"
        case .unreachable: "Not reachable from here"
        case .keyRefused: "Sign-in refused"
        case .behindSignInPage: "A sign-in page answered instead of the service"
        case .failed(let message): message
        }
    }

    public init(_ error: Error) {
        switch error as? ServiceError {
        case .unreachable?: self = .unreachable
        case .keyRefused?: self = .keyRefused
        case .signInPage?: self = .behindSignInPage
        case .rateLimited?: self = .failed("Busy, trying again later")
        case .status(let code)?: self = .failed("The service answered \(code)")
        case .refused(let message)?: self = .failed(message)
        case .badAnswer?: self = .failed("The service answered something unexpected")
        case nil: self = .unreachable
        }
    }
}
