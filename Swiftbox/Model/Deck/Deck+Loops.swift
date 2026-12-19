import Foundation

/// Loops and beat jump.
extension Deck {
    /// Starts a loop of `beats` beats from the current beat, or ends it when the
    /// same loop is already playing.
    func autoLoop(beats: Double) {
        guard isLoaded else { return }
        if loopActive && loopBeats == beats {
            exitLoop()
            return
        }
        loopBeats = beats
        let start: Double
        if quantize, let index = beatIndex(at: currentTime) {
            start = analysis.beats[index].time
        } else {
            start = currentTime
        }
        setLoop(start: start, end: start + beats * beatLength(at: start))
    }

    /// The FLX10's 4 BEAT/EXIT, as AlphaTheta's hardware diagram for rekordbox
    /// gives it: a 4-beat loop when no loop plays, and leaving the loop when one does.
    func fourBeatLoopOrExit() {
        if loopActive {
            exitLoop()
        } else {
            autoLoop(beats: 4)
        }
    }

    /// LOOP IN: marks where the next loop starts.
    func loopIn() {
        guard isLoaded else { return }
        loopStart = quantized(currentTime)
        pendingLoopIn = true
        if loopActive { exitLoop() }
    }

    /// LOOP OUT: starts the loop from LOOP IN to here.
    func loopOut() {
        guard isLoaded, pendingLoopIn else { return }
        let end = quantized(currentTime)
        guard end > loopStart + 0.01 else { return }  // at least 10 ms long
        pendingLoopIn = false
        loopBeats = ((end - loopStart) / beatLength(at: loopStart) * 4).rounded() / 4
        setLoop(start: loopStart, end: end)
    }

    /// RELOOP/EXIT: leaves the loop, or goes back into the last one.
    func reloopExit() {
        if loopActive {
            exitLoop()
        } else if loopEnd > loopStart {
            setLoop(start: loopStart, end: loopEnd)
            seek(to: loopStart)
        }
    }

    /// Halves (0.5) or doubles (2) the loop, keeping its start: 1/32 to 64 beats.
    func resizeLoop(by factor: Double) {
        let newBeats = max(1.0 / 32, min(64, loopBeats * factor))
        loopBeats = newBeats
        guard loopActive else { return }
        setLoop(start: loopStart, end: loopStart + newBeats * beatLength(at: loopStart))
        if currentTime > loopEnd { seek(to: loopStart) }
    }

    /// Jumps forward (positive) or back (negative) by `beats` beats, taking an
    /// active loop along.
    func beatJump(_ beats: Double) {
        guard isLoaded else { return }
        let offset = beats * beatLength(at: currentTime)
        if loopActive { setLoop(start: loopStart + offset, end: loopEnd + offset) }
        seek(to: max(0, currentTime + offset))
    }

    /// Plays a loop between `start` and `end` (seconds).
    func setLoop(start: Double, end: Double) {
        loopStart = start
        loopEnd = end
        loopActive = true
        voice.setLoop(active: true, start: start, end: end)
    }

    /// Leaves the loop; playback carries on past its end.
    func exitLoop() {
        loopActive = false
        voice.setLoop(active: false, start: loopStart, end: loopEnd)
    }
}
