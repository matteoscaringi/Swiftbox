import Foundation

/// Separated stems for one track, at the track's own sample rate.
///
/// Only drums, bass and vocals are stored (as Float16 to halve memory);
/// "instrumental/other" is the original mix minus those three, so with every
/// stem on, playback is bit-identical to the original file.
final class StemData: @unchecked Sendable {
    let frames: Int
    /// [drums, bass, vocals] × [left, right]
    let channels: [UnsafeMutablePointer<Float16>]

    /// Silent stems `frames` long.
    init(frames: Int) {
        self.frames = frames
        channels = (0..<6).map { _ in
            // Two spare samples, so playback can interpolate past the last frame.
            let samples = UnsafeMutablePointer<Float16>.allocate(capacity: frames + 2)
            samples.initialize(repeating: 0, count: frames + 2)
            return samples
        }
    }

    deinit {
        for channel in channels { channel.deallocate() }
    }

    /// The stems kept; "other" is the original minus these.
    static let storedKinds: [StemKind] = [.drums, .bass, .vocals]

    /// The samples of one stored stem's channel (0 left, 1 right); `nil` for "other",
    /// which isn't stored.
    func pointer(_ kind: StemKind, channel: Int) -> UnsafeMutablePointer<Float16>? {
        guard let index = Self.storedKinds.firstIndex(of: kind) else { return nil }
        return channels[index * 2 + channel]
    }
}
