import Foundation

/// One playable region of an SFZ instrument (the subset of SFZ that the
/// Salamander Grand Piano uses).
struct SFZRegion {
    enum Trigger { case attack, release }

    var sample: String = ""
    var loKey = 0
    var hiKey = 127
    var loVel = 1
    var hiVel = 127
    var keyCenter = 60
    var tuneCents = 0.0
    var volumeDB = 0.0
    var ampVeltrack = 100.0
    var ampegRelease = 0.0
    var trigger: Trigger = .attack
    /// dB of attenuation per second the key was held (release triggers).
    var rtDecay = 0.0
    var pitchKeytrack = 100.0
    /// Sustain-pedal (CC64) trigger range; nil for key-triggered regions.
    var ccLo: Int?
    var ccHi: Int?
    var loRand = 0.0
    var hiRand = 1.0

    var isPedal: Bool { ccLo != nil }

    func contains(note: Int, velocity: Int) -> Bool {
        (loKey...hiKey).contains(note) && (loVel...hiVel).contains(velocity)
    }

    /// Linear gain for a velocity, following the SFZ amp_veltrack definition.
    /// `veltrackScale` < 1 narrows the dynamic range on top of what the
    /// velocity layers already provide.
    func gain(velocity: Int, extraDB: Double = 0, veltrackScale: Double = 1) -> Float {
        let v = Double(max(1, min(127, velocity))) / 127.0
        let velDB = 20.0 * log10(v * v) * ampVeltrack * veltrackScale / 100.0
        return Float(pow(10.0, (volumeDB + extraDB + velDB) / 20.0))
    }

    /// Playback-rate ratio to sound `note`, converting from the file's sample rate.
    func rate(note: Int, fileRate: Double, outputRate: Double) -> Float {
        let semis = Double(note - keyCenter) * pitchKeytrack / 100.0 + tuneCents / 100.0
        return Float(pow(2.0, semis / 12.0) * fileRate / outputRate)
    }
}

enum SFZParser {
    static func parse(_ text: String) -> [SFZRegion] {
        var regions: [SFZRegion] = []
        var group: [String: String] = [:]
        var current: [String: String]?
        var inGroupHeader = false

        func flush() {
            guard let r = current else { return }
            regions.append(makeRegion(group.merging(r) { $1 }))
            current = nil
        }

        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.components(separatedBy: "//")[0]
            for token in line.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\r" }) {
                let t = String(token)
                if t == "<group>" || t == "<global>" || t == "<control>" {
                    flush()
                    group = [:]
                    inGroupHeader = true
                } else if t == "<region>" {
                    flush()
                    current = [:]
                    inGroupHeader = false
                } else if let eq = t.firstIndex(of: "=") {
                    let key = String(t[..<eq])
                    let value = String(t[t.index(after: eq)...])
                    if current != nil { current![key] = value }
                    else if inGroupHeader { group[key] = value }
                }
            }
        }
        flush()
        return regions
    }

    private static func makeRegion(_ op: [String: String]) -> SFZRegion {
        var r = SFZRegion()
        func int(_ k: String) -> Int? { op[k].flatMap { Int($0) } }
        func dbl(_ k: String) -> Double? { op[k].flatMap { Double($0) } }
        r.sample = (op["sample"] ?? "").replacingOccurrences(of: "\\", with: "/")
        if let k = int("key") { r.loKey = k; r.hiKey = k; r.keyCenter = k }
        if let v = int("lokey") { r.loKey = v }
        if let v = int("hikey") { r.hiKey = v }
        if let v = int("lovel") { r.loVel = v }
        if let v = int("hivel") { r.hiVel = v }
        if let v = int("pitch_keycenter") { r.keyCenter = v }
        if let v = dbl("tune") { r.tuneCents = v }
        if let v = dbl("volume") { r.volumeDB = v }
        if let v = dbl("amp_veltrack") { r.ampVeltrack = v }
        if let v = dbl("ampeg_release") { r.ampegRelease = v }
        if let v = dbl("rt_decay") { r.rtDecay = v }
        if let v = dbl("pitch_keytrack") { r.pitchKeytrack = v }
        if let v = dbl("lorand") { r.loRand = v }
        if let v = dbl("hirand") { r.hiRand = v }
        if op["trigger"] == "release" { r.trigger = .release }
        if let lo = int("on_locc64"), let hi = int("on_hicc64") { r.ccLo = lo; r.ccHi = hi }
        return r
    }
}
