import Foundation

/// The Beat FX unit's processor, run in place on one deck or on the master.
///
/// Times are in beats at the master BPM. ON/OFF ramps over a few
/// milliseconds; delay, echo, ping pong, spiral and reverb let their tails ring
/// out after OFF, the rest stop at once. LFO effects and TRANS follow
/// `beatPosition`, which is re-aligned to the master deck's beat grid
/// whenever the main thread bumps `phaseGeneration`.
final class BeatFXProcessor {
    private let sampleRate: Double
    private var type: BeatFXType = .echo
    private var onGain: Smoother
    private var level: Smoother
    private var delayTime: Smoother
    private var spiralTime: Smoother
    private var beatPosition: Double = 0
    private var phaseGeneration = -1

    private let delay: DelayLine
    private let flange: DelayLine
    private let reverb: Reverb
    private var feedbackFilter = StereoSVF()
    private var sweepFilter = StereoSVF()
    private let phaserL = UnsafeMutablePointer<Float>.allocate(capacity: 6)
    private let phaserR = UnsafeMutablePointer<Float>.allocate(capacity: 6)
    private var phaserFeedbackL: Float = 0, phaserFeedbackR: Float = 0
    private var transGain: Float = 1

    // Roll
    private enum RollState { case idle, recording, looping }
    private var rollState = RollState.idle
    private let rollL: UnsafeMutablePointer<Float>
    private let rollR: UnsafeMutablePointer<Float>
    private let rollCapacity: Int
    private var rollRecorded = 0, rollLength = 0, rollPosition = 0

    /// Samples of near-silent output since OFF; processing stops after a while.
    private var quietSamples = Int.max / 2

    init(sampleRate: Double) {
        self.sampleRate = sampleRate
        onGain = Smoother(0, seconds: 0.004, sampleRate: sampleRate)
        level = Smoother(0.5, seconds: 0.03, sampleRate: sampleRate)
        delayTime = Smoother(Float(sampleRate * 0.375), seconds: 0.06, sampleRate: sampleRate)
        spiralTime = Smoother(Float(sampleRate * 0.375), seconds: 0.7, sampleRate: sampleRate)
        delay = DelayLine(maxSeconds: 12, sampleRate: sampleRate)
        flange = DelayLine(maxSeconds: 0.05, sampleRate: sampleRate)
        reverb = Reverb(sampleRate: sampleRate)
        rollCapacity = Int(sampleRate * 8)
        rollL = .allocate(capacity: rollCapacity)
        rollR = .allocate(capacity: rollCapacity)
        rollL.initialize(repeating: 0, count: rollCapacity)
        rollR.initialize(repeating: 0, count: rollCapacity)
        feedbackFilter.set(cutoff: 9_000, q: 0.7, sampleRate: Float(sampleRate))
        phaserL.initialize(repeating: 0, count: 6)
        phaserR.initialize(repeating: 0, count: 6)
    }

    deinit {
        rollL.deallocate()
        rollR.deallocate()
        phaserL.deallocate()
        phaserR.deallocate()
    }

