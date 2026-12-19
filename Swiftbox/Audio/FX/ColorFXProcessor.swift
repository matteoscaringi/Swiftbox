import Foundation

/// One deck's Color FX, processed in place on the deck's audio.
///
/// The knob value (`amount`, −1…1) is smoothed per sample, and filter
/// coefficients are recomputed every 16 samples, so sweeping the knob is
/// click-free. Reverb and echo tails keep ringing after the knob returns to
/// the centre, then processing stops once they've died away.
///
/// The gains, feedback amounts, filter cutoffs and times inside the effects
/// are sound-design values, tuned by ear to sound like the FLX10's effects in
/// rekordbox. Change them by listening, then run `Tools/fx_selftest.sh`, which
/// checks the effects stay stable and in time.
final class ColorFXProcessor {
    // MARK: - Settings

    private let sampleRate: Float
    /// The COLOR knob (−1…1), smoothed.
    private var amount: Smoother
    /// The PARAMETER knob (0…1), smoothed.
    private var parameter: Smoother
    private var type: ColorFXType = .filter
    /// Which side the knob was last turned to; tails keep their colour at the centre.
    private var turnedLeft = false
    /// Samples since the effect last had anything to do. Used to stop processing.
    private var idleSamples = Int.max / 2
    /// How long SPACE and DUB ECHO tails may ring after the knob is centred (12 s).
    private let tailSamples: Int

    // MARK: - Effect state

    /// The main filter (FILTER, CRUSH, and NOISE's noise).
    private var filter = StereoSVF()
    /// Colours the reverb and echo.
    private var wetFilter = StereoSVF()
    /// NOISE: filters the track to follow the sweep.
    private var musicFilter = StereoSVF()
    private let reverb: Reverb
    private let echo: DelayLine
    private var echoTime: Smoother
    private var noise = NoiseSource()
    /// CRUSH: the held samples and how long they've been held.
    private var crushHoldLeft: Float = 0
    private var crushHoldRight: Float = 0
    private var crushCounter: Float = 0
    private let pitch: PitchShifter
    private var pitchRatio: Float = 1

    // MARK: - Life cycle

    /// A Color FX processor at this sample rate.
    init(sampleRate: Double) {
        self.sampleRate = Float(sampleRate)
        amount = Smoother(0, seconds: 0.012, sampleRate: sampleRate)
        parameter = Smoother(0.5, seconds: 0.05, sampleRate: sampleRate)
        echoTime = Smoother(Float(sampleRate * 0.375), seconds: 0.25, sampleRate: sampleRate)
        reverb = Reverb(sampleRate: sampleRate)
        pitch = PitchShifter(sampleRate: sampleRate)
        echo = DelayLine(maximumSeconds: 3, sampleRate: sampleRate)
        tailSamples = Int(sampleRate * 12)
    }

    /// Applies the Color FX to a stereo buffer in place (audio thread).
    func process(
        left: UnsafeMutablePointer<Float>,
        right: UnsafeMutablePointer<Float>,
        frames frameCount: Int,
        parameters: ColorFXParameters,
    ) {
        let target = parameters.enabled ? clamp(parameters.amount, -1, 1) : 0
        if parameters.type != type { switchEffect(to: parameters.type) }
        guard !isIdle(target: target, frameCount: frameCount) else { return }

        // DUB ECHO repeats every ¾ beat.
        let samplesPerBeat = 60 / max(parameters.bpm, 40) * sampleRate
        let echoTarget = clamp(samplesPerBeat * 0.75, 64, echo.maximumDelay)

        var chunkStart = 0
        while chunkStart < frameCount {
            let chunkLength = min(16, frameCount - chunkStart)
            let setting = nextSetting(
                target: target,
                parameter: parameters.parameter,
                chunkLength: chunkLength,
            )
            configure(for: setting)
            for frame in chunkStart..<(chunkStart + chunkLength) {
                let (outputLeft, outputRight) = processSample(
                    left[frame],
                    right[frame],
                    setting: setting,
                    echoTarget: echoTarget,
                )
                left[frame] = outputLeft
                right[frame] = outputRight
            }
            chunkStart += chunkLength
        }
        filter.sanitize()
        wetFilter.sanitize()
        musicFilter.sanitize()
    }

