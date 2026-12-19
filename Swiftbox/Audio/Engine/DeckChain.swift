import AVFoundation

/// One deck's processing chain: voice → key lock (time-pitch) → EQ.
/// Color FX and Beat FX run after it, in the output callback.
///
/// The chain carries four channels: 1-2 are the parts FX Part Select sends to
/// the effects (normally the whole track), 3-4 the parts that skip them. Both
/// pairs go through the same key lock and EQ, so they stay in step.
///
/// Each chain is an AVAudioEngine in real-time manual rendering mode, pulled by the
/// output callback. This lets Swiftbox route every deck to any output channel pair,
/// which is what the FLX10's hardware mixer expects (USB deck channels).
final class DeckChain: @unchecked Sendable {
    /// The deck's own engine, rendered offline (manual rendering) into `AudioOutput`.
    let engine = AVAudioEngine()
    /// Key lock: cancels the pitch change of the tempo fader.
    let timePitch = AVAudioUnitTimePitch()
    /// EQ LOW, MID and HI.
    let eq = AVAudioUnitEQ(numberOfBands: 3)
    /// Pulls the deck's audio from its `DeckVoice`.
    private let source: AVAudioSourceNode
    private let buffer: AVAudioPCMBuffer
    private let renderBlock: AVAudioEngineManualRenderingBlock
    /// The last render's output: the parts that go through the effects…
    private(set) var left: UnsafeMutablePointer<Float>
    private(set) var right: UnsafeMutablePointer<Float>
    /// …and the parts that skip them.
    private(set) var dryLeft: UnsafeMutablePointer<Float>
    private(set) var dryRight: UnsafeMutablePointer<Float>

    /// The deck's processing chain: key lock (time-pitch) and EQ on an
    /// `AVAudioEngine` in manual rendering mode, pulled by `AudioOutput`.
    init(voice: DeckVoice, sampleRate: Double, maximumFrames: AVAudioFrameCount) throws {
        guard let layout = AVAudioChannelLayout(layoutTag: kAudioChannelLayoutTag_DiscreteInOrder | 4) else {
            throw CocoaError(.featureUnsupported)
        }
        let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channelLayout: layout)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: maximumFrames),
            let channels = buffer.floatChannelData
        else {
            throw CocoaError(.featureUnsupported)
        }
        self.buffer = buffer
        left = channels[0]
        right = channels[1]
        dryLeft = channels[2]
        dryRight = channels[3]
        source = Self.makeSource(format: format, voice: voice)

        try engine.enableManualRenderingMode(.realtime, format: format, maximumFrameCount: maximumFrames)
        engine.attach(source)
        engine.attach(timePitch)
        engine.attach(eq)
        engine.connect(source, to: timePitch, format: format)
        engine.connect(timePitch, to: eq, format: format)
        engine.connect(eq, to: engine.mainMixerNode, format: format)
        engine.connect(engine.mainMixerNode, to: engine.outputNode, format: format)
        Self.setUpBands(of: eq)

        engine.prepare()
        try engine.start()
        renderBlock = engine.manualRenderingBlock
    }

    /// The node that plays the deck into the chain: `voice` renders straight into
    /// its four channels (FX bus left and right, dry left and right).
    private static func makeSource(format: AVAudioFormat, voice: DeckVoice) -> AVAudioSourceNode {
        AVAudioSourceNode(format: format) { _, _, frameCount, audioBufferList in
            let list = UnsafeMutableAudioBufferListPointer(audioBufferList)
            guard list.count >= 4,
                let left = list[0].mData?.assumingMemoryBound(to: Float.self),
                let right = list[1].mData?.assumingMemoryBound(to: Float.self),
                let dryLeft = list[2].mData?.assumingMemoryBound(to: Float.self),
                let dryRight = list[3].mData?.assumingMemoryBound(to: Float.self)
            else { return noErr }
            voice.render(
                frames: Int(frameCount),
                left: left,
                right: right,
                dryLeft: dryLeft,
                dryRight: dryRight,
            )
            return noErr
        }
    }

    /// The three EQ bands: a low shelf at 140 Hz, a mid bell at 1.1 kHz
    /// (2.2 octaves wide) and a high shelf at 5.2 kHz, all flat to start.
    private static func setUpBands(of eq: AVAudioUnitEQ) {
        let bands = eq.bands
        bands[0].filterType = .lowShelf
        bands[0].frequency = 140
        bands[0].gain = 0
        bands[0].bypass = false
        bands[1].filterType = .parametric
        bands[1].frequency = 1100
        bands[1].bandwidth = 2.2
        bands[1].gain = 0
        bands[1].bypass = false
        bands[2].filterType = .highShelf
        bands[2].frequency = 5200
        bands[2].gain = 0
        bands[2].bypass = false
    }

    /// Called on the audio thread. Leaves the deck's FX bus in `left` / `right`
    /// and the parts that skip the effects in `dryLeft` / `dryRight`.
    @inline(__always)
    func render(_ frames: UInt32) -> Bool {
        let bufferList = buffer.mutableAudioBufferList
        let list = UnsafeMutableAudioBufferListPointer(bufferList)
        for index in 0..<list.count {
            list[index].mDataByteSize = frames * UInt32(MemoryLayout<Float>.size)
        }
        var error: OSStatus = noErr
        let status = renderBlock(frames, bufferList, &error)
        guard status == .success, list.count >= 4,
            let renderedLeft = list[0].mData?.assumingMemoryBound(to: Float.self),
            let renderedRight = list[1].mData?.assumingMemoryBound(to: Float.self),
            let renderedDryLeft = list[2].mData?.assumingMemoryBound(to: Float.self),
            let renderedDryRight = list[3].mData?.assumingMemoryBound(to: Float.self)
        else { return false }
        left = renderedLeft
        right = renderedRight
        dryLeft = renderedDryLeft
        dryRight = renderedDryRight
        return true
    }

    // MARK: - Parameters (main thread)

    /// Shifts the pitch by `cents` to cancel the tempo's pitch change (key lock).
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

    /// Stops the chain's engine.
    func stop() {
        engine.stop()
    }
}
