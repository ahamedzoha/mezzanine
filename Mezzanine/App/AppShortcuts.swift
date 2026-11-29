import AppIntents
import MezzanineKit

/// What Shortcuts, Siri and Spotlight's actions reach the app through. They act on the profile in
/// use and never switch it, so a protected one can't be opened this way.
@MainActor
final class IntentBridge {
    static let shared = IntentBridge()
    private init() {}

    private(set) weak var session: SessionStore?
    private(set) weak var library: LibraryStore?
    private(set) weak var playback: PlaybackCoordinator?
    private(set) weak var commands: AppCommandCenter?
    weak var music: MusicActions?
    weak var radio: MusicRadio?

    func start(session: SessionStore, library: LibraryStore, playback: PlaybackCoordinator, commands: AppCommandCenter) {
        self.session = session
        self.library = library
        self.playback = playback
        self.commands = commands
    }

    /// The server and profile in use.
    var owner: String? { library?.indexKey }

    nonisolated static func ratingKey(_ id: String, owner: String) -> String? {
        id.hasPrefix(owner + "|") ? String(id.dropFirst(owner.count + 1)) : nil
    }

    func title(_ entity: TitleEntity) -> PlexMetadata? {
        guard let owner, let key = Self.ratingKey(entity.id, owner: owner) else { return nil }
        return (try? library?.index?.item(key))??.metadata()
    }

    /// Waits (the app may just have been launched) until it's connected and has its library.
    func ready() async throws {
        for _ in 0..<150 {
            if session?.phase == .ready, library?.index != nil { return }
            if session?.phase == .signedOut, session?.token == nil { throw IntentProblem.signedOut }
            try await Task.sleep(for: .milliseconds(100))
        }
        throw IntentProblem.notConnected
    }
}

nonisolated enum IntentProblem: Error, CustomLocalizedStringResourceConvertible {
    case signedOut, notConnected, nothingToResume, nothingUnwatched, gone, noMusic

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .signedOut: "Open Mezzanine and sign in to Plex first."
        case .notConnected: "Mezzanine couldn’t reach your Plex server."
        case .nothingToResume: "Nothing is in progress."
        case .nothingUnwatched: "Nothing unwatched here."
        case .gone: "That title isn’t on the server any more."
        case .noMusic: "There’s no music library on this server."
        }
    }
}

/// A film or show of the profile in use.
nonisolated struct TitleEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Title")
    static let defaultQuery = TitleQuery()

    let id: String
    let name: String
    let detail: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)", subtitle: "\(detail)") }

    /// `owner` is the server and profile: a saved shortcut never opens another one's title.
    init(_ item: PlexMetadata, owner: String) {
        id = "\(owner)|\(item.ratingKey)"
        name = item.title
        detail = [item.kind == .show ? "Show" : "Film", item.year.map(String.init)].compactMap { $0 }.joined(separator: " · ")
    }
}

nonisolated struct TitleQuery: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [TitleEntity] {
        let bridge = await IntentBridge.shared
        try await bridge.ready()
        guard let index = await bridge.library?.index, let owner = await bridge.owner else { return [] }
        return identifiers.compactMap { id in
            guard let key = IntentBridge.ratingKey(id, owner: owner) else { return nil }
            return (try? index.item(key))??.metadata().map { TitleEntity($0, owner: owner) }
        }
    }

    func entities(matching string: String) async throws -> [TitleEntity] {
        let bridge = await IntentBridge.shared
        try await bridge.ready()
        guard let library = await bridge.library, let owner = await bridge.owner else { return [] }
        return await library.search(string).filter { $0.kind == .movie || $0.kind == .show }.prefix(20).map { TitleEntity($0, owner: owner) }
    }

    func suggestedEntities() async throws -> [TitleEntity] {
        let bridge = await IntentBridge.shared
        try await bridge.ready()
        guard let library = await bridge.library, let owner = await bridge.owner else { return [] }
        return await library.wallItems(limit: 20).map { TitleEntity($0, owner: owner) }
    }
}

