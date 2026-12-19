#if DEBUG
    import Foundation

    /// The Beat FX tempo test (`SWIFTBOX_DEBUG_TEMPOTEST`): the effects follow the
    /// tempo of the channel CH SELECT picks.
    extension AppState {
        /// Loads two decks at different tempos, plays deck 1 (so it is the master)
        /// and moves CH SELECT across 1, 2 and MASTER. Logs, for each, the tempo
        /// the audio thread gets and the tempo of the channel in effect. Needs two
        /// decks loaded (`SWIFTBOX_DEBUG_LOAD` with two tracks); the master is
        /// muted. Run it with the FLX10 unplugged to test every channel: a
        /// connected FLX10 owns CH SELECT and the tempo sliders.
        func runBeatFXTempoTest() {
            masterVolume = 0
            Task { @MainActor in
                while decks.count < 2 || decks.prefix(2).contains(where: { !$0.isLoaded || $0.isLoading }) {
                    try? await Task.sleep(for: .milliseconds(100))
                }
                // Two different tempos, so following the wrong deck shows.
                for deck in decks { deck.syncEnabled = false }
                decks[0].setTempo(percent: 4)
                decks[1].setTempo(percent: -6)
                decks[0].play()
                beatFXAuto()
                var passed = true
                for target in [BeatFXTarget.deck1, .deck2, .master] {
                    setBeatFXTarget(target)
                    try? await Task.sleep(for: .milliseconds(300))  // a few ticks
                    // A connected FLX10 owns CH SELECT and may hold another channel:
                    // check the channel in effect, and say so when it differs.
                    let inEffect = settings.beatFXTarget
                    if inEffect != target {
                        tempoLog(
                            "CH \(target.title) asked for, the FLX10's CH SELECT holds \(inEffect.title)"
                        )
                    }
                    let deck = inEffect == .master ? masterDeck : decks[inEffect.rawValue]
                    let expected = deck?.currentBPM ?? 0
                    let sent = audio.fx.debugBeatFX().bpm
                    let ok = abs(sent - expected) < 0.01
                    passed = passed && ok
                    tempoLog(
                        String(
                            format: "CH %@: Beat FX at %.2f BPM, that deck at %.2f BPM %@",
                            inEffect.title,
                            sent,
                            expected,
                            ok ? "ok" : "WRONG",
                        )
                    )
                }
                decks[0].pause()
                tempoLog(passed ? "ALL PASSED" : "FAILED")
            }
        }

        /// One line of the tempo test's log, on stderr.
        private func tempoLog(_ text: String) {
            FileHandle.standardError.write(Data("[tempo] \(text)\n".utf8))
        }
    }
#endif