    /// A new effect: starts from the centre and clears the old one's state, so
    /// nothing leaks across.
    private func switchEffect(to newType: ColorFXType) {
        type = newType
        amount.reset(0)
        filter.reset()
        wetFilter.reset()
        musicFilter.reset()
        reverb.clear()
        echo.clear()
        pitch.clear()
        idleSamples = Int.max / 2
    }

    /// Whether there is nothing to do: the knob centred and no tail still
    /// ringing (SPACE and DUB ECHO ring for a while). Counts the idle time.
    private func isIdle(target: Float, frameCount: Int) -> Bool {
        let active = abs(target) > 0.002 || abs(amount.value) > 0.002
        if active {
            idleSamples = 0
            return false
        }
        let tailLength = (type == .space || type == .dubEcho) ? tailSamples : 0
        if idleSamples > tailLength {
            amount.reset(0)
            return true
        }
        idleSamples += frameCount
        return false
    }

    /// Moves the smoothed knobs on by one chunk and returns where they are.
    private func nextSetting(target: Float, parameter targetParameter: Float, chunkLength: Int) -> Setting {
        let knob = amount.next(target)
        for _ in 1..<chunkLength { _ = amount.next(target) }
        let parameterValue = parameter.next(targetParameter)
        // A dead zone, so a knob resting near the centre doesn't flip the side.
        if knob < -0.01 {
            turnedLeft = true
        } else if knob > 0.01 {
            turnedLeft = false
        }
        return Setting(turnedLeft: turnedLeft, depth: abs(knob), parameter: parameterValue)
    }

    // MARK: - Per-chunk coefficients

    /// Where the knobs are for one 16-sample chunk.
    private struct Setting {
        /// The COLOR knob is turned left of centre (LOW side).
        let turnedLeft: Bool
        /// How far the COLOR knob is from the centre (0…1).
        let depth: Float
        /// The PARAMETER knob (0…1).
        let parameter: Float
    }

    /// Sets the filters and effects for one chunk.
    private func configure(for setting: Setting) {
        let depth = setting.depth
        let parameter = setting.parameter
        switch type {
        case .filter:
            let resonance = 0.707 + parameter * 2.5
            if setting.turnedLeft {
                // The cutoff reaches 80 Hz at full turn.
                filter.set(cutoff: 20_000 * powf(0.004, depth), q: resonance, sampleRate: sampleRate)
            } else {
                // The cutoff reaches 8 kHz at full turn.
                filter.set(cutoff: 20 * powf(400, depth), q: resonance, sampleRate: sampleRate)
            }
        case .space:
            reverb.set(room: 0.55 + 0.4 * parameter + 0.05 * depth, damping: 0.25)
            if setting.turnedLeft {
                // The cutoff reaches 360 Hz at full turn.
                wetFilter.set(cutoff: 18_000 * powf(0.02, depth), q: 0.8, sampleRate: sampleRate)
            } else {
                // The cutoff reaches 2.4 kHz at full turn.
                wetFilter.set(cutoff: 20 * powf(120, depth), q: 0.8, sampleRate: sampleRate)
            }
        case .dubEcho:
            if setting.turnedLeft {
                // The cutoff reaches 840 Hz at full turn.
                wetFilter.set(cutoff: 7_000 * powf(0.12, depth), q: 0.9, sampleRate: sampleRate)
            } else {
                // The cutoff reaches 3 kHz at full turn.
                wetFilter.set(cutoff: 120 * powf(25, depth), q: 0.9, sampleRate: sampleRate)
            }
        case .pitch:
            // Up to an octave each way; PARAM sets the grain window (30–90 ms).
            pitchRatio = powf(2, (setting.turnedLeft ? -depth : depth))
            pitch.window = (0.03 + 0.06 * parameter) * sampleRate
        case .noise:
            // White noise through a resonant filter whose cutoff follows the
            // knob, so turning it sweeps a pitched "whoosh" up (HI) or down
            // (LOW). PARAM sets the resonance (the noise's tone). The track
            // is filtered the same way, more gently.
            let resonance = 1.5 + 6 * parameter
            if setting.turnedLeft {
                // The cutoff sweeps 9 kHz → 110 Hz.
                filter.set(cutoff: 9_000 * powf(0.012, depth), q: resonance, sampleRate: sampleRate)
                // The cutoff reaches 600 Hz at full turn.
                musicFilter.set(cutoff: 20_000 * powf(0.03, depth), q: 0.9, sampleRate: sampleRate)
            } else {
                // The cutoff sweeps 250 Hz → 16 kHz.
                filter.set(cutoff: 250 * powf(64, depth), q: resonance, sampleRate: sampleRate)
                // The cutoff reaches 1.2 kHz at full turn.
                musicFilter.set(cutoff: 20 * powf(60, depth), q: 0.9, sampleRate: sampleRate)
            }
        case .crush:
            if setting.turnedLeft {
                filter.set(cutoff: 20_000 * powf(0.05, depth * 0.8), q: 1, sampleRate: sampleRate)
            } else {
                filter.set(cutoff: 20 * powf(100, depth * 0.8), q: 1, sampleRate: sampleRate)
            }
        }
    }

