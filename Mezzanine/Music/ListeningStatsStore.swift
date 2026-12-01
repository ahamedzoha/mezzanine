import Foundation
import Observation
import MezzanineKit

/// The listens Music ▸ Stats counts: Tautulli's history when the profile has it on (real
/// listened time), else the Plex server's (each listen counts the song's length). Loaded on
/// demand, kept for ten minutes per server, profile, section and source. Read-only: nothing here
/// writes to Plex or Tautulli.
@MainActor @Observable
final class ListeningStatsStore {
    enum Source: Equatable {
        case plex
        case tautulli
    }

    enum Phase: Equatable {
        case idle
        case loading
        case loaded
        case failed(String)
    }

    private(set) var plays: [ListeningPlay] = []
    private(set) var source: Source = .plex
    private(set) var phase: Phase = .idle
    /// Tautulli was on but didn't answer; Plex's history stands in (said quietly on the page).
    private(set) var fallbackReason: String?
    private(set) var loadedAt: Date?

    @ObservationIgnored private var loadedKey: String?
    @ObservationIgnored private var generation = 0
    static let freshFor: TimeInterval = 600

    /// Loads the section's listens for the profile in use unless they are fresh. `force` asks again.
    func load(section: String, session: SessionStore, library: LibraryStore, services: ServiceRegistry, force: Bool = false) async {
        guard let client = session.client, let account = session.account, let server = session.currentServer else {
            phase = .failed("Not connected to a server")
            return
        }
        let stats = services.listeningStats
        let key = [server.clientIdentifier, String(account.id), section, stats?.config.id.uuidString ?? "plex"].joined(separator: "|")
        if !force, key == loadedKey, let loadedAt, Date().timeIntervalSince(loadedAt) < Self.freshFor, phase == .loaded { return }
        generation += 1
        let asked = generation
        if key != loadedKey { plays = [] }
        phase = .loading
        var reason: String?
        var answer: (plays: [ListeningPlay], source: Source)?
        var failure: String?
        if let stats {
            do {
                // Tautulli's user id is the plex.tv account id, for the owner too.
                answer = (try await stats.provider.plays(accountID: account.id), .tautulli)
            } catch {
                reason = "Tautulli: " + ServiceHealth(error).label + ". Counting Plex’s history instead."
            }
        }
        if answer == nil {
            do {
                // Plex numbers the server owner's account 1; everyone else by their plex.tv id.
                let accountID = server.owned ? 1 : account.id
                let entries = try await client.musicHistory(section: section, accountID: accountID)
                let seconds = (try? library.index?.trackSeconds(section: section)) ?? [:]
                answer = (ListeningPlay.fromPlexHistory(entries, seconds: seconds), .plex)
            } catch {
                failure = "Plex didn’t answer: \(error.localizedDescription)"
            }
        }
        // A newer load started (another section, profile or a refresh): its answer wins.
        guard asked == generation else { return }
        fallbackReason = reason
        if let answer {
            plays = answer.plays
            source = answer.source
            loadedKey = key
            loadedAt = Date()
            phase = .loaded
        } else {
            phase = .failed(failure ?? "Couldn’t load your history")
        }
    }
}
