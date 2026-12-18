import AVFoundation
import CoreAudio
import PianoDSP

enum ReverbMode: Int, CaseIterable {
    case off, room, hall, concertHall

    var title: String {
        switch self {
        case .off: "Dry"
        case .room: "Room"
        case .hall: "Hall"
        case .concertHall: "Concert hall"
        }
    }

    fileprivate var setting: (AVAudioUnitReverbPreset, Float)? {
        switch self {
        case .off: nil
        case .room: (.mediumRoom, 14)
        case .hall: (.mediumHall, 18)
        case .concertHall: (.largeHall, 22)
        }
    }

    var next: ReverbMode { ReverbMode(rawValue: (rawValue + 1) % ReverbMode.allCases.count)! }
}

/// AVAudioEngine graph: DSP source → reverb → peak limiter → output.
final class AudioOutput {
    let engine = AVAudioEngine()
    let dsp: OpaquePointer
    private(set) var sampleRate: Double
    private let reverb = AVAudioUnitReverb()
    private let limiter: AVAudioUnitEffect
    private var source: AVAudioSourceNode!
    var onRateChange: ((Double) -> Void)?

    init() {
        sampleRate = engine.outputNode.outputFormat(forBus: 0).sampleRate
        if sampleRate <= 0 { sampleRate = 48000 }
        dsp = pe_create(sampleRate)!
        limiter = AVAudioUnitEffect(audioComponentDescription: AudioComponentDescription(
            componentType: kAudioUnitType_Effect,
            componentSubType: kAudioUnitSubType_PeakLimiter,
            componentManufacturer: kAudioUnitManufacturer_Apple,
            componentFlags: 0, componentFlagsMask: 0))

        let dsp = self.dsp
        source = AVAudioSourceNode { _, _, frameCount, bufferList -> OSStatus in
            let buffers = UnsafeMutableAudioBufferListPointer(bufferList)
            guard buffers.count >= 2,
                  let l = buffers[0].mData?.assumingMemoryBound(to: Float.self),
                  let r = buffers[1].mData?.assumingMemoryBound(to: Float.self)
            else { return noErr }
            pe_render(dsp, l, r, Int32(frameCount))
            return noErr
        }
        engine.attach(source)
        engine.attach(reverb)
        engine.attach(limiter)
        connect()
        setReverb(.room)

        NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in self?.restart() }
    }

    private func connect() {
        let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2)!
        engine.connect(source, to: reverb, format: format)
        engine.connect(reverb, to: limiter, format: format)
        engine.connect(limiter, to: engine.mainMixerNode, format: format)
    }

    func start() throws {
        setDeviceBufferSize(128)
        try engine.start()
    }

    /// Output device changed (headphones, AirPods, sample rate…): rebuild.
    private func restart() {
        engine.stop()
        let rate = engine.outputNode.outputFormat(forBus: 0).sampleRate
        if rate > 0 && rate != sampleRate {
            sampleRate = rate
            pe_set_output_rate(dsp, rate)
            onRateChange?(rate)
        }
        connect()
        try? start()
    }

    func setReverb(_ mode: ReverbMode) {
        if let (preset, mix) = mode.setting {
            reverb.loadFactoryPreset(preset)
            reverb.wetDryMix = mix
            reverb.bypass = false
        } else {
            reverb.bypass = true
        }
    }

    /// Smaller hardware buffers mean lower key-to-sound latency (128 ≈ 2.7 ms).
    private func setDeviceBufferSize(_ frames: UInt32) {
        guard let unit = engine.outputNode.audioUnit else { return }
        var device = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioUnitGetProperty(unit, kAudioOutputUnitProperty_CurrentDevice,
                                   kAudioUnitScope_Global, 0, &device, &size) == noErr else { return }
        var value = frames
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyBufferFrameSize,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value)
    }
}
