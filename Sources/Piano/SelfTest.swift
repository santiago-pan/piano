import AVFoundation
import Foundation
import PianoDSP

/// Offline checks of the sound engine: `Piano --self-test <out-dir>`.
/// Renders through the same Instrument and DSP code the app uses, then checks
/// pitch, levels and render speed, and writes a demo WAV to listen to.
enum SelfTest {
    static func run(outputDir: URL) -> Int32 {
        guard let root = SampleLibrary.locate() else {
            print("FAIL: sample folder not found"); return 1
        }
        let rate = 48000.0
        let library: SampleLibrary
        do { library = try SampleLibrary(root: root) } catch {
            print("FAIL: \(error)"); return 1
        }
        print("regions: \(library.regions.count), files: \(library.slotFiles.count)")

        let dsp = pe_create(rate)!
        defer { pe_destroy(dsp) }
        let lock = NSLock()
        var decoded: [(Int, AVAudioPCMBuffer, Double)] = []
        let t0 = Date()
        library.decodeAll { slot, buf, r in lock.lock(); decoded.append((slot, buf, r)); lock.unlock() }
        for (slot, buf, r) in decoded { library.register(slot: slot, buffer: buf, rate: r, engine: dsp) }
        let bytes = decoded.reduce(0) { $0 + Int($1.1.frameLength) * Int($1.1.format.channelCount) * 4 }
        print(String(format: "loaded %d/%d files in %.1fs, %.0f MB in memory",
                     decoded.count, library.slotFiles.count, Date().timeIntervalSince(t0), Double(bytes) / 1e6))
        var failures = decoded.count == library.slotFiles.count ? 0 : 1

        var now = 0.0
        let instrument = Instrument(library: library, dsp: dsp, outputRate: rate)
        instrument.clock = { now }
        let block = 128
        var l = [Float](repeating: 0, count: block), r = l

        func render(seconds: Double) -> ([Float], [Float]) {
            var outL: [Float] = [], outR: [Float] = []
            let blocks = Int(seconds * rate) / block
            for _ in 0..<blocks {
                pe_render(dsp, &l, &r, Int32(block))
                outL += l; outR += r
                now += Double(block) / rate
            }
            return (outL, outR)
        }

        // 1. Pitch: sampled notes and pitch-shifted neighbours.
        print("\npitch check (expected vs measured):")
        for note in [33, 45, 57, 60, 61, 62, 68, 69, 70, 81, 93] {
            instrument.noteOn(note, velocity: 80)
            let (sig, _) = render(seconds: 1.2)
            instrument.allOff(); _ = render(seconds: 0.3)
            let expected = 440.0 * pow(2.0, Double(note - 69) / 12.0)
            let measured = estimatePitch(Array(sig[Int(0.3 * rate)..<Int(1.1 * rate)]), rate: rate, expected: expected)
            let cents = 1200 * log2(measured / expected)
            let ok = abs(cents) < 20
            if !ok { failures += 1 }
            print(String(format: "  %-4@ %8.2f Hz  %8.2f Hz  %+6.1f cents %@",
                         noteName(note) as NSString, expected, measured, cents, ok ? "ok" : "FAIL"))
        }

        // 2. Velocity layers get louder.
        print("\nvelocity → level (C4):")
        var lastRMS = 0.0
        for v in [20, 45, 70, 95, 120] {
            instrument.noteOn(60, velocity: v)
            let (sig, _) = render(seconds: 0.5)
            instrument.allOff(); _ = render(seconds: 0.2)
            let level = rms(sig)
            if level <= lastRMS { failures += 1 }
            print(String(format: "  vel %3d  rms %.4f (%.1f dBFS)", v, level, 20 * log10(level)))
            lastRMS = level
        }

        // 3. Dampers: release without pedal is quiet quickly; with pedal it rings.
        instrument.noteOn(48, velocity: 90); _ = render(seconds: 0.5)
        instrument.noteOff(48)
        let (dampedTail, _) = render(seconds: 1.5)
        instrument.allOff(); _ = render(seconds: 0.3)
        instrument.setPedal(true); _ = render(seconds: 0.3)
        instrument.noteOn(48, velocity: 90); _ = render(seconds: 0.5)
        instrument.noteOff(48)
        let (pedalTail, _) = render(seconds: 1.5)
        instrument.setPedal(false); _ = render(seconds: 2.0)
        let damped = rms(Array(dampedTail.suffix(Int(0.3 * rate))))
        let ringing = rms(Array(pedalTail.suffix(Int(0.3 * rate))))
        let dampOK = ringing > damped * 8
        if !dampOK { failures += 1 }
        print(String(format: "\ndamper: tail rms without pedal %.5f, with pedal %.5f  %@", damped, ringing, dampOK ? "ok" : "FAIL"))

        // 4. Demo phrase + loud-chord headroom.
        _ = render(seconds: 1.0)
        var demoL: [Float] = [], demoR: [Float] = []
        func play(_ notes: [Int], vel: Int, hold: Double, gap: Double = 0) {
            notes.forEach { instrument.noteOn($0, velocity: vel) }
            let (a, b) = render(seconds: hold); demoL += a; demoR += b
            notes.forEach { instrument.noteOff($0) }
            if gap > 0 { let (c, d) = render(seconds: gap); demoL += c; demoR += d }
        }
        let started = Date()
        instrument.setPedal(true)
        play([36, 48, 55, 64], vel: 70, hold: 0.6)
        for (i, n) in [67, 72, 76, 79, 84, 79, 76, 72].enumerated() { play([n], vel: 60 + i * 5, hold: 0.22) }
        instrument.setPedal(false); instrument.setPedal(true)
        play([41, 53, 60, 69], vel: 75, hold: 0.6)
        for n in [72, 77, 81, 84, 89, 84, 81, 77] { play([n], vel: 72, hold: 0.22) }
        instrument.setPedal(false); instrument.setPedal(true)
        play([43, 55, 62, 71, 74], vel: 85, hold: 1.2)
        instrument.setPedal(false); instrument.setPedal(true)
        play([24, 36, 48, 55, 60, 64, 67, 72, 76, 84, 88, 96], vel: 127, hold: 3.5)
        instrument.setPedal(false)
        let (tail, tailR) = render(seconds: 2.0); demoL += tail; demoR += tailR
        let audioSeconds = Double(demoL.count) / rate
        let cpu = Date().timeIntervalSince(started)
        let peak = max(demoL.map(abs).max() ?? 0, demoR.map(abs).max() ?? 0)
        let nan = demoL.contains { !$0.isFinite } || demoR.contains { !$0.isFinite }
        if nan { failures += 1 }
        print(String(format: "\ndemo: %.1fs audio rendered in %.2fs (%.0fx real time), peak %.3f (%.1f dBFS) before limiter%@",
                     audioSeconds, cpu, audioSeconds / cpu, peak, 20 * log10(peak), nan ? ", NaN FOUND" : ""))

        let url = outputDir.appendingPathComponent("piano-demo.wav")
        if writeWAV(url: url, left: demoL, right: demoR, rate: rate) { print("wrote \(url.path)") }

        // 5. Demo songs: well-formed, in range, and they render cleanly.
        print("\nsongs:")
        instrument.allOff(); _ = render(seconds: 0.5)
        for song in DemoSongs.all {
            let ons = song.events.filter { $0.kind == .noteOn }
            let offs = song.events.filter { $0.kind == .noteOff }
            let downs = song.events.filter { $0.kind == .pedalDown }.count
            let ups = song.events.filter { $0.kind == .pedalUp }.count
            let outOfRange = ons.filter { !(Instrument.lowestNote...Instrument.highestNote).contains($0.note) }
            let sorted = zip(song.events, song.events.dropFirst()).allSatisfy { $0.time <= $1.time }
            var songL: [Float] = [], songR: [Float] = []
            var i = 0
            while now >= 0, i < song.events.count || songL.count < Int(song.duration * rate) {
                let t = Double(songL.count) / rate
                while i < song.events.count, song.events[i].time <= t {
                    let e = song.events[i]
                    switch e.kind {
                    case .noteOn: instrument.noteOn(e.note, velocity: e.velocity)
                    case .noteOff: instrument.noteOff(e.note)
                    case .pedalDown: instrument.setPedal(true)
                    case .pedalUp: instrument.setPedal(false)
                    }
                    i += 1
                }
                let (a, b) = render(seconds: Double(block) / rate)
                songL += a; songR += b
            }
            instrument.allOff(); _ = render(seconds: 0.3)
            let peak = max(songL.map(abs).max() ?? 0, songR.map(abs).max() ?? 0)
            let finite = !songL.contains { !$0.isFinite }
            let ok = ons.count == offs.count && downs == ups && outOfRange.isEmpty && sorted && finite && peak > 0.01
            if !ok { failures += 1 }
            print(String(format: "  %-30@ %4d notes  %5.1fs  pedal %3d  peak %.2f  %@",
                         song.title as NSString, ons.count, song.duration, downs, peak, ok ? "ok" : "FAIL"))
            let file = outputDir.appendingPathComponent("song-\(song.id.replacingOccurrences(of: "bundled:", with: "")).wav")
            _ = writeWAV(url: file, left: songL, right: songR, rate: rate)
        }
        print("wrote song-*.wav to \(outputDir.path)")
        print(failures == 0 ? "\nALL CHECKS PASSED" : "\n\(failures) CHECK(S) FAILED")
        return failures == 0 ? 0 : 1
    }

