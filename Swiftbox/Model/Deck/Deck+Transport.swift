import Foundation

/// PLAY/PAUSE, CUE (CDJ style), seeking and hot cues.
extension Deck {
    /// PLAY/PAUSE. While CUE is held, it keeps the track playing after CUE is let go.
    func togglePlay() {
        guard isLoaded else { return }
        if cuePreviewing {
            cuePreviewing = false  // latch playback started from the cue button
            return
        }
        isPlaying ? pause() : play()
    }

    /// Starts playback.
    func play() {
        guard isLoaded else { return }
        voice.lock.withLock { voice.playing = true }
        isPlaying = true
    }

    /// Stops playback where it is.
    func pause() {
        voice.lock.withLock { voice.playing = false }
        isPlaying = false
    }

    /// CDJ-style cue: set the cue while paused, preview while held, return when playing.
    func cueDown() {
        guard isLoaded else { return }
        if isPlaying {
            pause()
            seek(to: cuePoint)
        } else if isAtCue {
            cuePreviewing = true
            play()
        } else {
            cuePoint = quantized(currentTime)
            seek(to: cuePoint)
        }
    }

    /// CUE let go: back to the cue point and paused, unless PLAY was pressed meanwhile.
    func cueUp() {
        guard cuePreviewing else { return }
        cuePreviewing = false
        pause()
        seek(to: cuePoint)
    }

    /// Moves the playhead to `seconds`.
    func seek(to seconds: Double) {
        voice.seek(seconds: seconds)
    }

    /// SHIFT + PLAY/PAUSE: back to the cue point and play (Stutter).
    func stutter() {
        guard isLoaded else { return }
        cuePreviewing = false
        seek(to: cuePoint)
        play()
    }

    /// SHIFT + CUE: back to the beginning of the track.
    func jumpToStart() {
        guard isLoaded else { return }
        if cuePreviewing {
            cuePreviewing = false
            pause()
        }
        seek(to: 0)
    }

    /// The playhead is on the cue point.
    var isAtCue: Bool { abs(currentTime - cuePoint) < Deck.cueTolerance }
    /// Playback stopped at the last frame; play isn't possible from here.
    var isAtEnd: Bool { isLoaded && currentTime >= duration - 0.01 }
    /// The platter is held (vinyl mode), so the deck isn't playing freely.
    var isScratching: Bool { voice.lock.withLock { voice.scratching } }

    /// Takes over what the audio thread changed: the track reached its end, or
    /// playback stopped or started there.
    func syncPlayState() {
        if voice.reachedEnd {
            voice.reachedEnd = false
            isPlaying = false
        }
        if isPlaying != voice.playing && !cuePreviewing {
            isPlaying = voice.playing
        }
    }

    // MARK: - Hot cues

    /// Plays from hot cue `slot` (0…7), or sets it here when it's empty.
    func triggerHotCue(_ slot: Int) {
        guard isLoaded, slot >= 0, slot < 8 else { return }
        if let cue = hotCues[slot] {
            seek(to: cue.time)
            if let end = cue.loopEnd, end > cue.time {
                setLoop(start: cue.time, end: end)
            }
            if !isPlaying { play() }
        } else {
            hotCues[slot] = HotCue(
                time: quantized(currentTime),
                color: RekordboxPalette.hotCueColor(slot: slot, colorIndex: nil),
            )
        }
    }

    /// Clears hot cue `slot` (0…7). Only in Swiftbox: rekordbox's files are never changed.
    func deleteHotCue(_ slot: Int) {
        guard slot >= 0, slot < 8 else { return }
        hotCues[slot] = nil
    }
}