    // MARK: - Per-sample processing

    /// One stereo sample through the effect.
    @inline(__always)
    private func processSample(
        _ inputLeft: Float,
        _ inputRight: Float,
        setting: Setting,
        echoTarget: Float,
    ) -> (Float, Float) {
        switch type {
        case .filter: return processFilter(inputLeft, inputRight, setting: setting)
        case .space: return processSpace(inputLeft, inputRight, setting: setting)
        case .dubEcho: return processDubEcho(inputLeft, inputRight, setting: setting, echoTarget: echoTarget)
        case .pitch: return processPitch(inputLeft, inputRight, setting: setting)
        case .noise: return processNoise(inputLeft, inputRight, setting: setting)
        case .crush: return processCrush(inputLeft, inputRight, setting: setting)
        }
    }

    /// FILTER: low-pass to the left, high-pass to the right.
    @inline(__always)
    private func processFilter(_ inputLeft: Float, _ inputRight: Float, setting: Setting) -> (Float, Float) {
        let filteredLeft = filter.tick(inputLeft, left: true)
        let filteredRight = filter.tick(inputRight, left: false)
        return setting.turnedLeft
            ? (filteredLeft.lowPass, filteredRight.lowPass)
            : (filteredLeft.highPass, filteredRight.highPass)
    }

    /// SPACE: reverb, its tail low-passed to the left and high-passed to the right.
    @inline(__always)
    private func processSpace(_ inputLeft: Float, _ inputRight: Float, setting: Setting) -> (Float, Float) {
        let depth = setting.depth
        let send = depth * depth * 1.6
        var (wetLeft, wetRight) = reverb.tick(inputLeft * send, inputRight * send)
        let filteredLeft = wetFilter.tick(wetLeft, left: true)
        let filteredRight = wetFilter.tick(wetRight, left: false)
        wetLeft = setting.turnedLeft ? filteredLeft.lowPass : filteredLeft.highPass
        wetRight = setting.turnedLeft ? filteredRight.lowPass : filteredRight.highPass
        return (inputLeft + wetLeft * 0.75, inputRight + wetRight * 0.75)
    }

