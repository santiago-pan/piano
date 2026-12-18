import AudioToolbox
import Foundation

/// A piece the piano can play by itself.
struct Song: Identifiable {
    enum Source { case builtIn, file }

    let id: String
    let title: String
    let composer: String
    let source: Source
    /// Sorted by time; at equal times: note-offs, pedal-up, pedal-down, note-ons.
    let events: [SongEvent]
    let duration: Double
}

struct SongEvent {
    enum Kind: Int { case noteOff = 0, pedalUp, pedalDown, noteOn }
    var time: Double
    var kind: Kind
    var note: Int = 0
    var velocity: Int = 0
}

extension Array where Element == SongEvent {
    func sortedForPlayback() -> [SongEvent] {
        sorted { $0.time != $1.time ? $0.time < $1.time : $0.kind.rawValue < $1.kind.rawValue }
    }
}

// MARK: - Score builder

/// A tiny notation for writing arrangements in code.
///
/// `line("E5/1 D#5/1 A4/2 r/1 C4+E4+G4/4@70", at: 0, vel: 60)` plays notes one
/// after another: `NOTE/length` in the score's units, `r` is a rest, `+` makes a
/// chord, `@n` overrides velocity. Times can bend with `tempo(...)` for ritardandos.
final class Score {
    let unit: Double
    private var notes: [(on: Double, off: Double, note: Int, vel: Int)] = []
    private var pedals: [(down: Double, up: Double)] = []
    private var tempoPoints: [(unit: Double, scale: Double)] = [(0, 1)]
    private var rng: UInt64

    init(secondsPerUnit: Double, seed: UInt64 = 7) {
        unit = secondsPerUnit
        rng = seed
    }

    /// From `unit` onwards, each unit lasts `scale`× longer (linear between points).
    func tempo(at u: Double, scale: Double) { tempoPoints.append((u, scale)); tempoPoints.sort { $0.unit < $1.unit } }

    func time(_ u: Double) -> Double {
        var t = 0.0, x = 0.0
        let step = 0.125
        while x < u {
            let dx = min(step, u - x)
            t += dx * unit * scale(at: x + dx / 2)
            x += dx
        }
        return t
    }

    private func scale(at u: Double) -> Double {
        guard let i = tempoPoints.lastIndex(where: { $0.unit <= u }) else { return 1 }
        let a = tempoPoints[i]
        guard i + 1 < tempoPoints.count else { return a.scale }
        let b = tempoPoints[i + 1]
        return a.scale + (b.scale - a.scale) * (u - a.unit) / (b.unit - a.unit)
    }

    private func random(_ range: ClosedRange<Double>) -> Double {
        rng = rng &* 6364136223846793005 &+ 1442695040888963407
        let r = Double(rng >> 11) / Double(1 << 53)
        return range.lowerBound + r * (range.upperBound - range.lowerBound)
    }

    func note(_ n: Int, at u: Double, len: Double, vel: Int, legato: Double = 0.95) {
        let on = time(u) + random(-0.006...0.006)
        let off = time(u + len * legato)
        let v = Int((Double(vel) + random(-3...3)).rounded())
        notes.append((max(0, on), max(on + 0.03, off), n, max(1, min(127, v))))
    }

    /// Plays the notes in `text` one after another from `u`; returns the end.
    @discardableResult
    func line(_ text: String, at u: Double, vel: Int, legato: Double = 0.95, transpose: Int = 0) -> Double {
        var t = u
        for token in text.split(separator: " ") {
            var body = Substring(token)
            var v = vel
            if let at = body.firstIndex(of: "@") {
                v = Int(body[body.index(after: at)...]) ?? vel
                body = body[..<at]
            }
            let parts = body.split(separator: "/")
            let len = parts.count > 1 ? Double(parts[1]) ?? 1 : 1
            if parts[0] != "r" {
                for name in parts[0].split(separator: "+") {
                    note(Score.midi(String(name)) + transpose, at: t, len: len, vel: v, legato: legato)
                }
            }
            t += len
        }
        return t
    }

    /// Sustain pedal held from `from` to `to`, changed just after each new
    /// downbeat (legato pedalling: new notes are caught, old ones damped).
    func pedal(from: Double, to: Double) {
        pedals.append((time(from) + 0.10, time(to) + 0.02))
    }

