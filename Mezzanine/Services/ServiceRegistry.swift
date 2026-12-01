import AppKit
import Foundation
import Observation
import MezzanineKit

/// The optional services the person added (Settings ▸ Services), per Plex profile. Configs live
/// in defaults; tokens, session keys and secrets in the Keychain (`<bundleID>.services`). Checks
/// each one at launch, on wake and every 10 minutes, and hands out the capability providers.
/// Plex alone stays complete: with nothing added, nothing here does anything.
@MainActor @Observable
final class ServiceRegistry {
    private static let defaultsKey = "services.v1"
    static let checkInterval: Duration = .seconds(600)

    private(set) var configs: [ServiceConfig] = []
    private(set) var health: [UUID: ServiceHealth] = [:]
    private(set) var lastChecked: [UUID: Date] = [:]
    /// Listens waiting to be sent, per service.
    private(set) var waiting: [UUID: Int] = [:]
    /// When a listen last reached each service.
    private(set) var lastSent: [UUID: Date] = [:]

    @ObservationIgnored private weak var session: SessionStore?
    @ObservationIgnored private let keychain = Keychain(service: (Bundle.main.bundleIdentifier ?? "com.mezzanine.mac") + ".services",
                                                       label: "Mezzanine — service key")
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private var wakeObserver: NSObjectProtocol?
    @ObservationIgnored private(set) var scrobbles: ScrobbleCenter!

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.defaultsKey),
           let stored = try? JSONDecoder().decode([ServiceConfig].self, from: data) {
            configs = stored
        }
        scrobbles = ScrobbleCenter(registry: self)
    }

    func start(session: SessionStore) {
        self.session = session
        guard timer == nil else { return }
        timer = Task { [weak self] in
            // The profile arrives once the session is restored; until then no service is its.
            for _ in 0..<60 where self?.profileID == nil { try? await Task.sleep(for: .seconds(1)) }
            #if DEBUG
            self?.seedAurralFromEnvIfAsked()
            #endif
            while !Task.isCancelled {
                await self?.checkAll()
                await self?.scrobbles.flushAll()
                try? await Task.sleep(for: Self.checkInterval)
            }
        }
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                // The network takes a moment to come back after wake.
                try? await Task.sleep(for: .seconds(8))
                await self?.checkAll()
                await self?.scrobbles.flushAll()
            }
        }
    }

    /// The Plex profile in use; services belong to it.
    var profileID: String? { session?.activeProfileUUID }

    /// The profile's services, in the order they were added.
    var services: [ServiceConfig] {
        guard let profileID else { return [] }
        return configs.filter { $0.plexUserID == profileID }
    }

    func config(_ id: UUID) -> ServiceConfig? { configs.first { $0.id == id } }

    func health(of id: UUID) -> ServiceHealth { health[id] ?? .unknown }

    // MARK: Editing

    /// Adds or replaces a service with its secrets. `secret` is the token or session key;
    /// `apiSecret` Last.fm's shared secret.
    func save(_ config: ServiceConfig, secret: String, apiSecret: String? = nil) throws {
        try keychain.write(secret, for: config.id.uuidString)
        if let apiSecret { try keychain.write(apiSecret, for: config.id.uuidString + ".secret") }
        if let index = configs.firstIndex(where: { $0.id == config.id }) {
            var updated = configs
            updated[index] = config
            configs = updated
        } else {
            configs = configs + [config]
        }
        persist()
        health[config.id] = .unknown
        Task { await check(config.id) }
    }

    func setEnabled(_ id: UUID, _ enabled: Bool) {
        guard let index = configs.firstIndex(where: { $0.id == id }) else { return }
        var updated = configs
        updated[index].enabled = enabled
        configs = updated
        persist()
        if enabled { Task { await check(id); await scrobbles.flush(id) } }
    }

    /// Forgets the service on this Mac: its secrets and any listens still waiting for it.
    func remove(_ id: UUID) {
        keychain.delete(id.uuidString)
        keychain.delete(id.uuidString + ".secret")
        configs = configs.filter { $0.id != id }
        health[id] = nil
        lastChecked[id] = nil
        waiting[id] = nil
        lastSent[id] = nil
        persist()
        Task { await scrobbles.discard(id) }
    }

    func secret(_ id: UUID) -> String? { keychain.read(id.uuidString) }
    func apiSecret(_ id: UUID) -> String? { keychain.read(id.uuidString + ".secret") }

    private func persist() {
        if let data = try? JSONEncoder().encode(configs) { UserDefaults.standard.set(data, forKey: Self.defaultsKey) }
    }

    // MARK: Providers and health

    /// A client for the service, or nil when its secret is missing.
    func scrobbler(for config: ServiceConfig) -> (any ScrobbleProvider)? {
        guard let secret = secret(config.id), !secret.isEmpty else { return nil }
        switch config.kind {
        case .listenBrainz:
            guard let base = config.address else { return nil }
            return ListenBrainzClient(base: base, token: secret)
        case .lastFM:
            guard let key = config.apiKey, let apiSecret = apiSecret(config.id) else { return nil }
            return LastFMClient(apiKey: key, secret: apiSecret, sessionKey: secret)
        case .tautulli, .aurral:
            return nil
        }
    }

    /// A Tautulli client for the service, or nil when it isn't one or its key is missing.
    func statsProvider(for config: ServiceConfig) -> (any ListeningStatsProvider)? {
        guard config.kind == .tautulli, let base = config.address, let secret = secret(config.id), !secret.isEmpty else { return nil }
        return TautulliClient(base: base, key: secret)
    }

    /// The profile's listening history service, when one is on (Stats counts Plex's history
    /// without it).
    var listeningStats: (config: ServiceConfig, provider: any ListeningStatsProvider)? {
        for config in services where config.enabled && config.kind.capabilities.contains(.listeningStats) {
            if let provider = statsProvider(for: config) { return (config, provider) }
        }
        return nil
    }

    /// The profile's Aurral, when one is on.
    var discovery: (config: ServiceConfig, client: AurralClient)? {
        for config in services where config.enabled && config.kind == .aurral {
            if let base = config.address, let secret = secret(config.id), !secret.isEmpty {
                return (config, AurralClient(base: base, key: secret))
            }
        }
        return nil
    }

    private func checker(for config: ServiceConfig) -> (any ServiceHealthChecking)? {
        switch config.kind {
        case .listenBrainz, .lastFM: scrobbler(for: config)
        case .tautulli: statsProvider(for: config)
        case .aurral: discovery.flatMap { $0.config.id == config.id ? $0.client : nil }
        }
    }

    func checkAll() async {
        for config in services where config.enabled { await check(config.id) }
    }

    func check(_ id: UUID) async {
        guard let config = config(id) else { return }
        guard let client = checker(for: config) else {
            health[id] = .keyRefused
            return
        }
        health[id] = .checking
        let result: ServiceHealth
        do {
            let user = try await client.check()
            result = .connected(user: user)
            if let user, config.userName != user, let index = configs.firstIndex(where: { $0.id == id }) {
                var updated = configs
                updated[index].userName = user
                configs = updated
                persist()
            }
        } catch {
            result = ServiceHealth(error)
        }
        // Removed while checking.
        guard self.config(id) != nil else { return }
        health[id] = result
        lastChecked[id] = Date()
    }

    /// Set by `ScrobbleCenter` after each send or queue change.
    func noteQueue(_ id: UUID, waiting count: Int, sent: Bool, error: ServiceError?) {
        guard config(id) != nil else { return }
        waiting[id] = count
        if sent { lastSent[id] = Date() }
        if let error {
            health[id] = ServiceHealth(error)
            lastChecked[id] = Date()
        } else if sent, !(health[id]?.isConnected ?? false) {
            health[id] = .connected(user: config(id)?.userName)
        }
    }

    #if DEBUG
    /// `-AurralFromEnv YES`: adds Aurral from `MEZZANINE_AURRAL_URL` / `MEZZANINE_AURRAL_KEY` (the dev
    /// env file) to the Debug container's profile, once. Debug builds only.
    func seedAurralFromEnvIfAsked() {
        guard UserDefaults.standard.bool(forKey: "AurralFromEnv"), let profileID,
              !services.contains(where: { $0.kind == .aurral }),
              let url = ProcessInfo.processInfo.environment["MEZZANINE_AURRAL_URL"].flatMap(ServiceConfig.parseAddress),
              let key = ProcessInfo.processInfo.environment["MEZZANINE_AURRAL_KEY"], !key.isEmpty else { return }
        try? save(ServiceConfig(kind: .aurral, baseURL: url, plexUserID: profileID), secret: key)
    }

    /// `-ServicesSeed YES`: one ListenBrainz on an address that never answers and one Last.fm
    /// without a sign-in, for review captures (Debug container only; no real service is asked).
    func seedForPreviewIfAsked() {
        guard UserDefaults.standard.bool(forKey: "ServicesSeed"), services.isEmpty, let profileID else { return }
        let lb = ServiceConfig(kind: .listenBrainz, baseURL: URL(string: "https://listens.invalid/apis/listenbrainz"),
                               plexUserID: profileID, userName: "listener")
        try? save(lb, secret: "preview-token")
        let fm = ServiceConfig(kind: .lastFM, enabled: false, plexUserID: profileID, apiKey: "preview")
        configs = configs + [fm]
        persist()
    }
    #endif
}
