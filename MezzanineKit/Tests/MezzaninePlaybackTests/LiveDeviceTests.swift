import Foundation
import AVFAudio
import Synchronization
import Testing
import MezzanineKit
@testable import MezzaninePlayback

/// The joins on a real output device, read from a tap inside the graph while the output is
/// muted. Opt in with `MEZZANINE_LIVE_AUDIO=1`. Rate matching stays off: the device is only
/// read, never changed.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["MEZZANINE_LIVE_AUDIO"] == "1"))
@MainActor struct LiveDeviceTests {
    /// What went into the equalizer, as the device pulled it.
    private final class Capture: Sendable {
        private let samples = Mutex<(left: [Float], right: [Float])>(([], []))
        var left: [Float] { samples.withLock { $0.left } }
        var right: [Float] { samples.withLock { $0.right } }
        func append(_ buffer: AVAudioPCMBuffer) {
            guard let data = buffer.floatChannelData else { return }
            let count = Int(buffer.frameLength)
            let left = Array(UnsafeBufferPointer(start: data[0], count: count))
            let right = Array(UnsafeBufferPointer(start: data[1], count: count))
            samples.withLock {
                $0.left += left
                $0.right += right
            }
        }

        /// Built outside the main actor: the tap runs on the audio thread.
        nonisolated static func tap(_ capture: Capture) -> AVAudioNodeTapBlock {
            { buffer, _ in capture.append(buffer) }
        }
    }

    private struct Run {
        let engine: MusicEngine
        let capture = Capture()
        let events = EventLog()
        let rate: Double

        @MainActor init(limiter: Bool = true) throws {
            engine = try MusicEngine(mode: .live, bypassLimiter: !limiter)
            engine.isMuted = true
            engine.volume = 0
            rate = engine.graphSampleRate
            engine.eq.installTap(onBus: 0, bufferSize: 4_096, format: nil, block: Capture.tap(capture))
            let events = events
            engine.onEvent = { events.add($0) }
        }
    }

    @MainActor private final class EventLog {
        var names: [String] = []
        func add(_ event: MusicEvent) {
            switch event {
            case .trackStarted(let t, _): names.append("started \(t.title)")
            case .trackEnded(let t, _): names.append("ended \(t.title)")
            case .advancing(let t): names.append("advancing \(t.title)")
            case .needsNext: names.append("needsNext")
            case .finished: names.append("finished")
            case .failed(let t, let m): names.append("failed \(t.title) \(m)")
            }
        }
    }

    private func wait(_ seconds: Double) async throws { try await Task.sleep(for: .seconds(seconds)) }

    /// With files at the device's own rate, and at 44.1 kHz (converted on the way, as most
    /// music is on a 48 kHz output).
    @Test(arguments: [true, false])
    func crossfadeLandsOnTimeOnTheDevice(atDeviceRate: Bool) async throws {
        let run = try Run()
        let files = try AudioFiles()
        let rate = atDeviceRate ? run.rate : 44_100
        let a = try files.level("a", left: 0.4, seconds: 3, rate: rate)
        let b = try files.level("b", right: 0.4, seconds: 3, rate: rate)
        try await run.engine.play(EngineRig.request("A", a, seconds: 3))
        run.engine.enqueueNext(EngineRig.request("B", b, seconds: 3, join: EngineRig.fade(1, outgoing: 3)))
        try await wait(3.5)
        #expect(run.engine.current?.track.title == "B")
        try await wait(3)
        let left = run.capture.left, right = run.capture.right
        run.engine.stop()
        let began = try #require(left.firstIndex { $0 > 0.2 })
        let incoming = try #require(right.firstIndex { $0 > 1e-4 })
        let offset = Double(incoming - began) / run.rate
        var worst: Float = 0
        for frame in stride(from: began + Int(2.05 * run.rate), to: began + Int(2.95 * run.rate), by: 100) {
            let time = Double(frame - began) / run.rate - 2
            worst = max(worst, abs(left[frame] - 0.4 * FadeCurve.equalPower.fadeOutGain(time)),
                        abs(right[frame] - 0.4 * FadeCurve.equalPower.fadeInGain(time)))
        }
        // Where each deck's ramp crosses the middle: equal when the two are aligned.
        let middle = Float(0.4 * 2.0.squareRoot() / 2)
        let leftMiddle = left[(began + Int(1.5 * run.rate))...].firstIndex { $0 < middle } ?? -1
        let rightMiddle = right.firstIndex { $0 > middle } ?? -1
        print("XFADE live files \(Int(rate)) on \(Int(run.rate)): incoming at +\(offset)s (planned 2.0), decks \(rightMiddle - leftMiddle) frames apart, worst curve error \(worst), events \(run.events.names)")
        // (The first sample over the threshold is 8 frames into the ramp.)
        #expect(abs(offset - 2) < (atDeviceRate ? 0.0003 : 0.005))
        #expect(worst < 0.005)
        #expect(run.events.names == ["started A", "needsNext", "ended A", "started B", "needsNext", "ended B", "finished"])
    }

