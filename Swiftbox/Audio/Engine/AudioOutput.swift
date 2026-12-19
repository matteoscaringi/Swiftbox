import Accelerate
import AudioToolbox
import CoreAudio
import Foundation

/// Drives the audio device directly (AUHAL) and pulls every deck chain each buffer.
final class AudioOutput: @unchecked Sendable {
    /// The decks' playback, pulled through their chains every buffer.
    let voices: [DeckVoice]
    /// The mixer's values, written by the main thread.
    let mix = MixState()
    /// The effects' values, written by the main thread.
    let fx = FXState()
    private(set) var chains: [DeckChain] = []
    private var colorFX: [ColorFXProcessor] = []
    private var deckBeatFX: [BeatFXProcessor] = []
    private var masterBeatFX: BeatFXProcessor?
    private let colorParameters = UnsafeMutablePointer<ColorFXParameters>.allocate(capacity: 4)
    #if DEBUG
        // Test meters (RMS of the last buffer): deck 1 before and after its FX,
        // its dry part, and the master bus.
        var debugDeckPre: Float = 0
        var debugDeckPost: Float = 0
        var debugDeckDry: Float = 0
        var debugMaster: Float = 0
        // What leaves for the device (RMS and peak): master and headphones.
        var debugMasterOut: Float = 0
        var debugMasterOutPeak: Float = 0
        var debugPhonesOut: Float = 0
        /// Tests: measure, then send silence to the device.
        var debugSilence = false
    #endif
    private(set) var device: AudioDevice?
    /// The output device's channel count (stereo until a device is open).
    private(set) var channelCount = 2
    private var unit: AudioUnit?
    /// The largest buffer the engine renders (the buffers are allocated for it).
    private let maximumFrames: UInt32 = 4096
    /// The headphones' cue bus: every cued deck, before its fader.
    private let cueLeft: UnsafeMutablePointer<Float>
    private let cueRight: UnsafeMutablePointer<Float>
    /// Parts that FX Part Select keeps out of the effects, summed for the master.
    private let dryMasterLeft: UnsafeMutablePointer<Float>
    private let dryMasterRight: UnsafeMutablePointer<Float>
    private let lock = UnfairLock()
    private var masterLimiter = PeakLimiter(sampleRate: 48_000)
    private var phonesLimiter = PeakLimiter(sampleRate: 48_000)
    private let meterScratch: UnsafeMutablePointer<Float>
    /// Highest peaks since the last read: decks 1-4 (after EQ and FX, before the
    /// fader, as a mixer's channel meters) and the master (before the limiter).
    private var peaks: [Float] = [0, 0, 0, 0, 0]
    private let peakLock = UnfairLock()

    /// The peaks since the last call (linear, 1 = 0 dBFS), then starts again.
    func takePeaks() -> [Float] {
        peakLock.withLock {
            let latest = peaks
            peaks = [0, 0, 0, 0, 0]
            return latest
        }
    }

    /// An engine for these decks. Buffers are allocated here, never on the audio thread.
    init(voices: [DeckVoice]) {
        self.voices = voices
        cueLeft = .allocate(capacity: Int(maximumFrames))
        cueRight = .allocate(capacity: Int(maximumFrames))
        dryMasterLeft = .allocate(capacity: Int(maximumFrames))
        dryMasterRight = .allocate(capacity: Int(maximumFrames))
        meterScratch = .allocate(capacity: Int(maximumFrames))
        colorParameters.initialize(repeating: ColorFXParameters(), count: 4)
    }

    deinit {
        stop()
        cueLeft.deallocate()
        cueRight.deallocate()
        dryMasterLeft.deallocate()
        dryMasterRight.deallocate()
        meterScratch.deallocate()
        colorParameters.deinitialize(count: 4).deallocate()
    }

