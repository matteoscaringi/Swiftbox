import AVFoundation
import CoreML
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

    init(frames: Int) {
        self.frames = frames
        channels = (0..<6).map { _ in
            let p = UnsafeMutablePointer<Float16>.allocate(capacity: frames + 2)
            p.initialize(repeating: 0, count: frames + 2)
            return p
        }
    }

    deinit { channels.forEach { $0.deallocate() } }

    static let storedKinds: [StemKind] = [.drums, .bass, .vocals]

    func pointer(_ kind: StemKind, channel: Int) -> UnsafeMutablePointer<Float16>? {
        guard let index = Self.storedKinds.firstIndex(of: kind) else { return nil }
        return channels[index * 2 + channel]
    }
}

final class CancelFlag: @unchecked Sendable {
    private let lock = UnfairLock()
    private var value = false
    var isCancelled: Bool { lock.withLock { value } }
    func cancel() { lock.withLock { value = true } }
}

/// Runs separations one at a time and caches the results on disk.
final class StemService: @unchecked Sendable {
    static let shared = StemService()

    private let queue = DispatchQueue(label: "app.swiftbox.stems", qos: .userInitiated)
    private var separator: StemSeparator?
    private var separatorUnits: MLComputeUnits?

    var isModelInstalled: Bool { StemSeparator.bundledModelURL != nil }

