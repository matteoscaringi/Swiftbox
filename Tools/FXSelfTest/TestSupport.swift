import Foundation

// MARK: - Test settings

/// The sample rate every test runs at, in Hz.
let sampleRate = 48_000.0
/// The block size the processors get, as the audio thread would hand them.
let blockLength = 512

// MARK: - Results

/// How many checks have failed so far.
nonisolated(unsafe) var failureCount = 0

/// Prints one check's result and counts it if it failed.
func check(_ passed: Bool, _ message: String) {
    print(passed ? "  ok   " : "  FAIL ", message)
    if !passed { failureCount += 1 }
}

// MARK: - Signals

/// The root-mean-square level of `samples`.
func rms<Samples: Collection<Float>>(_ samples: Samples) -> Float {
    sqrt(samples.reduce(0) { $0 + $1 * $1 } / Float(max(1, samples.count)))
}

/// A linear level in dB (−180 dB for silence).
func decibels(_ level: Float) -> Float { 20 * log10(max(level, 1e-9)) }

/// `count` samples of a sine wave at `frequency` Hz.
func sine(_ frequency: Double, count: Int, amplitude: Float = 0.5) -> [Float] {
    (0..<count).map { index in amplitude * Float(sin(2 * .pi * frequency * Double(index) / sampleRate)) }
}

/// Whether every sample is a number and none is louder than +18 dBFS (8.0):
/// an effect that blows up fails this.
func isFinite(_ samples: [Float]) -> Bool {
    samples.allSatisfy { $0.isFinite } && (samples.map(abs).max() ?? 0) < 8
}

/// The loudest sample in `samples`, ignoring its sign.
func peak<Samples: Collection<Float>>(_ samples: Samples) -> Float { samples.map(abs).max() ?? 0 }

/// The frequency of a tone, in Hz, from how often it crosses zero upwards.
func frequency(_ samples: ArraySlice<Float>) -> Double {
    guard var previous = samples.first else { return 0 }
    var crossings = 0
    for sample in samples.dropFirst() {
        if previous <= 0 && sample > 0 { crossings += 1 }
        previous = sample
    }
    return Double(crossings) / (Double(samples.count) / sampleRate)
}

// MARK: - Running a processor

/// Runs a processor block by block over stereo input, in place. `body` gets
/// the block's left and right samples, its length and where it starts.
func run(
    _ left: inout [Float],
    _ right: inout [Float],
    _ body: (UnsafeMutablePointer<Float>, UnsafeMutablePointer<Float>, Int, Int) -> Void,
) {
    left.withUnsafeMutableBufferPointer { leftBuffer in
        right.withUnsafeMutableBufferPointer { rightBuffer in
            guard let firstLeft = leftBuffer.baseAddress, let firstRight = rightBuffer.baseAddress else {
                return
            }
            var start = 0
            while start < leftBuffer.count {
                let length = min(blockLength, leftBuffer.count - start)
                body(firstLeft + start, firstRight + start, length, start)
                start += length
            }
        }
    }
}

/// Runs a Color FX over stereo input with the same settings throughout.
func runColorFX(_ parameters: ColorFXParameters, left: inout [Float], right: inout [Float]) {
    let processor = ColorFXProcessor(sampleRate: sampleRate)
    run(&left, &right) { leftBlock, rightBlock, length, _ in
        processor.process(left: leftBlock, right: rightBlock, frames: length, parameters: parameters)
    }
}

/// Beat FX settings for a test: the effect fully up at 120 BPM unless given.
func beatFXParameters(_ type: BeatFXType, beats: Double, bpm: Double = 120) -> BeatFXParameters {
    var parameters = BeatFXParameters()
    parameters.type = type
    parameters.beats = beats
    parameters.bpm = bpm
    parameters.level = 1
    return parameters
}

/// Runs a Beat FX, switched on, over stereo input with the same settings throughout.
func runBeatFX(_ parameters: BeatFXParameters, left: inout [Float], right: inout [Float]) {
    let processor = BeatFXProcessor(sampleRate: sampleRate)
    run(&left, &right) { leftBlock, rightBlock, length, _ in
        processor.process(
            left: leftBlock,
            right: rightBlock,
            frames: length,
            parameters: parameters,
            on: true,
        )
    }
}
