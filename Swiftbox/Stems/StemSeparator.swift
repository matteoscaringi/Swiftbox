import Accelerate
import CoreML
import Foundation

enum StemKind: Int, CaseIterable, Identifiable, Sendable {
    // Order of HT-Demucs' outputs.
    case drums = 0, bass, other, vocals

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .drums: return "DRUMS"
        case .bass: return "BASS"
        case .other: return "INST"
        case .vocals: return "VOCAL"
        }
    }
}

enum StemComputeChoice: String, CaseIterable, Codable, Identifiable, Sendable {
    case gpu = "GPU (recommended)"
    case neuralEngine = "Neural Engine (experimental, poor quality)"
    case cpu = "CPU (slow)"
    var id: String { rawValue }

    var computeUnits: MLComputeUnits {
        switch self {
        case .gpu: return .cpuAndGPU
        case .neuralEngine: return .cpuAndNeuralEngine
        case .cpu: return .cpuOnly
        }
    }
}

struct StemSeparationError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

/// Four-stem separation with HT-Demucs running in Core ML.
///
/// The network runs in Core ML; the STFT / iSTFT, normalisation and the
/// overlap-add over 7.8 s segments are done here with Accelerate, matching
/// demucs' `apply_model(split=True, overlap=0.25)`.
final class StemSeparator: @unchecked Sendable {
    static let sampleRate = 44_100.0

    let segment: Int
    let frames: Int
    let nfft = 4096
    let hop = 1024
    var bins: Int { nfft / 2 }

    private let model: MLModel
    private let window: [Float]
    private let forward: vDSP_DFT_Setup
    private let inverse: vDSP_DFT_Setup
    private let transition: [Float]

    static var bundledModelURL: URL? {
        Bundle.main.url(forResource: "HTDemucs", withExtension: "mlmodelc")
    }

    init(modelURL: URL, computeUnits: MLComputeUnits) throws {
        let configuration = MLModelConfiguration()
        configuration.computeUnits = computeUnits
        model = try MLModel(contentsOf: modelURL, configuration: configuration)

        let metadata = model.modelDescription.metadata[.creatorDefinedKey] as? [String: String]
        segment = Int(metadata?["segment_samples"] ?? "") ?? 343_980
        frames = Int(metadata?["frames"] ?? "") ?? (343_980 + 1023) / 1024

        // torch.hann_window(n) is periodic.
        window = (0..<4096).map { 0.5 - 0.5 * cos(2 * Float.pi * Float($0) / 4096) }
        guard let f = vDSP_DFT_zop_CreateSetup(nil, 4096, .FORWARD),
              let i = vDSP_DFT_zop_CreateSetup(nil, 4096, .INVERSE) else {
            throw StemSeparationError(message: "Could not set up the FFT.")
        }
        forward = f
        inverse = i

        // Triangular cross-fade weights between overlapping segments.
        let half = segment / 2
        var weight = (1...half).map { Float($0) }
        weight += stride(from: segment - half, through: 1, by: -1).map { Float($0) }
        let peak = weight.max() ?? 1
        transition = weight.map { $0 / peak }
    }

    deinit {
        vDSP_DFT_DestroySetup(forward)
        vDSP_DFT_DestroySetup(inverse)
    }