    func pedal(every length: Double, from: Double, to: Double) {
        var u = from
        while u < to - 0.001 {
            pedal(from: u, to: min(to, u + length))
            u += length
        }
    }

    func song(id: String, title: String, composer: String) -> Song {
        var events: [SongEvent] = []
        for n in notes {
            events.append(SongEvent(time: n.on, kind: .noteOn, note: n.note, velocity: n.vel))
            events.append(SongEvent(time: n.off, kind: .noteOff, note: n.note))
        }
        for p in pedals {
            events.append(SongEvent(time: p.down, kind: .pedalDown))
            events.append(SongEvent(time: p.up, kind: .pedalUp))
        }
        let sorted = events.sortedForPlayback()
        return Song(id: id, title: title, composer: composer, source: .builtIn,
                    events: sorted, duration: (sorted.last?.time ?? 0) + 2.5)
    }

    /// "C#4" → 61
    static func midi(_ name: String) -> Int {
        let pcs: [Character: Int] = ["C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11]
        var chars = Array(name)
        var pc = pcs[chars.removeFirst()] ?? 0
        while let c = chars.first, c == "#" || c == "b" {
            pc += c == "#" ? 1 : -1
            chars.removeFirst()
        }
        let octave = Int(String(chars)) ?? 4
        return (octave + 1) * 12 + pc
    }
}

// MARK: - Built-in pieces (public domain; arrangements are simplified)

enum DemoSongs {
    static var all: [Song] {
        var songs = [furElise()]
        songs += MIDISongs.bundled()
        songs += [bachPrelude(), greensleeves(), odeToJoy(), canon()]
        return songs
    }

    /// Beethoven, Bagatelle in A minor WoO 59: A–A–B–A. Unit: sixteenth note.
    static func furElise() -> Song {
        let s = Score(secondsPerUnit: 0.21, seed: 11)
        s.tempo(at: 152, scale: 1) // ritardando into the final A
        s.tempo(at: 170, scale: 1.6)
        let rhA = "E5/1 D#5/1 E5/1 B4/1 D5/1 C5/1  A4/2 r/1 C4/1 E4/1 A4/1  B4/2 r/1 E4/1 G#4/1 B4/1  C5/2 r/1 E4/1 E5/1 D#5/1"
            + "  E5/1 D#5/1 E5/1 B4/1 D5/1 C5/1  A4/2 r/1 C4/1 E4/1 A4/1  B4/2 r/1 E4/1 C5/1 B4/1"
        let lhA = "r/6  A2/1 E3/1 A3/1 r/3  E2/1 E3/1 G#3/1 r/3  A2/1 E3/1 A3/1 r/3  r/6  A2/1 E3/1 A3/1 r/3  E2/1 E3/1 G#3/1 r/3"
        let lhEnd = "A2/1 E3/1 A3/1 r/3"
        let pedalBars: [Double] = [1, 2, 3, 5, 6] // bars (0-based within A) with left-hand arpeggios

        func sectionA(at t: Double, vel: Int) {
            s.line(rhA, at: t, vel: vel)
            s.line(lhA, at: t, vel: vel - 16)
            for b in pedalBars { s.pedal(from: t + b * 6, to: t + b * 6 + 6) }
        }

        s.line("E5/1 D#5/1", at: 0, vel: 56)
        var t = 2.0
        sectionA(at: t, vel: 60); t += 42
        s.line("A4/2 r/2 E5/1 D#5/1", at: t, vel: 58); s.line(lhEnd, at: t, vel: 42); s.pedal(from: t, to: t + 4); t += 6
        sectionA(at: t, vel: 62); t += 42
        s.line("A4/2 r/1 B4/1 C5/1 D5/1", at: t, vel: 60); s.line(lhEnd, at: t, vel: 44); s.pedal(from: t, to: t + 6); t += 6
        // B section
        s.line("E5/3 G4/1 F5/1 E5/1  D5/3 F4/1 E5/1 D5/1  C5/3 E4/1 D5/1 C5/1  B4/2 r/1 E4/1 E5/1 D#5/1", at: t, vel: 68)
        s.line("C3/1 G3/1 C4/1 r/3  G2/1 G3/1 B3/1 r/3  A2/1 E3/1 A3/1 r/3  E2/1 E3/1 G#3/1 r/3", at: t, vel: 50)
        s.pedal(every: 6, from: t, to: t + 24); t += 24
        sectionA(at: t, vel: 58); t += 42
        s.line("A4/8", at: t, vel: 52)
        s.line("A2/1 E3/1 A3/6", at: t, vel: 38)
        s.pedal(from: t, to: t + 12)
        return s.song(id: "fur-elise", title: "Für Elise", composer: "Ludwig van Beethoven")
    }

