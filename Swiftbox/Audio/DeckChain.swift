import AVFoundation

/// One deck's processing chain: voice → key lock (time-pitch) → EQ.
/// Color FX and Beat FX run after it, in the output callback.
///
/// Each chain is an AVAudioEngine in real-time manual rendering mode, pulled by the
/// output callback. This lets Swiftbox route every deck to any output channel pair,
/// which is what the FLX10's hardware mixer expects (USB deck channels).
final class DeckChain: @unchecked Sendable {
    let engine = AVAudioEngine()
    let timePitch = AVAudioUnitTimePitch()
    let eq = AVAudioUnitEQ(numberOfBands: 3)
    private let source: AVAudioSourceNode
    private let buffer: AVAudioPCMBuffer
    private let renderBlock: AVAudioEngineManualRenderingBlock
    private(set) var left: UnsafeMutablePointer<Float>
    private(set) var right: UnsafeMutablePointer<Float>

    init(voice: DeckVoice, sampleRate: Double, maxFrames: AVAudioFrameCount) throws {
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: maxFrames) else {
            throw CocoaError(.featureUnsupported)
        }
        self.buffer = buffer
        left = buffer.floatChannelData![0]
        right = buffer.floatChannelData![1]

        source = AVAudioSourceNode(format: format) { _, _, frameCount, audioBufferList in
            let list = UnsafeMutableAudioBufferListPointer(audioBufferList)
            guard list.count >= 2,
                  let l = list[0].mData?.assumingMemoryBound(to: Float.self),
                  let r = list[1].mData?.assumingMemoryBound(to: Float.self) else { return noErr }
            voice.render(frames: Int(frameCount), left: l, right: r)
            return noErr
        }

        try engine.enableManualRenderingMode(.realtime, format: format, maximumFrameCount: maxFrames)
        engine.attach(source)
        engine.attach(timePitch)
        engine.attach(eq)
        engine.connect(source, to: timePitch, format: format)
        engine.connect(timePitch, to: eq, format: format)
        engine.connect(eq, to: engine.mainMixerNode, format: format)

        let bands = eq.bands
        bands[0].filterType = .lowShelf;  bands[0].frequency = 140;  bands[0].gain = 0; bands[0].bypass = false
        bands[1].filterType = .parametric; bands[1].frequency = 1100; bands[1].bandwidth = 2.2; bands[1].gain = 0; bands[1].bypass = false
        bands[2].filterType = .highShelf; bands[2].frequency = 5200; bands[2].gain = 0; bands[2].bypass = false

        engine.prepare()
        try engine.start()
        renderBlock = engine.manualRenderingBlock
    }

    /// Called on the audio thread. Leaves the deck's audio in `left` / `right`.
    @inline(__always)
    func render(_ frames: UInt32) -> Bool {
        let abl = buffer.mutableAudioBufferList
        let list = UnsafeMutableAudioBufferListPointer(abl)
        for i in 0..<list.count { list[i].mDataByteSize = frames * 4 }
        var error: OSStatus = noErr
        let status = renderBlock(frames, abl, &error)
        guard status == .success,
              let l = list[0].mData?.assumingMemoryBound(to: Float.self),
              let r = list[1].mData?.assumingMemoryBound(to: Float.self) else { return false }
        left = l
        right = r
        return true
    }

    // MARK: Parameters (main thread)

    func setKeyLockCents(_ cents: Float) {
        timePitch.pitch = cents
    }

    /// EQ gains in dB.
    func setEQ(low: Float, mid: Float, high: Float) {
        let bands = eq.bands
        bands[0].gain = low
        bands[1].gain = mid
        bands[2].gain = high
    }

    func stop() {
        engine.stop()
    }
}
