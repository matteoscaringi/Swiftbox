import AVFoundation

/// Sample-rate conversion (the stem model runs at 44.1 kHz).
enum Resampler {
    /// High-quality sample-rate conversion of one channel with AVAudioConverter.
    /// Returns `input` unchanged when the rates are the same. Throws when
    /// AVFoundation can't set up or run the conversion.
    static func resample(_ input: [Float], from source: Double, to target: Double) throws -> [Float] {
        guard source != target, !input.isEmpty else { return input }
        guard
            let inputFormat = AVAudioFormat(
                commonFormat: .pcmFormatFloat32,
                sampleRate: source,
                channels: 1,
                interleaved: false,
            ),
            let outputFormat = AVAudioFormat(
                commonFormat: .pcmFormatFloat32,
                sampleRate: target,
                channels: 1,
                interleaved: false,
            ),
            let converter = AVAudioConverter(from: inputFormat, to: outputFormat),
            let inputBuffer = AVAudioPCMBuffer(
                pcmFormat: inputFormat,
                frameCapacity: AVAudioFrameCount(input.count),
            ),
            let inputChannel = inputBuffer.floatChannelData?[0]
        else {
            throw StemSeparationError(
                message: "Couldn't convert the track from \(source) Hz to \(target) Hz."
            )
        }
        converter.sampleRateConverterQuality = AVAudioQuality.max.rawValue
        inputBuffer.frameLength = AVAudioFrameCount(input.count)
        input.withUnsafeBufferPointer { samples in
            inputChannel.update(from: samples.baseAddress!, count: input.count)
        }
        // Room for the converter's own latency on top of the new length.
        let capacity = AVAudioFrameCount(Double(input.count) * target / source) + 4096
        guard let outputBuffer = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: capacity),
            let outputChannel = outputBuffer.floatChannelData?[0]
        else {
            throw StemSeparationError(message: "Couldn't make a buffer for the converted track.")
        }
        var consumed = false
        var conversionError: NSError?
        let status = converter.convert(to: outputBuffer, error: &conversionError) { _, inputStatus in
            if consumed {
                inputStatus.pointee = .endOfStream
                return nil
            }
            consumed = true
            inputStatus.pointee = .haveData
            return inputBuffer
        }
        if status == .error {
            throw conversionError
                ?? StemSeparationError(message: "Converting the track's sample rate failed.")
        }
        return Array(UnsafeBufferPointer(start: outputChannel, count: Int(outputBuffer.frameLength)))
    }
}
