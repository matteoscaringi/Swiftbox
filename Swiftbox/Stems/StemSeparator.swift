import Accelerate
import CoreML

/// Four-stem separation with HT-Demucs running in Core ML.
///
/// The network runs in Core ML; the STFT / iSTFT (`StemSeparator+STFT.swift`),
/// normalisation and the overlap-add over 7.8 s segments are done here with
/// Accelerate, matching demucs' `apply_model(split=True, overlap=0.25)`.
final class StemSeparator: @unchecked Sendable {
    // MARK: - The model's sizes

    /// The sample rate the model runs at, in Hz.
    static let sampleRate = 44_100.0
    /// The segment length the model takes, in samples (from its metadata;
    /// 343,980 = 7.8 s at 44.1 kHz).
    let segmentLength: Int
    /// STFT frames per segment (from the model's metadata).
    let framesPerSegment: Int
    /// The STFT's size, as HT-Demucs uses.
    let fftSize = 4096
    /// The STFT's hop, as HT-Demucs uses.
    let hopLength = 1024
    /// STFT frequency bins (HT-Demucs drops the Nyquist bin).
    var binCount: Int { fftSize / 2 }

    // MARK: - Set-up

    private let model: MLModel
    /// The STFT's Hann window.
    let window: [Float]
    let forwardDFT: vDSP_DFT_Setup
    let inverseDFT: vDSP_DFT_Setup
    /// Triangular cross-fade weights between overlapping segments.
    private let segmentWeights: [Float]

    /// The compiled model in the app bundle (`nil` before `Tools/fetch_model.sh` was run).
    static var bundledModelURL: URL? {
        Bundle.main.url(forResource: "HTDemucs", withExtension: "mlmodelc")
    }

    /// Loads the compiled HT-Demucs model to run on `computeUnits`.
    init(modelURL: URL, computeUnits: MLComputeUnits) throws {
        let configuration = MLModelConfiguration()
        configuration.computeUnits = computeUnits
        model = try MLModel(contentsOf: modelURL, configuration: configuration)

        let metadata = model.modelDescription.metadata[.creatorDefinedKey] as? [String: String]
        segmentLength = Int(metadata?["segment_samples"] ?? "") ?? 343_980
        framesPerSegment = Int(metadata?["frames"] ?? "") ?? (343_980 + 1023) / 1024

        // torch.hann_window(n) is periodic.
        let fftSize = self.fftSize
        window = (0..<fftSize).map { 0.5 - 0.5 * cos(2 * Float.pi * Float($0) / Float(fftSize)) }
        guard let forwardDFT = vDSP_DFT_zop_CreateSetup(nil, vDSP_Length(fftSize), .FORWARD),
            let inverseDFT = vDSP_DFT_zop_CreateSetup(nil, vDSP_Length(fftSize), .INVERSE)
        else {
            throw StemSeparationError(message: "Could not set up the FFT.")
        }
        self.forwardDFT = forwardDFT
        self.inverseDFT = inverseDFT

        let half = segmentLength / 2
        var weights = (1...half).map { Float($0) }
        weights += stride(from: segmentLength - half, through: 1, by: -1).map { Float($0) }
        let largest = weights.max() ?? 1
        segmentWeights = weights.map { $0 / largest }
    }

    deinit {
        vDSP_DFT_DestroySetup(forwardDFT)
        vDSP_DFT_DestroySetup(inverseDFT)
    }

    // MARK: - Separating a track

    /// Separates 44.1 kHz stereo audio. Returns `stems[stem][channel][sample]`,
    /// the stems in `StemKind` order. `progress` gets 0…1 and returns `false` to cancel.
    func separate(
        left: UnsafePointer<Float>,
        right: UnsafePointer<Float>,
        count: Int,
        progress: (Double) -> Bool,
    ) throws -> [[[Float]]] {
        guard count > 0 else { throw StemSeparationError(message: "The track is empty.") }
        let track = Self.normalized(left: left, right: right, count: count)
        let stemCount = StemKind.allCases.count
        var stems = [[[Float]]](
            repeating: [[Float]](repeating: [Float](repeating: 0, count: count), count: 2),
            count: stemCount,
        )
        var weightSum = [Float](repeating: 0, count: count)

        // Segments overlap by a quarter.
        let step = Int(0.75 * Double(segmentLength))
        let segmentStarts = Array(stride(from: 0, to: count, by: step))
        var segmentLeft = [Float](repeating: 0, count: segmentLength)
        var segmentRight = [Float](repeating: 0, count: segmentLength)

        for (segmentNumber, segmentStart) in segmentStarts.enumerated() {
            // The last segment is shorter: centre it in a whole segment of silence.
            let usedLength = min(segmentLength, count - segmentStart)
            let padding = (segmentLength - usedLength) / 2
            copySegment(of: track.left, from: segmentStart - padding, into: &segmentLeft)
            copySegment(of: track.right, from: segmentStart - padding, into: &segmentRight)

            let segmentStems = try separateSegment(left: segmentLeft, right: segmentRight)
            for stem in 0..<stemCount {
                for channel in 0..<2 {
                    addWeighted(
                        segmentStems[stem][channel],
                        from: padding,
                        to: &stems[stem][channel],
                        at: segmentStart,
                        count: usedLength,
                    )
                }
            }
            addSegmentWeights(to: &weightSum, at: segmentStart, count: usedLength)
            if !progress(Double(segmentNumber + 1) / Double(segmentStarts.count)) {
                throw CancellationError()
            }
        }
        Self.finish(&stems, weightSum: weightSum, mean: track.mean, deviation: track.deviation)
        return stems
    }

