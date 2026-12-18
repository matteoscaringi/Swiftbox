import Foundation
import os

final class UnfairLock: @unchecked Sendable {
    private let l = OSAllocatedUnfairLock()
    func lock() { l.lock() }
    func unlock() { l.unlock() }
    func withLock<T>(_ body: () throws -> T) rethrows -> T { lock(); defer { unlock() }; return try body() }
}

let fs = 48_000.0
let block = 512

func rms(_ x: [Float]) -> Float { sqrt(x.reduce(0) { $0 + $1 * $1 } / Float(max(1, x.count))) }
func db(_ x: Float) -> Float { 20 * log10(max(x, 1e-9)) }
func sine(_ f: Double, _ n: Int, amp: Float = 0.5) -> [Float] { (0..<n).map { amp * Float(sin(2 * .pi * f * Double($0) / fs)) } }

/// Runs a processor block by block over stereo input.
func run(_ l: inout [Float], _ r: inout [Float], _ body: (UnsafeMutablePointer<Float>, UnsafeMutablePointer<Float>, Int, Int) -> Void) {
    l.withUnsafeMutableBufferPointer { lp in
        r.withUnsafeMutableBufferPointer { rp in
            var i = 0
            while i < lp.count {
                let n = min(block, lp.count - i)
                body(lp.baseAddress! + i, rp.baseAddress! + i, n, i)
                i += n
            }
        }
    }
}

var failures = 0
func check(_ ok: Bool, _ message: String) { print(ok ? "  ok   " : "  FAIL ", message); if !ok { failures += 1 } }
func finite(_ x: [Float]) -> Bool { x.allSatisfy { $0.isFinite } && (x.map(abs).max() ?? 0) < 8 }

// MARK: Color FX
print("Color FX")
for (f, amount, expectPass) in [(100.0, -0.9, true), (5000.0, -0.9, false), (5000.0, 0.9, true), (100.0, 0.9, false), (1000.0, 0.0, true)] {
    let p = ColorFXProcessor(sampleRate: fs)
    var l = sine(f, 48_000), r = l
    run(&l, &r) { lp, rp, n, _ in p.process(left: lp, right: rp, frames: n, params: ColorFXParams(type: .filter, amount: Float(amount), parameter: 0.3, bpm: 128)) }
    let gain = db(rms(Array(l[24_000...])) / rms(sine(f, 24_000)))
    check(expectPass ? gain > -3 : gain < -20, "FILTER amount \(amount) at \(Int(f)) Hz: \(String(format: "%.1f", gain)) dB")
}
for type in ColorFXType.allCases {
    for amount in [-1.0, -0.5, 0.5, 1.0] as [Float] {
        let p = ColorFXProcessor(sampleRate: fs)
        var l = sine(220, 96_000).enumerated().map { $0.element * ($0.offset % 24_000 < 4_000 ? 1 : 0.05) }
        var r = l
        run(&l, &r) { lp, rp, n, _ in p.process(left: lp, right: rp, frames: n, params: ColorFXParams(type: type, amount: amount, parameter: 0.5, bpm: 128)) }
        check(finite(l) && finite(r), "\(type.title) amount \(amount): finite, peak \(String(format: "%.2f", (l + r).map(abs).max()!))")
    }
}
do {
    // Centre = untouched (non-tail types process nothing).
    let p = ColorFXProcessor(sampleRate: fs)
    let input = sine(440, 4_800)
    var l = input, r = input
    run(&l, &r) { lp, rp, n, _ in p.process(left: lp, right: rp, frames: n, params: ColorFXParams(type: .crush, amount: 0, parameter: 0.5, bpm: 128)) }
    check(l == input, "CRUSH at centre is bit-identical")
}
do {
    // Dub echo: impulse should come back after ¾ beat.
    let p = ColorFXProcessor(sampleRate: fs)
    var l = [Float](repeating: 0, count: 96_000); l[100] = 1
    var r = l
    run(&l, &r) { lp, rp, n, _ in p.process(left: lp, right: rp, frames: n, params: ColorFXParams(type: .dubEcho, amount: 0.8, parameter: 0.5, bpm: 120)) }
    let expected = 100 + Int(0.375 * fs)
    let window = l[(expected - 200)..<(expected + 400)].map(abs).max()!
    let before = l[1_000..<(expected - 400)].map(abs).max()!
    check(window > 0.05 && before < 0.01, "DUB ECHO repeat at ¾ beat (peak \(String(format: "%.3f", window)), silence before \(String(format: "%.4f", before)))")
}

