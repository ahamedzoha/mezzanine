import SwiftUI
import MezzanineKit
import MezzaninePlayback

/// Holds quit until the final timeline report is sent (≤ 2 s), so quitting
/// mid-film still saves the resume point.
final class AppDelegate: NSObject, NSApplicationDelegate {
    var beforeQuit: (() async -> Void)?

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let beforeQuit else { return .terminateNow }
        Task { @MainActor in
            await beforeQuit()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}

@main
struct MezzanineApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var session: SessionStore
    @State private var player: MezzaninePlayer
    @State private var playback: PlaybackCoordinator
    @State private var commands = AppCommandCenter()
    @State private var library = LibraryStore()
    @State private var notifier = NewEpisodeNotifier()
    @State private var updater = AppUpdater()
    @State private var remote = RemoteControl()
    @State private var layouts = HomeLayoutStore()
    @State private var downloads = DownloadStore()
    @State private var titleActions = TitleActions()
    @State private var pins = PinnedStore()
    @State private var diagnostics = Diagnostics()
    @State private var watchlist = WatchlistStore()
    @State private var spotlight = SpotlightIndex()
    @State private var sound: SoundSettings
    @State private var subtitleSources = SubtitleSourceSettings()
    @State private var subtitleFinder = SubtitleFinder()
    @State private var music = MusicSession()
    @State private var musicSound: MusicSoundSettings
    @State private var mediaFocus = MediaFocus()
    @State private var musicActions = MusicActions()
    @State private var musicRadio = MusicRadio()
    @State private var services = ServiceRegistry()
    @State private var listeningStats = ListeningStatsStore()
    @State private var discover = DiscoverStore()
    @State private var preview = PreviewPlayer()
    @State private var boost = MasterBoost()
    @AppStorage(MusicMenuBar.settingKey) private var showsMusicMenuBar = true

    init() {
        #if DEBUG
        PerfLog.mark("app init")
        #endif
        TitleFont.register()
        let session = SessionStore()
        let player = MezzaninePlayer.makeShared()
        _session = State(initialValue: session)
        _player = State(initialValue: player)
        _playback = State(initialValue: PlaybackCoordinator(player: player, session: session))
        // One watch on the output for film and music sound.
        let route = AudioRouteMonitor()
        _sound = State(initialValue: SoundSettings(route: route, player: player))
        _musicSound = State(initialValue: MusicSoundSettings(route: route))
    }

    var body: some Scene {
        Window("Mezzanine", id: "main") {
            AppShell()
                .environment(session)
                .environment(player)
                .environment(playback)
                .environment(commands)
                .environment(library)
                .environment(layouts)
                .environment(downloads)
                .environment(sound)
                .environment(subtitleSources)
                .environment(subtitleFinder)
                .environment(notifier)
                .environment(updater)
                .environment(remote)
                .environment(titleActions)
                .environment(pins)
                .environment(watchlist)
                .environment(spotlight)
                .environment(music)
                .environment(musicSound)
                .environment(mediaFocus)
                .environment(musicActions)
                .environment(musicRadio)
                .environment(services)
                .environment(listeningStats)
                .environment(discover)
                .environment(preview)
                .task {
                    musicActions.configure(session: session, library: library, music: music, commands: commands)
                    musicRadio.configure(session: session, library: library, music: music, commands: commands)
                    musicActions.radio = musicRadio
                    discover.configure(services: services, library: library, images: session.images)
                    preview.music = music
                    preview.resolve = { [weak discover] path in await discover?.previewURL(path) }
                    playback.downloads = downloads
                    playback.mediaFocus = mediaFocus
                    mediaFocus.playback = playback
                    mediaFocus.music = music
                    mediaFocus.sound = musicSound
                    music.configure(session: session, mediaFocus: mediaFocus, sound: musicSound)
                    music.scrobbles = services.scrobbles
                    music.boost = boost
                    sound.boost = boost
                    services.start(session: session)
                    diagnostics.start(session: session, library: library, playback: playback, sound: sound)
                    #if DEBUG
                    // -DiagnosticsReport YES writes the report into the container after 15 s (tests).
                    if UserDefaults.standard.bool(forKey: "DiagnosticsReport") {
                        Task {
                            try? await Task.sleep(for: .seconds(15))
                            let url = URL.temporaryDirectory.appending(path: "report.txt")
                            try? await diagnostics.report().write(to: url, atomically: true, encoding: .utf8)
                            print("DIAGNOSTICS \(url.path)")
                        }
                    }
                    #endif
                    IntentBridge.shared.start(session: session, library: library, playback: playback, commands: commands)
                    IntentBridge.shared.music = musicActions
                    IntentBridge.shared.radio = musicRadio
                    commands.resolveItem = { [weak library] key in (try? library?.index?.item(key))??.metadata() }
                    titleActions.start(session: session, library: library, playback: playback, commands: commands, pins: pins, watchlist: watchlist)
                    updater.isWatching = { [playback] in playback.item != nil }
                    notifier.start(library: library, session: session, commands: commands)
                    notifier.afterSync = { [weak notifier, weak discover, weak commands] in
                        for album in discover?.arrivals(section: commands?.musicSections.first?.key) ?? [] {
                            await notifier?.postAlbumArrived(title: album.title, artist: album.artist, ratingKey: album.ratingKey)
                        }
                    }
                    #if DEBUG
                    if UserDefaults.standard.bool(forKey: "NotifyTest") {
                        Task { try? await Task.sleep(for: .seconds(8)); await notifier.postTest() }
                    }
                    #endif
                    remote.start(playback: playback, session: session)
                    appDelegate.beforeQuit = { [playback, downloads, remote, music, services] in
                        remote.stop()
                        await playback.finishForQuit()
                        await music.flushBeforeQuit()
                        await services.scrobbles?.flushBeforeQuit()
                        await downloads.suspendForQuit()
                    }
                    playback.onStopped = { [library] item, time, duration in
                        library.recordStop(item, at: time, duration: duration)
                    }
                    await session.restore()
                }
                #if DEBUG
                .modifier(LabLauncher())
                #endif
        }
        .defaultSize(width: 1440, height: 900)
        .windowResizability(.contentMinSize)
        .commands { MezzanineCommands(center: commands, sound: sound, session: session, downloads: downloads, updater: updater,
                                        actions: titleActions, library: library, diagnostics: diagnostics, music: music, musicSound: musicSound,
                                        musicActions: musicActions, services: services, preview: preview) }

        Settings {
            SettingsView()
                .environment(playback)
                .environment(session)
                .environment(library)
                .environment(layouts)
                .environment(downloads)
                .environment(sound)
                .environment(subtitleSources)
                .environment(notifier)
                .environment(updater)
                .environment(remote)
                .environment(spotlight)
                .environment(music)
                .environment(musicSound)
                .environment(commands)
                .environment(services)
                .environment(boost)
        }

        // The menu-bar mini player: while music is queued and Settings ▸ Music allows it.
        MenuBarExtra(isInserted: Binding(get: { showsMusicMenuBar && music.isActive }, set: { _ in })) {
            MusicMenuBar()
                .environment(session)
                .environment(music)
                .environment(musicActions)
        } label: {
            Image(systemName: music.isPlaying ? "waveform" : "music.note")
                .accessibilityLabel("Mezzanine Now Playing")
        }
        .menuBarExtraStyle(.window)

        Window("Keyboard Shortcuts", id: "shortcuts") {
            ShortcutsWindow()
        }
        .defaultSize(width: 520, height: 720)
        .windowResizability(.contentMinSize)
        // A reference window: it doesn't come back by itself after a relaunch.
        .restorationBehavior(.disabled)
        .defaultLaunchBehavior(.suppressed)

        #if DEBUG
        // Review captures: the rule sheet and collection picker as plain windows (window
        // snapshots of an attached sheet fail).
        Window("Sheet Preview", id: "sheetPreview") {
            SheetPreview()
                .environment(session)
                .environment(library)
                .environment(commands)
                .environment(subtitleSources)
        }
        Window("Lab", id: "lab") {
            LabView()
                .environment(session)
                .environment(player)
                .environment(playback)
                .environment(commands)
                .environment(library)
                .environment(layouts)
                .environment(downloads)
                .environment(subtitleSources)
                .environment(subtitleFinder)
        }
        .defaultSize(width: 1200, height: 800)
        #endif
    }
}

