import Accelerate
import AudioToolbox
import AVFoundation
import CoreAudio

enum RoutingMode: String, CaseIterable, Identifiable, Codable, Sendable {
    /// Every deck goes to its own output pair (1-2, 3-4, 5-6, 7-8) and the FLX10's
    /// hardware mixer does EQ, faders, crossfader and headphone cue.
    case controllerMixer = "Controller mixer"
    /// Swiftbox mixes internally: master on 1-2, headphones on 3-4.
    case softwareMixer = "Software mixer"
    var id: String { rawValue }
}

/// Values the audio thread reads every buffer. Written from the main thread.
final class MixState: @unchecked Sendable {
    var mode: RoutingMode = .softwareMixer
    var deckGain: [Float] = [1, 1, 1, 1]      // trim × fader × crossfader
    var deckCueGain: [Float] = [1, 1, 1, 1]   // pre-fader (trim only)
    var deckCue: [Bool] = [false, false, false, false]
    var masterGain: Float = 1
    var headphoneMix: Float = 0               // 0 = cue only … 1 = master only
    var masterChannel = 0
    var cueChannel = 2
    var deckChannels = [0, 2, 4, 6]
}

/// Drives the audio device directly (AUHAL) and pulls every deck chain each buffer.
final class AudioOutput: @unchecked Sendable {
    let voices: [DeckVoice]
    let mix = MixState()
    private(set) var chains: [DeckChain] = []
    private(set) var device: AudioDevice?
    private(set) var channelCount = 2
    private var unit: AudioUnit?
    private let maxFrames: UInt32 = 4096
    private let cueL: UnsafeMutablePointer<Float>
    private let cueR: UnsafeMutablePointer<Float>
    private let lock = UnfairLock()

    init(voices: [DeckVoice]) {
        self.voices = voices
        cueL = .allocate(capacity: Int(maxFrames))
        cueR = .allocate(capacity: Int(maxFrames))
    }

    deinit {
        stop()
        cueL.deallocate()
        cueR.deallocate()
    }

    func start(device: AudioDevice, bufferFrames: UInt32) throws {
        stop()

        let newChains = try voices.map { voice -> DeckChain in
            voice.outputSampleRate = device.sampleRate
            return try DeckChain(voice: voice, sampleRate: device.sampleRate, maxFrames: maxFrames)
        }

        var description = AudioComponentDescription(componentType: kAudioUnitType_Output,
                                                    componentSubType: kAudioUnitSubType_HALOutput,
                                                    componentManufacturer: kAudioUnitManufacturer_Apple,
                                                    componentFlags: 0, componentFlagsMask: 0)
        guard let component = AudioComponentFindNext(nil, &description) else { throw OSStatusError(-1) }
        var newUnit: AudioUnit?
        try check(AudioComponentInstanceNew(component, &newUnit))
        guard let au = newUnit else { throw OSStatusError(-1) }

        var deviceID = device.id
        try check(AudioUnitSetProperty(au, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0,
                                       &deviceID, UInt32(MemoryLayout<AudioDeviceID>.size)))
        AudioDevices.setBufferSize(device.id, frames: min(bufferFrames, maxFrames))

        var maxSlice = maxFrames
        AudioUnitSetProperty(au, kAudioUnitProperty_MaximumFramesPerSlice, kAudioUnitScope_Global, 0,
                             &maxSlice, UInt32(MemoryLayout<UInt32>.size))

        let channels = max(2, device.outputChannels)
        var format = AudioStreamBasicDescription(
            mSampleRate: device.sampleRate, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagsNativeFloatPacked | kAudioFormatFlagIsNonInterleaved,
            mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4,
            mChannelsPerFrame: UInt32(channels), mBitsPerChannel: 32, mReserved: 0)
        try check(AudioUnitSetProperty(au, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 0,
                                       &format, UInt32(MemoryLayout<AudioStreamBasicDescription>.size)))

        var callback = AURenderCallbackStruct(inputProc: swiftboxRenderCallback,
                                              inputProcRefCon: Unmanaged.passUnretained(self).toOpaque())
        try check(AudioUnitSetProperty(au, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, 0,
                                       &callback, UInt32(MemoryLayout<AURenderCallbackStruct>.size)))

        lock.withLock {
            chains = newChains
            channelCount = channels
        }
        self.device = device
        try check(AudioUnitInitialize(au))
        try check(AudioOutputUnitStart(au))
        unit = au
    }

    func stop() {
        if let au = unit {
            AudioOutputUnitStop(au)
            AudioUnitUninitialize(au)
            AudioComponentInstanceDispose(au)
        }
        unit = nil
        let old = lock.withLock { () -> [DeckChain] in
            let c = chains
            chains = []
            return c
        }
        old.forEach { $0.stop() }
        device = nil
    }

    // MARK: Render (audio thread)

