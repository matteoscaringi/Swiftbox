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
    /// Each deck's chain (key lock, EQ), made for the open device.
    private(set) var chains: [DeckChain] = []
    /// Each deck's Color FX.
    private var colorFX: [ColorFXProcessor] = []
    /// Each deck's Beat FX, for when it targets that deck.
    private var deckBeatFX: [BeatFXProcessor] = []
    /// The master and headphone buses, made for the open device.
    private var buses: OutputBuses?
    /// The Color FX settings for this buffer, one per deck (allocated once).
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
    /// The device playing, if any.
    private(set) var device: AudioDevice?
    /// The output device's channel count (stereo until a device is open).
    private(set) var channelCount = 2
    /// The running output unit.
    private var unit: AudioUnit?
    /// The largest buffer the engine renders (the buffers are allocated for it).
    private let maximumFrames: UInt32 = 4096
    /// Guards the chains, processors and buses, which `start` and `stop` replace.
    private let lock = UnfairLock()
    /// Room to add a deck's FX and dry parts together for its meter.
    private let meterScratch: UnsafeMutablePointer<Float>
    /// Highest peaks since the last read: decks 1-4 (after EQ and FX, before the
    /// fader, as a mixer's channel meters) and the master (before the limiter).
    private var peaks: [Float] = [0, 0, 0, 0, 0]
    /// Guards `peaks`, which the main thread reads.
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
        meterScratch = .allocate(capacity: Int(maximumFrames))
        colorParameters.initialize(repeating: ColorFXParameters(), count: 4)
    }

    deinit {
        stop()
        meterScratch.deallocate()
        colorParameters.deinitialize(count: 4).deallocate()
    }

    // MARK: - Starting and stopping

    /// Opens `device` (AUHAL) and starts pulling the decks. Stops any engine running first.
    func start(device: AudioDevice, bufferFrames: UInt32) throws {
        stop()

        let newChains = try voices.map { voice -> DeckChain in
            voice.outputSampleRate = device.sampleRate
            return try DeckChain(voice: voice, sampleRate: device.sampleRate, maximumFrames: maximumFrames)
        }
        // FX processors and buses are built for the device's sample rate.
        let newColorFX = voices.map { _ in ColorFXProcessor(sampleRate: device.sampleRate) }
        let newDeckBeatFX = voices.map { _ in BeatFXProcessor(sampleRate: device.sampleRate) }
        let newBuses = OutputBuses(
            mix: mix,
            sampleRate: device.sampleRate,
            maximumFrames: Int(maximumFrames),
        )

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
            buses = newBuses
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
            buses = nil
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
        let outputs = UnsafeMutableAudioBufferListPointer(ioData)
        Self.silence(outputs)
        guard frames <= maximumFrames else { return }
        let frameCount = Int(frames)

        lock.lock()
        defer { lock.unlock() }
        guard let buses else { return }

        var beatFX = BeatFXParameters()
        fx.snapshot(colorFX: colorParameters, beatFX: &beatFX)
        buses.clear(frameCount: frameCount)
        var bufferPeaks = MeterPeaks()
        defer {
            peakLock.withLock {
                for meter in 0..<5 { peaks[meter] = max(peaks[meter], bufferPeaks[meter]) }
            }
        }

        let master = Self.stereoPair(at: mix.masterChannel, of: outputs)
        let anythingCued = mixDecks(
            frames: frames,
            into: buses,
            master: master,
            beatFX: beatFX,
            peaks: &bufferPeaks,
        )
        guard let master else { return }
        bufferPeaks[MeterPeaks.master] = buses.finishMaster(master, beatFX: beatFX, frameCount: frameCount)

        let phones =
            mix.cueChannel != mix.masterChannel ? Self.stereoPair(at: mix.cueChannel, of: outputs) : nil
        if let phones {
            buses.mixHeadphones(
                into: phones,
                master: master,
                anythingCued: anythingCued,
                frameCount: frameCount,
            )
        }
        #if DEBUG
            debugMaster = buses.debugMaster
            measureForDebug(outputs: outputs, master: master, phones: phones, frameCount: frameCount)
        #endif
    }

    /// Zeroes every output buffer, so a channel nothing is mixed into stays silent.
    private static func silence(_ outputs: UnsafeMutableAudioBufferListPointer) {
        for buffer in outputs {
            if let data = buffer.mData { memset(data, 0, Int(buffer.mDataByteSize)) }
        }
    }

    /// The device's output channels `first` and `first + 1` (0-based) as a
    /// stereo pair, if it has both.
    @inline(__always) private static func stereoPair(
        at first: Int,
        of outputs: UnsafeMutableAudioBufferListPointer,
    ) -> StereoBuffer? {
        guard first >= 0, first + 1 < outputs.count,
            let left = outputs[first].mData?.assumingMemoryBound(to: Float.self),
            let right = outputs[first + 1].mData?.assumingMemoryBound(to: Float.self)
        else { return nil }
        return StereoBuffer(left: left, right: right)
    }

    /// Renders every deck through its chain and FX, and adds it to `master`
    /// (when the device has one) and to the cue bus when it is cued. Fills in the
    /// decks' meter peaks and returns whether any deck is cued.
    private func mixDecks(
        frames: UInt32,
        into buses: OutputBuses,
        master: StereoBuffer?,
        beatFX: BeatFXParameters,
        peaks bufferPeaks: inout MeterPeaks,
    ) -> Bool {
        let frameCount = Int(frames)
        let length = vDSP_Length(frameCount)
        var anythingCued = false
        for (deck, chain) in chains.enumerated() {
            guard chain.render(frames) else { continue }
            if deck < colorFX.count, deck < 4 {
                bufferPeaks[deck] = processDeckFX(deck, chain: chain, beatFX: beatFX, frameCount: frameCount)
            }
            if let master {
                buses.addToMaster(chain, gain: mix.deckGain[deck], master: master, length: length)
            }
            if mix.deckCue[deck] {
                anythingCued = true
                buses.addToCue(chain, gain: mix.deckCueGain[deck], length: length)
            }
        }
        return anythingCued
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

    #if DEBUG
        /// Measures the outputs for the debug tests, and silences them all when a
        /// test asks for silence.
        private func measureForDebug(
            outputs: UnsafeMutableAudioBufferListPointer,
            master: StereoBuffer,
            phones: StereoBuffer?,
            frameCount: Int,
        ) {
            let length = vDSP_Length(frameCount)
            vDSP_rmsqv(master.left, 1, &debugMasterOut, length)
            var outputPeak: Float = 0
            vDSP_maxmgv(master.left, 1, &outputPeak, length)
            debugMasterOutPeak = max(debugMasterOutPeak, outputPeak)
            if let phones { vDSP_rmsqv(phones.left, 1, &debugPhonesOut, length) }
            if debugSilence { Self.silence(outputs) }
        }
    #endif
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