    /// Separates 44.1 kHz stereo audio. Returns stems[source][channel][sample].
    func separate(left: UnsafePointer<Float>, right: UnsafePointer<Float>, count: Int,
                  progress: (Double) -> Bool) throws -> [[[Float]]] {
        guard count > 0 else { throw StemSeparationError(message: "The track is empty.") }

        // Normalise the whole track like demucs.separate does.
        var mono = [Float](repeating: 0, count: count)
        vDSP_vadd(left, 1, right, 1, &mono, 1, vDSP_Length(count))
        var half: Float = 0.5
        vDSP_vsmul(mono, 1, &half, &mono, 1, vDSP_Length(count))
        let (trackMean, trackStd) = Self.meanStd(mono)
        var l = [Float](repeating: 0, count: count)
        var r = [Float](repeating: 0, count: count)
        var negMean = -trackMean
        var invStd = 1 / max(trackStd, 1e-8)
        vDSP_vsadd(left, 1, &negMean, &l, 1, vDSP_Length(count))
        vDSP_vsmul(l, 1, &invStd, &l, 1, vDSP_Length(count))
        vDSP_vsadd(right, 1, &negMean, &r, 1, vDSP_Length(count))
        vDSP_vsmul(r, 1, &invStd, &r, 1, vDSP_Length(count))

        let sources = StemKind.allCases.count
        var out = [[[Float]]](repeating: [[Float]](repeating: [Float](repeating: 0, count: count), count: 2), count: sources)
        var weightSum = [Float](repeating: 0, count: count)

        let step = Int(0.75 * Double(segment))
        let offsets = Array(stride(from: 0, to: count, by: step))
        var chunkL = [Float](repeating: 0, count: segment)
        var chunkR = [Float](repeating: 0, count: segment)

        for (n, offset) in offsets.enumerated() {
            let length = min(segment, count - offset)
            let delta = segment - length
            let start = offset - delta / 2
            for i in 0..<segment {
                let j = start + i
                let inside = j >= 0 && j < count
                chunkL[i] = inside ? l[j] : 0
                chunkR[i] = inside ? r[j] : 0
            }

            let stems = try runSegment(chunkL, chunkR)
            let trim = delta / 2
            for s in 0..<sources {
                for c in 0..<2 {
                    stems[s][c].withUnsafeBufferPointer { src in
                        out[s][c].withUnsafeMutableBufferPointer { dst in
                            transition.withUnsafeBufferPointer { w in
                                // dst[offset + i] += w[i] * src[trim + i]
                                vDSP_vma(src.baseAddress! + trim, 1, w.baseAddress!, 1,
                                         dst.baseAddress! + offset, 1, dst.baseAddress! + offset, 1, vDSP_Length(length))
                            }
                        }
                    }
                }
            }
            weightSum.withUnsafeMutableBufferPointer { dst in
                transition.withUnsafeBufferPointer { w in
                    vDSP_vadd(dst.baseAddress! + offset, 1, w.baseAddress!, 1, dst.baseAddress! + offset, 1, vDSP_Length(length))
                }
            }
            if !progress(Double(n + 1) / Double(offsets.count)) {
                throw CancellationError()
            }
        }

        // Divide by the summed weights and undo the track normalisation.
        var inverseWeights = [Float](repeating: 0, count: count)
        var one: Float = 1
        vDSP_svdiv(&one, weightSum, 1, &inverseWeights, 1, vDSP_Length(count))
        var std = trackStd
        var mean = trackMean
        for s in 0..<sources {
            for c in 0..<2 {
                vDSP_vmul(out[s][c], 1, inverseWeights, 1, &out[s][c], 1, vDSP_Length(count))
                vDSP_vsmsa(out[s][c], 1, &std, &mean, &out[s][c], 1, vDSP_Length(count))
            }
        }
        return out
    }

    // MARK: - One segment

