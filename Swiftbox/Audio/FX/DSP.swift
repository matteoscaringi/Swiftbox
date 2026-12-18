import Foundation

// Real-time DSP building blocks for Color FX and Beat FX.
//
// Everything here runs on the audio thread: buffers are allocated up front,
// nothing allocates, locks or calls into Objective-C while processing.

@inline(__always) func clamp<T: Comparable>(_ x: T, _ lo: T, _ hi: T) -> T { min(hi, max(lo, x)) }

/// One-pole smoother: `value` glides toward `target` with time constant `seconds`.
struct Smoother {
    var value: Float
    private var coefficient: Float

    init(_ value: Float, seconds: Double, sampleRate: Double) {
        self.value = value
        coefficient = Float(exp(-1 / (max(seconds, 1e-5) * sampleRate)))
    }

    @inline(__always) mutating func next(_ target: Float) -> Float {
        value = target + (value - target) * coefficient
        return value
    }

    mutating func reset(_ to: Float) { value = to }
}

/// Topology-preserving state-variable filter (Andrew Simper / Cytomic), stereo.
/// Stable under fast cutoff modulation, which DJ filters need.
struct StereoSVF {
    private var a1: Float = 1, a2: Float = 0, a3: Float = 0, k: Float = 1.41
    private var l1: Float = 0, l2: Float = 0, r1: Float = 0, r2: Float = 0

    mutating func set(cutoff: Float, q: Float, sampleRate: Float) {
        let fc = clamp(cutoff, 10, sampleRate * 0.49)
        let g = tanf(Float.pi * fc / sampleRate)
        k = 1 / max(q, 0.05)
        a1 = 1 / (1 + g * (g + k))
        a2 = g * a1
        a3 = g * a2
    }

    mutating func reset() { l1 = 0; l2 = 0; r1 = 0; r2 = 0 }

    /// Returns (low, band, high) for one channel. `left` picks the state.
    @inline(__always) mutating func tick(_ x: Float, left: Bool) -> (lp: Float, bp: Float, hp: Float) {
        if left {
            let v3 = x - l2
            let v1 = a1 * l1 + a2 * v3
            let v2 = l2 + a2 * l1 + a3 * v3
            l1 = 2 * v1 - l1
            l2 = 2 * v2 - l2
            return (v2, v1, x - k * v1 - v2)
        } else {
            let v3 = x - r2
            let v1 = a1 * r1 + a2 * v3
            let v2 = r2 + a2 * r1 + a3 * v3
            r1 = 2 * v1 - r1
            r2 = 2 * v2 - r2
            return (v2, v1, x - k * v1 - v2)
        }
    }

    /// Flushes denormals and recovers from any blow-up.
    mutating func sanitize() {
        if !(l1.isFinite && l2.isFinite && r1.isFinite && r2.isFinite) { reset() }
        if abs(l1) < 1e-15 { l1 = 0 }
        if abs(l2) < 1e-15 { l2 = 0 }
        if abs(r1) < 1e-15 { r1 = 0 }
        if abs(r2) < 1e-15 { r2 = 0 }
    }
}

/// Stereo delay line with fractional (linearly interpolated) reads.
final class DelayLine {
    let capacity: Int
    private let mask: Int
    private let left: UnsafeMutablePointer<Float>
    private let right: UnsafeMutablePointer<Float>
    private var write = 0

    init(maxSeconds: Double, sampleRate: Double) {
        var size = 1
        while size < Int(maxSeconds * sampleRate) + 4 { size <<= 1 }
        capacity = size
        mask = size - 1
        left = .allocate(capacity: size)
        right = .allocate(capacity: size)
        left.initialize(repeating: 0, count: size)
        right.initialize(repeating: 0, count: size)
    }

    deinit {
        left.deallocate()
        right.deallocate()
    }

    var maxDelay: Float { Float(capacity - 4) }

    func clear() {
        left.update(repeating: 0, count: capacity)
        right.update(repeating: 0, count: capacity)
    }

    @inline(__always) func read(_ delay: Float) -> (Float, Float) {
        let d = clamp(delay, 1, maxDelay)
        let whole = Int(d)
        let frac = d - Float(whole)
        let i0 = (write - whole) & mask
        let i1 = (i0 - 1) & mask
        return (left[i0] + (left[i1] - left[i0]) * frac,
                right[i0] + (right[i1] - right[i0]) * frac)
    }

    /// Writes one frame and advances. Call after reading for this frame.
    @inline(__always) func push(_ l: Float, _ r: Float) {
        write = (write + 1) & mask
        left[write] = l
        right[write] = r
    }
}

/// Freeverb (Jezar at Dreampoint, public domain), stereo, tuned for any sample rate.
final class Reverb {
    private struct Comb {
        var buffer: UnsafeMutablePointer<Float>
        var size: Int
        var index = 0
        var store: Float = 0
    }

    private struct Allpass {
        var buffer: UnsafeMutablePointer<Float>
        var size: Int
        var index = 0
    }

    private static let combCount = 8, allpassCount = 4
    private let combs: UnsafeMutablePointer<Comb>      // 0..<8 left, 8..<16 right
    private let allpasses: UnsafeMutablePointer<Allpass> // 0..<4 left, 4..<8 right
    private var feedback: Float = 0.84
    private var damp1: Float = 0.2, damp2: Float = 0.8