    @Test func joinsOnTheDevice() async throws {
        let run = try Run(limiter: false)
        let files = try AudioFiles()
        let a = try files.noise("a", seconds: 2, seed: 41, rate: run.rate)
        let b = try files.noise("b", seconds: 1, seed: 42, rate: run.rate)
        let c = try files.noise("c", seconds: 1, seed: 43, rate: run.rate)
        try await run.engine.play(EngineRig.request("A", a, seconds: 2))
        run.engine.enqueueNext(EngineRig.request("B", b, seconds: 1))
        try await wait(0.5)
        // Taken back mid-song (the track moves to the other deck), then replaced.
        run.engine.enqueueNext(nil)
        try await wait(0.5)
        run.engine.enqueueNext(EngineRig.request("B", b, seconds: 1))
        try await wait(1.5)
        // A cross-deck join: another gain.
        run.engine.enqueueNext(EngineRig.request("C", c, seconds: 1, gain: -6))
        try await wait(2)
        let left = run.capture.left
        run.engine.stop()
        let first = try AudioFiles.samples(a).left, second = try AudioFiles.samples(b).left
        let third = try AudioFiles.samples(c).left.map { $0 * Float(pow(10, -6.0 / 20)) }
        func find(_ needle: [Float], from: Int, tolerance: Float) -> Int? {
            (max(0, from)..<(left.count - 256)).first { start in
                (0..<256).allSatisfy { abs(left[start + $0] - needle[$0]) <= tolerance }
            }
        }
        let startA = try #require(find(first, from: 0, tolerance: 1e-6))
        let moved = largestDifference(left[startA..<(startA + first.count)], first[...])
        let mismatched = (0..<first.count).filter { abs(left[startA + $0] - first[$0]) > 1e-6 }
        let startB = find(second, from: startA + first.count - 2_000, tolerance: 1e-6)
        let startC = startB.flatMap { find(third, from: $0 + second.count - 2_000, tolerance: 1e-5) }
        let gapB = startB.map { $0 - (startA + first.count) }
        let gapC = zip2(startB, startC).map { $1 - ($0 + second.count) }
        print("GAP live rate \(Int(run.rate)) moved-deck diff \(moved) (\(mismatched.count) frames, first \(mismatched.first ?? -1)), same-deck gap \(String(describing: gapB)) frames, cross-deck gap \(String(describing: gapC)) frames, events \(run.events.names)")
        #expect(gapB == 0)
        #expect(mismatched.count < 8)
        #expect(abs(try #require(gapC)) <= Int(run.rate / 500))
    }

    private func zip2(_ a: Int?, _ b: Int?) -> (Int, Int)? {
        guard let a, let b else { return nil }
        return (a, b)
    }