    /// Bach, Prelude in C major BWV 846 (complete). Unit: sixteenth note.
    static func bachPrelude() -> Song {
        let s = Score(secondsPerUnit: 0.19, seed: 3)
        s.tempo(at: 496, scale: 1) // broaden over the last bars
        s.tempo(at: 544, scale: 1.45)
        let bars = [
            "C4 E4 G4 C5 E5", "C4 D4 A4 D5 F5", "B3 D4 G4 D5 F5", "C4 E4 G4 C5 E5",
            "C4 E4 A4 E5 A5", "C4 D4 F#4 A4 D5", "B3 D4 G4 D5 G5", "B3 C4 E4 G4 C5",
            "A3 C4 E4 G4 C5", "D3 A3 D4 F#4 C5", "G3 B3 D4 G4 B4", "G3 Bb3 E4 G4 C#5",
            "F3 A3 D4 A4 D5", "F3 Ab3 D4 F4 B4", "E3 G3 C4 G4 C5", "E3 F3 A3 C4 F4",
            "D3 F3 A3 C4 F4", "G2 D3 G3 B3 F4", "C3 E3 G3 C4 E4", "C3 G3 Bb3 C4 E4",
            "F2 F3 A3 C4 E4", "F#2 C3 A3 C4 Eb4", "Ab2 F3 B3 C4 D4", "G2 F3 G3 B3 D4",
            "G2 E3 G3 C4 E4", "G2 D3 G3 C4 F4", "G2 D3 G3 B3 F4", "G2 Eb3 A3 C4 F#4",
            "G2 E3 G3 C4 G4", "G2 D3 G3 C4 F4", "G2 D3 G3 B3 F4", "C2 C3 G3 Bb3 E4",
        ].map { $0.split(separator: " ").map { Score.midi(String($0)) } }

        for (b, n) in bars.enumerated() {
            let u = Double(b * 16)
            // Gentle arch over the piece, building through the dominant pedal (bars 24–31).
            let shape = b < 23 ? 4 * sin(Double.pi * Double(b) / 22) : 2 + Double(b - 23) * 1.2
            let v = 50 + Int(shape)
            for half in 0..<2 {
                let o = u + Double(half * 8)
                s.note(n[0], at: o, len: 8, vel: v + 2)
                s.note(n[1], at: o + 1, len: 7, vel: v - 4)
                for (i, k) in [2, 3, 4, 2, 3, 4].enumerated() {
                    s.note(n[k], at: o + 2 + Double(i), len: 1, vel: v + (k == 4 ? 4 : 0))
                }
            }
            s.pedal(from: u, to: u + 16)
        }
        var u = 32.0 * 16
        s.note(Score.midi("C2"), at: u, len: 16, vel: 58)
        s.note(Score.midi("C3"), at: u + 1, len: 15, vel: 50)
        s.line("F3/1 A3/1 C4/1 F4/1 C4/1 A3/1 C4/1 A3/1 F3/1 A3/1 F3/1 D3/1 F3/1 D3/1", at: u + 2, vel: 54)
        s.pedal(from: u, to: u + 16); u += 16
        s.note(Score.midi("C2"), at: u, len: 16, vel: 56)
        s.note(Score.midi("B2"), at: u + 1, len: 15, vel: 48)
        s.line("G4/1 B4/1 D5/1 F5/1 D5/1 B4/1 D5/1 B4/1 G4/1 B4/1 D4/1 F4/1 E4/1 D4/1", at: u + 2, vel: 52)
        s.pedal(from: u, to: u + 16); u += 16
        for (i, name) in ["C2", "C3", "E4", "G4", "C5"].enumerated() {
            s.note(Score.midi(name), at: u + Double(i) * 0.12, len: 16, vel: 54 - i)
        }
        s.pedal(from: u, to: u + 20)
        return s.song(id: "bach-prelude", title: "Prelude in C major, BWV 846", composer: "Johann Sebastian Bach")
    }

