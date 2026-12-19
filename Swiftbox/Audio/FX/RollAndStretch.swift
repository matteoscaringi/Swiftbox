import Foundation

/// The Beat FX that replay captured audio: ROLL and SLIP ROLL (loop a slice)
/// and STRETCH (granular time-stretch). They share one 8-second capture buffer.
final class RollAndStretch {
    private let sampleRate: Double
    private let captureLeft: UnsafeMutablePointer<Float>
    private let captureRight: UnsafeMutablePointer<Float>
    private let captureCapacity: Int

    // Roll: records a slice, then loops it.
    /// Where ROLL is: not capturing, capturing the first loop, or replaying it.
    private enum RollState {
        case idle
        case recording
        case looping
    }
    private var rollState = RollState.idle
    private var rollRecorded = 0
    private var rollLength = 0
    private var rollPosition = 0
    private var rollBeats: Double = 0

    // Stretch: continuous capture, a slow read head, two overlapping grains.
    private var stretchActive = false
    private var stretchWriteIndex = 0
    private var stretchReadPosition: Double = 0
    private var grainStartA: Double = 0
    private var grainStartB: Double = 0
    private var grainAgeA = 0
    private var grainAgeB = 0

    /// Capture buffers for this sample rate, allocated here (never on the audio thread).
    init(sampleRate: Double) {
        self.sampleRate = sampleRate
        captureCapacity = Int(sampleRate * 8)  // 8 s
        captureLeft = .allocate(capacity: captureCapacity)
        captureRight = .allocate(capacity: captureCapacity)
        captureLeft.initialize(repeating: 0, count: captureCapacity)
        captureRight.initialize(repeating: 0, count: captureCapacity)
    }

    deinit {
        captureLeft.deallocate()
        captureRight.deallocate()
    }

    /// Stops rolling and stretching; the next switch-on captures afresh.
    func stop() {
        rollState = .idle
        stretchActive = false
    }

    // MARK: - Roll and slip roll

    /// ROLL and SLIP ROLL: records a slice the effect's length long when
    /// switched on, then loops it until switched off. With
    /// `recaptureOnBeatChange` (SLIP ROLL) a new beat length records a new
    /// slice; otherwise only a longer slice needs one.
    @inline(__always)
    func roll(_ sample: BeatFXSample, recaptureOnBeatChange: Bool) -> (Float, Float) {
        let inputLeft = sample.left
        let inputRight = sample.right
        let onRamp = sample.onRamp
        let depth = sample.depth
        let length = sample.length
        let beats = sample.beats
        let wanted = clamp(Int(length), 256, captureCapacity)
        switch rollState {
        case .idle:
            guard onRamp > 0.001 else { return (inputLeft, inputRight) }
            rollState = .recording
            rollRecorded = 0
            rollBeats = beats
            fallthrough
        case .recording:
            captureLeft[rollRecorded] = inputLeft
            captureRight[rollRecorded] = inputRight
            rollRecorded += 1
            if rollRecorded >= wanted {
                rollState = .looping
                rollLength = wanted
                rollPosition = 0
            }
            if onRamp < 0.001 { rollState = .idle }
            return (inputLeft, inputRight)
        case .looping:
            if onRamp < 0.001 {
                rollState = .idle
                return (inputLeft, inputRight)
            }
            if beats != rollBeats {
                rollBeats = beats
                if recaptureOnBeatChange || wanted > rollRecorded {
                    rollState = .recording
                    rollRecorded = 0
                    return (inputLeft, inputRight)
                }
                rollLength = wanted
                rollPosition %= rollLength
            }
            // Short fades (48 samples) at the loop seam to avoid clicks.
            let distanceToSeam = min(Float(rollPosition), Float(rollLength - 1 - rollPosition))
            let fade = min(1, distanceToSeam / 48)
            let loopLeft = captureLeft[rollPosition] * fade
            let loopRight = captureRight[rollPosition] * fade
            rollPosition += 1
            if rollPosition >= rollLength { rollPosition = 0 }
            let mix = onRamp * max(depth, 0.05)
            return (inputLeft + (loopLeft - inputLeft) * mix, inputRight + (loopRight - inputRight) * mix)
        }
    }

    // MARK: - Stretch

    /// Granular time-stretch: the input keeps being captured, a read head
    /// moves through it slower than real time (DEPTH sets how much slower),
    /// and two overlapping Hann-windowed grains replay from the read head at
    /// normal speed. Short grains give the grainy 90s jungle timestretch sound.
    @inline(__always)
    func stretch(
        _ inputLeft: Float,
        _ inputRight: Float,
        onRamp: Float,
        depth: Float,
        grain: Float,
    ) -> (Float, Float) {
        let capacity = captureCapacity
        let grainLength = Int(clamp(grain, 256, Float(sampleRate) * 0.5))
        if !stretchActive {
            guard onRamp > 0.001 else { return (inputLeft, inputRight) }
            stretchActive = true
            stretchWriteIndex = 0
            stretchReadPosition = 0
            // Grain B starts half a grain "earlier" so both read audio that exists.
            grainStartA = 0
            grainStartB = Double(capacity - grainLength / 2)
            grainAgeA = 0
            grainAgeB = grainLength / 2
        }
        captureLeft[stretchWriteIndex] = inputLeft
        captureRight[stretchWriteIndex] = inputRight
        stretchWriteIndex = (stretchWriteIndex + 1) % capacity

        stretchReadPosition += Double(1 - 0.85 * depth)
        if stretchReadPosition >= Double(capacity) { stretchReadPosition -= Double(capacity) }
        // Never let the read head fall out of the buffer.
        var lag = Double(stretchWriteIndex) - stretchReadPosition
        if lag < 0 { lag += Double(capacity) }
        if lag > Double(capacity - 2 * grainLength) {
            stretchReadPosition = Double(stretchWriteIndex - grainLength)
            if stretchReadPosition < 0 { stretchReadPosition += Double(capacity) }
        }

        // A grain that started near the write head can't read ahead of it:
        // grains replay at normal speed from a read head that's behind.
        let windowScale = 2 * Float.pi / Float(grainLength)
        let grainAIndex = (Int(grainStartA) + grainAgeA) % capacity
        let grainBIndex = (Int(grainStartB) + grainAgeB) % capacity
        let grainAWindow = 0.5 - 0.5 * cosf(windowScale * Float(grainAgeA))
        let grainBWindow = 0.5 - 0.5 * cosf(windowScale * Float(grainAgeB))
        let wetLeft = captureLeft[grainAIndex] * grainAWindow + captureLeft[grainBIndex] * grainBWindow
        let wetRight = captureRight[grainAIndex] * grainAWindow + captureRight[grainBIndex] * grainBWindow
        grainAgeA += 1
        grainAgeB += 1
        if grainAgeA >= grainLength {
            grainAgeA = 0
            grainStartA = stretchReadPosition
        }
        if grainAgeB >= grainLength {
            grainAgeB = 0
            grainStartB = stretchReadPosition
        }

        if onRamp < 0.001 { stretchActive = false }
        return (inputLeft + (wetLeft - inputLeft) * onRamp, inputRight + (wetRight - inputRight) * onRamp)
    }
}
