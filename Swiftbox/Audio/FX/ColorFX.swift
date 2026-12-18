import Foundation

/// One deck's Color FX, processed in place on the deck's audio.
///
/// The knob value (`amount`, −1…1) is smoothed per sample, and filter
/// coefficients are recomputed every 16 samples, so sweeping the knob is
/// click-free. Reverb and echo tails keep ringing after the knob returns to
/// the centre, then processing stops once they've died away.
final class ColorFXProcessor {
    private let sampleRate: Float
    private var amount: Smoother
    private var parameter: Smoother
    private var type: ColorFXType = .filter

    private var filter = StereoSVF()          // main filter (FILTER, NOISE, CRUSH, SWEEP band-pass)
    private var wetFilter = StereoSVF()       // reverb / echo colouring
    private let reverb: Reverb
    private let echo: DelayLine
    private var echoTime: Smoother
    private var noise = NoiseSource()
    private var crushHoldL: Float = 0, crushHoldR: Float = 0, crushCounter: Float = 0
    private var gateEnvelope: Float = 0, gatePeak: Float = 0, gateGain: Float = 1
    /// Which side the knob was last turned to; tails keep their colour at the centre.
    private var negative = false

    /// Samples since the effect last had anything to do. Used to stop processing.
    private var idleSamples = Int.max / 2
    private let tailSamples: Int

    init(sampleRate: Double) {
        self.sampleRate = Float(sampleRate)
        amount = Smoother(0, seconds: 0.012, sampleRate: sampleRate)
        parameter = Smoother(0.5, seconds: 0.05, sampleRate: sampleRate)
        echoTime = Smoother(Float(sampleRate * 0.375), seconds: 0.25, sampleRate: sampleRate)
        reverb = Reverb(sampleRate: sampleRate)
        echo = DelayLine(maxSeconds: 3, sampleRate: sampleRate)
        tailSamples = Int(sampleRate * 12)
    }

    func process(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frames n: Int, params: ColorFXParams) {
        let target = params.enabled ? clamp(params.amount, -1, 1) : 0

        if params.type != type {
            // New effect: start from the centre and clear old state, so nothing leaks across.
            type = params.type
            amount.reset(0)
            filter.reset(); wetFilter.reset()
            reverb.clear(); echo.clear()
            gateGain = 1
            idleSamples = Int.max / 2
        }

        // Nothing to do: knob centred, no tail ringing.
        let active = abs(target) > 0.002 || abs(amount.value) > 0.002
        if active {
            idleSamples = 0
        } else {
            let tailLength = (type == .space || type == .dubEcho) ? tailSamples : 0
            if idleSamples > tailLength {
                amount.reset(0)
                return
            }
            idleSamples += n
        }

        let beatSamples = 60 / max(params.bpm, 40) * sampleRate
        let echoTarget = clamp(beatSamples * 0.75, 64, echo.maxDelay)

        var i = 0
        while i < n {
            let chunk = min(16, n - i)
            // Coefficients for this chunk from the smoothed knob.
            let a = amount.next(target)
            for _ in 1..<chunk { _ = amount.next(target) }
            let p = parameter.next(params.parameter)
            let x = abs(a)
            if a < -0.01 { negative = true } else if a > 0.01 { negative = false }
            let neg = negative
            configure(neg: neg, x: x, p: p)

            for j in i..<(i + chunk) {
                let (l, r) = processSample(left[j], right[j], neg: neg, x: x, p: p, echoTarget: echoTarget)
                left[j] = l
                right[j] = r
            }
            i += chunk
        }
        filter.sanitize()
        wetFilter.sanitize()
    }

    // MARK: Per-chunk coefficients