    /// Traditional English ballad, 3/4. Unit: eighth note.
    static func greensleeves() -> Song {
        let s = Score(secondsPerUnit: 0.27, seed: 5)
        s.tempo(at: 176, scale: 1)
        s.tempo(at: 188, scale: 1.5)
        let verse = "C5/4 D5/2  E5/3 F5/1 E5/2  D5/4 B4/2  G4/3 A4/1 B4/2  C5/4 A4/2  A4/3 G#4/1 A4/2  B4/4 G#4/2  E4/4 A4/2"
            + "  C5/4 D5/2  E5/3 F5/1 E5/2  D5/4 B4/2  G4/3 A4/1 B4/2  C5/3 B4/1 A4/2  G#4/3 F#4/1 G#4/2  A4/6  r/6"
        let chorus = "G5/6  G5/3 F#5/1 E5/2  D5/4 B4/2  G4/3 A4/1 B4/2  C5/4 A4/2  A4/3 G#4/1 A4/2  B4/4 G#4/2  E4/6"
            + "  G5/6  G5/3 F#5/1 E5/2  D5/4 B4/2  G4/3 A4/1 B4/2  C5/3 B4/1 A4/2  G#4/3 F#4/1 G#4/2  A4/6"
        let arpeggio: [String: String] = [
            "Am": "A2/1 E3/1 A3/1 C4/1 A3/1 E3/1", "C": "C3/1 G3/1 C4/1 E4/1 C4/1 G3/1",
            "G": "G2/1 D3/1 G3/1 B3/1 G3/1 D3/1", "Em": "E2/1 B2/1 E3/1 G3/1 E3/1 B2/1",
            "E": "E2/1 B2/1 E3/1 G#3/1 E3/1 B2/1",
        ]
        let verseChords = ["Am", "C", "G", "Em", "Am", "Am", "E", "E", "Am", "C", "G", "Em", "Am", "E", "Am", "Am"]
        let chorusChords = ["C", "C", "G", "Em", "Am", "Am", "E", "E", "C", "C", "G", "Em", "Am", "E", "Am"]

        s.line("A4/2", at: 0, vel: 58)
        var t = 2.0
        s.line(verse, at: t, vel: 62, legato: 0.97)
        for (i, c) in verseChords.enumerated() { s.line(arpeggio[c]!, at: t + Double(i * 6), vel: 40) }
        s.pedal(every: 6, from: t, to: t + 96)
        t += 96
        s.line(chorus, at: t, vel: 70, legato: 0.97)
        for (i, c) in chorusChords.enumerated() { s.line(arpeggio[c]!, at: t + Double(i * 6), vel: 46) }
        let end = t + 90
        s.line("A2+E3+A3+C4+E4/8", at: end, vel: 44)
        s.pedal(every: 6, from: t, to: end)
        s.pedal(from: end, to: end + 10)
        return s.song(id: "greensleeves", title: "Greensleeves", composer: "Traditional")
    }

    /// Beethoven, Symphony No. 9 theme, two verses. Unit: eighth note.
    static func odeToJoy() -> Song {
        let s = Score(secondsPerUnit: 0.27, seed: 9)
        s.tempo(at: 240, scale: 1)
        s.tempo(at: 256, scale: 1.4)
        let melody = "E5/2 E5/2 F5/2 G5/2  G5/2 F5/2 E5/2 D5/2  C5/2 C5/2 D5/2 E5/2  E5/3 D5/1 D5/4"
            + "  E5/2 E5/2 F5/2 G5/2  G5/2 F5/2 E5/2 D5/2  C5/2 C5/2 D5/2 E5/2  D5/3 C5/1 C5/4"
            + "  D5/2 D5/2 E5/2 C5/2  D5/2 E5/1 F5/1 E5/2 C5/2  D5/2 E5/1 F5/1 E5/2 D5/2  C5/2 D5/2 G4/4"
            + "  E5/2 E5/2 F5/2 G5/2  G5/2 F5/2 E5/2 D5/2  C5/2 C5/2 D5/2 E5/2  D5/3 C5/1 C5/4"
        let halves = ["C", "C", "G", "G", "C", "C", "G", "G", "C", "C", "G", "G", "C", "C", "G", "C",
                      "G", "G", "G", "C", "G", "G", "C", "G", "C", "C", "G", "G", "C", "C", "G", "C"]
        let block = ["C": "C3+G3+E4/4", "G": "G2+D3+B3/4"]
        let alberti = ["C": "C3/1 G3/1 E3/1 G3/1", "G": "G2/1 D3/1 B2/1 D3/1"]

        // Verse 1: melody over soft chords.
        s.line(melody, at: 0, vel: 60, legato: 0.9)
        for (i, c) in halves.enumerated() { s.line(block[c]!, at: Double(i * 4), vel: 38) }
        s.pedal(every: 4, from: 0, to: 128)
        // Verse 2: melody in octaves over a flowing left hand.
        let t = 128.0
        s.line(melody, at: t, vel: 72, legato: 0.9)
        s.line(melody, at: t, vel: 50, legato: 0.9, transpose: -12)
        for (i, c) in halves.enumerated() { s.line(alberti[c]!, at: t + Double(i * 4), vel: 44) }
        s.pedal(every: 4, from: t, to: t + 128)
        s.line("C2+C3+G3+C4+E4+G4+C5/8", at: t + 128, vel: 58)
        s.pedal(from: t + 128, to: t + 140)
        return s.song(id: "ode-to-joy", title: "Ode to Joy", composer: "Ludwig van Beethoven")
    }

