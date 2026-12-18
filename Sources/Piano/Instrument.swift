import Foundation
import PianoDSP

/// Piano behaviour on top of the sample engine: picks velocity layers, models
/// dampers and the sustain pedal, and adds key-release, damper-resonance and
/// pedal-mechanism sounds. Main-thread only.
final class Instrument {
    static let lowestNote = 21   // A0
    static let highestNote = 108 // C8

    let library: SampleLibrary
    let dsp: OpaquePointer
    var outputRate: Double
    var clock: () -> Double = { ProcessInfo.processInfo.systemUptime }
    /// Overall level trim applied to every string sound.
    var trim: Float = 0.6
    /// Narrows the SFZ's velocity-to-volume curve: a computer keyboard picks
    /// dynamics in steps, so the very softest layers need to stay audible.
    var veltrackScale = 0.75

    private struct Strike { var velocity: Int; var time: Double }
    private var held: [Int: Strike] = [:]
    private var sustained: [Int: Strike] = [:]
    private(set) var pedalDown = false

    private let attackRegions: [Int]
    private let keyNoiseRegions: [Int]
    private let damperRegions: [Int]
    private let pedalDownRegions: [Int]
    private let pedalUpRegions: [Int]

    init(library: SampleLibrary, dsp: OpaquePointer, outputRate: Double) {
        self.library = library
        self.dsp = dsp
        self.outputRate = outputRate
        let r = library.regions
        let idx = r.indices
        attackRegions = idx.filter { r[$0].trigger == .attack && !r[$0].isPedal }
        keyNoiseRegions = idx.filter { r[$0].trigger == .release && r[$0].pitchKeytrack == 0 }
        damperRegions = idx.filter { r[$0].trigger == .release && r[$0].pitchKeytrack != 0 }
        pedalDownRegions = idx.filter { (r[$0].ccLo ?? -1) >= 64 }
        pedalUpRegions = idx.filter { r[$0].isPedal && (r[$0].ccHi ?? 127) < 64 }
    }

    /// A string sound for `note` is held by a key or the pedal.
    func isSounding(_ note: Int) -> Bool { held[note] != nil || sustained[note] != nil }

    func noteOn(_ note: Int, velocity: Int) {
        guard (Self.lowestNote...Self.highestNote).contains(note) else { return }
        let vel = max(1, min(127, velocity))
        guard let ri = attackRegions.first(where: { library.regions[$0].contains(note: note, velocity: vel) })
              ?? nearestLoadedLayer(note: note, velocity: vel)
        else { return }
        let region = library.regions[ri]
        let slot = library.regionSlot[ri]
        guard library.slotLoaded[slot] else { return }

        pe_note_on(dsp, Int32(note), Int32(slot),
                   region.rate(note: note, fileRate: library.slotRates[slot], outputRate: outputRate),
                   region.gain(velocity: vel, veltrackScale: veltrackScale) * trim,
                   damperSeconds(note: note, region: region))
        sustained[note] = nil
        held[note] = Strike(velocity: vel, time: clock())
    }

    func noteOff(_ note: Int) {
        guard let strike = held.removeValue(forKey: note) else { return }
        // The key mechanism makes its noise whether or not the pedal is down.
        playRelease(regions: keyNoiseRegions, note: note, strike: strike)
        if pedalDown {
            sustained[note] = strike
        } else {
            playRelease(regions: damperRegions, note: note, strike: strike)
        }
        pe_note_off(dsp, Int32(note))
    }

    func setPedal(_ down: Bool) {
        guard down != pedalDown else { return }
        pedalDown = down
        playPedalNoise(down ? pedalDownRegions : pedalUpRegions)
        pe_pedal(dsp, down ? 1 : 0)
        if !down {
            for (note, strike) in sustained {
                playRelease(regions: damperRegions, note: note, strike: strike)
            }
            sustained.removeAll()
        }
    }

    func allOff() {
        held.removeAll()
        sustained.removeAll()
        pedalDown = false
        pe_all_off(dsp)
    }

    // MARK: - Helpers

    /// While samples are still loading, fall back to the closest loaded layer.
    private func nearestLoadedLayer(note: Int, velocity: Int) -> Int? {
        attackRegions
            .filter { (library.regions[$0].loKey...library.regions[$0].hiKey).contains(note)
                && library.slotLoaded[library.regionSlot[$0]] }
            .min { abs(library.regions[$0].loVel - velocity) < abs(library.regions[$1].loVel - velocity) }
    }

    /// Time for the damper to silence the string (60 dB). Bass strings are
    /// heavier and take longer to stop. 0 means the string has no damper.
    private func damperSeconds(note: Int, region: SFZRegion) -> Float {
        if region.ampegRelease >= 4 { return 0 } // undamped top section
        let t = Double(note - Self.lowestNote) / Double(90 - Self.lowestNote)
        let base = region.ampegRelease > 0 ? region.ampegRelease : 1.0
        return Float(base * (1.0 - 0.45 * min(1, max(0, t))))
    }

    private func playRelease(regions: [Int], note: Int, strike: Strike) {
        let heldFor = max(0, clock() - strike.time)
        for ri in regions {
            let r = library.regions[ri]
            guard r.contains(note: note, velocity: strike.velocity) else { continue }
            let slot = library.regionSlot[ri]
            guard library.slotLoaded[slot] else { continue }
            let gain = r.gain(velocity: strike.velocity, extraDB: -r.rtDecay * heldFor, veltrackScale: veltrackScale) * trim
            guard gain > 0.0005 else { continue }
            pe_oneshot(dsp, Int32(slot),
                       r.rate(note: note, fileRate: library.slotRates[slot], outputRate: outputRate), gain)
        }
    }

    private func playPedalNoise(_ regions: [Int]) {
        let roll = Double.random(in: 0..<1)
        guard let ri = regions.first(where: { roll >= library.regions[$0].loRand && roll < library.regions[$0].hiRand })
                ?? regions.first else { return }
        let r = library.regions[ri]
        let slot = library.regionSlot[ri]
        guard library.slotLoaded[slot] else { return }
        pe_oneshot(dsp, Int32(slot), Float(library.slotRates[slot] / outputRate), r.gain(velocity: 127) * trim)
    }
}