    /// The track normalised like demucs.separate does it: minus the mono mix's
    /// mean, divided by its standard deviation (both returned, to undo it).
    private static func normalized(
        left: UnsafePointer<Float>,
        right: UnsafePointer<Float>,
        count: Int,
    ) -> (left: [Float], right: [Float], mean: Float, deviation: Float) {
        let length = vDSP_Length(count)
        var mono = [Float](repeating: 0, count: count)
        vDSP_vadd(left, 1, right, 1, &mono, 1, length)
        var half: Float = 0.5  // (left + right) / 2
        vDSP_vsmul(mono, 1, &half, &mono, 1, length)
        let (trackMean, trackDeviation) = meanAndStandardDeviation(of: mono)
        var normalizedLeft = [Float](repeating: 0, count: count)
        var normalizedRight = [Float](repeating: 0, count: count)
        var negativeMean = -trackMean
        var inverseDeviation = 1 / max(trackDeviation, 1e-8)
        vDSP_vsadd(left, 1, &negativeMean, &normalizedLeft, 1, length)
        vDSP_vsmul(normalizedLeft, 1, &inverseDeviation, &normalizedLeft, 1, length)
        vDSP_vsadd(right, 1, &negativeMean, &normalizedRight, 1, length)
        vDSP_vsmul(normalizedRight, 1, &inverseDeviation, &normalizedRight, 1, length)
        return (normalizedLeft, normalizedRight, trackMean, trackDeviation)
    }

    /// Copies one segment of `track`, starting at `start`, into `segment`;
    /// silence where the segment reaches past either end of the track.
    private func copySegment(of track: [Float], from start: Int, into segment: inout [Float]) {
        for index in 0..<segmentLength {
            let trackIndex = start + index
            let isInside = trackIndex >= 0 && trackIndex < track.count
            segment[index] = isInside ? track[trackIndex] : 0
        }
    }

    /// Adds the segment weights to `weightSum` where a segment was added, so the
    /// overlaps can be divided out at the end.
    private func addSegmentWeights(to weightSum: inout [Float], at start: Int, count: Int) {
        weightSum.withUnsafeMutableBufferPointer { sum in
            segmentWeights.withUnsafeBufferPointer { weights in
                vDSP_vadd(
                    sum.baseAddress! + start,
                    1,
                    weights.baseAddress!,
                    1,
                    sum.baseAddress! + start,
                    1,
                    vDSP_Length(count),
                )
            }
        }
    }

    /// Divides the stems by the summed segment weights and undoes the track's
    /// normalisation.
    private static func finish(_ stems: inout [[[Float]]], weightSum: [Float], mean: Float, deviation: Float)
    {
        let length = vDSP_Length(weightSum.count)
        var inverseWeights = [Float](repeating: 0, count: weightSum.count)
        var one: Float = 1
        vDSP_svdiv(&one, weightSum, 1, &inverseWeights, 1, length)
        var deviation = deviation
        var mean = mean
        for stem in 0..<stems.count {
            for channel in 0..<2 {
                vDSP_vmul(stems[stem][channel], 1, inverseWeights, 1, &stems[stem][channel], 1, length)
                vDSP_vsmsa(stems[stem][channel], 1, &deviation, &mean, &stems[stem][channel], 1, length)
            }
        }
    }