    /// Pachelbel, Canon in D: the ground bass with five variations. Unit: eighth note.
    static func canon() -> Song {
        let s = Score(secondsPerUnit: 0.40, seed: 13)
        s.tempo(at: 176, scale: 1)
        s.tempo(at: 192, scale: 1.5)
        let ground = ["D3/1 A3/1 D4/1 A3/1", "A2/1 E3/1 A3/1 E3/1", "B2/1 F#3/1 B3/1 F#3/1", "F#2/1 C#3/1 F#3/1 C#3/1",
                      "G2/1 D3/1 G3/1 D3/1", "D2/1 A2/1 D3/1 A2/1", "G2/1 D3/1 G3/1 D3/1", "A2/1 E3/1 A3/1 E3/1"]
        let upper = "F#5/4 E5/4 D5/4 C#5/4 B4/4 A4/4 B4/4 C#5/4"
        let lower = "D5/4 C#5/4 B4/4 A4/4 G4/4 F#4/4 G4/4 E4/4"
        let quarters = "D5/2 F#5/2 A5/2 G5/2 F#5/2 D5/2 F#5/2 E5/2 D5/2 B4/2 D5/2 A5/2 G5/2 B5/2 A5/2 G5/2"
        let arpeggios = "D5/1 F#5/1 A5/1 F#5/1 C#5/1 E5/1 A5/1 E5/1 B4/1 D5/1 F#5/1 D5/1 A4/1 C#5/1 F#5/1 C#5/1"
            + " G4/1 B4/1 D5/1 B4/1 F#4/1 A4/1 D5/1 A4/1 G4/1 B4/1 D5/1 B4/1 A4/1 C#5/1 E5/1 C#5/1"

        let cycles = 6
        for c in 0..<cycles {
            let t = Double(c * 32)
            let lift = [44, 46, 50, 54, 56, 52][c]
            for (i, g) in ground.enumerated() { s.line(g, at: t + Double(i * 4), vel: lift - 6) }
            s.pedal(every: 4, from: t, to: t + 32)
            switch c {
            case 1: s.line(upper, at: t, vel: 58, legato: 0.98)
            case 2: s.line(upper, at: t, vel: 62, legato: 0.98); s.line(lower, at: t, vel: 52, legato: 0.98)
            case 3: s.line(quarters, at: t, vel: 64)
            case 4: s.line(arpeggios, at: t, vel: 60); s.line(upper, at: t, vel: 66, legato: 0.98, transpose: 12)
            case 5: s.line(upper, at: t, vel: 62, legato: 0.98); s.line(lower, at: t, vel: 54, legato: 0.98)
            default: break
            }
        }
        let end = Double(cycles * 32)
        s.line("D2+A2+D3+F#4+A4+D5+F#5/8", at: end, vel: 52)
        s.pedal(from: end, to: end + 10)
        return s.song(id: "canon-in-d", title: "Canon in D", composer: "Johann Pachelbel")
    }
}

// MARK: - MIDI files

/// How to perform a "flat" MIDI file (one loudness everywhere, no pedal), as
/// files exported from engraved scores usually are.
struct Interpretation {
    /// Velocity of the quietest passages, and how much busier passages add.
    var base = 46.0
    var range = 30.0
    /// > 1 plays slower.
    var tempoScale = 1.0
    /// For files that do mark dynamics: map their loudest/softest into
    /// base … base + range instead of playing them as written.
    var rescale = false
}

enum MIDISongs {
    /// Pieces shipped with the app (Resources/Songs; credits in CREDITS.md there).
    static let bundledPieces: [(file: String, title: String, composer: String, style: Interpretation)] = [
        ("moonlight-sonata-1", "Moonlight Sonata, 1st movement", "Ludwig van Beethoven",
         Interpretation(base: 34, range: 24, tempoScale: 1.1)),
        ("clair-de-lune", "Clair de Lune", "Claude Debussy",
         Interpretation(base: 36, range: 46, tempoScale: 1.0)),
        ("gymnopedie-1", "Gymnopédie No. 1", "Erik Satie",
         Interpretation(base: 30, range: 16, tempoScale: 1.3, rescale: true)),
        ("nocturne-op9-2", "Nocturne in E-flat, Op. 9 No. 2", "Frédéric Chopin",
         Interpretation(base: 36, range: 36, tempoScale: 1.2)),
        ("consolation-3", "Consolation No. 3", "Franz Liszt",
         Interpretation(base: 32, range: 40, tempoScale: 1.1, rescale: true)),
        ("prelude-e-minor", "Prelude in E minor, Op. 28 No. 4", "Frédéric Chopin",
         Interpretation(base: 32, range: 36, tempoScale: 1.15)),
        ("raindrop-prelude", "Raindrop Prelude, Op. 28 No. 15", "Frédéric Chopin",
         Interpretation(base: 34, range: 44, tempoScale: 1.15)),
        ("arabesque-1", "Première Arabesque", "Claude Debussy",
         Interpretation(base: 38, range: 32, tempoScale: 1.3)),
        ("the-entertainer", "The Entertainer", "Scott Joplin",
         Interpretation(base: 50, range: 26, tempoScale: 1.0)),
    ]

