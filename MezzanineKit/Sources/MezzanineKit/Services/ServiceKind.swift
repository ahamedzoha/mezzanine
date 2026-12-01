import Foundation

/// The optional services Mezzanine can talk to. Plex alone stays a complete app: every feature a
/// service adds is hidden without it (ROADMAP §2).
public enum ServiceKind: String, Sendable, Hashable, Codable, CaseIterable, Identifiable {
    case listenBrainz
    case lastFM
    case tautulli
    case aurral

    public var id: String { rawValue }

    public var name: String {
        switch self {
        case .listenBrainz: "ListenBrainz"
        case .lastFM: "Last.fm"
        case .tautulli: "Tautulli"
        case .aurral: "Aurral"
        }
    }

    /// What the service adds, in a few words (the Add sheet and the row's subtitle).
    public var summary: String {
        switch self {
        case .listenBrainz: "Sends the songs you listen to to your ListenBrainz profile."
        case .lastFM: "Scrobbles the songs you listen to to your Last.fm profile."
        case .tautulli: "Exact listening time for Music ▸ Stats, from your server's history."
        case .aurral: "Music ▸ Discover: recommendations, charts, previews and album requests."
        }
    }

    public enum Auth: Sendable, Hashable {
        /// A user token pasted from the service's settings page.
        case userToken
        /// The service's sign-in page in the browser, with the person's own API account.
        case signedWebSignIn
        /// An API key from the service's own settings, with the address of the server.
        case apiKey
    }

    public var auth: Auth {
        switch self {
        case .listenBrainz: .userToken
        case .lastFM: .signedWebSignIn
        case .tautulli, .aurral: .apiKey
        }
    }

    /// The address used when the person doesn't give one. Nil: an address is required.
    public var defaultBaseURL: URL? {
        switch self {
        case .listenBrainz: URL(string: "https://api.listenbrainz.org")
        case .lastFM: URL(string: "https://ws.audioscrobbler.com/2.0/")
        case .tautulli, .aurral: nil
        }
    }

    /// Whether the person may point it somewhere else (a self-hosted ListenBrainz-compatible
    /// server such as Maloja or Koito).
    public var allowsCustomAddress: Bool { self != .lastFM }

    public enum Capability: Sendable, Hashable {
        case scrobble
        case listeningStats
        case discovery
    }

    public var capabilities: Set<Capability> {
        switch self {
        case .listenBrainz, .lastFM: [.scrobble]
        case .tautulli: [.listeningStats]
        case .aurral: [.discovery]
        }
    }

    /// Whether it sends the songs being played (and so belongs in the scrobble queue).
    public var scrobbles: Bool { capabilities.contains(.scrobble) }
}
