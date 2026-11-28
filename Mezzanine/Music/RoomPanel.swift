import Foundation
import MezzanineKit

/// What the Now Playing room's side column can show in place of the song and its next two.
enum RoomPanel: String, CaseIterable, Identifiable {
    case lyrics, upNext, history

    var id: String { rawValue }

    var title: String {
        switch self {
        case .lyrics: "Lyrics"
        case .upNext: "Up Next"
        case .history: "History"
        }
    }

    var symbol: String {
        switch self {
        case .lyrics: "quote.bubble"
        case .upNext: "list.bullet"
        case .history: "clock.arrow.circlepath"
        }
    }
}

/// Music's sleep timer choices in words.
enum MusicSleepWords {
    static let choices: [SleepTimer.Choice] = [.off, .endOfTitle, .endOfQueue] + SleepTimer.minuteChoices.map { .minutes($0) }

    static func label(_ choice: SleepTimer.Choice) -> String {
        switch choice {
        case .off: "Off"
        case .endOfTitle: "End of Song"
        case .endOfQueue: "End of Queue"
        case .minutes(let n): "\(n) Minutes"
        }
    }
}

extension SleepTimer.Choice {
    /// Counts down on the clock, whether or not anything plays.
    var isTimed: Bool { if case .minutes = self { true } else { false } }
}