    fileprivate func render(frames: UInt32, ioData: UnsafeMutablePointer<AudioBufferList>?) {
        guard let ioData else { return }
        let buffers = UnsafeMutableAudioBufferListPointer(ioData)
        let n = Int(frames)
        for buffer in buffers {
            if let data = buffer.mData { memset(data, 0, Int(buffer.mDataByteSize)) }
        }
        guard frames <= maxFrames else { return }

        @inline(__always) func channel(_ index: Int) -> UnsafeMutablePointer<Float>? {
            guard index >= 0, index < buffers.count else { return nil }
            return buffers[index].mData?.assumingMemoryBound(to: Float.self)
        }

        lock.lock()
        defer { lock.unlock() }

        let mode = mix.mode
        let length = vDSP_Length(n)
        cueL.update(repeating: 0, count: n)
        cueR.update(repeating: 0, count: n)
        var anyCue = false

        for (index, chain) in chains.enumerated() {
            guard chain.render(frames) else { continue }
            let L = chain.left, R = chain.right
            switch mode {
            case .controllerMixer:
                let pair = index < mix.deckChannels.count ? mix.deckChannels[index] : index * 2
                if let outL = channel(pair), let outR = channel(pair + 1) {
                    vDSP_vadd(L, 1, outL, 1, outL, 1, length)
                    vDSP_vadd(R, 1, outR, 1, outR, 1, length)
                } else if let outL = channel(0), let outR = channel(1) {
                    // Device has fewer channels than decks: fold into 1-2 so nothing is lost.
                    var g: Float = 1
                    vDSP_vsma(L, 1, &g, outL, 1, outL, 1, length)
                    vDSP_vsma(R, 1, &g, outR, 1, outR, 1, length)
                }
            case .softwareMixer:
                var gain = mix.deckGain[index]
                if let outL = channel(mix.masterChannel), let outR = channel(mix.masterChannel + 1), gain > 0 {
                    vDSP_vsma(L, 1, &gain, outL, 1, outL, 1, length)
                    vDSP_vsma(R, 1, &gain, outR, 1, outR, 1, length)
                }
                if mix.deckCue[index] {
                    anyCue = true
                    var cueGain = mix.deckCueGain[index]
                    vDSP_vsma(L, 1, &cueGain, cueL, 1, cueL, 1, length)
                    vDSP_vsma(R, 1, &cueGain, cueR, 1, cueR, 1, length)
                }
            }
        }

        guard mode == .softwareMixer,
              let masterL = channel(mix.masterChannel), let masterR = channel(mix.masterChannel + 1) else { return }

        var masterGain = mix.masterGain
        vDSP_vsmul(masterL, 1, &masterGain, masterL, 1, length)
        vDSP_vsmul(masterR, 1, &masterGain, masterR, 1, length)
        var low: Float = -1, high: Float = 1
        vDSP_vclip(masterL, 1, &low, &high, masterL, 1, length)
        vDSP_vclip(masterR, 1, &low, &high, masterR, 1, length)

        if let phonesL = channel(mix.cueChannel), let phonesR = channel(mix.cueChannel + 1),
           mix.cueChannel != mix.masterChannel {
            var masterAmount = anyCue ? mix.headphoneMix : 1
            var cueAmount = anyCue ? 1 - mix.headphoneMix : 0
            vDSP_vsmul(cueL, 1, &cueAmount, phonesL, 1, length)
            vDSP_vsmul(cueR, 1, &cueAmount, phonesR, 1, length)
            vDSP_vsma(masterL, 1, &masterAmount, phonesL, 1, phonesL, 1, length)
            vDSP_vsma(masterR, 1, &masterAmount, phonesR, 1, phonesR, 1, length)
            vDSP_vclip(phonesL, 1, &low, &high, phonesL, 1, length)
            vDSP_vclip(phonesR, 1, &low, &high, phonesR, 1, length)
        }
    }

    private func check(_ status: OSStatus) throws {
        if status != noErr { throw OSStatusError(status) }
    }
}

struct OSStatusError: LocalizedError {
    let status: OSStatus
    init(_ status: OSStatus) { self.status = status }
    var errorDescription: String? { "Audio device error (\(status))." }
}

private func swiftboxRenderCallback(_ inRefCon: UnsafeMutableRawPointer,
                                    _ ioActionFlags: UnsafeMutablePointer<AudioUnitRenderActionFlags>,
                                    _ inTimeStamp: UnsafePointer<AudioTimeStamp>,
                                    _ inBusNumber: UInt32,
                                    _ inNumberFrames: UInt32,
                                    _ ioData: UnsafeMutablePointer<AudioBufferList>?) -> OSStatus {
    let output = Unmanaged<AudioOutput>.fromOpaque(inRefCon).takeUnretainedValue()
    output.render(frames: inNumberFrames, ioData: ioData)
    return noErr
}