    /// Taking back a follower moves the track to the other deck. With a conversion in the way
    /// the decks can sit a few milliseconds apart: no click either way.
    @Test func movingAConvertedTrackBetweenDecksDoesNotClick() async throws {
        let run = try Run(limiter: false)
        let files = try AudioFiles()
        let tone: (Int) -> Float = { 0.4 * Float(sin(2 * .pi * 220 * Double($0) / 44_100)) }
        let a = try files.make("a", seconds: 3, left: tone, right: tone)
        let b = try files.noise("b", seconds: 1, seed: 44)
        try await run.engine.play(EngineRig.request("A", a, seconds: 3))
        run.engine.enqueueNext(EngineRig.request("B", b, seconds: 1))
        try await wait(0.8)
        run.engine.enqueueNext(nil)
        try await wait(1.2)
        let left = run.capture.left
        run.engine.stop()
        let began = try #require(left.firstIndex { abs($0) > 0.1 })
        let heard = left[(began + 200)..<min(left.count, began + Int(1.8 * run.rate))]
        let slope = Float(0.4 * 2 * .pi * 220 / run.rate)
        var largest: Float = 0, smallestPeak: Float = 1
        for index in heard.indices.dropFirst() { largest = max(largest, abs(heard[index] - heard[index - 1])) }
        // The level through the move, a cycle at a time.
        let cycle = Int(run.rate / 220)
        for start in stride(from: heard.startIndex, to: heard.endIndex - cycle, by: cycle) {
            smallestPeak = min(smallestPeak, heard[start..<(start + cycle)].map(abs).max() ?? 0)
        }
        print("GAP live move at 44100 on \(Int(run.rate)): largest step x\(largest / slope) of the tone's own, lowest cycle peak \(smallestPeak) of 0.4")
        #expect(largest < slope * 1.6)
        #expect(smallestPeak > 0.05)
    }

    /// A seek reschedules both decks: the join after it still lands where it should.
    @Test func aCrossfadeScheduledAfterASeekLandsOnTime() async throws {
        let run = try Run()
        let files = try AudioFiles()
        let a = try files.level("a", left: 0.4, seconds: 20)
        let b = try files.level("b", right: 0.4, seconds: 8)
        let c = try files.make("c", seconds: 8, left: { _ in 0 }, right: { _ in -0.4 })
        var started: [(String, Double)] = []
        let events = run.events
        run.engine.onEvent = { [weak engine = run.engine] event in
            events.add(event)
            if case .trackStarted(let track, _) = event { started.append((track.title, engine?.position ?? -1)) }
        }
        try await run.engine.play(EngineRig.request("A", a, seconds: 20))
        run.engine.enqueueNext(EngineRig.request("B", b, seconds: 8, join: EngineRig.fade(2, outgoing: 20)))
        try await wait(1.5)
        await run.engine.seek(to: 15)
        try await wait(4.5)
        // B is current now; the same again on the decks the other way round.
        run.engine.enqueueNext(EngineRig.request("C", c, seconds: 8, join: EngineRig.fade(2, outgoing: 8)))
        await run.engine.seek(to: 3)
        let soughtAt = run.capture.right.count
        try await wait(5)
        let left = run.capture.left, right = run.capture.right
        run.engine.stop()
        // A resumes at 15 s and B starts 3 s later; where A's fade is half done, B's is too.
        let middle = Float(0.4 * 2.0.squareRoot() / 2)
        let leftMiddle = try #require(left.indices.first { $0 > Int(1.8 * run.rate) && left[$0] > 0.001 && left[$0] < middle })
        let rightMiddle = try #require(right.indices.first { right[$0] > middle })
        // B sought to 3 s: C starts 3 s later, again 2 s before B's end.
        // (The tap hands over its audio in blocks, so this one is good to a tenth or so.)
        // C outweighs B by half its level about 1.45 s into the 2 s fade. (Past the ringing
        // the converter leaves around the seek itself.)
        let cStart = try #require(right.indices.first { $0 > soughtAt + Int(0.5 * run.rate) && right[$0] < -0.2 })
        let cAfter = Double(cStart - soughtAt) / run.rate
        print("XFADE live after seek: decks \(rightMiddle - leftMiddle) frames apart, C leads at +\(cAfter)s after the second seek (planned 4.45), positions at start \(started.map { "\($0.0) \(String(format: "%.3f", $0.1))" }), events \(events.names.count)")
        #expect(abs(rightMiddle - leftMiddle) < Int(run.rate / 100))
        #expect(started.allSatisfy { $0.1 < 0.2 })
        #expect(abs(cAfter - 4.45) < 0.25)
    }

