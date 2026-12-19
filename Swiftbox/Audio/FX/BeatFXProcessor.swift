import Foundation

/// The Beat FX unit's processor, run in place on one deck or on the master.
///
/// Times are in beats at the Beat FX BPM. ON/OFF ramps over a few
/// milliseconds; the echo family and reverb let their tails ring out after
/// OFF, the rest stop at once. LFO effects, TRANS and MOBIUS follow
/// `beatPosition`, which is re-aligned to the master deck's beat grid
/// whenever the main thread bumps `phaseGeneration`.
///
/// The gains, feedback amounts, filter cutoffs and times inside the effects
/// are sound-design values, tuned by ear to sound like the FLX10's effects in
/// rekordbox. Change them by listening, then run `Tools/fx_selftest.sh`, which
/// checks the effects stay stable and in time.
final class BeatFXProcessor {
    // MARK: - Settings and timing

    private let sampleRate: Double
    /// The sample rate as a `Float`, for the per-sample maths.
    private let floatSampleRate: Float
    private var type: BeatFXType = .echo
    /// ON/OFF, ramped (0 off … 1 on) so switching never clicks.
    private var onAmount: Smoother
    /// LEVEL/DEPTH, smoothed.
    private var levelDepth: Smoother
    /// The echo's delay, in samples, gliding when the beat length changes.
    private var delayTime: Smoother
    /// SPIRAL's delay, in samples, gliding slowly (that glide is the effect).
    private var spiralTime: Smoother
    /// Where we are in beats, for the LFO and gate effects.
    private var beatPosition: Double = 0
    private var phaseGeneration = -1
    /// Samples of near-silent output since OFF; processing stops after a while.
    private var quietSamples = Int.max / 2
    /// The loudest wet sample of the buffer being processed (to tell when tails end).
    private var bufferPeak: Float = 0

    // MARK: - Effect state

    private let delay: DelayLine
    private let reverb: Reverb
    private let flanger: Flanger
    private let phaser: Phaser
    private let rollAndStretch: RollAndStretch
    private var feedbackFilter = StereoSVF()
    /// TRANS: the gate's gain, gliding between open and closed.
    private var transGain: Float = 1
    private let shifterA: PitchShifter
    private let shifterB: PitchShifter

    // MARK: - Life cycle

    /// A Beat FX processor at this sample rate.
    init(sampleRate: Double) {
        self.sampleRate = sampleRate
        floatSampleRate = Float(sampleRate)
        onAmount = Smoother(0, seconds: 0.004, sampleRate: sampleRate)
        levelDepth = Smoother(0.5, seconds: 0.03, sampleRate: sampleRate)
        delayTime = Smoother(Float(sampleRate * 0.375), seconds: 0.06, sampleRate: sampleRate)
        spiralTime = Smoother(Float(sampleRate * 0.375), seconds: 0.7, sampleRate: sampleRate)
        delay = DelayLine(maximumSeconds: 12, sampleRate: sampleRate)
        reverb = Reverb(sampleRate: sampleRate)
        flanger = Flanger(sampleRate: sampleRate)
        phaser = Phaser(sampleRate: sampleRate)
        rollAndStretch = RollAndStretch(sampleRate: sampleRate)
        shifterA = PitchShifter(sampleRate: sampleRate, windowSeconds: 0.05)
        shifterB = PitchShifter(sampleRate: sampleRate, windowSeconds: 0.05)
    }

    /// Clears every effect's memory, for a newly selected effect.
    private func reset() {
        delay.clear()
        flanger.clear()
        reverb.clear()
        shifterA.clear()
        shifterB.clear()
        feedbackFilter.reset()
        phaser.clear()
        rollAndStretch.stop()
        onAmount.reset(0)
        transGain = 1
    }

    // MARK: - Processing

    /// What every effect needs for one sample.
    private struct Sample {
        let left: Float
        let right: Float
        /// ON/OFF, ramped (0 off … 1 on).
        let onRamp: Float
        /// LEVEL/DEPTH (0…1).
        let depth: Float
        /// The effect's length, in samples and in beats.
        let length: Float
        let beats: Double

        /// The dry signal blended toward the wet one by `amount` (0 dry … 1 wet).
        func blend(_ wetLeft: Float, _ wetRight: Float, amount: Float) -> (Float, Float) {
            (left + (wetLeft - left) * amount, right + (wetRight - right) * amount)
        }
    }