    private var cacheRoot: URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("app.swiftbox.Swiftbox/Stems", isDirectory: true)
    }

    func cacheFolder(for track: Track) -> URL {
        let size = (try? FileManager.default.attributesOfItem(atPath: track.filePath)[.size] as? Int) ?? 0
        return cacheRoot.appendingPathComponent("\(track.id)-\(size)", isDirectory: true)
    }

    /// Loads cached stems, or separates the track. `progress` is called on the main queue.
    func stems(for track: Track, pcm: PCMData, units: MLComputeUnits, cancel: CancelFlag,
               progress: @escaping @Sendable (Double) -> Void) async throws -> StemData {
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
                    self.writeCache(data, to: folder, sampleRate: pcm.sampleRate)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    // MARK: Separation

    private func separate(_ pcm: PCMData, units: MLComputeUnits, cancel: CancelFlag,
                          progress: @escaping @Sendable (Double) -> Void) throws -> StemData {
        guard let url = StemSeparator.bundledModelURL else {
            throw StemSeparationError(message: "The stem model isn't installed (run Tools/fetch_model.sh and rebuild).")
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
            left = Resampler.resample(left, from: pcm.sampleRate, to: rate)
            right = Resampler.resample(right, from: pcm.sampleRate, to: rate)
        }

        var lastReport = Date.distantPast
        let stems = try separator.separate(left: left, right: right, count: left.count) { fraction in
            if Date().timeIntervalSince(lastReport) > 0.2 || fraction >= 1 {
                lastReport = Date()
                DispatchQueue.main.async { progress(fraction) }
            }
            return !cancel.isCancelled
        }

        let data = StemData(frames: pcm.frames)
        for kind in StemData.storedKinds {
            for c in 0..<2 {
                var samples = stems[kind.rawValue][c]
                if pcm.sampleRate != rate {
                    samples = Resampler.resample(samples, from: rate, to: pcm.sampleRate)
                }
                guard let destination = data.pointer(kind, channel: c) else { continue }
                let n = min(samples.count, pcm.frames)
                for i in 0..<n { destination[i] = Float16(samples[i]) }
            }
        }
        return data
    }

    // MARK: Cache (AAC 256 kbps, ~30 MB per track)

    private func writeCache(_ data: StemData, to folder: URL, sampleRate: Double) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: 2,
            AVEncoderBitRateKey: 256_000,
        ]
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2) else { return }
        for kind in StemData.storedKinds {
            let url = folder.appendingPathComponent("\(kind.title.lowercased()).m4a")
            guard let file = try? AVAudioFile(forWriting: url, settings: settings,
                                              commonFormat: .pcmFormatFloat32, interleaved: false) else { continue }
            let chunk = 65_536
            var start = 0
            while start < data.frames {
                let n = min(chunk, data.frames - start)
                guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(n)),
                      let out = buffer.floatChannelData,
                      let l = data.pointer(kind, channel: 0), let r = data.pointer(kind, channel: 1) else { break }
                buffer.frameLength = AVAudioFrameCount(n)
                for i in 0..<n {
                    out[0][i] = Float(l[start + i])
                    out[1][i] = Float(r[start + i])
                }
                try? file.write(from: buffer)
                start += n
            }
        }
        trimCache()
    }

    private func loadCache(_ folder: URL, frames: Int, sampleRate: Double) -> StemData? {
        let data = StemData(frames: frames)
        for kind in StemData.storedKinds {
            let url = folder.appendingPathComponent("\(kind.title.lowercased()).m4a")
            guard let file = try? AVAudioFile(forReading: url),
                  file.processingFormat.sampleRate == sampleRate,
                  let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
                  (try? file.read(into: buffer)) != nil,
                  let source = buffer.floatChannelData else { return nil }
            let n = min(frames, Int(buffer.frameLength))
            for c in 0..<2 {
                guard let destination = data.pointer(kind, channel: c) else { continue }
                let channel = source[min(c, Int(buffer.format.channelCount) - 1)]
                for i in 0..<n { destination[i] = Float16(channel[i]) }
            }
        }
        // Touch the folder so the cache keeps recently used tracks.
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: folder.path)
        return data
    }

    /// Keeps the cache under ~6 GB by removing the least recently used tracks.
    private func trimCache(limit: Int = 6_000_000_000) {
        let fm = FileManager.default
        guard let folders = try? fm.contentsOfDirectory(at: cacheRoot, includingPropertiesForKeys: [.contentModificationDateKey]) else { return }
        var entries: [(URL, Date, Int)] = folders.map { folder in
            let date = (try? folder.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let size = ((try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.fileSizeKey])) ?? [])
                .reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
            return (folder, date, size)
        }
        var total = entries.reduce(0) { $0 + $1.2 }
        entries.sort { $0.1 < $1.1 }
        for (folder, _, size) in entries where total > limit {
            try? fm.removeItem(at: folder)
            total -= size
        }
    }

    func clearCache() {
        try? FileManager.default.removeItem(at: cacheRoot)
    }

    var cacheSize: Int {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(at: cacheRoot, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
        var total = 0
        for case let url as URL in enumerator {
            total += (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        }
        return total
    }
}

enum Resampler {
    /// High-quality sample-rate conversion of one channel with AVAudioConverter.
    static func resample(_ input: [Float], from source: Double, to target: Double) -> [Float] {
        guard source != target, !input.isEmpty,
              let inFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: source, channels: 1, interleaved: false),
              let outFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: target, channels: 1, interleaved: false),
              let converter = AVAudioConverter(from: inFormat, to: outFormat),
              let inBuffer = AVAudioPCMBuffer(pcmFormat: inFormat, frameCapacity: AVAudioFrameCount(input.count)) else { return input }
        converter.sampleRateConverterQuality = AVAudioQuality.max.rawValue
        inBuffer.frameLength = AVAudioFrameCount(input.count)
        input.withUnsafeBufferPointer { inBuffer.floatChannelData![0].update(from: $0.baseAddress!, count: input.count) }
        let capacity = AVAudioFrameCount(Double(input.count) * target / source) + 4096
        guard let outBuffer = AVAudioPCMBuffer(pcmFormat: outFormat, frameCapacity: capacity) else { return input }
        var consumed = false
        _ = converter.convert(to: outBuffer, error: nil) { _, status in
            if consumed {
                status.pointee = .endOfStream
                return nil
            }
            consumed = true
            status.pointee = .haveData
            return inBuffer
        }
        return Array(UnsafeBufferPointer(start: outBuffer.floatChannelData![0], count: Int(outBuffer.frameLength)))
    }
}
