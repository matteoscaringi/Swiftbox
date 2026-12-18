import Foundation

/// The Beat FX unit's processor, run in place on one deck or on the master.
///
/// Times are in beats at the Beat FX BPM. ON/OFF ramps over a few
/// milliseconds; the echo family and reverb let their tails ring out after
/// OFF, the rest stop at once. LFO effects, TRANS and MOBIUS follow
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
    private let phaserL = UnsafeMutablePointer<Float>.allocate(capacity: 6)
    private let phaserR = UnsafeMutablePointer<Float>.allocate(capacity: 6)
    private var phaserFeedbackL: Float = 0, phaserFeedbackR: Float = 0
    private var transGain: Float = 1
    private let shifterA: PitchShifter
    private let shifterB: PitchShifter

    // Roll / slip roll / stretch share one capture buffer.
    private enum RollState { case idle, recording, looping }
    private var rollState = RollState.idle
    private let captureL: UnsafeMutablePointer<Float>
    private let captureR: UnsafeMutablePointer<Float>
    private let captureCapacity: Int
    private var rollRecorded = 0, rollLength = 0, rollPosition = 0
    private var rollBeats: Double = 0

    // Stretch: continuous capture, a slow read head, two overlapping grains.
    private var stretchActive = false
    private var stretchWrite = 0
    private var stretchRead: Double = 0
    private var grainStartA: Double = 0, grainStartB: Double = 0
    private var grainAgeA = 0, grainAgeB = 0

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
        shifterA = PitchShifter(sampleRate: sampleRate, windowSeconds: 0.05)
        shifterB = PitchShifter(sampleRate: sampleRate, windowSeconds: 0.05)
        captureCapacity = Int(sampleRate * 8)
        captureL = .allocate(capacity: captureCapacity)
        captureR = .allocate(capacity: captureCapacity)
        captureL.initialize(repeating: 0, count: captureCapacity)
        captureR.initialize(repeating: 0, count: captureCapacity)
        phaserL.initialize(repeating: 0, count: 6)
        phaserR.initialize(repeating: 0, count: 6)
    }

    deinit {
        captureL.deallocate()
        captureR.deallocate()
        phaserL.deallocate()
        phaserR.deallocate()
    }

    private func reset() {
        delay.clear(); flange.clear(); reverb.clear()
        shifterA.clear(); shifterB.clear()
        feedbackFilter.reset()
        for i in 0..<6 { phaserL[i] = 0; phaserR[i] = 0 }
        phaserFeedbackL = 0; phaserFeedbackR = 0
        rollState = .idle
        stretchActive = false
        onGain.reset(0)
        transGain = 1
    }

    /// `on` is passed separately so the same parameters can drive several
    /// processors with only the targeted ones switched on.
    func process(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frames n: Int,
                 params: BeatFXParams, on: Bool) {
        if params.type != type {
            type = params.type
            reset()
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
                stretchActive = false
                return
            }
        }

        // Starting from silence: jump straight to the right delay time instead
        // of gliding there (which would bend the pitch of the first repeats).
        if onGain.value < 0.0005 && quietSamples > Int(sampleRate * 0.5) {
            delayTime.reset(min(span, delay.maxDelay))
            spiralTime.reset(min(span, delay.maxDelay))
        }

        let fs = Float(sampleRate)
        var peak: Float = 0

        // Per-block settings.
        switch type {
        case .echo: feedbackFilter.set(cutoff: 8_500, q: 0.7, sampleRate: fs)
        case .lowCutEcho: feedbackFilter.set(cutoff: 500, q: 0.7, sampleRate: fs)
        case .mtDelay: feedbackFilter.set(cutoff: 7_000, q: 0.7, sampleRate: fs)
        case .spiral: feedbackFilter.set(cutoff: 6_000, q: 0.8, sampleRate: fs)
        case .reverb: reverb.set(room: Float(clamp(0.5 + 0.47 * beats, 0.5, 0.97)), damping: 0.3)
        default: break
        }

        for i in 0..<n {
            let g = onGain.next(switchedOn ? 1 : 0)
            let lv = level.next(clamp(params.level, 0, 1))
            beatPosition += beatAdvance
            let l = left[i], r = right[i]
            var outL = l, outR = r

            switch type {
            case .echo, .lowCutEcho:
                let d = delayTime.next(min(span, delay.maxDelay))
                let (dl, dr) = delay.read(d)
                let feedback = 0.5 + 0.22 * lv
                if type == .echo {
                    let fl = feedbackFilter.tick(dl, left: true).lp, fr = feedbackFilter.tick(dr, left: false).lp
                    delay.push(softClip(l * g + fl * feedback), softClip(r * g + fr * feedback))
                } else {
                    // High-pass what goes into the echo, so every repeat is free of bass.
                    let hl = feedbackFilter.tick(l * g + dl * feedback, left: true).hp
                    let hr = feedbackFilter.tick(r * g + dr * feedback, left: false).hp
                    delay.push(softClip(hl), softClip(hr))
                }
                outL = l * (1 - 0.25 * lv * g) + dl * lv
                outR = r * (1 - 0.25 * lv * g) + dr * lv
                peak = max(peak, abs(dl), abs(dr))

            case .mtDelay:
                // Four taps across the beat length, alternating sides, light feedback.
                let d = delayTime.next(min(span, delay.maxDelay))
                let (t1l, _) = delay.read(d * 0.25)
                let (_, t2r) = delay.read(d * 0.5)
                let (t3l, _) = delay.read(d * 0.75)
                let (t4l, t4r) = delay.read(d)
                let wetL = t1l * 0.7 + t3l * 0.5 + t4l * 0.55
                let wetR = t2r * 0.6 + t4r * 0.55
                let fl = feedbackFilter.tick(t4l, left: true).lp, fr = feedbackFilter.tick(t4r, left: false).lp
                delay.push(softClip(l * g + fl * 0.35), softClip(r * g + fr * 0.35))
                outL = l * (1 - 0.25 * lv * g) + wetL * lv
                outR = r * (1 - 0.25 * lv * g) + wetR * lv
                peak = max(peak, abs(wetL), abs(wetR))

            case .spiral:
                // High-feedback echo whose time glides slowly, so changing the
                // beat bends the pitch of the repeats.
                let d = spiralTime.next(min(span, delay.maxDelay))
                let (dl, dr) = delay.read(d)
                let feedback = 0.8 + 0.12 * lv
                let fl = feedbackFilter.tick(dl, left: true).lp, fr = feedbackFilter.tick(dr, left: false).lp
                delay.push(softClip(l * g * 0.8 + fl * feedback), softClip(r * g * 0.8 + fr * feedback))
                outL = l + dl * lv * 0.7
                outR = r + dr * lv * 0.7
                peak = max(peak, abs(dl), abs(dr))

            case .reverb:
                let (wl, wr) = reverb.tick(l * g, r * g)
                outL = l * (1 - 0.2 * lv * g) + wl * 0.8 * lv
                outR = r * (1 - 0.2 * lv * g) + wr * 0.8 * lv
                peak = max(peak, abs(wl), abs(wr))

            case .trans:
                // Gate on for the first half of each beat division.
                let position = beatPosition / beats
                let open = position - floor(position) < 0.5
                let target: Float = open ? 1 : 1 - lv
                transGain += (target - transGain) * 0.03
                let gain = 1 - (1 - transGain) * g
                outL = l * gain
                outR = r * gain

            case .flanger:
                let (wl, wr) = flanger(l, r, phase: beatPosition / beats, feedback: 0.6, fs: fs)
                let mix = g * lv
                outL = l + (wl - l) * mix
                outR = r + (wr - r) * mix

            case .phaser:
                let (wl, wr) = phaser(l, r, phase: beatPosition / beats, stages: 6, fs: fs)
                let mix = g * lv
                outL = l + (wl - l) * mix
                outR = r + (wr - r) * mix

            case .enigmaJet:
                // Flanger into a counter-swept phaser: a dense, jet-like sweep.
                let phase = beatPosition / beats
                let (fl, fr) = flanger(l, r, phase: phase, feedback: 0.72, fs: fs)
                var (wl, wr) = phaser(fl, fr, phase: phase + 0.5, stages: 4, fs: fs)
                wl *= 0.85; wr *= 0.85  // the double resonance runs hot
                let mix = g * lv
                outL = l + (wl - l) * mix
                outR = r + (wr - r) * mix

            case .roll, .slipRoll:
                (outL, outR) = roll(l, r, g: g, lv: lv, span: span, beats: beats)

            case .stretch:
                (outL, outR) = stretch(l, r, g: g, lv: lv, grain: span)

            case .mobiusSaw:
                // Two shifters half a cycle apart, each faded out where its
                // pitch wraps from +1 octave back to 0: the sum keeps rising
                // forever (a Shepard tone).
                var pa = Float((beatPosition / beats).truncatingRemainder(dividingBy: 1))
                if pa < 0 { pa += 1 }
                var pb = pa + 0.5
                if pb >= 1 { pb -= 1 }
                let (al, ar) = shifterA.tick(l, r, ratio: powf(2, pa))
                let (bl, br) = shifterB.tick(l, r, ratio: powf(2, pb))
                let ga = sinf(.pi * pa), gb = sinf(.pi * pb)
                let wl = al * ga + bl * gb, wr = ar * ga + br * gb
                let mix = g * lv
                outL = l + (wl - l) * mix
                outR = r + (wr - r) * mix

            case .mobiusTriangle:
                var p = Float((beatPosition / beats).truncatingRemainder(dividingBy: 1))
                if p < 0 { p += 1 }
                let triangle = 1 - abs(2 * p - 1)
                let (wl, wr) = shifterA.tick(l, r, ratio: powf(2, triangle))
                let mix = g * lv
                outL = l + (wl - l) * mix
                outR = r + (wr - r) * mix
            }

            left[i] = outL
            right[i] = outR
        }

        feedbackFilter.sanitize()
        if !switchedOn && peak < 0.00003 {
            quietSamples += n
        } else {
            quietSamples = 0
        }
    }

    // MARK: Modulation effects

    @inline(__always)
    private func flanger(_ l: Float, _ r: Float, phase: Double, feedback: Float, fs: Float) -> (Float, Float) {
        let lfoL = Float(sin(2 * .pi * phase))
        let lfoR = Float(sin(2 * .pi * (phase + 0.25)))
        let dL = (0.0004 + 0.0045 * (0.5 + 0.5 * lfoL)) * fs
        let dR = (0.0004 + 0.0045 * (0.5 + 0.5 * lfoR)) * fs
        let (fl, _) = flange.read(dL)
        let (_, fr) = flange.read(dR)
        flange.push(softClip(l + fl * feedback), softClip(r + fr * feedback))
        return ((l + fl) * 0.55, (r + fr) * 0.55)
    }

    @inline(__always)
    private func phaser(_ l: Float, _ r: Float, phase: Double, stages: Int, fs: Float) -> (Float, Float) {
        let lfo = Float(sin(2 * .pi * phase))
        let fc = 300 * powf(20, 0.5 + 0.5 * lfo)
        let t = tanf(Float.pi * min(fc, fs * 0.45) / fs)
        let a = (t - 1) / (t + 1)
        var yl = l + phaserFeedbackL * 0.55
        var yr = r + phaserFeedbackR * 0.55
        for s in 0..<stages {
            let ol = a * yl + phaserL[s]; phaserL[s] = yl - a * ol; yl = ol
            let or = a * yr + phaserR[s]; phaserR[s] = yr - a * or; yr = or
        }
        phaserFeedbackL = softClip(yl)
        phaserFeedbackR = softClip(yr)
        return ((l + yl) * 0.55, (r + yr) * 0.55)
    }

    // MARK: Roll / slip roll

    @inline(__always)
    private func roll(_ l: Float, _ r: Float, g: Float, lv: Float, span: Float, beats: Double) -> (Float, Float) {
        let wanted = clamp(Int(span), 256, captureCapacity)
        switch rollState {
        case .idle:
            guard g > 0.001 else { return (l, r) }
            rollState = .recording
            rollRecorded = 0
            rollBeats = beats
            fallthrough
        case .recording:
            captureL[rollRecorded] = l
            captureR[rollRecorded] = r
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
            if beats != rollBeats {
                rollBeats = beats
                if type == .slipRoll || wanted > rollRecorded {
                    // SLIP ROLL re-captures from now; ROLL only re-captures if the slice must grow.
                    rollState = .recording
                    rollRecorded = 0
                    return (l, r)
                }
                rollLength = wanted
                rollPosition %= rollLength
            }
            // Short fades at the loop seam to avoid clicks.
            let edge = min(Float(rollPosition), Float(rollLength - 1 - rollPosition))
            let window = min(1, edge / 48)
            let pl = captureL[rollPosition] * window, pr = captureR[rollPosition] * window
            rollPosition += 1
            if rollPosition >= rollLength { rollPosition = 0 }
            let mix = g * max(lv, 0.05)
            return (l + (pl - l) * mix, r + (pr - r) * mix)
        }
    }

    // MARK: Stretch

    /// Granular time-stretch: the input keeps being captured, a read head
    /// moves through it slower than real time (DEPTH sets how much slower),
    /// and two overlapping Hann-windowed grains replay from the read head at
    /// normal speed. Short grains give the grainy 90s jungle timestretch sound.
    @inline(__always)
    private func stretch(_ l: Float, _ r: Float, g: Float, lv: Float, grain: Float) -> (Float, Float) {
        let capacity = captureCapacity
        let grainLength = Int(clamp(grain, 256, Float(sampleRate) * 0.5))
        if !stretchActive {
            guard g > 0.001 else { return (l, r) }
            stretchActive = true
            stretchWrite = 0
            stretchRead = 0
            // Grain B starts half a grain "earlier" so both read audio that exists.
            grainStartA = 0; grainStartB = Double(capacity - grainLength / 2)
            grainAgeA = 0; grainAgeB = grainLength / 2
        }
        captureL[stretchWrite] = l
        captureR[stretchWrite] = r
        stretchWrite = (stretchWrite + 1) % capacity

        stretchRead += Double(1 - 0.85 * lv)
        if stretchRead >= Double(capacity) { stretchRead -= Double(capacity) }
        // Never let the read head fall out of the buffer.
        var lag = Double(stretchWrite) - stretchRead
        if lag < 0 { lag += Double(capacity) }
        if lag > Double(capacity - 2 * grainLength) {
            stretchRead = Double(stretchWrite - grainLength)
            if stretchRead < 0 { stretchRead += Double(capacity) }
        }

        // A grain that started near the write head can't read ahead of it:
        // grains replay at normal speed from a read head that's behind.
        let windowScale = 2 * Float.pi / Float(grainLength)
        let ia = (Int(grainStartA) + grainAgeA) % capacity
        let ib = (Int(grainStartB) + grainAgeB) % capacity
        let wa = 0.5 - 0.5 * cosf(windowScale * Float(grainAgeA))
        let wb = 0.5 - 0.5 * cosf(windowScale * Float(grainAgeB))
        let wl = captureL[ia] * wa + captureL[ib] * wb
        let wr = captureR[ia] * wa + captureR[ib] * wb
        grainAgeA += 1
        grainAgeB += 1
        if grainAgeA >= grainLength { grainAgeA = 0; grainStartA = stretchRead }
        if grainAgeB >= grainLength { grainAgeB = 0; grainStartB = stretchRead }

        if g < 0.001 { stretchActive = false }
        return (l + (wl - l) * g, r + (wr - r) * g)
    }
}