    /// Applies the Beat FX to a stereo buffer in place (audio thread). `on` is
    /// passed separately so the same parameters can drive several processors
    /// with only the targeted ones switched on.
    func process(
        left: UnsafeMutablePointer<Float>,
        right: UnsafeMutablePointer<Float>,
        frames frameCount: Int,
        parameters: BeatFXParameters,
        on: Bool,
    ) {
        if parameters.type != type {
            type = parameters.type
            reset()
        }
        if parameters.phaseGeneration != phaseGeneration {
            phaseGeneration = parameters.phaseGeneration
            beatPosition = parameters.phase
        }

        let bpm = clamp(parameters.bpm, 40, 300)
        let beatsPerSample = bpm / 60 / sampleRate
        let samplesPerBeat = 60 / bpm * sampleRate
        let beats = max(parameters.beats, 1.0 / 32)
        let effectLength = Float(beats * samplesPerBeat)

        // Skip entirely when off and silent.
        if !on && onAmount.value < 0.0005 {
            if !type.hasTail || quietSamples > Int(sampleRate * 0.5) {
                beatPosition += beatsPerSample * Double(frameCount)
                onAmount.reset(0)
                rollAndStretch.stop()
                return
            }
        }

        // Starting from silence: jump straight to the right delay time instead
        // of gliding there (which would bend the pitch of the first repeats).
        if onAmount.value < 0.0005 && quietSamples > Int(sampleRate * 0.5) {
            delayTime.reset(min(effectLength, delay.maximumDelay))
            spiralTime.reset(min(effectLength, delay.maximumDelay))
        }

        configure(beats: beats)
        bufferPeak = 0
        for frame in 0..<frameCount {
            beatPosition += beatsPerSample
            let sample = Sample(
                left: left[frame],
                right: right[frame],
                onRamp: onAmount.next(on ? 1 : 0),
                depth: levelDepth.next(clamp(parameters.level, 0, 1)),
                length: effectLength,
                beats: beats,
            )
            (left[frame], right[frame]) = process(sample)
        }

        feedbackFilter.sanitize()
        if !on && bufferPeak < 0.00003 {
            quietSamples += frameCount
        } else {
            quietSamples = 0
        }
    }

    /// Settings that hold for a whole buffer: the echo filters and the reverb's size.
    private func configure(beats: Double) {
        switch type {
        case .echo: feedbackFilter.set(cutoff: 8_500, q: 0.7, sampleRate: floatSampleRate)
        case .lowCutEcho: feedbackFilter.set(cutoff: 500, q: 0.7, sampleRate: floatSampleRate)
        case .mtDelay: feedbackFilter.set(cutoff: 7_000, q: 0.7, sampleRate: floatSampleRate)
        case .spiral: feedbackFilter.set(cutoff: 6_000, q: 0.8, sampleRate: floatSampleRate)
        case .reverb: reverb.set(room: Float(clamp(0.5 + 0.47 * beats, 0.5, 0.97)), damping: 0.3)
        default: break
        }
    }

    /// One stereo sample through the selected effect.
    @inline(__always)
    private func process(_ sample: Sample) -> (Float, Float) {
        switch type {
        case .echo: return processEcho(sample)
        case .lowCutEcho: return processLowCutEcho(sample)
        case .mtDelay: return processMultiTapDelay(sample)
        case .spiral: return processSpiral(sample)
        case .reverb: return processReverb(sample)
        case .trans: return processTrans(sample)
        case .flanger: return processFlanger(sample)
        case .phaser: return processPhaser(sample)
        case .enigmaJet: return processEnigmaJet(sample)
        case .roll, .slipRoll:
            // SLIP ROLL re-captures from now when the beat changes; ROLL only
            // re-captures if the slice must grow.
            return rollAndStretch.roll(
                sample.left,
                sample.right,
                onRamp: sample.onRamp,
                depth: sample.depth,
                length: sample.length,
                beats: sample.beats,
                recaptureOnBeatChange: type == .slipRoll,
            )
        case .stretch:
            return rollAndStretch.stretch(
                sample.left,
                sample.right,
                onRamp: sample.onRamp,
                depth: sample.depth,
                grain: sample.length,
            )
        case .mobiusSaw: return processMobiusSaw(sample)
        case .mobiusTriangle: return processMobiusTriangle(sample)
        }
    }

    // MARK: - Echo family

