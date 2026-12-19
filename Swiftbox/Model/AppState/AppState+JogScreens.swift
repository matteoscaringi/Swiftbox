import Foundation

/// The FLX10's jog screens (see `FLX10Screens`).
extension AppState {
    /// Keeps a deck's jog screen up to date: loads the track's waveform and
    /// artwork when they change, and sends its time, BPM, tempo and key.
    func updateJogScreen(_ deck: Deck) {
        guard deck.id < 4, screens.isConnected else { return }
        let state = Self.jogScreenState(of: deck)
        guard state.loaded, let waveform = deck.waveform else {
            if screenLoads[deck.id] != nil {
                screenLoads[deck.id] = nil
                screens.setState(state, deck: deck.id)
            }
            return
        }
        let load = "\(deck.track?.id ?? "")|\(waveform.count)|\(deck.artwork != nil)"
        if screenLoads[deck.id] != load {
            screenLoads[deck.id] = load
            screens.load(
                deck: deck.id,
                entries: waveform.jogScreenEntries,
                state: state,
                artwork: deck.artwork,
            )
        } else {
            screens.setState(state, deck: deck.id)
        }
    }

    /// What `deck`'s jog screen shows now. Its BPM is `Deck.displayedBPM`, the
    /// number the Mac's screens show too.
    static func jogScreenState(of deck: Deck) -> FLX10Screens.DeckState {
        let rate = max(0.05, deck.tempoRate)  // never divide by a stopped tempo (−100 %)
        var state = FLX10Screens.DeckState()
        state.loaded = deck.isLoaded && deck.waveform != nil
        state.playing = deck.isPlaying
        state.played = deck.currentTime / rate
        state.length = deck.duration / rate
        state.bpm = deck.displayedBPM
        state.tempoPercent = deck.tempoPercent
        state.keyByte = FLX10Screens.keyByte(deck.track?.key ?? "")
        state.entriesPerWallSecond = WaveformData.columnsPerSecond * rate
        return state
    }
}
