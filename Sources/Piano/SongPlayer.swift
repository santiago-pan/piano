import Foundation

/// Plays a Song in real time by "pressing" keys and the pedal through the
/// same path as the computer keyboard, so the on-screen keys move with it.
/// Main-thread only.
final class SongPlayer {
    var noteOn: (Int, Int) -> Void = { _, _ in }
    var noteOff: (Int) -> Void = { _ in }
    var pedal: (Bool) -> Void = { _ in }
    var progress: (Double) -> Void = { _ in }
    var finished: () -> Void = {}

    private(set) var song: Song?
    private var timer: DispatchSourceTimer?
    private var index = 0
    private var startTime = 0.0
    private var lastProgress = -1.0
    private var held: [Int: Int] = [:]
    private var pedalDown = false
    private let leadIn = 0.35

    var isPlaying: Bool { song != nil }

    func play(_ song: Song) {
        stop()
        self.song = song
        index = 0
        startTime = ProcessInfo.processInfo.systemUptime + leadIn
        let timer = DispatchSource.makeTimerSource(flags: .strict, queue: .main)
        timer.schedule(deadline: .now(), repeating: .milliseconds(2), leeway: .microseconds(500))
        timer.setEventHandler { [weak self] in self?.tick() }
        self.timer = timer
        timer.resume()
    }

    /// Stops and lifts every key and the pedal the song is holding.
    func stop() {
        timer?.cancel()
        timer = nil
        for (note, count) in held { for _ in 0..<count { noteOff(note) } }
        held.removeAll()
        if pedalDown { pedal(false); pedalDown = false }
        song = nil
    }

    private func tick() {
        guard let song else { return }
        let now = ProcessInfo.processInfo.systemUptime - startTime
        while index < song.events.count, song.events[index].time <= now {
            let e = song.events[index]
            switch e.kind {
            case .noteOn:
                held[e.note, default: 0] += 1
                noteOn(e.note, e.velocity)
            case .noteOff:
                if let c = held[e.note] {
                    if c > 1 { held[e.note] = c - 1 } else { held[e.note] = nil }
                    noteOff(e.note)
                }
            case .pedalDown:
                if !pedalDown { pedalDown = true; pedal(true) }
            case .pedalUp:
                if pedalDown { pedalDown = false; pedal(false) }
            }
            index += 1
        }
        if now - lastProgress >= 0.1 || now < lastProgress {
            lastProgress = now
            progress(max(0, now))
        }
        if now >= song.duration {
            stop()
            finished()
        }
    }
}
