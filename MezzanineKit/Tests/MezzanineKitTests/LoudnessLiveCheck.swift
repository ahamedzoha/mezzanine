import Foundation
import Testing
@testable import MezzanineKit

/// Opt-in: `MEZZANINE_LOUDNESS_DIR=<dir of audio files> swift test --filter LoudnessLiveCheck`
/// prints Mezzanine's measurement of each file, to compare with Plex's numbers.
@Suite struct LoudnessLiveCheck {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["MEZZANINE_LOUDNESS_DIR"] != nil))
    func printMeasurements() throws {
        let dir = URL(fileURLWithPath: ProcessInfo.processInfo.environment["MEZZANINE_LOUDNESS_DIR"]!)
        for url in try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil).sorted(by: { $0.path < $1.path }) {
            let began = Date()
            guard let m = try? LoudnessMeter.measure(fileURL: url) else { print("LOUDNESS \(url.lastPathComponent) unreadable"); continue }
            print(String(format: "LOUDNESS %@ L=%.2f peak=%.6f in %.2fs", url.lastPathComponent, m.loudness ?? .nan, m.peak, Date().timeIntervalSince(began)))
        }
    }
}
