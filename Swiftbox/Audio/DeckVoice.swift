import AVFoundation
import os

final class UnfairLock: @unchecked Sendable {
    private let pointer: UnsafeMutablePointer<os_unfair_lock>
    init() {
        pointer = .allocate(capacity: 1)
        pointer.initialize(to: os_unfair_lock())
    }
    deinit {
        pointer.deinitialize(count: 1)
        pointer.deallocate()
    }
    @inline(__always) func lock() { os_unfair_lock_lock(pointer) }
    @inline(__always) func unlock() { os_unfair_lock_unlock(pointer) }
    @inline(__always) func withLock<T>(_ body: () throws -> T) rethrows -> T {
        lock(); defer { unlock() }
        return try body()
    }
}

/// Decoded stereo audio held in memory, so seeking, looping and scratching are instant.
final class PCMData: @unchecked Sendable {
    let left: UnsafeMutablePointer<Float>
    let right: UnsafeMutablePointer<Float>
    let frames: Int
    let sampleRate: Double
    private var owned = true

    init(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frames: Int, sampleRate: Double) {
        self.left = left; self.right = right; self.frames = frames; self.sampleRate = sampleRate
    }

    static func load(url: URL) throws -> PCMData {
        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        let capacity = AVAudioFrameCount(max(1, file.length))
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        try file.read(into: buffer)
        let frames = Int(buffer.frameLength)
        guard frames > 0, let channels = buffer.floatChannelData else { throw CocoaError(.fileReadCorruptFile) }
        let left = UnsafeMutablePointer<Float>.allocate(capacity: frames + 2)
        let right = UnsafeMutablePointer<Float>.allocate(capacity: frames + 2)
        left.update(from: channels[0], count: frames)
        right.update(from: channels[format.channelCount > 1 ? 1 : 0], count: frames)
        left[frames] = 0; left[frames + 1] = 0; right[frames] = 0; right[frames + 1] = 0
        return PCMData(left: left, right: right, frames: frames, sampleRate: format.sampleRate)
    }

    deinit {
        if owned {
            left.deallocate()
            right.deallocate()
        }
    }
}

/// The real-time playback voice of one deck: variable-speed playback, scratching,
/// pitch bend and loops. Rendered from the audio thread; controlled from UI and MIDI.
final class DeckVoice: @unchecked Sendable {
    let lock = UnfairLock()

    private var pcm: PCMData?
    private(set) var frameCount = 0
    private(set) var fileSampleRate: Double = 44_100
    var outputSampleRate: Double = 44_100

    // Transport state (guarded by `lock` when changed together).
    var position: Double = 0          // in source frames
    var playing = false
    var tempoRate: Double = 1         // 1 + pitch fader
    var bend: Double = 0              // jog-ring nudge, decays on its own
    var scratching = false
    var scratchTarget: Double = 0
    var loopActive = false
    var loopStart: Double = 0
    var loopEnd: Double = 0
    var reachedEnd = false

    private var currentRate: Double = 0
    private(set) var peak: Float = 0

    // Stems: target gains [drums, bass, other, vocals] and the smoothed gains in use.
    private var stems: StemData?
    var stemGains: [Float] = [1, 1, 1, 1]
    private var stemCurrent: [Float] = [1, 1, 1, 1]

    func setStems(_ data: StemData?) {
        lock.withLock {
            stems = data
            stemCurrent = stemGains
        }
    }

    func setStemGain(_ kind: StemKind, _ gain: Float) {
        lock.withLock { stemGains[kind.rawValue] = gain }
    }

    var seconds: Double { position / fileSampleRate }
    var durationSeconds: Double { Double(frameCount) / fileSampleRate }
    var isLoaded: Bool { frameCount > 0 }

    func setTrack(_ data: PCMData?) {
        lock.withLock {
            pcm = data
            stems = nil
            frameCount = data?.frames ?? 0
            fileSampleRate = data?.sampleRate ?? 44_100
            position = 0
            playing = false
            scratching = false
            loopActive = false
            currentRate = 0
            bend = 0
            reachedEnd = false
        }
    }

    func seek(seconds: Double) {
        lock.withLock {
            position = max(0, min(Double(max(0, frameCount - 1)), seconds * fileSampleRate))
            if scratching { scratchTarget = position }
        }
    }

    func setLoop(active: Bool, start: Double, end: Double) {
        lock.withLock {
            loopActive = active && end > start
            loopStart = start * fileSampleRate
            loopEnd = end * fileSampleRate
        }
    }

    // MARK: Jog wheel (called from the MIDI thread)

    func jogTouch(_ down: Bool, vinylMode: Bool) {
        lock.withLock {
            if down && vinylMode {
                scratching = true
                scratchTarget = position
            } else if !down {
                scratching = false
            }
        }
    }

