import Foundation

/// The deck's beat grid: BPM, beats, bars, phase, quantize and the memory
/// cue countdown, all from rekordbox's analysis.
extension Deck {
    /// The BPM at `time`, from the beat grid, or the track's BPM if it has no grid.
    func bpm(at time: Double) -> Double {
        if let beat = beatIndex(at: time).map({ analysis.beats[$0] }), beat.bpm > 0 { return beat.bpm }
        return track?.bpm ?? 0
    }

    /// Seconds per beat at `time` (half a second, 120 BPM, when there's no BPM).
    func beatLength(at time: Double) -> Double {
        let bpm = bpm(at: time)
        return bpm > 0 ? 60 / bpm : 0.5
    }

    /// Index of the last beat at or before `time`.
    func beatIndex(at time: Double) -> Int? {
        let beats = analysis.beats
        guard !beats.isEmpty else { return nil }
        if time < beats[0].time { return 0 }
        // Binary search: the answer stays within lowest…highest.
        var lowest = 0
        var highest = beats.count - 1
        while lowest < highest {
            let middle = (lowest + highest + 1) / 2
            if beats[middle].time <= time {
                lowest = middle
            } else {
                highest = middle - 1
            }
        }
        return lowest
    }

    /// Position on the beat grid in beats (fractional), or nil without a grid.
    func beatPosition(at time: Double) -> Double? {
        guard let index = beatIndex(at: time) else { return nil }
        return Double(index) + (time - analysis.beats[index].time) / beatLength(at: time)
    }

    /// Next memory cue ahead of the playhead: whole beats left on the beat grid
    /// (counting the beat you're in, like a CDJ), or seconds without a grid.
    func nextMemoryCueCountdown(at now: Double) -> (beats: Int?, seconds: Double)? {
        // A cue less than 20 ms ahead is playing now: count to the next one.
        guard let cue = memoryCues.first(where: { $0 > now + 0.02 }) else { return nil }
        var beats: Int?
        if let playheadBeat = beatPosition(at: now), let cueBeat = beatPosition(at: cue) {
            // A hair under, so a cue exactly on a beat isn't counted one beat early.
            beats = max(0, Int((cueBeat - playheadBeat - 0.001).rounded(.up)))
        }
        return (beats, cue - now)
    }

    /// How far into the beat `time` is: 0 on the beat, up to (not including) 1.
    func beatPhase(at time: Double) -> Double {
        let length = beatLength(at: time)
        let anchor: Double
        if let index = beatIndex(at: time) { anchor = analysis.beats[index].time } else { anchor = 0 }
        let phase = (time - anchor) / length
        return phase - floor(phase)
    }

    /// `time` moved to the nearest beat when quantize is on; otherwise unchanged.
    func quantized(_ time: Double) -> Double {
        guard quantize else { return time }
        let beats = analysis.beats
        guard let index = beatIndex(at: time) else {
            let length = beatLength(at: time)
            return (time / length).rounded() * length
        }
        let candidates = [index, min(index + 1, beats.count - 1)].map { beats[$0].time }
        return candidates.min { abs($0 - time) < abs($1 - time) } ?? time
    }
}