    /// Opens `device` (AUHAL) and starts pulling the decks. Stops any engine running first.
    func start(device: AudioDevice, bufferFrames: UInt32) throws {
        stop()

        let newChains = try voices.map { voice -> DeckChain in
            voice.outputSampleRate = device.sampleRate
            return try DeckChain(voice: voice, sampleRate: device.sampleRate, maximumFrames: maximumFrames)
        }
        // FX processors are built for the device's sample rate.
        let newColorFX = voices.map { _ in ColorFXProcessor(sampleRate: device.sampleRate) }
        let newDeckBeatFX = voices.map { _ in BeatFXProcessor(sampleRate: device.sampleRate) }
        let newMasterBeatFX = BeatFXProcessor(sampleRate: device.sampleRate)

        let (audioUnit, channels) = try OutputUnit.make(
            for: device,
            bufferFrames: bufferFrames,
            maximumFrames: maximumFrames,
            renderCallback: swiftboxRenderCallback,
            context: Unmanaged.passUnretained(self).toOpaque(),
        )

        lock.withLock {
            chains = newChains
            colorFX = newColorFX
            deckBeatFX = newDeckBeatFX
            masterBeatFX = newMasterBeatFX
            masterLimiter = PeakLimiter(sampleRate: device.sampleRate)
            phonesLimiter = PeakLimiter(sampleRate: device.sampleRate)
            channelCount = channels
        }
        self.device = device
        try SystemStatusError.check(AudioUnitInitialize(audioUnit), "Preparing the audio device")
        try SystemStatusError.check(AudioOutputUnitStart(audioUnit), "Starting the audio device")
        unit = audioUnit
    }

    /// Stops the output and releases the device.
    func stop() {
        if let unit {
            // Tearing down: if any of these fail, there is nothing more to do.
            AudioOutputUnitStop(unit)
            AudioUnitUninitialize(unit)
            AudioComponentInstanceDispose(unit)
        }
        unit = nil
        let oldChains = lock.withLock { () -> [DeckChain] in
            let running = chains
            chains = []
            colorFX = []
            deckBeatFX = []
            masterBeatFX = nil
            return running
        }
        for chain in oldChains { chain.stop() }
        device = nil
    }

    // MARK: - Render (audio thread)

    /// Fills the device's output buffers: every deck through its chain and FX,
    /// mixed to the master and the headphones.
    fileprivate func render(frames: UInt32, ioData: UnsafeMutablePointer<AudioBufferList>?) {
        guard let ioData else { return }
        let buffers = UnsafeMutableAudioBufferListPointer(ioData)
        Self.silence(buffers)
        guard frames <= maximumFrames else { return }
        let frameCount = Int(frames)

        lock.lock()
        defer { lock.unlock() }

        var beatFX = BeatFXParameters()
        fx.snapshot(colorFX: colorParameters, beatFX: &beatFX)
        cueLeft.update(repeating: 0, count: frameCount)
        cueRight.update(repeating: 0, count: frameCount)
        dryMasterLeft.update(repeating: 0, count: frameCount)
        dryMasterRight.update(repeating: 0, count: frameCount)
        var bufferPeaks = BufferPeaks()
        defer {
            peakLock.withLock {
                for meter in 0..<5 { peaks[meter] = max(peaks[meter], bufferPeaks[meter]) }
            }
        }

        let masterLeft = Self.channel(mix.masterChannel, of: buffers)
        let masterRight = Self.channel(mix.masterChannel + 1, of: buffers)
        let anythingCued = mixDecks(
            frames: frames,
            masterLeft: masterLeft,
            masterRight: masterRight,
            beatFX: beatFX,
            peaks: &bufferPeaks,
        )
        guard let masterLeft, let masterRight else { return }
        bufferPeaks[4] = finishMaster(
            left: masterLeft,
            right: masterRight,
            beatFX: beatFX,
            frameCount: frameCount,
        )

        let phonesLeft = Self.channel(mix.cueChannel, of: buffers)
        let phonesRight = Self.channel(mix.cueChannel + 1, of: buffers)
        if let phonesLeft, let phonesRight, mix.cueChannel != mix.masterChannel {
            mixHeadphones(
                left: phonesLeft,
                right: phonesRight,
                masterLeft: masterLeft,
                masterRight: masterRight,
                anythingCued: anythingCued,
                frameCount: frameCount,
            )
        }
        #if DEBUG
            measureForDebug(
                buffers: buffers,
                masterLeft: masterLeft,
                phonesLeft: mix.cueChannel != mix.masterChannel ? phonesLeft : nil,
                frameCount: frameCount,
            )
        #endif
    }

