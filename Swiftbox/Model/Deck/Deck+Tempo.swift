import Foundation

/// The tempo fader, key lock and BEAT SYNC.
extension Deck {
    /// Sets the tempo, −100 % to +100 %.
    func setTempo(percent: Double) {
        tempoPercent = max(-100, min(100, percent))
    }

    /// Sends the tempo and key lock to the audio thread and the engine.
    func applyTempo() {
        let rate = tempoRate
        voice.tempoRate = rate
        // Key lock: shift the pitch back by the cents playing at `rate` adds
        // (1200 cents an octave; double speed is one octave up).
        chain?.setKeyLockCents(keyLock ? Float(-1200 * log2(rate)) : 0)
    }

    /// BEAT SYNC: matches `master`'s BPM (allowing half and double time) and lines
    /// up the beats.
    func sync(to master: Deck) {
        guard isLoaded, master.isLoaded, master !== self,
            let percent = tempoPercent(matching: master.currentBPM)
        else { return }
        tempoPercent = percent

        // Line up the beats: move by the phase difference, the shorter way
        // round (never more than half a beat).
        var shift = master.beatPhase(at: master.currentTime) - beatPhase(at: currentTime)
        if shift > 0.5 { shift -= 1 }
        if shift < -0.5 { shift += 1 }
        seek(to: currentTime + shift * beatLength(at: currentTime))
    }

    /// The tempo (percent) that plays this track at `bpm`, or at half or double
    /// `bpm` when that's closer (an 87 BPM track syncs to 174 at +0 %): the
    /// target is kept within ×0.67…×1.5 of the track's own BPM. `nil` without a BPM.
    func tempoPercent(matching bpm: Double) -> Double? {
        let base = originalBPM
        guard base > 0, bpm > 0 else { return nil }
        var target = bpm
        while target / base > 1.5 { target /= 2 }
        while target / base < 0.67 { target *= 2 }
        return (target / base - 1) * 100
    }
}