    /// `on` is passed separately so the same parameters can drive several
    /// processors with only the targeted ones switched on.
    func process(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frames n: Int,
                 params: BeatFXParams, on: Bool) {
        if params.type != type {
            type = params.type
            delay.clear(); flange.clear(); reverb.clear()
            feedbackFilter.reset(); sweepFilter.reset()
            for i in 0..<6 { phaserL[i] = 0; phaserR[i] = 0 }
            phaserFeedbackL = 0; phaserFeedbackR = 0
            rollState = .idle
            onGain.reset(0)
            transGain = 1
        }
        if params.phaseGeneration != phaseGeneration {
            phaseGeneration = params.phaseGeneration
            beatPosition = params.phase
        }

        let bpm = clamp(params.bpm, 40, 300)
        let beatAdvance = bpm / 60 / sampleRate
        let beatSamples = 60 / bpm * sampleRate
        let beats = max(params.beats, 1.0 / 32)
        let span = Float(beats * beatSamples)

        // Skip entirely when off and silent.
        let switchedOn = on && params.enabled
        if !switchedOn && onGain.value < 0.0005 {
            if !type.hasTail || quietSamples > Int(sampleRate * 0.5) {
                beatPosition += beatAdvance * Double(n)
                onGain.reset(0)
                rollState = .idle
                return
            }
        }

        let fs = Float(sampleRate)
        var peak: Float = 0

        // Per-block settings.
        switch type {
        case .echo, .pingPong: feedbackFilter.set(cutoff: 8_500, q: 0.7, sampleRate: fs)
        case .spiral: feedbackFilter.set(cutoff: 6_000, q: 0.8, sampleRate: fs)
        case .reverb: reverb.set(room: Float(clamp(0.78 + 0.08 * log2(beats), 0.5, 0.97)), damping: 0.3)
        default: break
        }

        for i in 0..<n {
            let g = onGain.next(switchedOn ? 1 : 0)
            let lv = level.next(clamp(params.level, 0, 1))
            beatPosition += beatAdvance
            let l = left[i], r = right[i]
            var outL = l, outR = r

            switch type {
            case .delay:
                let d = delayTime.next(min(span, delay.maxDelay))
                let (dl, dr) = delay.read(d)
                delay.push(l * g, r * g)
                outL = l + dl * lv
                outR = r + dr * lv
                peak = max(peak, abs(dl), abs(dr))

            case .echo:
                let d = delayTime.next(min(span, delay.maxDelay))
                let (dl, dr) = delay.read(d)
                let feedback = 0.5 + 0.22 * lv
                let fl = feedbackFilter.tick(dl, left: true).lp, fr = feedbackFilter.tick(dr, left: false).lp
                delay.push(softClip(l * g + fl * feedback), softClip(r * g + fr * feedback))
                outL = l * (1 - 0.25 * lv * g) + dl * lv
                outR = r * (1 - 0.25 * lv * g) + dr * lv
                peak = max(peak, abs(dl), abs(dr))

            case .pingPong:
                // Repeats alternate left / right.
                let d = delayTime.next(min(span, delay.maxDelay))
                let (dl, dr) = delay.read(d)
                let feedback = 0.55 + 0.2 * lv
                let fl = feedbackFilter.tick(dl, left: true).lp, fr = feedbackFilter.tick(dr, left: false).lp
                delay.push(softClip((l + r) * 0.5 * g + fr * feedback), softClip(fl * feedback))
                outL = l * (1 - 0.25 * lv * g) + dl * lv
                outR = r * (1 - 0.25 * lv * g) + dr * lv
                peak = max(peak, abs(dl), abs(dr))

            case .spiral:
                // High-feedback echo whose time glides slowly, so changing the
                // beat bends the pitch of the repeats.
                let d = spiralTime.next(min(span, delay.maxDelay))
                let (dl, dr) = delay.read(d)
                let feedback = 0.8 + 0.12 * lv
                let fl = feedbackFilter.tick(dl, left: true).lp, fr = feedbackFilter.tick(dr, left: false).lp
                delay.push(softClip(l * g * 0.8 + fl * feedback), softClip(r * g * 0.8 + fr * feedback))
                outL = l + dl * lv
                outR = r + dr * lv
                peak = max(peak, abs(dl), abs(dr))

            case .reverb:
                let (wl, wr) = reverb.tick(l * g, r * g)
                outL = l * (1 - 0.2 * lv * g) + wl * 0.8 * lv
                outR = r * (1 - 0.2 * lv * g) + wr * 0.8 * lv
                peak = max(peak, abs(wl), abs(wr))

            case .flanger:
                let phase = beatPosition / beats
                let lfoL = Float(sin(2 * .pi * phase))
                let lfoR = Float(sin(2 * .pi * (phase + 0.25)))
                let dL = (0.0004 + 0.0045 * (0.5 + 0.5 * lfoL)) * fs
                let dR = (0.0004 + 0.0045 * (0.5 + 0.5 * lfoR)) * fs
                let (fl, _) = flange.read(dL)
                let (_, fr) = flange.read(dR)
                flange.push(softClip(l + fl * 0.6), softClip(r + fr * 0.6))
                let wl = (l + fl) * 0.55, wr = (r + fr) * 0.55
                let mix = g * lv
                outL = l + (wl - l) * mix
                outR = r + (wr - r) * mix

            case .phaser:
                let phase = beatPosition / beats
                let lfo = Float(sin(2 * .pi * phase))
                let fc = 300 * powf(20, 0.5 + 0.5 * lfo)
                let t = tanf(Float.pi * min(fc, fs * 0.45) / fs)
                let a = (t - 1) / (t + 1)
                var yl = l + phaserFeedbackL * 0.55
                var yr = r + phaserFeedbackR * 0.55
                for s in 0..<6 {
                    let ol = a * yl + phaserL[s]; phaserL[s] = yl - a * ol; yl = ol
                    let or = a * yr + phaserR[s]; phaserR[s] = yr - a * or; yr = or
                }
                phaserFeedbackL = softClip(yl)
                phaserFeedbackR = softClip(yr)
                let wl = (l + yl) * 0.55, wr = (r + yr) * 0.55
                let mix = g * lv
                outL = l + (wl - l) * mix
                outR = r + (wr - r) * mix

            case .filter:
                if i % 16 == 0 {
                    let phase = beatPosition / beats
                    let lfo = Float(sin(2 * .pi * phase))
                    sweepFilter.set(cutoff: 250 * powf(40, 0.5 + 0.5 * lfo), q: 2.2, sampleRate: fs)
                }
                let fl = sweepFilter.tick(l, left: true).lp, fr = sweepFilter.tick(r, left: false).lp
                let mix = g * lv
                outL = l + (fl - l) * mix
                outR = r + (fr - r) * mix

            case .trans:
                // Gate on for the first half of each beat division.
                let position = beatPosition / beats
                let open = position - floor(position) < 0.5
                let target: Float = open ? 1 : 1 - lv
                transGain += (target - transGain) * 0.03
                let gain = 1 - (1 - transGain) * g
                outL = l * gain
                outR = r * gain

            case .roll:
                (outL, outR) = roll(l, r, g: g, lv: lv, span: span)
            }

            left[i] = outL
            right[i] = outR
        }

        feedbackFilter.sanitize()
        sweepFilter.sanitize()
        if !switchedOn && peak < 0.00003 {
            quietSamples += n
        } else {
            quietSamples = 0
        }
    }