    /// A song at 48 kHz, then two at 44.1: the second deck's clock restarts when its rate
    /// changes, and the joins must still be timed by what is playing.
    @Test(arguments: [true, false])
    func joinsStayOnTimeAfterADeckChangesRateOnTheDevice(crossfading: Bool) async throws {
        let run = try Run(limiter: false)
        let files = try AudioFiles()
        let a = try files.level("a", left: 0.4, seconds: 4, rate: 48_000)
        let b = try files.level("b", right: 0.4, seconds: 4)
        let c = try files.level("c", left: -0.3, seconds: 2)
        func join(_ outgoing: Double) -> CrossfadePlan { crossfading ? EngineRig.fade(1, outgoing: outgoing) : .gapless }
        // A plain join between decks needs a different gain.
        let gain: (Double) -> Double = { crossfading ? 0 : $0 }
        try await run.engine.play(EngineRig.request("A", a, seconds: 4))
        run.engine.enqueueNext(EngineRig.request("B", b, seconds: 4, join: join(4)))
        let overlap = crossfading ? 1.0 : 0
        try await wait(4.6 - overlap)
        run.engine.enqueueNext(EngineRig.request("C", c, seconds: 2, gain: gain(-1), join: join(4)))
        try await wait(5.5)
        let left = run.capture.left, right = run.capture.right
        run.engine.stop()
        let aStart = try #require(left.firstIndex { $0 > 0.2 })
        let bStart = try #require(right.firstIndex { $0 > 0.01 })
        let cStart = try #require(left.indices.first { $0 > aStart + Int(4.5 * run.rate) && left[$0] < -0.005 })
        let bAfter = Double(bStart - aStart) / run.rate, cAfter = Double(cStart - aStart) / run.rate
        print("XFADE live rate change (\(crossfading ? "crossfade" : "plain")): B at \(bAfter)s (planned \(4 - overlap)), C at \(cAfter)s (planned \(8 - 2 * overlap))")
        #expect(abs(bAfter - (4 - overlap)) < 0.015)
        #expect(abs(cAfter - (8 - 2 * overlap)) < 0.02)
    }

    /// A playlist of mixed rates: the idle deck keeps changing rate just before a song is timed
    /// on it. Every song must be sounding as it becomes the current one (one timed by the old
    /// rate's clock stayed silent at 0:00 for seconds, or had long begun).
    @Test(arguments: [[48_000.0, 96_000, 44_100, 44_100, 96_000], [44_100, 44_100, 96_000, 48_000, 44_100]], [true, false])
    func everySongOfAMixedRatePlaylistStartsOnTime(rates: [Double], crossfading: Bool) async throws {
        let run = try Run()
        let files = try AudioFiles()
        let seconds = 6.0
        let songs = try rates.enumerated().map { index, rate in
            EngineRig.request("S\(index)", try files.level("s\(index)", left: 0.3, right: 0.3, seconds: seconds, rate: rate),
                              seconds: seconds, gain: -Double(index % 2),
                              join: crossfading ? EngineRig.fade(1, outgoing: seconds) : .gapless)
        }
        let events = run.events, engine = run.engine
        // Where each song was as it became current, and half a second on.
        var atStart: [Double] = [], halfASecondOn: [Double] = []
        engine.onEvent = { event in
            events.add(event)
            switch event {
            case .trackStarted:
                atStart.append(engine.position)
                Task {
                    try? await Task.sleep(for: .seconds(0.5))
                    halfASecondOn.append(engine.position)
                }
            case .needsNext:
                let next = atStart.count
                Task { if next < songs.count { engine.enqueueNext(songs[next]) } }
            default: break
            }
        }
        try await engine.play(songs[0])
        try await wait(seconds * Double(songs.count) + 1)
        engine.stop()
        print("XFADE live mixed rates (\(crossfading ? "crossfade" : "plain")): positions at start \(atStart), half a second on \(halfASecondOn)")
        #expect(atStart.count == songs.count)
        #expect(halfASecondOn.count == songs.count)
        #expect(atStart.allSatisfy { $0 < 0.2 })
        #expect(halfASecondOn.allSatisfy { $0 > 0.3 && $0 < 0.8 })
    }