    /// Platter movement while touched: moves the record under the needle.
    func jogScratch(seconds: Double) {
        lock.withLock {
            if scratching {
                scratchTarget = max(0, scratchTarget + seconds * fileSampleRate)
            } else if !playing {
                position = max(0, min(Double(max(0, frameCount - 1)), position + seconds * fileSampleRate))
            } else {
                bend = max(-0.6, min(0.6, bend + seconds * 2))
            }
        }
    }

    /// Jog ring: nudges tempo while playing, searches while paused.
    func jogNudge(ticks: Double, searchSecondsPerTick: Double) {
        lock.withLock {
            if playing {
                bend = max(-0.6, min(0.6, bend + ticks * 0.01))
            } else {
                position = max(0, min(Double(max(0, frameCount - 1)), position + ticks * searchSecondsPerTick * fileSampleRate))
                if scratching { scratchTarget = position }
            }
        }
    }

    // MARK: Render (audio thread)

    func render(frames n: Int, left outL: UnsafeMutablePointer<Float>, right outR: UnsafeMutablePointer<Float>) {
        lock.lock()
        defer { lock.unlock() }

        guard let pcm, frameCount > 1 else {
            outL.update(repeating: 0, count: n)
            outR.update(repeating: 0, count: n)
            peak *= 0.8
            return
        }

        let L = pcm.left, R = pcm.right
        let ratio = fileSampleRate / outputSampleRate

        // Stem mix: out = g_other·mix + Σ (g_s − g_other)·stem_s for drums, bass, vocals.
        var useStems = false
        var stemPointers: [UnsafeMutablePointer<Float16>] = []
        if let stems, stems.frames == frameCount {
            for i in 0..<4 where abs(stemGains[i] - 1) > 0.0001 || abs(stemCurrent[i] - 1) > 0.0001 { useStems = true }
            if useStems { stemPointers = stems.channels }
        }
        var gD = stemCurrent[0], gB = stemCurrent[1], gO = stemCurrent[2], gV = stemCurrent[3]
        let tD = stemGains[0], tB = stemGains[1], tO = stemGains[2], tV = stemGains[3]
        let smoothing: Float = 0.0025
        let last = Double(frameCount - 1)
        let scratchTau = 0.018 * outputSampleRate
        var localPeak: Float = 0

        if !playing && !scratching && abs(currentRate) < 1e-6 {
            outL.update(repeating: 0, count: n)
            outR.update(repeating: 0, count: n)
            peak *= 0.8
            return
        }

        for i in 0..<n {
            if scratching {
                let target = max(-10, min(10, (scratchTarget - position) / scratchTau))
                currentRate += (target - currentRate) * 0.06
            } else {
                let target = playing ? tempoRate * ratio * (1 + bend) : 0
                currentRate += (target - currentRate) * 0.004
            }

            var l: Float = 0, r: Float = 0
            if position >= 0 && position < last {
                let i0 = Int(position)
                let f = Float(position - Double(i0))
                l = L[i0] + (L[i0 + 1] - L[i0]) * f
                r = R[i0] + (R[i0 + 1] - R[i0]) * f
                if useStems {
                    gD += (tD - gD) * smoothing; gB += (tB - gB) * smoothing
                    gO += (tO - gO) * smoothing; gV += (tV - gV) * smoothing
                    @inline(__always) func stem(_ p: UnsafeMutablePointer<Float16>) -> Float {
                        let a = Float(p[i0]); return a + (Float(p[i0 + 1]) - a) * f
                    }
                    let dD = gD - gO, dB = gB - gO, dV = gV - gO
                    l = gO * l + dD * stem(stemPointers[0]) + dB * stem(stemPointers[2]) + dV * stem(stemPointers[4])
                    r = gO * r + dD * stem(stemPointers[1]) + dB * stem(stemPointers[3]) + dV * stem(stemPointers[5])
                }
            }
            outL[i] = l
            outR[i] = r
            localPeak = max(localPeak, abs(l), abs(r))

            position += currentRate
            if loopActive && currentRate > 0 && position >= loopEnd {
                position -= (loopEnd - loopStart)
            }
            if position < 0 { position = 0 }
            if position >= last {
                position = last
                if playing && !scratching {
                    playing = false
                    reachedEnd = true
                }
            }
        }

        // Element-wise so the audio thread never allocates.
        if useStems {
            stemCurrent[0] = gD; stemCurrent[1] = gB; stemCurrent[2] = gO; stemCurrent[3] = gV
        } else {
            for i in 0..<4 { stemCurrent[i] = stemGains[i] }
        }
        bend *= max(0, 1 - Double(n) / (0.15 * outputSampleRate))
        peak = max(localPeak, peak * 0.85)
    }
}