    static func bundled() -> [Song] {
        guard let dir = bundledFolder else { return [] }
        return bundledPieces.compactMap { p in
            load(dir.appendingPathComponent(p.file + ".mid"), id: "bundled:" + p.file,
                 title: p.title, composer: p.composer, source: .builtIn, style: p.style)
        }
    }

    private static var bundledFolder: URL? {
        let fm = FileManager.default
        var candidates: [URL] = []
        if let res = Bundle.main.resourceURL { candidates.append(res.appendingPathComponent("Songs")) }
        var dir = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath().deletingLastPathComponent()
        for _ in 0..<6 {
            candidates.append(dir.appendingPathComponent("Resources/Songs"))
            dir = dir.deletingLastPathComponent()
        }
        return candidates.first { fm.fileExists(atPath: $0.appendingPathComponent("clair-de-lune.mid").path) }
    }

    /// ~/Library/Application Support/Grand Piano/Songs — created on first launch.
    static var folder: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Grand Piano/Songs")
    }

    static func loadAll() -> [Song] {
        guard let folder else { return [] }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files
            .filter { ["mid", "midi"].contains($0.pathExtension.lowercased()) }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            .compactMap { url in
                load(url, id: "file:" + url.lastPathComponent,
                     title: url.deletingPathExtension().lastPathComponent.replacingOccurrences(of: "_", with: " "),
                     composer: "MIDI file", source: .file, style: Interpretation())
            }
    }

    struct RawNote { var on: Double; var off: Double; var note: Int; var velocity: Int }