    /// Adds `count` samples of `segment`, from `sourceStart`, times the segment
    /// weights, into `track` at `trackStart`.
    private func addWeighted(
        _ segment: [Float],
        from sourceStart: Int,
        to track: inout [Float],
        at trackStart: Int,
        count: Int,
    ) {
        segment.withUnsafeBufferPointer { source in
            track.withUnsafeMutableBufferPointer { destination in
                segmentWeights.withUnsafeBufferPointer { weights in
                    // destination[trackStart + i] += weights[i] * source[sourceStart + i]
                    vDSP_vma(
                        source.baseAddress! + sourceStart,
                        1,
                        weights.baseAddress!,
                        1,
                        destination.baseAddress! + trackStart,
                        1,
                        destination.baseAddress! + trackStart,
                        1,
                        vDSP_Length(count),
                    )
                }
            }
        }
    }

    // MARK: - One segment

    /// Runs the model on one segment. Returns `stems[stem][channel][sample]`.
    private func separateSegment(left: [Float], right: [Float]) throws -> [[[Float]]] {
        // Time-branch input, normalised.
        let (waveMean, waveDeviation) = Self.meanAndStandardDeviation(of: left + right)
        let mix = try MLMultiArray(shape: [1, 2, NSNumber(value: segmentLength)], dataType: .float32)
        let mixValues = mix.dataPointer.assumingMemoryBound(to: Float.self)
        for index in 0..<segmentLength {
            mixValues[index] = (left[index] - waveMean) / (1e-5 + waveDeviation)
            mixValues[segmentLength + index] = (right[index] - waveMean) / (1e-5 + waveDeviation)
        }

        // Frequency-branch input: the STFT as real/imaginary channels, normalised.
        var spectrum = [Float](repeating: 0, count: 4 * binCount * framesPerSegment)
        for (channel, samples) in [left, right].enumerated() {
            stft(samples, into: &spectrum, realChannel: channel * 2)
        }
        let (spectrumMean, spectrumDeviation) = Self.meanAndStandardDeviation(of: spectrum)
        let spectrumInput = try MLMultiArray(
            shape: [1, 4, NSNumber(value: binCount), NSNumber(value: framesPerSegment)],
            dataType: .float32,
        )
        let spectrumValues = spectrumInput.dataPointer.assumingMemoryBound(to: Float.self)
        let scale = 1 / (1e-5 + spectrumDeviation)
        for index in 0..<spectrum.count {
            spectrumValues[index] = (spectrum[index] - spectrumMean) * scale
        }

        let input = try MLDictionaryFeatureProvider(dictionary: ["mix": mix, "spec": spectrumInput])
        let result = try model.prediction(from: input)
        guard let spectrumOutput = result.featureValue(for: "spec_out")?.multiArrayValue,
            let waveOutput = result.featureValue(for: "wave_out")?.multiArrayValue
        else {
            throw StemSeparationError(message: "The stem model returned no output.")
        }
        let spectrumReader = MultiArrayReader(spectrumOutput)
        let waveReader = MultiArrayReader(waveOutput)

        // Each stem is its frequency branch (back through the iSTFT) plus its time branch.
        var stems = [[[Float]]](
            repeating: [[Float]](repeating: [], count: 2),
            count: StemKind.allCases.count,
        )
        for stem in 0..<StemKind.allCases.count {
            for channel in 0..<2 {
                // spec_out holds real and imaginary parts for each stem and channel.
                let realIndex = stem * 4 + channel * 2
                var wave = istft { bin, frame in
                    let real =
                        spectrumReader.value(0, realIndex, bin, frame) * spectrumDeviation + spectrumMean
                    let imaginary =
                        spectrumReader.value(0, realIndex + 1, bin, frame) * spectrumDeviation + spectrumMean
                    return (real, imaginary)
                }
                let waveChannel = stem * 2 + channel
                for index in 0..<segmentLength {
                    wave[index] += waveReader.value(0, waveChannel, index) * waveDeviation + waveMean
                }
                stems[stem][channel] = wave
            }
        }
        return stems
    }

    // MARK: - Helpers

    /// The mean and standard deviation of `samples` (HT-Demucs normalises its
    /// input with them).
    static func meanAndStandardDeviation(of samples: [Float]) -> (mean: Float, deviation: Float) {
        let length = vDSP_Length(samples.count)
        var mean: Float = 0
        vDSP_meanv(samples, 1, &mean, length)
        var centred = [Float](repeating: 0, count: samples.count)
        var negativeMean = -mean
        vDSP_vsadd(samples, 1, &negativeMean, &centred, 1, length)
        var sumOfSquares: Float = 0
        vDSP_svesq(centred, 1, &sumOfSquares, length)
        // torch.std is unbiased.
        return (mean, sqrt(sumOfSquares / Float(max(1, samples.count - 1))))
    }
}