    private func configure(neg: Bool, x: Float, p: Float) {
        switch type {
        case .filter:
            let q = 0.707 + p * 2.5
            if neg {
                filter.set(cutoff: 20_000 * powf(0.004, x), q: q, sampleRate: sampleRate)      // → 80 Hz
            } else {
                filter.set(cutoff: 20 * powf(400, x), q: q, sampleRate: sampleRate)            // → 8 kHz
            }
        case .space:
            reverb.set(room: 0.55 + 0.4 * p + 0.05 * x, damping: 0.25)
            if neg {
                wetFilter.set(cutoff: 18_000 * powf(0.02, x), q: 0.8, sampleRate: sampleRate)  // → 360 Hz
            } else {
                wetFilter.set(cutoff: 20 * powf(120, x), q: 0.8, sampleRate: sampleRate)       // → 2.4 kHz
            }
        case .dubEcho:
            if neg {
                wetFilter.set(cutoff: 7_000 * powf(0.12, x), q: 0.9, sampleRate: sampleRate)   // → 840 Hz
            } else {
                wetFilter.set(cutoff: 120 * powf(25, x), q: 0.9, sampleRate: sampleRate)       // → 3 kHz
            }
        case .sweep:
            if !neg {
                filter.set(cutoff: 180 * powf(45, x), q: 1 + 5 * x + 2 * p, sampleRate: sampleRate)
            }
        case .noise:
            if neg {
                filter.set(cutoff: 18_000 * powf(0.03, x), q: 1.2, sampleRate: sampleRate)
            } else {
                filter.set(cutoff: 40 * powf(250, x), q: 1.2, sampleRate: sampleRate)
            }
        case .crush:
            if neg {
                filter.set(cutoff: 20_000 * powf(0.05, x * 0.8), q: 1, sampleRate: sampleRate)
            } else {
                filter.set(cutoff: 20 * powf(100, x * 0.8), q: 1, sampleRate: sampleRate)
            }
        }
    }

    // MARK: Per-sample processing

    @inline(__always)
    private func processSample(_ l: Float, _ r: Float, neg: Bool, x: Float, p: Float, echoTarget: Float) -> (Float, Float) {
        switch type {
        case .filter:
            let fl = filter.tick(l, left: true), fr = filter.tick(r, left: false)
            return neg ? (fl.lp, fr.lp) : (fl.hp, fr.hp)

        case .space:
            let send = x * x * 1.6
            var (wl, wr) = reverb.tick(l * send, r * send)
            let fl = wetFilter.tick(wl, left: true), fr = wetFilter.tick(wr, left: false)
            wl = neg ? fl.lp : fl.hp
            wr = neg ? fr.lp : fr.hp
            return (l + wl * 0.75, r + wr * 0.75)

        case .dubEcho:
            let delay = echoTime.next(echoTarget)
            let (dl, dr) = echo.read(delay)
            let feedback = 0.45 + 0.47 * x
            let fl = wetFilter.tick(dl, left: true), fr = wetFilter.tick(dr, left: false)
            let cl = neg ? fl.lp : fl.hp, cr = neg ? fr.lp : fr.hp
            let send = sqrtf(x)
            // Cross-feed a little for a wider, tape-like echo.
            echo.push(softClip(l * send + (cl * 0.8 + cr * 0.2) * feedback),
                      softClip(r * send + (cr * 0.8 + cl * 0.2) * feedback))
            return (l + cl, r + cr)

        case .sweep:
            if !neg {
                let fl = filter.tick(l, left: true), fr = filter.tick(r, left: false)
                let mix = min(1, x * 6)
                let gain: Float = 1 + x   // make up for the band-pass level drop
                return (l + (fl.bp * gain - l) * mix, r + (fr.bp * gain - r) * mix)
            } else {
                // Gate: follow the level, close quickly when it falls below a
                // threshold that rises as the knob turns, so only the hits remain.
                let level = max(abs(l), abs(r))
                gateEnvelope = level > gateEnvelope ? level : gateEnvelope * 0.9985
                gatePeak = level > gatePeak ? level : gatePeak * 0.99998
                let open = gateEnvelope > gatePeak * (0.15 + 0.75 * x)
                let targetGain: Float = open ? 1 : 1 - min(1, x * 1.4)
                gateGain += (targetGain - gateGain) * (open ? 0.08 : 0.004)
                return (l * gateGain, r * gateGain)
            }

        case .noise:
            let n = noise.next() * x * 0.18
            let fl = filter.tick(n, left: true), fr = filter.tick(n * 0.9 + noise.next() * x * 0.018, left: false)
            let nl = neg ? fl.lp : fl.hp, nr = neg ? fr.lp : fr.hp
            let duck = 1 - x * 0.25
            return (l * duck + nl, r * duck + nr)

        case .crush:
            // Sample-rate reduction (hold) and bit-depth reduction.
            let hold = 1 + 23 * x * x
            crushCounter += 1
            if crushCounter >= hold {
                crushCounter -= hold
                let levels = powf(2, 15 - 12 * x)
                crushHoldL = (l * levels).rounded() / levels
                crushHoldR = (r * levels).rounded() / levels
            }
            let mix = min(1, x * 5)
            let cl = l + (crushHoldL - l) * mix, cr = r + (crushHoldR - r) * mix
            let fl = filter.tick(cl, left: true), fr = filter.tick(cr, left: false)
            return neg ? (fl.lp, fr.lp) : (fl.hp, fr.hp)
        }
    }
}