    /// DUB ECHO: a filtered, cross-fed echo whose feedback grows with the knob.
    @inline(__always)
    private func processDubEcho(
        _ inputLeft: Float,
        _ inputRight: Float,
        setting: Setting,
        echoTarget: Float,
    ) -> (Float, Float) {
        let depth = setting.depth
        let delay = echoTime.next(echoTarget)
        let (echoLeft, echoRight) = echo.read(delay)
        let feedback = 0.45 + 0.47 * depth
        let filteredLeft = wetFilter.tick(echoLeft, left: true)
        let filteredRight = wetFilter.tick(echoRight, left: false)
        let colouredLeft = setting.turnedLeft ? filteredLeft.lowPass : filteredLeft.highPass
        let colouredRight = setting.turnedLeft ? filteredRight.lowPass : filteredRight.highPass
        let send = sqrtf(depth)
        // Cross-feed a little for a wider, tape-like echo.
        echo.push(
            softClip(inputLeft * send + (colouredLeft * 0.8 + colouredRight * 0.2) * feedback),
            softClip(inputRight * send + (colouredRight * 0.8 + colouredLeft * 0.2) * feedback),
        )
        return (inputLeft + colouredLeft, inputRight + colouredRight)
    }

    /// PITCH: the track shifted down (left) or up (right), mixed in quickly.
    @inline(__always)
    private func processPitch(_ inputLeft: Float, _ inputRight: Float, setting: Setting) -> (Float, Float) {
        let (shiftedLeft, shiftedRight) = pitch.tick(inputLeft, inputRight, ratio: pitchRatio)
        let mix = min(1, setting.depth * 10)
        return (
            inputLeft + (shiftedLeft - inputLeft) * mix, inputRight + (shiftedRight - inputRight) * mix,
        )
    }

    /// NOISE: filtered white noise swept with the track's own filter.
    @inline(__always)
    private func processNoise(_ inputLeft: Float, _ inputRight: Float, setting: Setting) -> (Float, Float) {
        // Noise comes in quickly and is mostly a resonant band around the
        // cutoff, which is what makes the sweep audible.
        let level = min(1, setting.depth * 4) * 0.16
        let noiseLeft = noise.next()
        let noiseRight = noiseLeft * 0.7 + noise.next() * 0.3
        let filteredLeft = filter.tick(noiseLeft, left: true)
        let filteredRight = filter.tick(noiseRight, left: false)
        // The band-pass is the sweep; LOW adds some low-pass body.
        let sweptNoiseLeft =
            setting.turnedLeft
            ? filteredLeft.bandPass + filteredLeft.lowPass * 0.3 : filteredLeft.bandPass * 1.3
        let sweptNoiseRight =
            setting.turnedLeft
            ? filteredRight.bandPass + filteredRight.lowPass * 0.3 : filteredRight.bandPass * 1.3
        let musicLeft = musicFilter.tick(inputLeft, left: true)
        let musicRight = musicFilter.tick(inputRight, left: false)
        let trackLeft = setting.turnedLeft ? musicLeft.lowPass : musicLeft.highPass
        let trackRight = setting.turnedLeft ? musicRight.lowPass : musicRight.highPass
        return (trackLeft + sweptNoiseLeft * level, trackRight + sweptNoiseRight * level)
    }

    /// CRUSH: sample-rate reduction (hold) and bit-depth reduction, then filtered.
    @inline(__always)
    private func processCrush(_ inputLeft: Float, _ inputRight: Float, setting: Setting) -> (Float, Float) {
        let depth = setting.depth
        let hold = 1 + 23 * depth * depth
        crushCounter += 1
        if crushCounter >= hold {
            crushCounter -= hold
            let levels = powf(2, 15 - 12 * depth)
            crushHoldLeft = (inputLeft * levels).rounded() / levels
            crushHoldRight = (inputRight * levels).rounded() / levels
        }
        let mix = min(1, depth * 5)
        let crushedLeft = inputLeft + (crushHoldLeft - inputLeft) * mix
        let crushedRight = inputRight + (crushHoldRight - inputRight) * mix
        let filteredLeft = filter.tick(crushedLeft, left: true)
        let filteredRight = filter.tick(crushedRight, left: false)
        return setting.turnedLeft
            ? (filteredLeft.lowPass, filteredRight.lowPass)
            : (filteredLeft.highPass, filteredRight.highPass)
    }
}