    init(sampleRate: Double) {
        let scale = sampleRate / 44_100
        let combTuning = [1116, 1188, 1277, 1356, 1422, 1491, 1557, 1617]
        let allpassTuning = [556, 441, 341, 225]
        let spread = 23
        func buffer(_ n: Int) -> UnsafeMutablePointer<Float> {
            let p = UnsafeMutablePointer<Float>.allocate(capacity: n)
            p.initialize(repeating: 0, count: n)
            return p
        }
        combs = .allocate(capacity: Self.combCount * 2)
        allpasses = .allocate(capacity: Self.allpassCount * 2)
        for (i, t) in combTuning.enumerated() {
            let l = max(1, Int(Double(t) * scale)), r = max(1, Int(Double(t + spread) * scale))
            (combs + i).initialize(to: Comb(buffer: buffer(l), size: l))
            (combs + Self.combCount + i).initialize(to: Comb(buffer: buffer(r), size: r))
        }
        for (i, t) in allpassTuning.enumerated() {
            let l = max(1, Int(Double(t) * scale)), r = max(1, Int(Double(t + spread) * scale))
            (allpasses + i).initialize(to: Allpass(buffer: buffer(l), size: l))
            (allpasses + Self.allpassCount + i).initialize(to: Allpass(buffer: buffer(r), size: r))
        }
    }

    deinit {
        for i in 0..<Self.combCount * 2 { combs[i].buffer.deallocate() }
        for i in 0..<Self.allpassCount * 2 { allpasses[i].buffer.deallocate() }
        combs.deinitialize(count: Self.combCount * 2).deallocate()
        allpasses.deinitialize(count: Self.allpassCount * 2).deallocate()
    }

    /// room 0…1 (decay), damping 0…1 (high-frequency absorption).
    func set(room: Float, damping: Float) {
        feedback = 0.7 + 0.28 * clamp(room, 0, 1)
        damp1 = 0.4 * clamp(damping, 0, 1)
        damp2 = 1 - damp1
    }

    func clear() {
        for i in 0..<Self.combCount * 2 {
            combs[i].buffer.update(repeating: 0, count: combs[i].size)
            combs[i].store = 0
        }
        for i in 0..<Self.allpassCount * 2 {
            allpasses[i].buffer.update(repeating: 0, count: allpasses[i].size)
        }
    }

    /// Wet output only.
    @inline(__always) func tick(_ l: Float, _ r: Float) -> (Float, Float) {
        let input = (l + r) * 0.015
        var outL: Float = 0, outR: Float = 0
        for i in 0..<Self.combCount {
            outL += Self.comb(combs + i, input, feedback, damp1, damp2)
            outR += Self.comb(combs + Self.combCount + i, input, feedback, damp1, damp2)
        }
        for i in 0..<Self.allpassCount {
            outL = Self.allpass(allpasses + i, outL)
            outR = Self.allpass(allpasses + Self.allpassCount + i, outR)
        }
        return (outL, outR)
    }

    @inline(__always) private static func comb(_ c: UnsafeMutablePointer<Comb>, _ input: Float, _ fb: Float, _ d1: Float, _ d2: Float) -> Float {
        let out = c.pointee.buffer[c.pointee.index]
        var store = out * d2 + c.pointee.store * d1
        if abs(store) < 1e-15 { store = 0 }
        c.pointee.store = store
        c.pointee.buffer[c.pointee.index] = input + store * fb
        c.pointee.index += 1
        if c.pointee.index >= c.pointee.size { c.pointee.index = 0 }
        return out
    }

    @inline(__always) private static func allpass(_ a: UnsafeMutablePointer<Allpass>, _ input: Float) -> Float {
        let buffered = a.pointee.buffer[a.pointee.index]
        a.pointee.buffer[a.pointee.index] = input + buffered * 0.5
        a.pointee.index += 1
        if a.pointee.index >= a.pointee.size { a.pointee.index = 0 }
        return buffered - input
    }
}

/// Fast white noise (xorshift32), −1…1.
struct NoiseSource {
    private var state: UInt32 = 0x9E37_79B9

    @inline(__always) mutating func next() -> Float {
        state ^= state << 13
        state ^= state >> 17
        state ^= state << 5
        return Float(Int32(bitPattern: state)) / Float(Int32.max)
    }
}

/// Soft clip that keeps feedback loops bounded.
@inline(__always) func softClip(_ x: Float) -> Float {
    if x > 1.5 { return 1 }
    if x < -1.5 { return -1 }
    return x - x * x * x * (4.0 / 27.0)
}

/// Delay-line pitch shifter: two read taps sweep through a short window at the
/// rate that gives the wanted pitch, crossfaded with sine windows (constant
/// power). Cheap and click-free; the classic "DJ mixer" pitch sound.
final class PitchShifter {
    private let line: DelayLine
    private var phase: Float = 0
    var window: Float

    init(sampleRate: Double, windowSeconds: Double = 0.06) {
        line = DelayLine(maxSeconds: 0.25, sampleRate: sampleRate)
        window = Float(windowSeconds * sampleRate)
    }

    func clear() {
        line.clear()
        phase = 0
    }

    /// `ratio` = 2^(semitones/12). Returns the shifted (wet) signal.
    @inline(__always) func tick(_ l: Float, _ r: Float, ratio: Float) -> (Float, Float) {
        phase += (1 - ratio) / window
        phase -= floorf(phase)
        var other = phase + 0.5
        if other >= 1 { other -= 1 }
        let (al, ar) = line.read(2 + phase * window)
        let (bl, br) = line.read(2 + other * window)
        let ga = sinf(.pi * phase), gb = sinf(.pi * other)
        line.push(l, r)
        return (al * ga + bl * gb, ar * ga + br * gb)
    }
}