    // MARK: Roll

    @inline(__always)
    private func roll(_ l: Float, _ r: Float, g: Float, lv: Float, span: Float) -> (Float, Float) {
        let wanted = clamp(Int(span), 256, rollCapacity)
        switch rollState {
        case .idle:
            guard g > 0.001 else { return (l, r) }
            rollState = .recording
            rollRecorded = 0
            fallthrough
        case .recording:
            rollL[rollRecorded] = l
            rollR[rollRecorded] = r
            rollRecorded += 1
            if rollRecorded >= wanted {
                rollState = .looping
                rollLength = wanted
                rollPosition = 0
            }
            if g < 0.001 { rollState = .idle }
            return (l, r)
        case .looping:
            if g < 0.001 {
                rollState = .idle
                return (l, r)
            }
            // A shorter beat setting while rolling: loop the start of the slice.
            if wanted <= rollRecorded, wanted != rollLength {
                rollLength = wanted
                rollPosition %= rollLength
            } else if wanted > rollRecorded {
                rollState = .recording
                return (l, r)
            }
            // Short fades at the loop seam to avoid clicks.
            let edge = min(Float(rollPosition), Float(rollLength - 1 - rollPosition))
            let window = min(1, edge / 48)
            let pl = rollL[rollPosition] * window, pr = rollR[rollPosition] * window
            rollPosition += 1
            if rollPosition >= rollLength { rollPosition = 0 }
            let mix = g * max(lv, 0.05)
            return (l + (pl - l) * mix, r + (pr - r) * mix)
        }
    }
}
