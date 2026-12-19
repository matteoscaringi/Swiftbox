import Foundation

/// The Beat FX checks.
func testBeatFX() {
    print("Beat FX")
    testEchoRepeats()
    testMultiTapDelay()
    testLowCutEcho()
    testTransGate()
    testRoll()
    testSlipRoll()
    testStretch()
    testMobius()
    testBeatFXStability()
    testOffIsUntouched()
}

// MARK: - Settings

/// At 120 BPM one beat is half a second.
private let beatLength = Int(0.5 * sampleRate)

// MARK: - Delays and echoes

/// ECHO: an impulse repeats after 1 and 2 beats, quieter each time.
private func testEchoRepeats() {
    var left = [Float](repeating: 0, count: 96_000)
    left[1_000] = 1
    var right = left
    runBeatFX(beatFXParameters(.echo, beats: 1), left: &left, right: &right)
    let first = peak(left[(1_000 + beatLength - 50)..<(1_000 + beatLength + 300)])
    let second = peak(left[(1_000 + 2 * beatLength - 50)..<(1_000 + 2 * beatLength + 300)])
    check(
        first > 0.3 && second > 0.1 && second < first,
        "ECHO repeats at 1 beat (\(String(format: "%.2f", first))) and 2 beats (\(String(format: "%.2f", second)))",
    )
}

/// MT DELAY: taps at ¼, ¾ and 1 of the beat length on the left, ½ and 1 on the right.
private func testMultiTapDelay() {
    var left = [Float](repeating: 0, count: 96_000)
    left[1_000] = 1
    var right = left
    runBeatFX(beatFXParameters(.mtDelay, beats: 1), left: &left, right: &right)
    /// The loudest sample just after `fraction` of the beat length.
    func tapPeak(of samples: [Float], at fraction: Double) -> Float {
        let center = 1_000 + Int(Double(beatLength) * fraction)
        return peak(samples[(center - 60)..<(center + 400)])
    }
    let leftTaps = [0.25, 0.75, 1.0].map { tapPeak(of: left, at: $0) }
    let rightTaps = [0.5, 1.0].map { tapPeak(of: right, at: $0) }
    check(
        leftTaps.allSatisfy { $0 > 0.2 } && rightTaps.allSatisfy { $0 > 0.2 }
            && tapPeak(of: right, at: 0.25) < 0.05,
        "MT DELAY taps L \(leftTaps.map { String(format: "%.2f", $0) }) R \(rightTaps.map { String(format: "%.2f", $0) })",
    )
}

/// LOW CUT ECHO keeps the bass out of the repeats; ECHO doesn't.
private func testLowCutEcho() {
    /// The level of the first repeat of a 60 Hz burst.
    func repeatLevel(_ type: BeatFXType) -> Float {
        var left = sine(60, count: 96_000).enumerated().map { index, sample in index < 4_800 ? sample : 0 }
        var right = left
        runBeatFX(beatFXParameters(type, beats: 1), left: &left, right: &right)
        return rms(left[24_000..<28_800])
    }
    let echo = repeatLevel(.echo)
    let lowCut = repeatLevel(.lowCutEcho)
    check(
        lowCut < echo * 0.1,
        "LOW CUT ECHO 60 Hz repeat \(String(format: "%.1f", decibels(lowCut / echo))) dB vs ECHO",
    )
}

// MARK: - Gates, rolls and pitch

/// TRANS: ¼ beat at 120 BPM is 6000 samples, open for the first 3000 and closed
/// for the rest.
private func testTransGate() {
    var left = [Float](repeating: 0.5, count: 48_000)
    var right = left
    runBeatFX(beatFXParameters(.trans, beats: 0.25), left: &left, right: &right)
    let open = left[1_000..<2_500].reduce(0, +) / 1_500
    let closed = left[4_000..<5_500].reduce(0, +) / 1_500
    check(
        open > 0.45 && closed < 0.05,
        "TRANS gate open \(String(format: "%.2f", open)) / closed \(String(format: "%.3f", closed))",
    )
}

/// ROLL: after capturing ¼ beat (6000 samples) it repeats it, so the sample at
/// 6000 + k matches the one at k (away from the seams).
private func testRoll() {
    let input = (0..<96_000).map { index in Float(index % 9_000) / 9_000 - 0.5 }
    var left = input
    var right = input
    runBeatFX(beatFXParameters(.roll, beats: 0.25), left: &left, right: &right)
    check(
        abs(left[6_000 + 3_000] - input[3_000]) < 0.02 && abs(left[12_000 + 3_000] - input[3_000]) < 0.02,
        "ROLL repeats the captured ¼-beat slice",
    )
}

