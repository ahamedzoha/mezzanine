import Foundation

/// The optional services Mezzanine can talk to. Plex alone stays a complete app: every feature a
/// service adds is hidden without it (ROADMAP §2).
public enum ServiceKind: String, Sendable, Hashable, Codable, CaseIterable, Identifiable {
    case listenBrainz
    case lastFM

    public var id: String { rawValue }

    public var name: String {
        switch self {
        case .listenBrainz: "ListenBrainz"
        case .lastFM: "Last.fm"
        }
    }

    /// What the service adds, in a few words (the Add sheet and the row's subtitle).
    public var summary: String {
        switch self {
        case .listenBrainz: "Sends the songs you listen to to your ListenBrainz profile."
        case .lastFM: "Scrobbles the songs you listen to to your Last.fm profile."
        }
    }

    public enum Auth: Sendable, Hashable {
        /// A user token pasted from the service's settings page.
        case userToken
        /// The service's sign-in page in the browser, with the person's own API account.
        case signedWebSignIn
    }

    public var auth: Auth {
        switch self {
        case .listenBrainz: .userToken
        case .lastFM: .signedWebSignIn
        }
    }

    /// The address used when the person doesn't give one. Nil: an address is required.
    public var defaultBaseURL: URL? {
        switch self {
        case .listenBrainz: URL(string: "https://api.listenbrainz.org")
        case .lastFM: URL(string: "https://ws.audioscrobbler.com/2.0/")
        }
    }

    /// Whether the person may point it somewhere else (a self-hosted ListenBrainz-compatible
    /// server such as Maloja or Koito).
    public var allowsCustomAddress: Bool { self == .listenBrainz }

    public enum Capability: Sendable, Hashable {
        case scrobble
    }

    public var capabilities: Set<Capability> { [.scrobble] }
}