// MARK: Beat FX
print("Beat FX")
do {
    let p = BeatFXProcessor(sampleRate: fs)
    var l = [Float](repeating: 0, count: 96_000); l[1_000] = 1
    var r = l
    var params = BeatFXParams(); params.type = .echo; params.beats = 1; params.bpm = 120; params.level = 1
    run(&l, &r) { lp, rp, n, _ in p.process(left: lp, right: rp, frames: n, params: params, on: true) }
    let beat = Int(0.5 * fs)
    let first = l[(1_000 + beat - 50)..<(1_000 + beat + 300)].map(abs).max()!
    let second = l[(1_000 + 2 * beat - 50)..<(1_000 + 2 * beat + 300)].map(abs).max()!
    check(first > 0.3 && second > 0.1 && second < first, "ECHO repeats at 1 beat (\(String(format: "%.2f", first))) and 2 beats (\(String(format: "%.2f", second)))")
}
do {
    let p = BeatFXProcessor(sampleRate: fs)
    var l = [Float](repeating: 0, count: 96_000); l[1_000] = 1
    var r = l
    var params = BeatFXParams(); params.type = .pingPong; params.beats = 0.5; params.bpm = 120; params.level = 1
    run(&l, &r) { lp, rp, n, _ in p.process(left: lp, right: rp, frames: n, params: params, on: true) }
    let d = Int(0.25 * fs)
    let l1 = l[(1_000 + d - 50)..<(1_000 + d + 300)].map(abs).max()!, r1 = r[(1_000 + d - 50)..<(1_000 + d + 300)].map(abs).max()!
    let l2 = l[(1_000 + 2 * d - 50)..<(1_000 + 2 * d + 300)].map(abs).max()!, r2 = r[(1_000 + 2 * d - 50)..<(1_000 + 2 * d + 300)].map(abs).max()!
    check(l1 > 0.2 && r1 < 0.02 && r2 > 0.1 && l2 < 0.02, "PING PONG: L first (\(String(format: "%.2f/%.2f", l1, r1))), then R (\(String(format: "%.2f/%.2f", l2, r2)))")
}
do {
    let p = BeatFXProcessor(sampleRate: fs)
    var l = [Float](repeating: 0.5, count: 48_000), r = l
    var params = BeatFXParams(); params.type = .trans; params.beats = 0.25; params.bpm = 120; params.level = 1
    run(&l, &r) { lp, rp, n, _ in p.process(left: lp, right: rp, frames: n, params: params, on: true) }
    // 1/4 beat at 120 = 6000 samples: open 3000, closed 3000.
    let open = l[1_000..<2_500].reduce(0, +) / 1_500, closed = l[4_000..<5_500].reduce(0, +) / 1_500
    check(open > 0.45 && closed < 0.05, "TRANS gate open \(String(format: "%.2f", open)) / closed \(String(format: "%.3f", closed))")
}
do {
    let p = BeatFXProcessor(sampleRate: fs)
    let input = (0..<96_000).map { Float($0 % 9_000) / 9_000 - 0.5 }
    var l = input, r = input
    var params = BeatFXParams(); params.type = .roll; params.beats = 0.25; params.bpm = 120; params.level = 1
    run(&l, &r) { lp, rp, n, _ in p.process(left: lp, right: rp, frames: n, params: params, on: true) }
    // After recording 6000 samples it repeats them: sample at 6000+k ≈ sample at k (away from seams).
    let a = l[6_000 + 3_000], b = input[3_000 + 100 - 100]
    check(abs(a - b) < 0.02 && abs(l[12_000 + 3_000] - input[3_000]) < 0.02, "ROLL repeats the captured ¼-beat slice")
}
for type in BeatFXType.allCases {
    let p = BeatFXProcessor(sampleRate: fs)
    var l = sine(330, 144_000).enumerated().map { $0.element * ($0.offset % 12_000 < 2_000 ? 1 : 0.1) }
    var r = l
    var params = BeatFXParams(); params.type = type; params.beats = type.defaultBeats; params.bpm = 128; params.level = 1
    run(&l, &r) { lp, rp, n, start in p.process(left: lp, right: rp, frames: n, params: params, on: start < 96_000) }
    check(finite(l) && finite(r), "\(type.title): finite, peak \(String(format: "%.2f", (l + r).map(abs).max()!))")
}
do {
    // OFF and silent → untouched.
    let p = BeatFXProcessor(sampleRate: fs)
    let input = sine(440, 4_800)
    var l = input, r = input
    var params = BeatFXParams(); params.type = .flanger
    run(&l, &r) { lp, rp, n, _ in p.process(left: lp, right: rp, frames: n, params: params, on: false) }
    check(l == input, "FLANGER off is bit-identical")
}

// MARK: Performance
print("Performance (worst case: 4 decks × Color FX SPACE + Beat FX REVERB on master)")
do {
    let cfx = (0..<4).map { _ in ColorFXProcessor(sampleRate: fs) }
    let bfx = BeatFXProcessor(sampleRate: fs)
    var l = sine(220, block), r = l
    var params = BeatFXParams(); params.type = .reverb; params.level = 1
    let seconds = 10.0
    let blocks = Int(seconds * fs) / block
    let start = DispatchTime.now()
    for _ in 0..<blocks {
        for c in cfx { c.process(left: &l, right: &r, frames: block, params: ColorFXParams(type: .space, amount: 0.7, parameter: 0.5, bpm: 128)) }
        bfx.process(left: &l, right: &r, frames: block, params: params, on: true)
        for i in 0..<block { l[i] *= 0.2; r[i] *= 0.2 }
    }
    let elapsed = Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1e9
    print(String(format: "  %.1f%% of one core for 10 s of audio", elapsed / seconds * 100))
}
print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED")