/// SLIP ROLL captures again when the beat length changes; ROLL keeps the old slice.
private func testSlipRoll() {
    /// How far the output is from the input just after the beat length changes.
    func differenceAfterChange(_ type: BeatFXType) -> Float {
        let processor = BeatFXProcessor(sampleRate: sampleRate)
        let input = (0..<96_000).map { index in Float(index % 7_000) / 7_000 - 0.5 }
        var left = input
        var right = input
        var parameters = beatFXParameters(type, beats: 0.5)
        run(&left, &right) { leftBlock, rightBlock, length, start in
            parameters.beats = start < 30_000 ? 0.5 : 0.25
            processor.process(
                left: leftBlock,
                right: rightBlock,
                frames: length,
                parameters: parameters,
                on: true,
            )
        }
        // Just after the change (at about 30 208): capturing passes the input through.
        return (30_400..<31_400).map { index in abs(left[index] - input[index]) }.max()!
    }
    check(
        differenceAfterChange(.slipRoll) < 0.001 && differenceAfterChange(.roll) > 0.05,
        "SLIP ROLL re-captures on beat change, ROLL keeps looping",
    )
}

/// STRETCH: at full depth the output lags further and further behind the input.
private func testStretch() {
    // A slow sine, so each sample says where in the input it came from.
    let input = (0..<96_000).map { index in Float(sin(Double(index) * 0.002)) * 0.5 }
    var left = input
    var right = input
    runBeatFX(beatFXParameters(.stretch, beats: 0.125), left: &left, right: &right)
    let difference = rms(zip(left[60_000..<70_000], input[60_000..<70_000]).map { $0 - $1 })
    check(
        isFinite(left) && difference > 0.05 && rms(left[60_000..<70_000]) > 0.1,
        "STRETCH plays slowed audio (difference \(String(format: "%.2f", difference)))",
    )
}

/// MOBIUS (SAW and TRIANGLE): the pitch of a 440 Hz tone moves, within bounds.
private func testMobius() {
    for type in [BeatFXType.mobiusSaw, .mobiusTriangle] {
        var left = sine(440, count: 96_000)
        var right = left
        runBeatFX(beatFXParameters(type, beats: 4), left: &left, right: &right)
        let early = frequency(left[30_000..<36_000])
        let late = frequency(left[60_000..<66_000])
        check(
            isFinite(left) && (early != 440 || late != 440) && early >= 400 && late <= 950,
            "\(type.title): pitch moves (\(Int(early)) Hz, \(Int(late)) Hz)",
        )
    }
}

// MARK: - Every effect

/// Every Beat FX at its default beat length stays finite, on and then off (its tail).
private func testBeatFXStability() {
    for type in BeatFXType.allCases {
        let processor = BeatFXProcessor(sampleRate: sampleRate)
        // A 330 Hz tone, loud for 2000 samples of every 12 000.
        var left = sine(330, count: 144_000).enumerated().map { index, sample in
            sample * (index % 12_000 < 2_000 ? 1 : 0.1)
        }
        var right = left
        let parameters = beatFXParameters(type, beats: type.defaultBeats, bpm: 128)
        run(&left, &right) { leftBlock, rightBlock, length, start in
            processor.process(
                left: leftBlock,
                right: rightBlock,
                frames: length,
                parameters: parameters,
                on: start < 96_000,
            )
        }
        check(
            isFinite(left) && isFinite(right),
            "\(type.title): finite, peak \(String(format: "%.2f", peak(left + right)))",
        )
    }
}

/// Off, with no tail, an effect leaves the sound bit for bit as it was.
private func testOffIsUntouched() {
    let processor = BeatFXProcessor(sampleRate: sampleRate)
    let input = sine(440, count: 4_800)
    var left = input
    var right = input
    var parameters = BeatFXParameters()
    parameters.type = .flanger
    run(&left, &right) { leftBlock, rightBlock, length, _ in
        processor.process(
            left: leftBlock,
            right: rightBlock,
            frames: length,
            parameters: parameters,
            on: false,
        )
    }
    check(left == input, "FLANGER off is bit-identical")
}