    /// ECHO: repeats one effect length apart, darker each time.
    @inline(__always)
    private func processEcho(_ sample: Sample) -> (Float, Float) {
        let delaySamples = delayTime.next(min(sample.length, delay.maximumDelay))
        let (echoLeft, echoRight) = delay.read(delaySamples)
        let feedback = 0.5 + 0.22 * sample.depth
        let filteredLeft = feedbackFilter.tick(echoLeft, left: true).lowPass
        let filteredRight = feedbackFilter.tick(echoRight, left: false).lowPass
        delay.push(
            softClip(sample.left * sample.onRamp + filteredLeft * feedback),
            softClip(sample.right * sample.onRamp + filteredRight * feedback),
        )
        return echoOutput(sample, echoLeft, echoRight)
    }

    /// LOW CUT ECHO: high-passes what goes into the echo, so every repeat is free of bass.
    @inline(__always)
    private func processLowCutEcho(_ sample: Sample) -> (Float, Float) {
        let delaySamples = delayTime.next(min(sample.length, delay.maximumDelay))
        let (echoLeft, echoRight) = delay.read(delaySamples)
        let feedback = 0.5 + 0.22 * sample.depth
        let filteredLeft = feedbackFilter.tick(sample.left * sample.onRamp + echoLeft * feedback, left: true)
        let filteredRight = feedbackFilter.tick(
            sample.right * sample.onRamp + echoRight * feedback,
            left: false,
        )
        delay.push(softClip(filteredLeft.highPass), softClip(filteredRight.highPass))
        return echoOutput(sample, echoLeft, echoRight)
    }

    /// The echo family's output: the dry signal, dipped a little while ON,
    /// plus the echoes at LEVEL.
    @inline(__always)
    private func echoOutput(_ sample: Sample, _ echoLeft: Float, _ echoRight: Float) -> (Float, Float) {
        bufferPeak = max(bufferPeak, abs(echoLeft), abs(echoRight))
        let dryGain = 1 - 0.25 * sample.depth * sample.onRamp
        return (
            sample.left * dryGain + echoLeft * sample.depth,
            sample.right * dryGain + echoRight * sample.depth,
        )
    }

    /// MT DELAY: four taps across the beat length, alternating sides, light feedback.
    @inline(__always)
    private func processMultiTapDelay(_ sample: Sample) -> (Float, Float) {
        let delaySamples = delayTime.next(min(sample.length, delay.maximumDelay))
        let (tap1Left, _) = delay.read(delaySamples * 0.25)
        let (_, tap2Right) = delay.read(delaySamples * 0.5)
        let (tap3Left, _) = delay.read(delaySamples * 0.75)
        let (tap4Left, tap4Right) = delay.read(delaySamples)
        let wetLeft = tap1Left * 0.7 + tap3Left * 0.5 + tap4Left * 0.55
        let wetRight = tap2Right * 0.6 + tap4Right * 0.55
        let filteredLeft = feedbackFilter.tick(tap4Left, left: true).lowPass
        let filteredRight = feedbackFilter.tick(tap4Right, left: false).lowPass
        delay.push(
            softClip(sample.left * sample.onRamp + filteredLeft * 0.35),
            softClip(sample.right * sample.onRamp + filteredRight * 0.35),
        )
        return echoOutput(sample, wetLeft, wetRight)
    }

    /// SPIRAL: a high-feedback echo whose time glides slowly, so changing the
    /// beat bends the pitch of the repeats.
    @inline(__always)
    private func processSpiral(_ sample: Sample) -> (Float, Float) {
        let delaySamples = spiralTime.next(min(sample.length, delay.maximumDelay))
        let (echoLeft, echoRight) = delay.read(delaySamples)
        let feedback = 0.8 + 0.12 * sample.depth
        let filteredLeft = feedbackFilter.tick(echoLeft, left: true).lowPass
        let filteredRight = feedbackFilter.tick(echoRight, left: false).lowPass
        delay.push(
            softClip(sample.left * sample.onRamp * 0.8 + filteredLeft * feedback),
            softClip(sample.right * sample.onRamp * 0.8 + filteredRight * feedback),
        )
        bufferPeak = max(bufferPeak, abs(echoLeft), abs(echoRight))
        return (sample.left + echoLeft * sample.depth * 0.7, sample.right + echoRight * sample.depth * 0.7)
    }

