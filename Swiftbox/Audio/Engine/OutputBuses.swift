import Accelerate
import Foundation

/// The master's and headphones' buses (audio thread): the decks' parts FX Part
/// Select keeps dry, the cue bus, the master Beat FX, the master volume and
/// the limiters. Made for one device's sample rate.
final class OutputBuses {
    /// The mixer's values, written by the main thread.
    private let mix: MixState
    /// Parts that FX Part Select keeps out of the effects, summed for the master.
    private let dryMaster: StereoBuffer
    /// The headphones' cue bus: every cued deck, before its fader.
    private let cue: StereoBuffer
    /// Beat FX on the master bus.
    private let masterBeatFX: BeatFXProcessor
    /// Turns the master's peaks above full scale down instead of clipping them.
    private var masterLimiter: PeakLimiter
    /// The same for the headphones.
    private var phonesLimiter: PeakLimiter
    #if DEBUG
        /// Tests: the master's RMS before its volume and limiter.
        private(set) var debugMaster: Float = 0
    #endif

    /// Buses for buffers of up to `maximumFrames`, allocated here (never on the
    /// audio thread).
    init(mix: MixState, sampleRate: Double, maximumFrames: Int) {
        self.mix = mix
        dryMaster = .allocate(frames: maximumFrames)
        cue = .allocate(frames: maximumFrames)
        masterBeatFX = BeatFXProcessor(sampleRate: sampleRate)
        masterLimiter = PeakLimiter(sampleRate: sampleRate)
        phonesLimiter = PeakLimiter(sampleRate: sampleRate)
    }

    deinit {
        dryMaster.deallocate()
        cue.deallocate()
    }

    // MARK: - Mixing the decks

    /// Empties the buses for a new buffer.
    func clear(frameCount: Int) {
        cue.clear(count: frameCount)
        dryMaster.clear(count: frameCount)
    }

    /// Adds one deck to `master` at `gain` (trim × fader × crossfader).
    func addToMaster(_ chain: DeckChain, gain: Float, master: StereoBuffer, length: vDSP_Length) {
        guard gain > 0 else { return }
        var gain = gain
        vDSP_vsma(chain.left, 1, &gain, master.left, 1, master.left, 1, length)
        vDSP_vsma(chain.right, 1, &gain, master.right, 1, master.right, 1, length)
        // The parts FX Part Select keeps out of the effects are kept apart, so
        // the master Beat FX doesn't touch them either.
        vDSP_vsma(chain.dryLeft, 1, &gain, dryMaster.left, 1, dryMaster.left, 1, length)
        vDSP_vsma(chain.dryRight, 1, &gain, dryMaster.right, 1, dryMaster.right, 1, length)
    }

    /// Adds one cued deck to the headphones' cue bus, before its fader.
    func addToCue(_ chain: DeckChain, gain: Float, length: vDSP_Length) {
        var gain = gain
        vDSP_vsma(chain.left, 1, &gain, cue.left, 1, cue.left, 1, length)
        vDSP_vsma(chain.right, 1, &gain, cue.right, 1, cue.right, 1, length)
        vDSP_vsma(chain.dryLeft, 1, &gain, cue.left, 1, cue.left, 1, length)
        vDSP_vsma(chain.dryRight, 1, &gain, cue.right, 1, cue.right, 1, length)
    }

    // MARK: - Finishing the outputs

    /// The master's Beat FX, dry parts, volume and limiter. Returns the master
    /// meter's peak (before the limiter).
    func finishMaster(_ master: StereoBuffer, beatFX: BeatFXParameters, frameCount: Int) -> Float {
        let length = vDSP_Length(frameCount)
        // Beat FX on the master bus (post-fader, so tails ring out after a fader closes).
        masterBeatFX.process(
            left: master.left,
            right: master.right,
            frames: frameCount,
            parameters: beatFX,
            on: beatFX.on && beatFX.target == .master,
        )
        vDSP_vadd(dryMaster.left, 1, master.left, 1, master.left, 1, length)
        vDSP_vadd(dryMaster.right, 1, master.right, 1, master.right, 1, length)
        #if DEBUG
            vDSP_rmsqv(master.left, 1, &debugMaster, length)
        #endif

        // With the FLX10 the master leaves at full level: its MASTER LEVEL knob sets the volume.
        var masterGain = mix.hardwareMonitor ? 1 : mix.masterGain
        vDSP_vsmul(master.left, 1, &masterGain, master.left, 1, length)
        vDSP_vsmul(master.right, 1, &masterGain, master.right, 1, length)
        var leftPeak: Float = 0
        var rightPeak: Float = 0
        vDSP_maxmgv(master.left, 1, &leftPeak, length)
        vDSP_maxmgv(master.right, 1, &rightPeak, length)
        masterLimiter.process(left: master.left, right: master.right, frames: frameCount)
        return max(leftPeak, rightPeak)
    }

    /// Fills `phones`: what's cued, and with MASTER CUE (or no FLX10) the
    /// master too.
    func mixHeadphones(into phones: StereoBuffer, master: StereoBuffer, anythingCued: Bool, frameCount: Int) {
        let length = vDSP_Length(frameCount)
        var anythingCued = anythingCued
        if mix.masterCue {
            anythingCued = true
            vDSP_vadd(master.left, 1, cue.left, 1, cue.left, 1, length)
            vDSP_vadd(master.right, 1, cue.right, 1, cue.right, 1, length)
        }
        if mix.hardwareMonitor {
            // The FLX10 blends the master in itself (HEADPHONES MIX): send only what's cued.
            memcpy(phones.left, cue.left, frameCount * MemoryLayout<Float>.size)
            memcpy(phones.right, cue.right, frameCount * MemoryLayout<Float>.size)
        } else {
            var masterAmount = anythingCued ? mix.headphoneMix : 1
            var cueAmount = anythingCued ? 1 - mix.headphoneMix : 0
            vDSP_vsmul(cue.left, 1, &cueAmount, phones.left, 1, length)
            vDSP_vsmul(cue.right, 1, &cueAmount, phones.right, 1, length)
            vDSP_vsma(master.left, 1, &masterAmount, phones.left, 1, phones.left, 1, length)
            vDSP_vsma(master.right, 1, &masterAmount, phones.right, 1, phones.right, 1, length)
        }
        phonesLimiter.process(left: phones.left, right: phones.right, frames: frameCount)
    }
}
