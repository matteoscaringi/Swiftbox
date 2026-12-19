import Foundation

/// Topology-preserving state-variable filter (Andrew Simper / Cytomic), stereo.
/// Stable under fast cutoff modulation, which DJ filters need.
///
/// The maths follows Simper's paper "Linear Trapezoidal Integrated SVF"
/// (cytomic.com); `a1`–`a3` are the paper's coefficient names, kept so the
/// two can be compared.
struct StereoSVF {
    /// The filter's three outputs for one sample.
    struct Output {
        let lowPass: Float
        let bandPass: Float
        let highPass: Float
    }

    /// The coefficients for the cutoff and resonance last set.
    private struct Coefficients {
        var a1: Float = 1
        var a2: Float = 0
        var a3: Float = 0
        /// 1 / Q: how much the filter's resonance is damped.
        var damping: Float = 1.41
    }

    /// The coefficients in use.
    private var coefficients = Coefficients()
    /// Each channel's two integrator states (the paper's `ic1eq`, `ic2eq`).
    private var leftState1: Float = 0
    private var leftState2: Float = 0
    private var rightState1: Float = 0
    private var rightState2: Float = 0

    /// Sets the cutoff (Hz) and resonance (`q`).
    mutating func set(cutoff: Float, q: Float, sampleRate: Float) {
        let frequency = clamp(cutoff, 10, sampleRate * 0.49)
        let gain = tanf(Float.pi * frequency / sampleRate)
        let damping = 1 / max(q, 0.05)
        let a1 = 1 / (1 + gain * (gain + damping))
        let a2 = gain * a1
        coefficients = Coefficients(a1: a1, a2: a2, a3: gain * a2, damping: damping)
    }

    /// Clears the filter's memory.
    mutating func reset() {
        leftState1 = 0
        leftState2 = 0
        rightState1 = 0
        rightState2 = 0
    }

    /// Filters one sample of one channel. `left` picks which channel's state to use.
    @inline(__always)
    mutating func tick(_ input: Float, left: Bool) -> Output {
        if left {
            return Self.step(input, &leftState1, &leftState2, coefficients)
        } else {
            return Self.step(input, &rightState1, &rightState2, coefficients)
        }
    }

    /// One step of the filter for one channel's state.
    @inline(__always)
    private static func step(
        _ input: Float,
        _ state1: inout Float,
        _ state2: inout Float,
        _ coefficients: Coefficients,
    ) -> Output {
        let difference = input - state2
        let bandPass = coefficients.a1 * state1 + coefficients.a2 * difference
        let lowPass = state2 + coefficients.a2 * state1 + coefficients.a3 * difference
        state1 = 2 * bandPass - state1
        state2 = 2 * lowPass - state2
        let highPass = input - coefficients.damping * bandPass - lowPass
        return Output(lowPass: lowPass, bandPass: bandPass, highPass: highPass)
    }

    /// Flushes denormals and recovers from any blow-up.
    mutating func sanitize() {
        if !(leftState1.isFinite && leftState2.isFinite && rightState1.isFinite && rightState2.isFinite) {
            reset()
        }
        // Values this small are inaudible, and slow on the CPU as denormals.
        if abs(leftState1) < 1e-15 { leftState1 = 0 }
        if abs(leftState2) < 1e-15 { leftState2 = 0 }
        if abs(rightState1) < 1e-15 { rightState1 = 0 }
        if abs(rightState2) < 1e-15 { rightState2 = 0 }
    }
}