    /// Zeroes every output buffer, so a channel nothing is mixed into stays silent.
    private static func silence(_ buffers: UnsafeMutableAudioBufferListPointer) {
        for buffer in buffers {
            if let data = buffer.mData { memset(data, 0, Int(buffer.mDataByteSize)) }
        }
    }

    /// The device's output buffer for channel `index` (0-based), if it has one.
    @inline(__always) private static func channel(
        _ index: Int,
        of buffers: UnsafeMutableAudioBufferListPointer,
    ) -> UnsafeMutablePointer<Float>? {
        guard index >= 0, index < buffers.count else { return nil }
        return buffers[index].mData?.assumingMemoryBound(to: Float.self)
    }

    /// Renders every deck through its chain and FX, and adds it to the master
    /// (when the device has one) and to the cue bus when it is cued. Fills in the
    /// decks' meter peaks and returns whether any deck is cued.
    private func mixDecks(
        frames: UInt32,
        masterLeft: UnsafeMutablePointer<Float>?,
        masterRight: UnsafeMutablePointer<Float>?,
        beatFX: BeatFXParameters,
        peaks bufferPeaks: inout BufferPeaks,
    ) -> Bool {
        let frameCount = Int(frames)
        let length = vDSP_Length(frameCount)
        var anythingCued = false
        for (deck, chain) in chains.enumerated() {
            guard chain.render(frames) else { continue }
            if deck < colorFX.count, deck < 4 {
                bufferPeaks[deck] = processDeckFX(deck, chain: chain, beatFX: beatFX, frameCount: frameCount)
            }
            if let masterLeft, let masterRight {
                addToMaster(
                    chain,
                    gain: mix.deckGain[deck],
                    left: masterLeft,
                    right: masterRight,
                    length: length,
                )
            }
            if mix.deckCue[deck] {
                anythingCued = true
                addToCue(chain, gain: mix.deckCueGain[deck], length: length)
            }
        }
        return anythingCued
    }

    #if DEBUG
        /// Measures the outputs for the debug tests, and silences them all when a
        /// test asks for silence.
        private func measureForDebug(
            buffers: UnsafeMutableAudioBufferListPointer,
            masterLeft: UnsafeMutablePointer<Float>,
            phonesLeft: UnsafeMutablePointer<Float>?,
            frameCount: Int,
        ) {
            let length = vDSP_Length(frameCount)
            vDSP_rmsqv(masterLeft, 1, &debugMasterOut, length)
            var outputPeak: Float = 0
            vDSP_maxmgv(masterLeft, 1, &outputPeak, length)
            debugMasterOutPeak = max(debugMasterOutPeak, outputPeak)
            if let phonesLeft { vDSP_rmsqv(phonesLeft, 1, &debugPhonesOut, length) }
            if debugSilence { Self.silence(buffers) }
        }
    #endif

    /// The five meters' peaks for one buffer (decks 1–4, then the master),
    /// kept in a tuple so the audio thread doesn't allocate.
    private struct BufferPeaks {
        private var values: (Float, Float, Float, Float, Float) = (0, 0, 0, 0, 0)

        subscript(meter: Int) -> Float {
            get {
                switch meter {
                case 0: return values.0
                case 1: return values.1
                case 2: return values.2
                case 3: return values.3
                default: return values.4
                }
            }
            set {
                switch meter {
                case 0: values.0 = newValue
                case 1: values.1 = newValue
                case 2: values.2 = newValue
                case 3: values.3 = newValue
                default: values.4 = newValue
                }
            }
        }
    }

