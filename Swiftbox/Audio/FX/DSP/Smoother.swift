import Foundation

/// One-pole smoother: `value` glides toward `target` with time constant `seconds`.
struct Smoother {
    /// The current (smoothed) value.
    var value: Float
    private var coefficient: Float

    /// Starts at `value`; `seconds` is the time constant (63 % of the way there).
    init(_ value: Float, seconds: Double, sampleRate: Double) {
        self.value = value
        coefficient = Float(exp(-1 / (max(seconds, 1e-5) * sampleRate)))
    }

    /// One sample on toward `target`.
    @inline(__always)
    mutating func next(_ target: Float) -> Float {
        value = target + (value - target) * coefficient
        return value
    }

    /// Jumps straight to `newValue`.
    mutating func reset(_ newValue: Float) { value = newValue }
}