    /// Reads a MIDI file and fills in what a score export leaves out: dynamics
    /// when it has a single loudness, pedalling when it has none. Expressive
    /// recordings (varied loudness and their own pedal) play as recorded.
    static func load(_ url: URL, id: String, title: String, composer: String,
                     source: Song.Source, style: Interpretation) -> Song? {
        guard var (notes, pedals) = read(url), !notes.isEmpty else { return nil }
        if style.tempoScale != 1 {
            for i in notes.indices {
                notes[i].on *= style.tempoScale
                notes[i].off *= style.tempoScale
            }
            for i in pedals.indices { pedals[i].0 *= style.tempoScale }
        }
        let velocities = notes.map(\.velocity)
        if Set(velocities).count == 1 {
            Interpreter.shapeDynamics(&notes, style: style)
        } else if style.rescale, let lo = velocities.min(), let hi = velocities.max() {
            for i in notes.indices {
                let x = Double(notes[i].velocity - lo) / Double(max(1, hi - lo))
                notes[i].velocity = Int((style.base + x * style.range).rounded())
            }
        }
        if pedals.isEmpty {
            pedals = Interpreter.pedalling(notes).flatMap { [($0.down, true), ($0.up, false)] }
        } else {
            // Keep only real changes, and make sure the pedal comes up at the end.
            var clean: [(Double, Bool)] = []
            var down = false
            let ordered = pedals.enumerated()
                .sorted { $0.element.0 != $1.element.0 ? $0.element.0 < $1.element.0 : $0.offset < $1.offset }
                .map(\.element)
            for p in ordered where p.1 != down {
                clean.append(p)
                down = p.1
            }
            if down { clean.append(((notes.map(\.off).max() ?? 0) + 1.0, false)) }
            pedals = clean
        }
        var events: [SongEvent] = []
        for n in notes {
            events.append(SongEvent(time: n.on, kind: .noteOn, note: n.note, velocity: n.velocity))
            events.append(SongEvent(time: n.off, kind: .noteOff, note: n.note))
        }
        for p in pedals { events.append(SongEvent(time: p.0, kind: p.1 ? .pedalDown : .pedalUp)) }
        let sorted = events.sortedForPlayback()
        return Song(id: id, title: title, composer: composer, source: source,
                    events: sorted, duration: (sorted.last?.time ?? 0) + 2.5)
    }

    private static func read(_ url: URL) -> ([RawNote], [(Double, Bool)])? {
        var sequence: MusicSequence?
        guard NewMusicSequence(&sequence) == noErr, let seq = sequence else { return nil }
        defer { DisposeMusicSequence(seq) }
        guard MusicSequenceFileLoad(seq, url as CFURL, .midiType, []) == noErr else { return nil }

        func seconds(_ beats: MusicTimeStamp) -> Double {
            var s: Float64 = 0
            MusicSequenceGetSecondsForBeats(seq, beats, &s)
            return s
        }

        var notes: [RawNote] = []
        var pedals: [(Double, Bool)] = []
        var trackCount: UInt32 = 0
        MusicSequenceGetTrackCount(seq, &trackCount)
        for t in 0..<trackCount {
            var track: MusicTrack?
            guard MusicSequenceGetIndTrack(seq, t, &track) == noErr, let track else { continue }
            var iterator: MusicEventIterator?
            guard NewMusicEventIterator(track, &iterator) == noErr, let it = iterator else { continue }
            defer { DisposeMusicEventIterator(it) }
            var hasEvent: DarwinBoolean = false
            MusicEventIteratorHasCurrentEvent(it, &hasEvent)
            while hasEvent.boolValue {
                var stamp: MusicTimeStamp = 0
                var type: MusicEventType = 0
                var data: UnsafeRawPointer?
                var size: UInt32 = 0
                MusicEventIteratorGetEventInfo(it, &stamp, &type, &data, &size)
                if let data {
                    if type == kMusicEventType_MIDINoteMessage {
                        let m = data.load(as: MIDINoteMessage.self)
                        if m.channel != 9, m.velocity > 0 { // skip General MIDI drums
                            let on = seconds(stamp)
                            let off = seconds(stamp + MusicTimeStamp(m.duration))
                            notes.append(RawNote(on: on, off: max(on + 0.02, off), note: Int(m.note), velocity: Int(m.velocity)))
                        }
                    } else if type == kMusicEventType_MIDIChannelMessage {
                        let m = data.load(as: MIDIChannelMessage.self)
                        if m.status & 0xF0 == 0xB0, m.data1 == 64 { pedals.append((seconds(stamp), m.data2 >= 64)) }
                    }
                }
                MusicEventIteratorNextEvent(it)
                MusicEventIteratorHasCurrentEvent(it, &hasEvent)
            }
        }
        notes.sort { $0.on < $1.on }
        return (notes, pedals)
    }
}