    /// Runs one deck's channel FX (its Color FX, then the Beat FX when it
    /// targets this deck) and returns its channel meter's peak.
    private func processDeckFX(
        _ deck: Int,
        chain: DeckChain,
        beatFX: BeatFXParameters,
        frameCount: Int,
    ) -> Float {
        let length = vDSP_Length(frameCount)
        #if DEBUG
            if deck == 0 {
                vDSP_rmsqv(chain.left, 1, &debugDeckPre, length)
                vDSP_rmsqv(chain.dryLeft, 1, &debugDeckDry, length)
            }
        #endif
        colorFX[deck].process(
            left: chain.left,
            right: chain.right,
            frames: frameCount,
            parameters: colorParameters[deck],
        )
        let beatFXOnThisDeck = beatFX.on && beatFX.target.rawValue == deck
        deckBeatFX[deck].process(
            left: chain.left,
            right: chain.right,
            frames: frameCount,
            parameters: beatFX,
            on: beatFXOnThisDeck,
        )
        #if DEBUG
            if deck == 0 { vDSP_rmsqv(chain.left, 1, &debugDeckPost, length) }
        #endif
        // Channel meter: the whole deck (FX and dry parts) after EQ and FX,
        // with TRIM, before the fader.
        var leftPeak: Float = 0
        var rightPeak: Float = 0
        vDSP_vadd(chain.left, 1, chain.dryLeft, 1, meterScratch, 1, length)
        vDSP_maxmgv(meterScratch, 1, &leftPeak, length)
        vDSP_vadd(chain.right, 1, chain.dryRight, 1, meterScratch, 1, length)
        vDSP_maxmgv(meterScratch, 1, &rightPeak, length)
        return max(leftPeak, rightPeak) * mix.deckCueGain[deck]
    }

    /// Adds one deck to the master at `gain` (trim × fader × crossfader).
    private func addToMaster(
        _ chain: DeckChain,
        gain: Float,
        left masterLeft: UnsafeMutablePointer<Float>,
        right masterRight: UnsafeMutablePointer<Float>,
        length: vDSP_Length,
    ) {
        guard gain > 0 else { return }
        var gain = gain
        vDSP_vsma(chain.left, 1, &gain, masterLeft, 1, masterLeft, 1, length)
        vDSP_vsma(chain.right, 1, &gain, masterRight, 1, masterRight, 1, length)
        // The parts FX Part Select keeps out of the effects are kept apart, so
        // the master Beat FX doesn't touch them either.
        vDSP_vsma(chain.dryLeft, 1, &gain, dryMasterLeft, 1, dryMasterLeft, 1, length)
        vDSP_vsma(chain.dryRight, 1, &gain, dryMasterRight, 1, dryMasterRight, 1, length)
    }

    /// Adds one cued deck to the headphones' cue bus, before its fader.
    private func addToCue(_ chain: DeckChain, gain: Float, length: vDSP_Length) {
        var gain = gain
        vDSP_vsma(chain.left, 1, &gain, cueLeft, 1, cueLeft, 1, length)
        vDSP_vsma(chain.right, 1, &gain, cueRight, 1, cueRight, 1, length)
        vDSP_vsma(chain.dryLeft, 1, &gain, cueLeft, 1, cueLeft, 1, length)
        vDSP_vsma(chain.dryRight, 1, &gain, cueRight, 1, cueRight, 1, length)
    }