    /// Reads only: nothing is set.
    @Test func theDefaultOutputReportsItsRates() throws {
        let devices = CoreAudioRateDevices()
        let device = try #require(devices.defaultOutputID())
        let rates = devices.availableRates(device: device)
        let current = try #require(devices.currentRate(device: device))
        print("RATE live current \(Int(current)) available \(rates.map { $0.lowerBound == $0.upperBound ? "\(Int($0.lowerBound))" : "\(Int($0.lowerBound))-\(Int($0.upperBound))" })")
        #expect(!rates.isEmpty)
        #expect(rates.contains { $0.contains(current) })
        #expect(devices.currentRate(device: "no-such-device") == nil)
        // What matching would do here, without doing it.
        let output = OutputSampleRate(devices: devices)
        #expect(output.target(trackRate: Int(current)) == nil)
        #expect(output.changedDevices.isEmpty)
    }

    @Test func pauseSeekAndResumeOnTheDevice() async throws {
        let run = try Run()
        let files = try AudioFiles()
        let a = try files.level("a", left: 0.4, seconds: 4)
        let b = try files.level("b", right: 0.4, seconds: 4)
        try await run.engine.play(EngineRig.request("A", a))
        run.engine.enqueueNext(EngineRig.request("B", b, join: EngineRig.fade(2)))
        try await wait(0.8)
        run.engine.pause()
        let held = run.engine.position
        try await wait(0.5)
        #expect(run.engine.position == held)
        run.engine.resume()
        try await wait(0.7)
        let after = run.engine.position
        // Into the fade, and paused there.
        try await wait(1.2)
        #expect(run.engine.current?.track.title == "B")
        run.engine.pause()
        let inFade = run.engine.position
        let silentFrom = run.capture.left.count
        try await wait(0.6)
        run.engine.resume()
        try await wait(0.3)
        let resumed = run.engine.position
        await run.engine.seek(to: 3)
        try await wait(0.4)
        let sought = run.engine.position
        try await wait(1)
        let left = run.capture.left, right = run.capture.right
        run.engine.stop()
        let quiet = (silentFrom + Int(0.2 * run.rate))..<(silentFrom + Int(0.4 * run.rate))
        let leftDuringPause = left[quiet].map(abs).max() ?? 1, rightDuringPause = right[quiet].map(abs).max() ?? 1
        // The largest step between neighbouring samples anywhere B was fading in and out.
        print("XFADE live pause held \(held) after resume \(after) paused in fade \(inFade) resumed \(resumed) sought \(sought), level while paused \(leftDuringPause)/\(rightDuringPause), events \(run.events.names)")
        #expect(after > held + 0.5 && after < held + 0.9)
        #expect(resumed > inFade + 0.15 && resumed < inFade + 0.5)
        #expect(abs(sought - 3.4) < 0.15)
        #expect(leftDuringPause == 0 && rightDuringPause == 0)
        #expect(run.events.names == ["started A", "needsNext", "ended A", "started B", "needsNext", "ended B", "finished"])
    }
}
