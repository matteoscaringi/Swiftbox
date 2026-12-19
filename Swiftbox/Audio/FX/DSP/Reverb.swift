import Foundation

/// Freeverb (Jezar at Dreampoint, public domain), stereo, tuned for any sample rate.
final class Reverb {
    /// A feedback comb filter with a low-pass in its loop (Freeverb's
    /// "lowpass-feedback comb").
    private struct Comb {
        var buffer: UnsafeMutablePointer<Float>
        var size: Int
        var index = 0
        /// The loop's low-pass filter state.
        var filterStore: Float = 0
    }

    /// A Schroeder all-pass filter, which diffuses the combs' echoes.
    private struct Allpass {
        var buffer: UnsafeMutablePointer<Float>
        var size: Int
        var index = 0
    }

    /// Freeverb's eight combs and four all-passes per channel.
    private static let combCount = 8
    private static let allpassCount = 4
    /// 0..<8 left, 8..<16 right.
    private let combs: UnsafeMutablePointer<Comb>
    /// 0..<4 left, 4..<8 right.
    private let allpasses: UnsafeMutablePointer<Allpass>
    /// The combs' feedback (room size): 0.7 + 0.28 × room, so 0.84 is Freeverb's
    /// default room of 0.5.
    private var feedback: Float = 0.84
    /// How much of the comb loop's previous value the low-pass keeps (high-frequency damping).
    private var damping: Float = 0.2
    /// 1 − `damping`.
    private var undamped: Float = 0.8

    /// A reverb with Freeverb's delay lengths scaled to this sample rate.
    init(sampleRate: Double) {
        let scale = sampleRate / 44_100
        // Freeverb's delay lengths at 44.1 kHz; the right channel's are 23 samples longer.
        let combLengths = [1116, 1188, 1277, 1356, 1422, 1491, 1557, 1617]
        let allpassLengths = [556, 441, 341, 225]
        let stereoSpread = 23
        /// A new silent buffer of `count` samples.
        func silentBuffer(_ count: Int) -> UnsafeMutablePointer<Float> {
            let buffer = UnsafeMutablePointer<Float>.allocate(capacity: count)
            buffer.initialize(repeating: 0, count: count)
            return buffer
        }
        combs = .allocate(capacity: Self.combCount * 2)
        allpasses = .allocate(capacity: Self.allpassCount * 2)
        for (index, length) in combLengths.enumerated() {
            let leftLength = max(1, Int(Double(length) * scale))
            let rightLength = max(1, Int(Double(length + stereoSpread) * scale))
            (combs + index).initialize(to: Comb(buffer: silentBuffer(leftLength), size: leftLength))
            (combs + Self.combCount + index).initialize(
                to: Comb(buffer: silentBuffer(rightLength), size: rightLength)
            )
        }
        for (index, length) in allpassLengths.enumerated() {
            let leftLength = max(1, Int(Double(length) * scale))
            let rightLength = max(1, Int(Double(length + stereoSpread) * scale))
            (allpasses + index).initialize(to: Allpass(buffer: silentBuffer(leftLength), size: leftLength))
            (allpasses + Self.allpassCount + index).initialize(
                to: Allpass(buffer: silentBuffer(rightLength), size: rightLength)
            )
        }
    }

    deinit {
        for index in 0..<Self.combCount * 2 { combs[index].buffer.deallocate() }
        for index in 0..<Self.allpassCount * 2 { allpasses[index].buffer.deallocate() }
        combs.deinitialize(count: Self.combCount * 2).deallocate()
        allpasses.deinitialize(count: Self.allpassCount * 2).deallocate()
    }

    /// Sets the room size, 0…1 (how long it decays), and the damping, 0…1
    /// (how much high frequency is absorbed). Freeverb's scaling.
    func set(room: Float, damping newDamping: Float) {
        feedback = 0.7 + 0.28 * clamp(room, 0, 1)
        damping = 0.4 * clamp(newDamping, 0, 1)
        undamped = 1 - damping
    }

    /// Silences the reverb's tail.
    func clear() {
        for index in 0..<Self.combCount * 2 {
            combs[index].buffer.update(repeating: 0, count: combs[index].size)
            combs[index].filterStore = 0
        }
        for index in 0..<Self.allpassCount * 2 {
            allpasses[index].buffer.update(repeating: 0, count: allpasses[index].size)
        }
    }

    /// One stereo sample through the reverb. Returns the wet signal only.
    @inline(__always)
    func tick(_ inputLeft: Float, _ inputRight: Float) -> (Float, Float) {
        // Freeverb feeds the combs a mono mix at its fixed input gain (0.015).
        let input = (inputLeft + inputRight) * 0.015
        var outputLeft: Float = 0
        var outputRight: Float = 0
        for index in 0..<Self.combCount {
            outputLeft += Self.comb(combs + index, input, feedback, damping, undamped)
            outputRight += Self.comb(combs + Self.combCount + index, input, feedback, damping, undamped)
        }
        for index in 0..<Self.allpassCount {
            outputLeft = Self.allpass(allpasses + index, outputLeft)
            outputRight = Self.allpass(allpasses + Self.allpassCount + index, outputRight)
        }
        return (outputLeft, outputRight)
    }

    /// One sample through a comb filter.
    @inline(__always)
    private static func comb(
        _ comb: UnsafeMutablePointer<Comb>,
        _ input: Float,
        _ feedback: Float,
        _ damping: Float,
        _ undamped: Float,
    ) -> Float {
        let output = comb.pointee.buffer[comb.pointee.index]
        var filterStore = output * undamped + comb.pointee.filterStore * damping
        if abs(filterStore) < 1e-15 { filterStore = 0 }  // flush denormals
        comb.pointee.filterStore = filterStore
        comb.pointee.buffer[comb.pointee.index] = input + filterStore * feedback
        comb.pointee.index += 1
        if comb.pointee.index >= comb.pointee.size { comb.pointee.index = 0 }
        return output
    }

    /// One sample through an all-pass filter (Freeverb's fixed feedback, 0.5).
    @inline(__always)
    private static func allpass(_ allpass: UnsafeMutablePointer<Allpass>, _ input: Float) -> Float {
        let buffered = allpass.pointee.buffer[allpass.pointee.index]
        allpass.pointee.buffer[allpass.pointee.index] = input + buffered * 0.5
        allpass.pointee.index += 1
        if allpass.pointee.index >= allpass.pointee.size { allpass.pointee.index = 0 }
        return buffered - input
    }
}