nonisolated struct ResumeWatchingIntent: AppIntent {
    static let title: LocalizedStringResource = "Resume Watching"
    static let description = IntentDescription("Plays what you were watching last, from where you stopped.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        let bridge = IntentBridge.shared
        try await bridge.ready()
        if bridge.library?.continueItems.isEmpty == true { await bridge.library?.loadContinue() }
        guard let item = bridge.library?.continueItems.first else { throw IntentProblem.nothingToResume }
        await bridge.playback?.play(item, from: nil)
        return .result()
    }
}

struct PlayNextEpisodeIntent: AppIntent {
    nonisolated static let title: LocalizedStringResource = "Play Next Episode"
    nonisolated static let description = IntentDescription("Plays a show’s next unwatched episode, or a film.")
    nonisolated static let openAppWhenRun = true

    @Parameter(title: "Title") var target: TitleEntity
    nonisolated static var parameterSummary: some ParameterSummary { Summary("Play the next episode of \(\.$target)") }

    @MainActor
    func perform() async throws -> some IntentResult {
        let bridge = IntentBridge.shared
        try await bridge.ready()
        guard let item = bridge.title(target) else { throw IntentProblem.gone }
        await bridge.playback?.play(item, from: nil)
        return .result()
    }
}

struct OpenTitleIntent: AppIntent {
    nonisolated static let title: LocalizedStringResource = "Open Title"
    nonisolated static let description = IntentDescription("Shows a film’s or show’s page.")
    nonisolated static let openAppWhenRun = true

    @Parameter(title: "Title") var target: TitleEntity
    nonisolated static var parameterSummary: some ParameterSummary { Summary("Open \(\.$target)") }

    @MainActor
    func perform() async throws -> some IntentResult {
        let bridge = IntentBridge.shared
        try await bridge.ready()
        guard let item = bridge.title(target) else { throw IntentProblem.gone }
        bridge.commands?.openWhenReady(item.ratingKey)
        return .result()
    }
}

nonisolated struct SurpriseMeIntent: AppIntent {
    static let title: LocalizedStringResource = "Surprise Me"
    static let description = IntentDescription("Shows a random unwatched film or show.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        let bridge = IntentBridge.shared
        try await bridge.ready()
        guard let item = await bridge.library?.surprise(section: nil, kinds: ["movie", "show"]) else { throw IntentProblem.nothingUnwatched }
        bridge.commands?.openWhenReady(item.ratingKey)
        return .result()
    }
}

/// An artist or album of the profile in use.
nonisolated struct MusicEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Music")
    static let defaultQuery = MusicQuery()

    let id: String
    let name: String
    let detail: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)", subtitle: "\(detail)") }

    init(_ item: PlexMetadata, owner: String) {
        id = "\(owner)|\(item.ratingKey)"
        name = item.title
        detail = item.kind == .artist ? "Artist" : (["Album", item.parentTitle, item.year.map(String.init)].compactMap { $0 }.joined(separator: " · "))
    }
}

nonisolated struct MusicQuery: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [MusicEntity] {
        let bridge = await IntentBridge.shared
        try await bridge.ready()
        guard let index = await bridge.library?.index, let owner = await bridge.owner else { return [] }
        return identifiers.compactMap { id in
            guard let key = IntentBridge.ratingKey(id, owner: owner) else { return nil }
            return (try? index.item(key))??.metadata().map { MusicEntity($0, owner: owner) }
        }
    }

    func entities(matching string: String) async throws -> [MusicEntity] {
        let bridge = await IntentBridge.shared
        try await bridge.ready()
        guard let library = await bridge.library, let owner = await bridge.owner else { return [] }
        return await library.searchMusic(string, limit: 40).filter { $0.kind == .artist || $0.kind == .album }
            .prefix(20).map { MusicEntity($0, owner: owner) }
    }

    func suggestedEntities() async throws -> [MusicEntity] {
        let bridge = await IntentBridge.shared
        try await bridge.ready()
        guard let library = await bridge.library, let owner = await bridge.owner,
              let section = await bridge.commands?.musicSections.first?.key else { return [] }
        let albums = await library.items(LibraryQuery(section: section, kinds: ["album"], sort: .recentlyPlayed))
        return albums.prefix(20).map { MusicEntity($0, owner: owner) }
    }
}