    private func runSegment(_ left: [Float], _ right: [Float]) throws -> [[[Float]]] {
        let L = segment, T = frames, F = bins

        // Time-branch input, normalised.
        let (meanT, stdT) = Self.meanStd(left + right)
        let mix = try MLMultiArray(shape: [1, 2, NSNumber(value: L)], dataType: .float32)
        let mixPtr = mix.dataPointer.assumingMemoryBound(to: Float.self)
        for i in 0..<L {
            mixPtr[i] = (left[i] - meanT) / (1e-5 + stdT)
            mixPtr[L + i] = (right[i] - meanT) / (1e-5 + stdT)
        }

        // Frequency-branch input: STFT as real/imag channels, normalised.
        var specValues = [Float](repeating: 0, count: 4 * F * T)
        for (c, channel) in [left, right].enumerated() {
            stft(channel, into: &specValues, realChannel: c * 2)
        }
        let (meanF, stdF) = Self.meanStd(specValues)
        let spec = try MLMultiArray(shape: [1, 4, NSNumber(value: F), NSNumber(value: T)], dataType: .float32)
        let specPtr = spec.dataPointer.assumingMemoryBound(to: Float.self)
        let scale = 1 / (1e-5 + stdF)
        for i in 0..<specValues.count { specPtr[i] = (specValues[i] - meanF) * scale }

        let input = try MLDictionaryFeatureProvider(dictionary: ["mix": mix, "spec": spec])
        let result = try model.prediction(from: input)
        guard let specOut = result.featureValue(for: "spec_out")?.multiArrayValue,
              let waveOut = result.featureValue(for: "wave_out")?.multiArrayValue else {
            throw StemSeparationError(message: "The stem model returned no output.")
        }
        let specReader = ArrayReader(specOut)
        let waveReader = ArrayReader(waveOut)

        var stems = [[[Float]]](repeating: [[Float]](repeating: [], count: 2), count: StemKind.allCases.count)
        for s in 0..<StemKind.allCases.count {
            for c in 0..<2 {
                var wave = istft { f, t in
                    let re = specReader.value(0, s * 4 + c * 2, f, t) * stdF + meanF
                    let im = specReader.value(0, s * 4 + c * 2 + 1, f, t) * stdF + meanF
                    return (re, im)
                }
                let channel = s * 2 + c
                for i in 0..<L {
                    wave[i] += waveReader.value(0, channel, i) * stdT + meanT
                }
                stems[s][c] = wave
            }
        }
        return stems
    }

    // MARK: - STFT (matches demucs' _spec / torch.stft, normalized, centred)

    private func stft(_ x: [Float], into out: inout [Float], realChannel: Int) {
        let L = segment, N = nfft, F = bins, T = frames
        // demucs pads 3/2 hop on the left and up to a whole number of hops on the right…
        let pad = hop / 2 * 3
        let right = pad + T * hop - L
        let padded = Self.reflectPad(x, left: pad, right: right)
        // …then torch.stft(center=True) reflect-pads n_fft/2 on both sides.
        let centred = Self.reflectPad(padded, left: N / 2, right: N / 2)

        var re = [Float](repeating: 0, count: N), im = [Float](repeating: 0, count: N)
        var outRe = [Float](repeating: 0, count: N), outIm = [Float](repeating: 0, count: N)
        let norm = 1 / sqrt(Float(N))
        let zeros = [Float](repeating: 0, count: N)
        for t in 0..<T {
            let start = (t + 2) * hop   // demucs drops the first two frames
            centred.withUnsafeBufferPointer { src in
                vDSP_vmul(src.baseAddress! + start, 1, window, 1, &re, 1, vDSP_Length(N))
            }
            im = zeros
            vDSP_DFT_Execute(forward, re, im, &outRe, &outIm)
            for f in 0..<F {
                out[((realChannel) * F + f) * T + t] = outRe[f] * norm
                out[((realChannel + 1) * F + f) * T + t] = outIm[f] * norm
            }
        }
    }

    // MARK: - iSTFT (matches demucs' _ispec / torch.istft)