    static func noteName(_ n: Int) -> String {
        ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"][n % 12] + String(n / 12 - 1)
    }

    private static func rms(_ x: [Float]) -> Double {
        guard !x.isEmpty else { return 0 }
        return sqrt(x.reduce(0.0) { $0 + Double($1 * $1) } / Double(x.count))
    }

    /// Normalised autocorrelation around the expected period (±1 semitone… ±2),
    /// refined with parabolic interpolation.
    private static func estimatePitch(_ x: [Float], rate: Double, expected: Double) -> Double {
        let lo = Int(rate / (expected * 1.2)), hi = Int(rate / (expected / 1.2))
        let n = x.count - hi - 1
        func ac(_ lag: Int) -> Double {
            var s = 0.0, e1 = 0.0, e2 = 0.0
            for i in stride(from: 0, to: n, by: 1) {
                let a = Double(x[i]), b = Double(x[i + lag])
                s += a * b; e1 += a * a; e2 += b * b
            }
            return s / sqrt(e1 * e2 + 1e-12)
        }
        var best = lo, bestV = -2.0
        var vals: [Int: Double] = [:]
        for lag in lo...hi { let v = ac(lag); vals[lag] = v; if v > bestV { bestV = v; best = lag } }
        let a = vals[best - 1] ?? ac(best - 1), b = bestV, c = vals[best + 1] ?? ac(best + 1)
        let shift = (a - c) / (2 * (a - 2 * b + c))
        return rate / (Double(best) + (shift.isFinite ? shift : 0))
    }

    private static func writeWAV(url: URL, left: [Float], right: [Float], rate: Double) -> Bool {
        let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2)!
        guard let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(left.count)) else { return false }
        buf.frameLength = AVAudioFrameCount(left.count)
        // Simple safety normalisation for the file only (the app uses a limiter).
        let peak = max(left.map(abs).max() ?? 1, right.map(abs).max() ?? 1)
        let g: Float = peak > 0.98 ? 0.98 / peak : 1
        for i in 0..<left.count { buf.floatChannelData![0][i] = left[i] * g; buf.floatChannelData![1][i] = right[i] * g }
        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate,
                                       AVNumberOfChannelsKey: 2, AVLinearPCMBitDepthKey: 24,
                                       AVLinearPCMIsFloatKey: false]
        do {
            let file = try AVAudioFile(forWriting: url, settings: settings)
            try file.write(from: buf)
            return true
        } catch { print("could not write wav: \(error)"); return false }
    }
}
