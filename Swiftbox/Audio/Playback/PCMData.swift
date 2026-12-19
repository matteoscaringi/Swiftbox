import AVFoundation

/// Decoded stereo audio held in memory, so seeking, looping and scratching are instant.
final class PCMData: @unchecked Sendable {
    /// The left channel's samples.
    let left: UnsafeMutablePointer<Float>
    /// The right channel's samples.
    let right: UnsafeMutablePointer<Float>
    /// How many samples each channel has.
    let frames: Int
    /// The file's sample rate, in Hz.
    let sampleRate: Double
    private var owned = true

    /// A track's audio, decoded: `left` and `right` hold `frames` samples each.
    init(
        left: UnsafeMutablePointer<Float>,
        right: UnsafeMutablePointer<Float>,
        frames: Int,
        sampleRate: Double,
    ) {
        self.left = left
        self.right = right
        self.frames = frames
        self.sampleRate = sampleRate
    }

    /// Decodes the whole audio file at `url` into memory.
    static func load(url: URL) throws -> PCMData {
        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        let capacity = AVAudioFrameCount(max(1, file.length))
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        try file.read(into: buffer)
        let frames = Int(buffer.frameLength)
        guard frames > 0, let channels = buffer.floatChannelData else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let left = UnsafeMutablePointer<Float>.allocate(capacity: frames + 2)
        let right = UnsafeMutablePointer<Float>.allocate(capacity: frames + 2)
        left.update(from: channels[0], count: frames)
        right.update(from: channels[format.channelCount > 1 ? 1 : 0], count: frames)
        left[frames] = 0
        left[frames + 1] = 0
        right[frames] = 0
        right[frames + 1] = 0
        return PCMData(left: left, right: right, frames: frames, sampleRate: format.sampleRate)
    }

    deinit {
        if owned {
            left.deallocate()
            right.deallocate()
        }
    }
}
