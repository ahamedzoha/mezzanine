import Foundation
import MezzanineKit

/// Hands what music plays to the profile's scrobblers (ListenBrainz, Last.fm): a "now playing"
/// notice when a song starts, and a listen once it was heard for half its length or four
/// minutes. Listens go through a file queue per service, so they survive being offline.
///
/// `-MezzanineNoActivity YES` prints `ACTION scrobble …` and sends and queues nothing;
/// `-ServicesDryRun YES` queues nothing and logs what would be sent; `-ScrobbleTrace YES` logs
/// each decision with the `SCROBBLE` tag.
@MainActor
final class ScrobbleCenter {
    private unowned let registry: ServiceRegistry
    private var queues: [UUID: ScrobbleQueue] = [:]
    private var flushing: Set<UUID> = []

    init(registry: ServiceRegistry) {
        self.registry = registry
    }

    private static var noActivity: Bool { ActivityReporter.isDisabled }
    private static var dryRun: Bool { UserDefaults.standard.bool(forKey: "ServicesDryRun") }
    private static var trace: Bool { UserDefaults.standard.bool(forKey: "ScrobbleTrace") }

    private func log(_ message: @autoclosure () -> String) {
        if Self.trace { print("SCROBBLE \(message())") }
    }

    /// The scrobblers that hear about this profile's music now.
    private var active: [ServiceConfig] {
        registry.services.filter { $0.enabled && $0.kind.capabilities.contains(.scrobble) }
    }

    var hasScrobblers: Bool { !active.isEmpty }

    // MARK: From the music session

    func nowPlaying(_ track: QueuedTrack) {
        guard ScrobbleRules.isNowPlayingEligible(duration: track.duration) else { return }
        let listen = Listen(track, startedAt: Date())
        guard listen.isNameable else { return }
        for config in active {
            if Self.noActivity {
                print("ACTION scrobble \(config.kind.rawValue) nowPlaying \(track.ratingKey)")
                continue
            }
            guard let client = registry.scrobbler(for: config) else { continue }
            if Self.dryRun {
                print("SCROBBLE dry-run \(config.kind.rawValue) nowPlaying \(track.ratingKey)")
                continue
            }
            Task {
                do { try await client.nowPlaying(listen); self.log("\(config.kind.rawValue) nowPlaying ok") }
                catch { self.log("\(config.kind.rawValue) nowPlaying failed \(error)") }
            }
        }
    }

    /// The song stopped (ended, skipped, or the app quits) after `listened` seconds of real play.
    /// Returns once the listen is in each queue; sending happens afterwards.
    func finished(_ track: QueuedTrack, startedAt: Date, tracker: ListenTracker, recordingMBID: String? = nil) async {
        log("\(track.ratingKey) listened=\(Int(tracker.listened))/\(Int(track.duration)) counts=\(tracker.counts) recording=\(recordingMBID ?? "none")")
        guard tracker.counts else { return }
        var listen = Listen(track, startedAt: startedAt)
        listen.recordingMBID = recordingMBID
        guard listen.isNameable else { return }
        for config in active {
            if Self.noActivity {
                print("ACTION scrobble \(config.kind.rawValue) listen \(track.ratingKey) listened=\(Int(tracker.listened)) recording=\(recordingMBID ?? "none")")
                continue
            }
            if Self.dryRun {
                print("SCROBBLE dry-run \(config.kind.rawValue) listen \(track.ratingKey) recording=\(recordingMBID ?? "none")")
                continue
            }
            let queue = queue(for: config.id)
            await queue.append(listen)
            registry.noteQueue(config.id, waiting: await queue.count, sent: false, error: nil)
            Task { await flush(config.id) }
        }
    }

    // MARK: Sending

    func flushAll() async {
        guard !Self.noActivity, !Self.dryRun else { return }
        for config in active { await flush(config.id) }
    }

    /// At quit: sends what's waiting (the song just stopped is queued by then) for at most
    /// `seconds`. Past that the request is cancelled and the listens stay queued for the next launch.
    func flushBeforeQuit(within seconds: Double = 3) async {
        let sending = Task {
            await flushAll()
            // `finished` starts its own send for the song that just stopped: wait for that too.
            while !flushing.isEmpty, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(100)) }
        }
        await withTaskGroup(of: Bool.self) { group in
            group.addTask { await sending.value; return true }
            group.addTask { try? await Task.sleep(for: .seconds(seconds)); return false }
            if await group.next() == false {
                log("quit before every listen went out; the rest wait for the next launch")
                sending.cancel()
            }
            group.cancelAll()
        }
    }

    func flush(_ id: UUID) async {
        guard !Self.noActivity, !Self.dryRun, !flushing.contains(id),
              let config = registry.config(id), config.enabled,
              let client = registry.scrobbler(for: config) else { return }
        let queue = queue(for: id)
        guard await queue.count > 0 else { return }
        flushing.insert(id)
        defer { flushing.remove(id) }
        let result = await queue.flush(to: client)
        let left = await queue.count
        switch result {
        case .sent(let n):
            log("\(config.kind.rawValue) sent \(n)")
            registry.noteQueue(id, waiting: left, sent: n > 0, error: nil)
        case .kept(let n, let error):
            log("\(config.kind.rawValue) sent \(n), kept \(left): \(error)")
            registry.noteQueue(id, waiting: left, sent: n > 0, error: error)
        }
    }

    /// Forgets the listens waiting for a removed service.
    func discard(_ id: UUID) async {
        await queue(for: id).clear()
        queues[id] = nil
    }

    /// Reads the waiting counts for Settings.
    func refreshCounts() async {
        for config in registry.services where config.kind.scrobbles {
            registry.noteQueue(config.id, waiting: await queue(for: config.id).count, sent: false, error: nil)
        }
    }

    private func queue(for id: UUID) -> ScrobbleQueue {
        if let queue = queues[id] { return queue }
        let support = (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                    appropriateFor: nil, create: true)) ?? URL.temporaryDirectory
        let file = support.appendingPathComponent("Scrobbles", isDirectory: true)
            .appendingPathComponent(id.uuidString).appendingPathExtension("json")
        let queue = ScrobbleQueue(file: file)
        queues[id] = queue
        return queue
    }
}