    /// The master's Beat FX, dry parts, volume and limiter. Returns the master
    /// meter's peak (before the limiter).
    private func finishMaster(
        left masterLeft: UnsafeMutablePointer<Float>,
        right masterRight: UnsafeMutablePointer<Float>,
        beatFX: BeatFXParameters,
        frameCount: Int,
    ) -> Float {
        let length = vDSP_Length(frameCount)
        // Beat FX on the master bus (post-fader, so tails ring out after a fader closes).
        masterBeatFX?.process(
            left: masterLeft,
            right: masterRight,
            frames: frameCount,
            parameters: beatFX,
            on: beatFX.on && beatFX.target == .master,
        )
        vDSP_vadd(dryMasterLeft, 1, masterLeft, 1, masterLeft, 1, length)
        vDSP_vadd(dryMasterRight, 1, masterRight, 1, masterRight, 1, length)
        #if DEBUG
            vDSP_rmsqv(masterLeft, 1, &debugMaster, length)
        #endif

        // With the FLX10 the master leaves at full level: its MASTER LEVEL knob sets the volume.
        var masterGain = mix.hardwareMonitor ? 1 : mix.masterGain
        vDSP_vsmul(masterLeft, 1, &masterGain, masterLeft, 1, length)
        vDSP_vsmul(masterRight, 1, &masterGain, masterRight, 1, length)
        var leftPeak: Float = 0
        var rightPeak: Float = 0
        vDSP_maxmgv(masterLeft, 1, &leftPeak, length)
        vDSP_maxmgv(masterRight, 1, &rightPeak, length)
        // Peaks above full scale are turned down instead of clipped.
        masterLimiter.process(left: masterLeft, right: masterRight, frames: frameCount)
        return max(leftPeak, rightPeak)
    }

    /// Fills the headphones: what's cued, and with MASTER CUE (or no FLX10)
    /// the master too.
    private func mixHeadphones(
        left phonesLeft: UnsafeMutablePointer<Float>,
        right phonesRight: UnsafeMutablePointer<Float>,
        masterLeft: UnsafeMutablePointer<Float>,
        masterRight: UnsafeMutablePointer<Float>,
        anythingCued: Bool,
        frameCount: Int,
    ) {
        let length = vDSP_Length(frameCount)
        var anythingCued = anythingCued
        if mix.masterCue {
            anythingCued = true
            vDSP_vadd(masterLeft, 1, cueLeft, 1, cueLeft, 1, length)
            vDSP_vadd(masterRight, 1, cueRight, 1, cueRight, 1, length)
        }
        if mix.hardwareMonitor {
            // The FLX10 blends the master in itself (HEADPHONES MIX): send only what's cued.
            memcpy(phonesLeft, cueLeft, frameCount * MemoryLayout<Float>.size)
            memcpy(phonesRight, cueRight, frameCount * MemoryLayout<Float>.size)
        } else {
            var masterAmount = anythingCued ? mix.headphoneMix : 1
            var cueAmount = anythingCued ? 1 - mix.headphoneMix : 0
            vDSP_vsmul(cueLeft, 1, &cueAmount, phonesLeft, 1, length)
            vDSP_vsmul(cueRight, 1, &cueAmount, phonesRight, 1, length)
            vDSP_vsma(masterLeft, 1, &masterAmount, phonesLeft, 1, phonesLeft, 1, length)
            vDSP_vsma(masterRight, 1, &masterAmount, phonesRight, 1, phonesRight, 1, length)
        }
        phonesLimiter.process(left: phonesLeft, right: phonesRight, frames: frameCount)
    }
}

/// Core Audio's render callback: a C function, so it hands the call on to the
/// `AudioOutput` passed in `inRefCon`. Runs on the real-time audio thread.
private func swiftboxRenderCallback(
    _ inRefCon: UnsafeMutableRawPointer,
    _ ioActionFlags: UnsafeMutablePointer<AudioUnitRenderActionFlags>,
    _ inTimeStamp: UnsafePointer<AudioTimeStamp>,
    _ inBusNumber: UInt32,
    _ inNumberFrames: UInt32,
    _ ioData: UnsafeMutablePointer<AudioBufferList>?,
) -> OSStatus {
    let output = Unmanaged<AudioOutput>.fromOpaque(inRefCon).takeUnretainedValue()
    output.render(frames: inNumberFrames, ioData: ioData)
    return noErr
}
