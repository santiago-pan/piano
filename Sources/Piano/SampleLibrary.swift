import AVFoundation
import Foundation
import PianoDSP

/// The Salamander Grand Piano: its SFZ mapping plus decoded sample data.
final class SampleLibrary {
    static let sfzName = "SalamanderGrandPianoV3Retuned.sfz"
    static let folderName = "SalamanderGrandPianoV3_48khz24bit"

    let root: URL
    let regions: [SFZRegion]
    /// Region index → sample slot in the DSP engine.
    let regionSlot: [Int]
    /// Slot → file path relative to `root`.
    let slotFiles: [String]
    private(set) var slotRates: [Double]
    private(set) var slotLoaded: [Bool]
    /// Keeps decoded audio alive; the DSP engine reads it directly.
    private var buffers: [AVAudioPCMBuffer?]

    init(root: URL) throws {
        self.root = root
        let text = try String(contentsOf: root.appendingPathComponent(Self.sfzName), encoding: .utf8)
        regions = SFZParser.parse(text)
        var slots: [String: Int] = [:]
        var files: [String] = []
        regionSlot = regions.map { r in
            if let s = slots[r.sample] { return s }
            slots[r.sample] = files.count
            files.append(r.sample)
            return files.count - 1
        }
        slotFiles = files
        slotRates = Array(repeating: 48000, count: files.count)
        slotLoaded = Array(repeating: false, count: files.count)
        buffers = Array(repeating: nil, count: files.count)
    }

    /// Finds the sample folder: next to the app, inside it, or in the project.
    static func locate() -> URL? {
        let fm = FileManager.default
        var candidates: [URL] = []
        if let env = ProcessInfo.processInfo.environment["PIANO_SAMPLES"] {
            candidates.append(URL(fileURLWithPath: env))
        }
        // Application Support needs no privacy permission (unlike ~/Documents).
        if let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            candidates.append(support.appendingPathComponent("Grand Piano/Samples/\(folderName)"))
        }
        if let res = Bundle.main.resourceURL {
            candidates.append(res.appendingPathComponent("Samples/\(folderName)"))
        }
        var dir = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath().deletingLastPathComponent()
        for _ in 0..<6 {
            candidates.append(dir.appendingPathComponent("Samples/\(folderName)"))
            dir = dir.deletingLastPathComponent()
        }
        return candidates.first { fm.fileExists(atPath: $0.appendingPathComponent(sfzName).path) }
    }

    /// Slots ordered so the most-played middle register loads first.
    private var loadOrder: [Int] {
        var priority = Array(repeating: 1000, count: slotFiles.count)
        for (i, r) in regions.enumerated() {
            let distance = abs(r.keyCenter - 64) + (r.trigger == .release ? 40 : 0) + (r.isPedal ? 0 : 0)
            priority[regionSlot[i]] = min(priority[regionSlot[i]], distance)
        }
        return priority.indices.sorted { priority[$0] < priority[$1] }
    }

    /// Decodes every file on all cores. `perFile` is called on worker threads.
    func decodeAll(perFile: @escaping (Int, AVAudioPCMBuffer, Double) -> Void) {
        let order = loadOrder
        DispatchQueue.concurrentPerform(iterations: order.count) { i in
            let slot = order[i]
            let url = root.appendingPathComponent(slotFiles[slot])
            guard let file = try? AVAudioFile(forReading: url, commonFormat: .pcmFormatFloat32, interleaved: false),
                  let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat,
                                                frameCapacity: AVAudioFrameCount(file.length)),
                  (try? file.read(into: buffer)) != nil
            else {
                NSLog("Piano: could not read \(url.path)")
                return
            }
            perFile(slot, buffer, file.processingFormat.sampleRate)
        }
    }

    /// Hands decoded audio to the DSP engine. Call on the control (main) thread.
    func register(slot: Int, buffer: AVAudioPCMBuffer, rate: Double, engine: OpaquePointer) {
        guard let channels = buffer.floatChannelData else { return }
        let left = channels[0]
        let right = buffer.format.channelCount > 1 ? channels[1] : channels[0]
        buffers[slot] = buffer
        slotRates[slot] = rate
        pe_set_sample(engine, Int32(slot), left, right, Int64(buffer.frameLength))
        slotLoaded[slot] = true
    }

    var loadedFraction: Double {
        Double(slotLoaded.filter { $0 }.count) / Double(max(1, slotLoaded.count))
    }
}