/// Turns a mechanical score export into a performance.
enum Interpreter {
    /// Loudness follows how busy and how high the music is (smoothed over a few
    /// seconds), long melody notes sing above the accompaniment, and the bass
    /// is slightly weighted.
    static func shapeDynamics(_ notes: inout [MIDISongs.RawNote], style: Interpretation) {
        guard !notes.isEmpty else { return }
        let onsets = notes.map(\.on)
        let window = 3.0
        func count(_ lo: Double, _ hi: Double) -> Int { lowerBound(onsets, hi) - lowerBound(onsets, lo) }
        let density = notes.map { Double(count($0.on - window, $0.on + window)) }
        let sortedD = density.sorted()
        let p20 = sortedD[sortedD.count / 5], p95 = sortedD[min(sortedD.count - 1, sortedD.count * 95 / 100)]
        let meanPitch = Double(notes.map(\.note).reduce(0, +)) / Double(notes.count)
        let durations = notes.map { $0.off - $0.on }.sorted()
        let medianDuration = durations[durations.count / 2]

        // Highest and lowest note of each chord (notes starting within 30 ms).
        var groupTop: [Int] = Array(repeating: 0, count: notes.count)
        var groupBottom: [Int] = Array(repeating: 127, count: notes.count)
        var i = 0
        while i < notes.count {
            var j = i
            while j < notes.count, notes[j].on - notes[i].on < 0.03 { j += 1 }
            let top = notes[i..<j].map(\.note).max()!, bottom = notes[i..<j].map(\.note).min()!
            for k in i..<j { groupTop[k] = top; groupBottom[k] = bottom }
            i = j
        }

        var seed: UInt64 = 0x9E3779B97F4A7C15
        for k in notes.indices {
            let n = notes[k]
            let busy = max(0, min(1, (density[k] - p20) / max(1, p95 - p20)))
            let lo = lowerBound(onsets, n.on - window), hi = lowerBound(onsets, n.on + window)
            let localPitch = Double(notes[lo..<max(lo + 1, hi)].map(\.note).reduce(0, +)) / Double(max(1, hi - lo))
            let height = max(-1, min(1, (localPitch - meanPitch) / 12)) * 0.2
            var v = style.base + style.range * max(0, busy + height)
            let long = n.off - n.on >= medianDuration * 1.6
            if n.note >= 55 && long && n.note == groupTop[k] { v += 12 }      // melody
            else if n.note < 55 && n.note == groupBottom[k] { v += 3 }        // bass
            else if n.note != groupTop[k] { v -= 4 }                          // inner voices
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            v += Double(Int(seed >> 61)) - 3.5                                // ±3 humanisation
            notes[k].velocity = Int(max(12, min(118, v.rounded())))
        }
    }

    /// Legato pedalling: change on each new bass note, never faster than every
    /// 0.35 s, and never hold one pedal longer than 6 s.
    static func pedalling(_ notes: [MIDISongs.RawNote]) -> [(down: Double, up: Double)] {
        var bottoms: [(time: Double, note: Int)] = []
        var i = 0
        while i < notes.count {
            var j = i
            while j < notes.count, notes[j].on - notes[i].on < 0.03 { j += 1 }
            bottoms.append((notes[i].on, notes[i..<j].map(\.note).min()!))
            i = j
        }
        // Bass means below G3; if a piece rarely goes that low, use its lowest 30%.
        let lows = bottoms.map(\.note).sorted()
        let duration = (notes.last?.on ?? 0) - (notes.first?.on ?? 0)
        let realBass = bottoms.filter { $0.note < 55 }.count
        let threshold = Double(realBass) >= duration / 8 ? 54 : min(60, lows[lows.count * 3 / 10])
        var changes: [Double] = []
        for b in bottoms where b.note <= threshold {
            if let last = changes.last, b.time - last < 0.35 { continue }
            changes.append(b.time)
        }
        let end = (notes.map(\.off).max() ?? 0) + 1.5
        var out: [(Double, Double)] = []
        for (k, c) in changes.enumerated() {
            let next = k + 1 < changes.count ? changes[k + 1] : end
            out.append((c + 0.08, min(next + 0.02, c + 6)))
        }
        return out
    }

    private static func lowerBound(_ a: [Double], _ x: Double) -> Int {
        var lo = 0, hi = a.count
        while lo < hi { let m = (lo + hi) / 2; if a[m] < x { lo = m + 1 } else { hi = m } }
        return lo
    }
}
