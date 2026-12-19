import Foundation

/// The Color FX checks.
func testColorFX() {
    print("Color FX")
    testFilterResponse()
    testColorFXStability()
    testCentreIsUntouched()
    testDubEchoTiming()
    testPitchShift()
    testNoiseSweep()
}

/// FILTER: low-pass to the left, high-pass to the right, nothing at the centre.
private func testFilterResponse() {
    for (toneFrequency, amount, expectPass) in [
        (100.0, -0.9, true), (5000.0, -0.9, false), (5000.0, 0.9, true), (100.0, 0.9, false),
        (1000.0, 0.0, true),
    ] {
        var left = sine(toneFrequency, count: 48_000)
        var right = left
        let parameters = ColorFXParameters(type: .filter, amount: Float(amount), parameter: 0.3, bpm: 128)
        runColorFX(parameters, left: &left, right: &right)
        // The second half, once the filter has settled.
        let gain = decibels(rms(left[24_000...]) / rms(sine(toneFrequency, count: 24_000)))
        check(
            expectPass ? gain > -3 : gain < -20,
            "FILTER amount \(amount) at \(Int(toneFrequency)) Hz: \(String(format: "%.1f", gain)) dB",
        )
    }
}

/// Every Color FX at both ends of the knob stays finite on a gated tone.
private func testColorFXStability() {
    for type in ColorFXType.allCases {
        for amount in [-1.0, -0.5, 0.5, 1.0] as [Float] {
            // A 220 Hz tone, loud for 4000 samples of every 24 000.
            var left = sine(220, count: 96_000).enumerated().map { index, sample in
                sample * (index % 24_000 < 4_000 ? 1 : 0.05)
            }
            var right = left
            let parameters = ColorFXParameters(type: type, amount: amount, parameter: 0.5, bpm: 128)
            runColorFX(parameters, left: &left, right: &right)
            check(
                isFinite(left) && isFinite(right),
                "\(type.title) amount \(amount): finite, peak \(String(format: "%.2f", peak(left + right)))",
            )
        }
    }
}

/// At the centre an effect without a tail leaves the sound bit for bit as it was.
private func testCentreIsUntouched() {
    let input = sine(440, count: 4_800)
    var left = input
    var right = input
    runColorFX(
        ColorFXParameters(type: .crush, amount: 0, parameter: 0.5, bpm: 128),
        left: &left,
        right: &right,
    )
    check(left == input, "CRUSH at centre is bit-identical")
}

/// DUB ECHO: an impulse comes back after ¾ beat.
private func testDubEchoTiming() {
    var left = [Float](repeating: 0, count: 96_000)
    left[100] = 1
    var right = left
    runColorFX(
        ColorFXParameters(type: .dubEcho, amount: 0.8, parameter: 0.5, bpm: 120),
        left: &left,
        right: &right,
    )
    let expected = 100 + Int(0.375 * sampleRate)  // ¾ beat at 120 BPM: 0.375 s
    let repeatPeak = peak(left[(expected - 200)..<(expected + 400)])
    let before = peak(left[1_000..<(expected - 400)])
    check(
        repeatPeak > 0.05 && before < 0.01,
        "DUB ECHO repeat at ¾ beat (peak \(String(format: "%.3f", repeatPeak)), silence before \(String(format: "%.4f", before)))",
    )
}

/// PITCH: full right is an octave up, full left an octave down, half right half
/// an octave up.
private func testPitchShift() {
    for (amount, expected) in [(1.0, 880.0), (-1.0, 220.0), (0.5, 622.3)] as [(Float, Double)] {
        var left = sine(440, count: 48_000)
        var right = left
        runColorFX(
            ColorFXParameters(type: .pitch, amount: amount, parameter: 0.5, bpm: 128),
            left: &left,
            right: &right,
        )
        let measured = frequency(left[24_000..<48_000])
        check(
            abs(measured - expected) / expected < 0.03,
            "PITCH \(amount): 440 Hz → \(Int(measured)) Hz (expected \(Int(expected)))",
        )
    }
}

/// NOISE sweeps: on silence, the noise's brightness (zero-crossing rate)
/// rises as the knob goes towards HI and falls towards LOW.
private func testNoiseSweep() {
    let high = [0.2, 0.5, 0.8, 1.0].map { noiseBrightness(amount: $0) }
    let low = [-0.2, -0.5, -0.8, -1.0].map { noiseBrightness(amount: $0) }
    let rising = zip(high, high.dropFirst()).allSatisfy { $0 < $1 }
    let falling = zip(low, low.dropFirst()).allSatisfy { $0 > $1 }
    check(
        // One reading per step of the sweep, so neither is empty.
        rising && falling && high.last! > high.first! * 4 && low.first! > low.last! * 4,
        "NOISE sweeps: HI \(high.map { Int($0) }) Hz, LOW \(low.map { Int($0) }) Hz",
    )
}

/// How bright NOISE sounds at `amount`: its zero crossings a second, halved.
private func noiseBrightness(amount: Float) -> Double {
    var left = [Float](repeating: 0, count: 48_000)
    var right = left
    runColorFX(
        ColorFXParameters(type: .noise, amount: amount, parameter: 0.5, bpm: 128),
        left: &left,
        right: &right,
    )
    let tail = left[24_000...]
    guard var previous = tail.first else { return 0 }
    var crossings = 0
    for sample in tail.dropFirst() {
        if (previous <= 0) != (sample <= 0) { crossings += 1 }
        previous = sample
    }
    return Double(crossings) / (Double(tail.count) / sampleRate) / 2
}