struct PlayMusicIntent: AppIntent {
    nonisolated static let title: LocalizedStringResource = "Play Music"
    nonisolated static let description = IntentDescription("Plays an album, or an artist’s songs.")
    nonisolated static let openAppWhenRun = true

    @Parameter(title: "Album or artist") var target: MusicEntity
    @Parameter(title: "Shuffle", default: false) var shuffled: Bool
    nonisolated static var parameterSummary: some ParameterSummary { Summary("Play \(\.$target)") { \.$shuffled } }

    @MainActor
    func perform() async throws -> some IntentResult {
        let bridge = IntentBridge.shared
        try await bridge.ready()
        guard let owner = bridge.owner, let key = IntentBridge.ratingKey(target.id, owner: owner),
              let item = (try? bridge.library?.index?.item(key))??.metadata() else { throw IntentProblem.gone }
        bridge.music?.play(item, shuffled: shuffled)
        return .result()
    }
}

struct StartArtistRadioIntent: AppIntent {
    nonisolated static let title: LocalizedStringResource = "Start Radio"
    nonisolated static let description = IntentDescription("Plays an endless station from an artist or album: it, then music like it.")
    nonisolated static let openAppWhenRun = true

    @Parameter(title: "Artist or album") var target: MusicEntity
    nonisolated static var parameterSummary: some ParameterSummary { Summary("Start radio from \(\.$target)") }

    @MainActor
    func perform() async throws -> some IntentResult {
        let bridge = IntentBridge.shared
        try await bridge.ready()
        guard let owner = bridge.owner, let key = IntentBridge.ratingKey(target.id, owner: owner),
              let item = (try? bridge.library?.index?.item(key))??.metadata() else { throw IntentProblem.gone }
        bridge.radio?.startRadio(from: item)
        return .result()
    }
}

nonisolated struct PlayLibraryRadioIntent: AppIntent {
    static let title: LocalizedStringResource = "Play Whole Library Radio"
    static let description = IntentDescription("Plays the whole music library as an endless station, leaning on what you play and rate.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        let bridge = IntentBridge.shared
        try await bridge.ready()
        guard bridge.commands?.musicSections.isEmpty == false else { throw IntentProblem.noMusic }
        bridge.radio?.start(.library, title: "Whole Library")
        return .result()
    }
}

nonisolated struct MezzanineShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: ResumeWatchingIntent(), phrases: ["Resume watching in \(.applicationName)", "Resume \(.applicationName)"],
                    shortTitle: "Resume Watching", systemImageName: "play.fill")
        AppShortcut(intent: PlayNextEpisodeIntent(), phrases: ["Play next episode in \(.applicationName)"],
                    shortTitle: "Play Next Episode", systemImageName: "forward.end.fill")
        AppShortcut(intent: OpenTitleIntent(), phrases: ["Open a title in \(.applicationName)"],
                    shortTitle: "Open Title", systemImageName: "film")
        AppShortcut(intent: SurpriseMeIntent(), phrases: ["Surprise me in \(.applicationName)", "Surprise me with \(.applicationName)"],
                    shortTitle: "Surprise Me", systemImageName: "dice")
        AppShortcut(intent: PlayMusicIntent(), phrases: ["Play music in \(.applicationName)", "Play \(\.$target) in \(.applicationName)"],
                    shortTitle: "Play Music", systemImageName: "music.note")
        AppShortcut(intent: StartArtistRadioIntent(), phrases: ["Start radio in \(.applicationName)", "Start \(\.$target) radio in \(.applicationName)"],
                    shortTitle: "Start Radio", systemImageName: "dot.radiowaves.left.and.right")
        AppShortcut(intent: PlayLibraryRadioIntent(), phrases: ["Play library radio in \(.applicationName)"],
                    shortTitle: "Library Radio", systemImageName: "radio")
    }
}
