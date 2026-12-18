import AppKit
import Combine
import PianoDSP

/// App state and keyboard handling. Main-thread only.
final class PianoController: ObservableObject {
    static let dynamics: [(name: String, velocity: Int)] = [
        ("ppp", 22), ("pp", 34), ("p", 48), ("mp", 62), ("mf", 76), ("f", 92), ("ff", 108), ("fff", 124),
    ]

    @Published private(set) var pressed: Set<Int> = []
    /// Released keys still ringing because the sustain pedal is down.
    @Published private(set) var ringing: Set<Int> = []
    @Published private(set) var lowerBase = 48 // C3
    @Published private(set) var upperBase = 60 // C4
    @Published private(set) var dynamic = 4    // mf
    @Published private(set) var pedal = false
    @Published private(set) var reverb: ReverbMode = .room
    @Published private(set) var loadProgress = 0.0
    @Published private(set) var accent: Accent = .none
    @Published private(set) var error: String?
    @Published private(set) var keyLabels: [UInt16: String] = KeyMap.labels()

    // Demo songs
    @Published private(set) var songs: [Song] = DemoSongs.all
    @Published var showingSongs = false
    @Published var selectedSong = 0
    @Published private(set) var nowPlaying: Song?
    @Published private(set) var songElapsed = 0.0
    private let player = SongPlayer()

    enum Accent { case none, loud, soft }

    private var audio: AudioOutput?
    private var instrument: Instrument?
    /// Physical key → note it started (octave shifts don't orphan notes).
    private var activeKeys: [UInt16: Int] = [:]
    private var holders: [Int: Int] = [:]
    private var mouseNote: Int?

    init() {
        player.noteOn = { [weak self] note, velocity in self?.press(note, velocity: velocity) }
        player.noteOff = { [weak self] note in self?.release(note) }
        player.pedal = { [weak self] down in self?.setPedal(down) }
        player.progress = { [weak self] t in self?.songElapsed = t }
        player.finished = { [weak self] in self?.nowPlaying = nil }
    }

    // MARK: - Startup

    func start() {
        guard let root = SampleLibrary.locate() else {
            error = "Piano samples not found. Expected Samples/\(SampleLibrary.folderName) next to the app."
            return
        }
        let library: SampleLibrary
        do { library = try SampleLibrary(root: root) } catch {
            self.error = "Could not read the sample map: \(error.localizedDescription)"
            return
        }
        let audio = AudioOutput()
        self.audio = audio
        let instrument = Instrument(library: library, dsp: audio.dsp, outputRate: audio.sampleRate)
        self.instrument = instrument
        audio.onRateChange = { [weak instrument] rate in instrument?.outputRate = rate }
        do { try audio.start() } catch {
            self.error = "Audio output failed to start: \(error.localizedDescription)"
        }

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            library.decodeAll { slot, buffer, rate in
                DispatchQueue.main.async {
                    guard let self, let audio = self.audio else { return }
                    library.register(slot: slot, buffer: buffer, rate: rate, engine: audio.dsp)
                    self.loadProgress = library.loadedFraction
                }
            }
        }

        NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.releaseUserInput() }
        NotificationCenter.default.addObserver(
            forName: NSTextInputContext.keyboardSelectionDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.keyLabels = KeyMap.labels() }
    }

    // MARK: - Keyboard

    /// Returns true when the event was used (so it doesn't beep).
    func handle(_ event: NSEvent) -> Bool {
        if event.type == .flagsChanged {
            updateAccent(event.modifierFlags)
            return false
        }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags.contains(.command) || flags.contains(.control) { return false }
        let down = event.type == .keyDown
        let code = event.keyCode

        if let (manual, offset) = KeyMap.notes[code] {
            if down {
                guard !event.isARepeat, activeKeys[code] == nil else { return true }
                let note = (manual == .lower ? lowerBase : upperBase) + offset
                activeKeys[code] = note
                press(note, velocity: velocity(flags))
            } else if let note = activeKeys.removeValue(forKey: code) {
                release(note)
            }
            return true
        }

        guard let control = KeyMap.Control(rawValue: code) else { return false }
        if control == .space {
            if down, !event.isARepeat { setPedal(true) } else if !down { setPedal(false) }
            return true
        }
        guard down else { return true }
        if showingSongs, handleSongList(control) { return true }
        switch control {
        case .left, .right:
            let step = control == .left ? -12 : 12
            let lowerOnly = flags.contains(.shift), upperOnly = flags.contains(.option)
            if !upperOnly { lowerBase = clampBase(lowerBase + step) }
            if !lowerOnly { upperBase = clampBase(upperBase + step) }
        case .up: dynamic = min(Self.dynamics.count - 1, dynamic + 1)
        case .down: dynamic = max(0, dynamic - 1)
        case .tab: setReverb(reverb.next)
        case .escape: releaseEverything()
        case .enter, .keypadEnter: openSongs()
        case .space: break
        }
        return true
    }

    private func clampBase(_ b: Int) -> Int { min(96, max(12, b)) }

    private func updateAccent(_ flags: NSEvent.ModifierFlags) {
        accent = flags.contains(.shift) ? .loud : flags.contains(.option) ? .soft : .none
    }

    private func velocity(_ flags: NSEvent.ModifierFlags) -> Int {
        var v = Self.dynamics[dynamic].velocity
        if flags.contains(.shift) { v += 20 }
        if flags.contains(.option) { v -= 20 }
        // A little human variation so repeated notes never sound identical.
        v += Int.random(in: -3...3)
        return max(1, min(127, v))
    }

    // MARK: - Notes

    func press(_ note: Int, velocity: Int) {
        guard (Instrument.lowestNote...Instrument.highestNote).contains(note) else { return }
        holders[note, default: 0] += 1
        instrument?.noteOn(note, velocity: velocity)
        pressed.insert(note)
        ringing.remove(note)
    }

    func release(_ note: Int) {
        guard let count = holders[note] else { return }
        if count > 1 { holders[note] = count - 1; return }
        holders[note] = nil
        instrument?.noteOff(note)
        pressed.remove(note)
        if pedal { ringing.insert(note) }
    }

    func mouseDown(note: Int?) {
        guard note != mouseNote else { return }
        if let old = mouseNote { release(old) }
        mouseNote = note
        if let note { press(note, velocity: velocity(NSEvent.modifierFlags)) }
    }

    func mouseUp() {
        if let old = mouseNote { release(old) }
        mouseNote = nil
    }

    func setPedal(_ down: Bool) {
        guard pedal != down else { return }
        pedal = down
        instrument?.setPedal(down)
        if !down { ringing.removeAll() }
    }

    func setReverb(_ mode: ReverbMode) {
        reverb = mode
        audio?.setReverb(mode)
    }

    func setDynamic(_ index: Int) { dynamic = max(0, min(Self.dynamics.count - 1, index)) }

    func releaseEverything() {
        stopSong()
        activeKeys.removeAll()
        holders.removeAll()
        mouseNote = nil
        pressed.removeAll()
        ringing.removeAll()
        pedal = false
        accent = .none
        instrument?.allOff()
    }

    /// App lost focus: lift the user's keys but let a song keep playing.
    private func releaseUserInput() {
        for note in activeKeys.values { release(note) }
        activeKeys.removeAll()
        mouseUp()
        accent = .none
        if !player.isPlaying { setPedal(false) }
    }

    // MARK: - Songs

    func openSongs() {
        songs = DemoSongs.all + MIDISongs.loadAll()
        if let playing = nowPlaying, let i = songs.firstIndex(where: { $0.id == playing.id }) { selectedSong = i }
        selectedSong = min(selectedSong, songs.count - 1)
        showingSongs = true
    }

    /// Arrow keys, return and escape drive the list while it is open.
    private func handleSongList(_ control: KeyMap.Control) -> Bool {
        switch control {
        case .up: selectedSong = (selectedSong - 1 + songs.count) % songs.count
        case .down: selectedSong = (selectedSong + 1) % songs.count
        case .enter, .keypadEnter: play(songs[selectedSong])
        case .escape: showingSongs = false
        default: return false
        }
        return true
    }

    func play(_ song: Song) {
        stopSong()
        showingSongs = false
        setPedal(false)
        songElapsed = 0
        nowPlaying = song
        player.play(song)
    }

    func stopSong() {
        guard player.isPlaying else { return }
        player.stop()
        nowPlaying = nil
    }

    /// Which computer key plays each piano note right now.
    func labelsByNote() -> [Int: [(String, KeyMap.Manual)]] {
        var out: [Int: [(String, KeyMap.Manual)]] = [:]
        for (code, (manual, offset)) in KeyMap.notes.sorted(by: { $0.value.0 == .lower && $1.value.0 == .upper }) {
            let note = (manual == .lower ? lowerBase : upperBase) + offset
            out[note, default: []].append((keyLabels[code] ?? "?", manual))
        }
        return out
    }

    /// For UI snapshots in the self-test.
    func preview(pressed: Set<Int>, ringing: Set<Int>, pedal: Bool, progress: Double,
                 songList: Bool = false, playing: Song? = nil, elapsed: Double = 0) {
        self.showingSongs = songList
        self.nowPlaying = playing
        self.songElapsed = elapsed
        self.pressed = pressed
        self.ringing = ringing
        self.pedal = pedal
        self.loadProgress = progress
    }
}
