import Accelerate

/// The short-time Fourier transform and its inverse, matching demucs' `_spec`
/// and `_ispec` (`torch.stft` / `torch.istft` with `normalized=True`, centred).
extension StemSeparator {
    /// Writes the STFT of one segment's channel into `spectrum`, laid out as
    /// [real/imaginary channel][bin][frame], at `realChannel` (its imaginary
    /// part goes in the channel after).
    func stft(_ samples: [Float], into spectrum: inout [Float], realChannel: Int) {
        // demucs pads 3/2 hop on the left and up to a whole number of hops on the right…
        let leftPadding = hopLength / 2 * 3
        let rightPadding = leftPadding + framesPerSegment * hopLength - segmentLength
        let padded = Self.reflectPad(samples, left: leftPadding, right: rightPadding)
        // …then torch.stft(center=True) reflect-pads n_fft/2 on both sides.
        let centred = Self.reflectPad(padded, left: fftSize / 2, right: fftSize / 2)

        var real = [Float](repeating: 0, count: fftSize)
        var imaginary = [Float](repeating: 0, count: fftSize)
        var outputReal = [Float](repeating: 0, count: fftSize)
        var outputImaginary = [Float](repeating: 0, count: fftSize)
        let normalization = 1 / sqrt(Float(fftSize))
        let zeros = [Float](repeating: 0, count: fftSize)
        for frame in 0..<framesPerSegment {
            let start = (frame + 2) * hopLength  // demucs drops the first two frames
            centred.withUnsafeBufferPointer { source in
                vDSP_vmul(source.baseAddress! + start, 1, window, 1, &real, 1, vDSP_Length(fftSize))
            }
            imaginary = zeros
            vDSP_DFT_Execute(forwardDFT, real, imaginary, &outputReal, &outputImaginary)
            for bin in 0..<binCount {
                spectrum[(realChannel * binCount + bin) * framesPerSegment + frame] =
                    outputReal[bin] * normalization
                spectrum[((realChannel + 1) * binCount + bin) * framesPerSegment + frame] =
                    outputImaginary[bin] * normalization
            }
        }
    }

    /// One segment's channel back from its spectrum; `spectrumValue(bin, frame)`
    /// gives each bin's (real, imaginary) value.
    func istft(_ spectrumValue: (Int, Int) -> (Float, Float)) -> [Float] {
        let totalFrames = framesPerSegment + 4  // demucs pads two empty frames each side
        let overlapLength = fftSize + hopLength * (totalFrames - 1)
        var overlapAdded = [Float](repeating: 0, count: overlapLength)
        var windowSum = [Float](repeating: 0, count: overlapLength)
        var real = [Float](repeating: 0, count: fftSize)
        var imaginary = [Float](repeating: 0, count: fftSize)
        var outputReal = [Float](repeating: 0, count: fftSize)
        var outputImaginary = [Float](repeating: 0, count: fftSize)
        var windowSquared = [Float](repeating: 0, count: fftSize)
        vDSP_vsq(window, 1, &windowSquared, 1, vDSP_Length(fftSize))
        // normalized=True: × sqrt(N), then the 1/N of the inverse DFT.
        var scale = 1 / sqrt(Float(fftSize))

        for paddedFrame in 0..<totalFrames {
            let offset = paddedFrame * hopLength
            windowSum.withUnsafeMutableBufferPointer { sum in
                vDSP_vadd(
                    sum.baseAddress! + offset,
                    1,
                    windowSquared,
                    1,
                    sum.baseAddress! + offset,
                    1,
                    vDSP_Length(fftSize),
                )
            }
            let frame = paddedFrame - 2
            guard frame >= 0 && frame < framesPerSegment else { continue }

            // Hermitian spectrum; the Nyquist bin was dropped by demucs (zero).
            for bin in 0..<binCount {
                let (realPart, imaginaryPart) = spectrumValue(bin, frame)
                real[bin] = realPart
                imaginary[bin] = bin == 0 ? 0 : imaginaryPart
            }
            real[binCount] = 0
            imaginary[binCount] = 0
            for bin in 1..<binCount {
                real[fftSize - bin] = real[bin]
                imaginary[fftSize - bin] = -imaginary[bin]
            }
            vDSP_DFT_Execute(inverseDFT, real, imaginary, &outputReal, &outputImaginary)
            vDSP_vsmul(outputReal, 1, &scale, &outputReal, 1, vDSP_Length(fftSize))
            vDSP_vmul(outputReal, 1, window, 1, &outputReal, 1, vDSP_Length(fftSize))
            overlapAdded.withUnsafeMutableBufferPointer { output in
                vDSP_vadd(
                    output.baseAddress! + offset,
                    1,
                    outputReal,
                    1,
                    output.baseAddress! + offset,
                    1,
                    vDSP_Length(fftSize),
                )
            }
        }

        // Window normalisation, centre trim (N/2) and demucs' 3/2-hop trim.
        let start = fftSize / 2 + hopLength / 2 * 3
        var result = [Float](repeating: 0, count: segmentLength)
        for index in 0..<segmentLength {
            let windowTotal = windowSum[start + index]
            result[index] = windowTotal > 1e-11 ? overlapAdded[start + index] / windowTotal : 0
        }
        return result
    }

    /// `samples` padded at both ends with its own mirror image, as PyTorch's
    /// reflect padding.
    static func reflectPad(_ samples: [Float], left: Int, right: Int) -> [Float] {
        let count = samples.count
        var result = [Float](repeating: 0, count: count + left + right)
        for index in 0..<result.count {
            var sourceIndex = index - left
            if sourceIndex < 0 { sourceIndex = -sourceIndex }
            if sourceIndex >= count { sourceIndex = 2 * (count - 1) - sourceIndex }
            result[index] = samples[max(0, min(count - 1, sourceIndex))]
        }
        return result
    }
}