    /// REVERB: the room's size follows the beat length (set in `configure`).
    @inline(__always)
    private func processReverb(_ sample: Sample) -> (Float, Float) {
        let (wetLeft, wetRight) = reverb.tick(sample.left * sample.onRamp, sample.right * sample.onRamp)
        bufferPeak = max(bufferPeak, abs(wetLeft), abs(wetRight))
        let dryGain = 1 - 0.2 * sample.depth * sample.onRamp
        return (
            sample.left * dryGain + wetLeft * 0.8 * sample.depth,
            sample.right * dryGain + wetRight * 0.8 * sample.depth,
        )
    }

    // MARK: - Gate and modulation

    /// TRANS: the gate is open for the first half of each beat division.
    @inline(__always)
    private func processTrans(_ sample: Sample) -> (Float, Float) {
        let position = beatPosition / sample.beats
        let isOpen = position - floor(position) < 0.5
        let target: Float = isOpen ? 1 : 1 - sample.depth
        transGain += (target - transGain) * 0.03
        let gain = 1 - (1 - transGain) * sample.onRamp
        return (sample.left * gain, sample.right * gain)
    }

    /// FLANGER, swept once per effect length.
    @inline(__always)
    private func processFlanger(_ sample: Sample) -> (Float, Float) {
        let (wetLeft, wetRight) = flanger.tick(
            sample.left,
            sample.right,
            phase: beatPosition / sample.beats,
            feedback: 0.6,
        )
        return sample.blend(wetLeft, wetRight, amount: sample.onRamp * sample.depth)
    }

    /// PHASER (six stages), swept once per effect length.
    @inline(__always)
    private func processPhaser(_ sample: Sample) -> (Float, Float) {
        let (wetLeft, wetRight) = phaser.tick(
            sample.left,
            sample.right,
            phase: beatPosition / sample.beats,
            stages: 6,
        )
        return sample.blend(wetLeft, wetRight, amount: sample.onRamp * sample.depth)
    }

    /// ENIGMA JET: a flanger into a counter-swept phaser, a dense, jet-like sweep.
    @inline(__always)
    private func processEnigmaJet(_ sample: Sample) -> (Float, Float) {
        let phase = beatPosition / sample.beats
        let (flangedLeft, flangedRight) = flanger.tick(
            sample.left,
            sample.right,
            phase: phase,
            feedback: 0.72,
        )
        let (phasedLeft, phasedRight) = phaser.tick(flangedLeft, flangedRight, phase: phase + 0.5, stages: 4)
        // The double resonance runs hot.
        return sample.blend(phasedLeft * 0.85, phasedRight * 0.85, amount: sample.onRamp * sample.depth)
    }

    // MARK: - Pitch

    /// MOBIUS (SAW): two shifters half a cycle apart, each faded out where its
    /// pitch wraps from +1 octave back to 0, so the sum keeps rising forever
    /// (a Shepard tone).
    @inline(__always)
    private func processMobiusSaw(_ sample: Sample) -> (Float, Float) {
        var phaseA = Float((beatPosition / sample.beats).truncatingRemainder(dividingBy: 1))
        if phaseA < 0 { phaseA += 1 }
        var phaseB = phaseA + 0.5
        if phaseB >= 1 { phaseB -= 1 }
        let (shiftedALeft, shiftedARight) = shifterA.tick(sample.left, sample.right, ratio: powf(2, phaseA))
        let (shiftedBLeft, shiftedBRight) = shifterB.tick(sample.left, sample.right, ratio: powf(2, phaseB))
        let gainA = sinf(.pi * phaseA)
        let gainB = sinf(.pi * phaseB)
        let wetLeft = shiftedALeft * gainA + shiftedBLeft * gainB
        let wetRight = shiftedARight * gainA + shiftedBRight * gainB
        return sample.blend(wetLeft, wetRight, amount: sample.onRamp * sample.depth)
    }

    /// MOBIUS (TRIANGLE): the pitch rises to an octave up and falls back each cycle.
    @inline(__always)
    private func processMobiusTriangle(_ sample: Sample) -> (Float, Float) {
        var cyclePosition = Float((beatPosition / sample.beats).truncatingRemainder(dividingBy: 1))
        if cyclePosition < 0 { cyclePosition += 1 }
        let triangle = 1 - abs(2 * cyclePosition - 1)
        let (wetLeft, wetRight) = shifterA.tick(sample.left, sample.right, ratio: powf(2, triangle))
        return sample.blend(wetLeft, wetRight, amount: sample.onRamp * sample.depth)
    }
}
