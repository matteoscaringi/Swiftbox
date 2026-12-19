import AVFoundation
import CoreML
import os

private let log = Logger(subsystem: "app.swiftbox.Swiftbox", category: "Stems")

/// Runs separations one at a time and caches the results on disk.
final class StemService: @unchecked Sendable {
    /// The one service: separations run one at a time.
    static let shared = StemService()

    private let queue = DispatchQueue(label: "app.swiftbox.stems", qos: .userInitiated)
    private var separator: StemSeparator?
    private var separatorUnits: MLComputeUnits?

    var isModelInstalled: Bool { StemSeparator.bundledModelURL != nil }

    private var cacheRoot: URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("app.swiftbox.Swiftbox/Stems", isDirectory: true)
    }

    /// The cache folder for a track's stems: its ID and file size, so a changed
    /// file gets new stems.
    func cacheFolder(for track: Track) -> URL {
        // An unreadable file gets size 0; loading its audio then fails with a real error.
        let size = (try? FileManager.default.attributesOfItem(atPath: track.filePath)[.size] as? Int) ?? 0
        return cacheRoot.appendingPathComponent("\(track.id)-\(size)", isDirectory: true)
    }

    /// Loads cached stems, or separates the track. `progress` is called on the main queue.
    func stems(
        for track: Track,
        pcm: PCMData,
        units: MLComputeUnits,
        cancel: CancelFlag,
        progress: @escaping @Sendable (Double) -> Void,
    ) async throws -> StemData {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                do {
                    let folder = self.cacheFolder(for: track)
                    if let cached = self.loadCache(folder, frames: pcm.frames, sampleRate: pcm.sampleRate) {
                        continuation.resume(returning: cached)
                        return
                    }
                    let data = try self.separate(pcm, units: units, cancel: cancel, progress: progress)
                    continuation.resume(returning: data)
                    do {
                        try self.writeCache(data, to: folder, sampleRate: pcm.sampleRate)
                    } catch {
                        // Not fatal: the stems play from memory and are separated
                        // again next time.
                        log.error(
                            "Couldn't cache stems for track \(track.id, privacy: .public): \(error.localizedDescription, privacy: .public)"
                        )
                    }
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    // MARK: - Separation

    /// Separates a track with the bundled model. Blocks; runs on `queue`.
    private func separate(
        _ pcm: PCMData,
        units: MLComputeUnits,
        cancel: CancelFlag,
        progress: @escaping @Sendable (Double) -> Void,
    ) throws -> StemData {
        guard let url = StemSeparator.bundledModelURL else {
            throw StemSeparationError(
                message: "The stem model isn't installed (run Tools/fetch_model.sh and rebuild)."
            )
        }
        if separator == nil || separatorUnits != units {
            separator = try StemSeparator(modelURL: url, computeUnits: units)
            separatorUnits = units
        }
        guard let separator else { throw StemSeparationError(message: "Couldn't load the stem model.") }

        // The model runs at 44.1 kHz.
        let rate = StemSeparator.sampleRate
        var left = Array(UnsafeBufferPointer(start: pcm.left, count: pcm.frames))
        var right = Array(UnsafeBufferPointer(start: pcm.right, count: pcm.frames))
        if pcm.sampleRate != rate {
            left = try Resampler.resample(left, from: pcm.sampleRate, to: rate)
            right = try Resampler.resample(right, from: pcm.sampleRate, to: rate)
        }

        var lastReport = Date.distantPast
        let stems = try separator.separate(left: left, right: right, count: left.count) { fraction in
            if Date().timeIntervalSince(lastReport) > 0.2 || fraction >= 1 {  // 5 updates a second
                lastReport = Date()
                DispatchQueue.main.async { progress(fraction) }
            }
            return !cancel.isCancelled
        }

        let data = StemData(frames: pcm.frames)
        for kind in StemData.storedKinds {
            for channel in 0..<2 {
                var samples = stems[kind.rawValue][channel]
                if pcm.sampleRate != rate {
                    samples = try Resampler.resample(samples, from: rate, to: pcm.sampleRate)
                }
                guard let destination = data.pointer(kind, channel: channel) else { continue }
                let count = min(samples.count, pcm.frames)
                for index in 0..<count { destination[index] = Float16(samples[index]) }
            }
        }
        return data
    }

    // MARK: - Cache (AAC 256 kbps, ~30 MB per track)

    /// Writes the stems into a temporary folder and moves it into place only
    /// when every file is complete, so a failed write (a full disk, say) never
    /// leaves a cut-short stem in the cache.
    private func writeCache(_ data: StemData, to folder: URL, sampleRate: Double) throws {
        let fileManager = FileManager.default
        let partial = folder.deletingLastPathComponent()
            .appendingPathComponent(".\(folder.lastPathComponent)-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: partial, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: partial) }  // whatever is left of a failed write

        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: 2,
            AVEncoderBitRateKey: 256_000,
        ]
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2) else {
            throw StemSeparationError(message: "No audio format for \(sampleRate) Hz.")
        }
        for kind in StemData.storedKinds {
            let url = partial.appendingPathComponent("\(kind.title.lowercased()).m4a")
            let file = try AVAudioFile(
                forWriting: url,
                settings: settings,
                commonFormat: .pcmFormatFloat32,
                interleaved: false,
            )
            let chunk = 65_536  // frames per write
            var start = 0
            while start < data.frames {
                let count = min(chunk, data.frames - start)
                guard
                    let buffer = AVAudioPCMBuffer(
                        pcmFormat: format,
                        frameCapacity: AVAudioFrameCount(count),
                    ),
                    let output = buffer.floatChannelData,
                    let left = data.pointer(kind, channel: 0),
                    let right = data.pointer(kind, channel: 1)
                else {
                    throw StemSeparationError(message: "Couldn't make an audio buffer.")
                }
                buffer.frameLength = AVAudioFrameCount(count)
                for index in 0..<count {
                    output[0][index] = Float(left[start + index])
                    output[1][index] = Float(right[start + index])
                }
                try file.write(from: buffer)
                start += count
            }
        }
        // Complete: replace any older copy with it.
        if fileManager.fileExists(atPath: folder.path) { try fileManager.removeItem(at: folder) }
        try fileManager.moveItem(at: partial, to: folder)
        trimCache()
    }

    /// The cached stems in `folder`, or `nil` if any is missing or doesn't fit the track.
    private func loadCache(_ folder: URL, frames: Int, sampleRate: Double) -> StemData? {
        let data = StemData(frames: frames)
        for kind in StemData.storedKinds {
            let url = folder.appendingPathComponent("\(kind.title.lowercased()).m4a")
            // Any stem that can't be read means separating again, so the error isn't needed.
            guard let file = try? AVAudioFile(forReading: url),
                file.processingFormat.sampleRate == sampleRate,
                // A stem shorter than the track (cut short by an older version
                // that kept failed writes) is no good: separate again. Half a
                // second allows for the AAC encoder's padding.
                file.length >= AVAudioFramePosition(frames) - AVAudioFramePosition(sampleRate / 2),
                let buffer = AVAudioPCMBuffer(
                    pcmFormat: file.processingFormat,
                    frameCapacity: AVAudioFrameCount(file.length),
                ),
                // As above: a stem that can't be read is separated again.
                (try? file.read(into: buffer)) != nil,
                let source = buffer.floatChannelData
            else { return nil }
            let count = min(frames, Int(buffer.frameLength))
            for channel in 0..<2 {
                guard let destination = data.pointer(kind, channel: channel) else { continue }
                // A mono file fills both channels.
                let samples = source[min(channel, Int(buffer.format.channelCount) - 1)]
                for index in 0..<count { destination[index] = Float16(samples[index]) }
            }
        }
        // Touch the folder so the cache keeps recently used tracks.
        // If this fails, the track is only trimmed from the cache a little sooner.
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: folder.path)
        return data
    }

    /// Keeps the cache under ~6 GB by removing the least recently used tracks.
    private func trimCache(limit: Int = 6_000_000_000) {
        // Trimming is best effort: whatever it can't read or delete now, it tries
        // again after the next separation.
        let fileManager = FileManager.default
        guard
            // Best effort, as above.
            let folders = try? fileManager.contentsOfDirectory(
                at: cacheRoot,
                includingPropertiesForKeys: [.contentModificationDateKey],
            )
        else { return }
        var entries: [(URL, Date, Int)] = folders.map { folder in
            let date =
                // Best effort, as above.
                (try? folder.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
                ?? .distantPast
            let size =
                // Best effort, as above.
                ((try? fileManager.contentsOfDirectory(
                    at: folder,
                    includingPropertiesForKeys: [.fileSizeKey],
                )) ?? [])
                // Best effort, as above.
                .reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
            return (folder, date, size)
        }
        var total = entries.reduce(0) { $0 + $1.2 }
        entries.sort { $0.1 < $1.1 }
        for (folder, _, size) in entries where total > limit {
            // Best effort, as above.
            try? fileManager.removeItem(at: folder)
            total -= size
        }
    }

    /// Deletes every cached stem (Settings › General › Clear). An empty cache
    /// (no folder yet) is not an error.
    func clearCache() throws {
        guard FileManager.default.fileExists(atPath: cacheRoot.path) else { return }
        try FileManager.default.removeItem(at: cacheRoot)
    }

    /// The stem cache's size on disk, in bytes.
    var cacheSize: Int {
        let fileManager = FileManager.default
        guard
            let enumerator = fileManager.enumerator(
                at: cacheRoot,
                includingPropertiesForKeys: [.fileSizeKey],
            )
        else {
            return 0
        }
        var total = 0
        for case let url as URL in enumerator {
            // A file that vanished or can't be read counts as 0 bytes.
            total += (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        }
        return total
    }
}