    private func istft(_ bin: (Int, Int) -> (Float, Float)) -> [Float] {
        let N = nfft, F = bins, T = frames, L = segment
        let totalFrames = T + 4                       // demucs pads two empty frames each side
        let olaLength = N + hop * (totalFrames - 1)
        var ola = [Float](repeating: 0, count: olaLength)
        var envelope = [Float](repeating: 0, count: olaLength)
        var re = [Float](repeating: 0, count: N), im = [Float](repeating: 0, count: N)
        var outRe = [Float](repeating: 0, count: N), outIm = [Float](repeating: 0, count: N)
        var windowSquared = [Float](repeating: 0, count: N)
        vDSP_vsq(window, 1, &windowSquared, 1, vDSP_Length(N))
        let scale = 1 / sqrt(Float(N))   // normalized=True: × sqrt(N), then the 1/N of the inverse DFT

        for frame in 0..<totalFrames {
            let offset = frame * hop
            envelope.withUnsafeMutableBufferPointer { e in
                vDSP_vadd(e.baseAddress! + offset, 1, windowSquared, 1, e.baseAddress! + offset, 1, vDSP_Length(N))
            }
            let t = frame - 2
            guard t >= 0 && t < T else { continue }

            // Hermitian spectrum; the Nyquist bin was dropped by demucs (zero).
            for f in 0..<F {
                let (a, b) = bin(f, t)
                re[f] = a
                im[f] = f == 0 ? 0 : b
            }
            re[F] = 0; im[F] = 0
            for f in 1..<F {
                re[N - f] = re[f]
                im[N - f] = -im[f]
            }
            vDSP_DFT_Execute(inverse, re, im, &outRe, &outIm)
            var s = scale
            vDSP_vsmul(outRe, 1, &s, &outRe, 1, vDSP_Length(N))
            vDSP_vmul(outRe, 1, window, 1, &outRe, 1, vDSP_Length(N))
            ola.withUnsafeMutableBufferPointer { o in
                vDSP_vadd(o.baseAddress! + offset, 1, outRe, 1, o.baseAddress! + offset, 1, vDSP_Length(N))
            }
        }

        // Window normalisation, centre trim (N/2) and demucs' 3/2-hop trim.
        let start = N / 2 + hop / 2 * 3
        var result = [Float](repeating: 0, count: L)
        for i in 0..<L {
            let e = envelope[start + i]
            result[i] = e > 1e-11 ? ola[start + i] / e : 0
        }
        return result
    }

    // MARK: - Helpers

    static func meanStd(_ x: [Float]) -> (Float, Float) {
        var mean: Float = 0
        vDSP_meanv(x, 1, &mean, vDSP_Length(x.count))
        var centred = [Float](repeating: 0, count: x.count)
        var negMean = -mean
        vDSP_vsadd(x, 1, &negMean, &centred, 1, vDSP_Length(x.count))
        var sumSquares: Float = 0
        vDSP_svesq(centred, 1, &sumSquares, vDSP_Length(x.count))
        // torch.std is unbiased.
        return (mean, sqrt(sumSquares / Float(max(1, x.count - 1))))
    }

    static func reflectPad(_ x: [Float], left: Int, right: Int) -> [Float] {
        let n = x.count
        var out = [Float](repeating: 0, count: n + left + right)
        for i in 0..<out.count {
            var j = i - left
            if j < 0 { j = -j }
            if j >= n { j = 2 * (n - 1) - j }
            out[i] = x[max(0, min(n - 1, j))]
        }
        return out
    }
}

/// Reads an MLMultiArray (Float32 or Float16, any strides) by index.
private struct ArrayReader {
    let array: MLMultiArray
    let strides: [Int]
    let isHalf: Bool

    init(_ array: MLMultiArray) {
        self.array = array
        strides = array.strides.map(\.intValue)
        isHalf = array.dataType == .float16
    }

    @inline(__always) func value(_ a: Int, _ b: Int, _ c: Int, _ d: Int) -> Float {
        read(a * strides[0] + b * strides[1] + c * strides[2] + d * strides[3])
    }

    @inline(__always) func value(_ a: Int, _ b: Int, _ c: Int) -> Float {
        read(a * strides[0] + b * strides[1] + c * strides[2])
    }

    @inline(__always) private func read(_ index: Int) -> Float {
        if isHalf {
            return Float(array.dataPointer.assumingMemoryBound(to: Float16.self)[index])
        }
        return array.dataPointer.assumingMemoryBound(to: Float.self)[index]
    }
}