#if DEBUG
/// Opens the Lab window for the scripted matrix (`-LabAutoMatrix YES`).
private struct LabLauncher: ViewModifier {
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings
    func body(content: Content) -> some View {
        content.task {
            if LabAutoRunner.isEnabled || LabMusicRunner.isEnabled { openWindow(id: "lab") }
            // -MezzanineOpenWindow shortcuts: open a window at launch, for review captures.
            if let id = UserDefaults.standard.string(forKey: "MezzanineOpenWindow") {
                if id == "settings" { openSettings() } else { openWindow(id: id) }
            }
        }
    }
}
#endif

#if DEBUG
/// `-MezzanineOpenWindow sheetPreview -SheetPreviewKind picker|rules|mix`.
private struct SheetPreview: View {
    @Environment(AppCommandCenter.self) private var commands
    @Environment(SessionStore.self) private var session
    @Environment(LibraryStore.self) private var library
    @State private var artworkItem: PlexMetadata?
    var body: some View {
        let kind = UserDefaults.standard.string(forKey: "SheetPreviewKind")
        if kind == "artwork" {
            ZStack {
                Color.clear
                if let artworkItem, session.client != nil {
                    ArtworkPicker(request: ArtworkRequest(item: artworkItem, kind: .poster))
                }
            }
            .task(id: library.revision) {
                let key = UserDefaults.standard.string(forKey: "ArtworkKey") ?? "52003"
                artworkItem = try? library.index?.item(key)?.metadata()
            }
        } else if kind == "opensubtitles" {
            OpenSubtitlesSheet()
        } else if kind == "mix" {
            if let music = commands.musicSections.first {
                SmartShelfSheet(existing: ShelfSpec(title: "Deep Hi-Res", source: .smart(SmartRule(
                    sections: [music.key], kinds: ["track"],
                    conditions: [.quality(.hiRes), .notPlayedFor(days: 180), .mood("Energetic")], sort: .mostPlayed, limit: 100))),
                                scope: music.key, sections: commands.musicSections, isMix: true) { _ in }
            }
        } else if kind == "picker" {
            if session.client != nil && !commands.sections.isEmpty {
                CollectionPicker(sections: commands.sections, existing: []) { _, _ in }
            }
        } else {
            SmartShelfSheet(existing: ShelfSpec(title: "", source: .smart(SmartRule(
                conditions: [.watch(.unwatched), .genre("Comedy", excluded: false), .decade(1990), .minRating(7)],
                sort: .rating))), scope: HomeLayout.mainScope, sections: commands.sections) { _ in }
        }
    }
}
#endif

#if DEBUG
/// `PERF` lines for performance passes: milliseconds since the app's process started.
enum PerfLog {
    static let processStart: Date = {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.size
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0 else { return Date() }
        let t = info.kp_proc.p_starttime
        return Date(timeIntervalSince1970: Double(t.tv_sec) + Double(t.tv_usec) / 1_000_000)
    }()
    static func mark(_ what: String) {
        print(String(format: "PERF %@ +%.0f ms", what, Date().timeIntervalSince(processStart) * 1000))
    }
}
#endif
