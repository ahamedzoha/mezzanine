import Foundation
import Observation

/// Settings ▸ Sound ▸ Boost: extra gain on top of everything else, for music, films or both.
/// Music adds it after leveling (songs still match; the music engine's limiter catches peaks);
/// films multiply it into the output's own volume (up to the 400 % ceiling, limiter included).
@MainActor @Observable
final class MasterBoost {
    enum Scope: String, CaseIterable, Identifiable {
        case music, films, both
        var id: String { rawValue }
        var label: String {
            switch self {
            case .music: "Music"
            case .films: "Films and shows"
            case .both: "Music, films and shows"
            }
        }
    }

    static let maximumDB = 12.0
    private static let dbKey = "masterBoostDB"
    private static let scopeKey = "masterBoostScope"

    var db: Double {
        didSet {
            let clamped = min(Self.maximumDB, max(0, db.rounded()))
            if db != clamped { db = clamped; return }
            UserDefaults.standard.set(db, forKey: Self.dbKey)
            notify()
        }
    }

    var scope: Scope {
        didSet {
            UserDefaults.standard.set(scope.rawValue, forKey: Self.scopeKey)
            notify()
        }
    }

    /// Called after a change, by the music session and the film sound settings.
    @ObservationIgnored var onMusicChange: (@MainActor () -> Void)?
    @ObservationIgnored var onFilmChange: (@MainActor () -> Void)?

    init() {
        let d = UserDefaults.standard
        db = min(Self.maximumDB, max(0, d.double(forKey: Self.dbKey)))
        scope = d.string(forKey: Self.scopeKey).flatMap(Scope.init(rawValue:)) ?? .both
        #if DEBUG
        // -MasterBoost 6 (dB, this run only).
        if d.object(forKey: "MasterBoost") != nil { db = min(Self.maximumDB, max(0, d.double(forKey: "MasterBoost"))) }
        #endif
    }

    /// dB added to every song.
    var musicDB: Double { scope == .films ? 0 : db }
    /// Factor on the film volume percent.
    var filmFactor: Double { scope == .music ? 1 : pow(10, db / 20) }

    private func notify() {
        onMusicChange?()
        onFilmChange?()
    }
}
