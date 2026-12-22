import Foundation
import Testing
@testable import MezzanineKit

/// Opt-in: `MEZZANINE_LYRICSFIT_DIR=<dir> swift test --filter LyricsFitLiveCheck` prints the
/// timing verdict for every audio file in the directory that has a `<same name>.lrc` beside it
/// (synced lyrics, as LRCLIB serves them). Keep real files and lyrics out of the repo.
@Suite struct LyricsFitLiveCheck {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["MEZZANINE_LYRICSFIT_DIR"] != nil))
    func printVerdicts() async throws {
        let dir = URL(fileURLWithPath: ProcessInfo.processInfo.environment["MEZZANINE_LYRICSFIT_DIR"]!)
        let files = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension != "lrc" }.sorted { $0.path < $1.path }
        for url in files {
            let lrc = url.deletingPathExtension().appendingPathExtension("lrc")
            guard let text = try? String(contentsOf: lrc, encoding: .utf8), let lyrics = LRC.parse(text) else { continue }
            let began = Date()
            guard let vocals = try? await VocalActivity.analyze(url) else { print("LYRICSFIT \(url.lastPathComponent) unreadable"); continue }
            let r = LyricsFit.check(lyrics, vocals: vocals)
            print(String(format: "LYRICSFIT %@ %@ misplaced=%d/%d sung=%.2f in %.2fs", url.lastPathComponent, r.verdict.rawValue,
                         r.misplaced, r.lines, r.sungShare, Date().timeIntervalSince(began)))
        }
    }
}
