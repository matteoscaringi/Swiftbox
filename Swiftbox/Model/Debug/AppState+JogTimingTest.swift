#if DEBUG
    import Foundation

    /// The jog screen timing test (`SWIFTBOX_DEBUG_JOGTIMING`): measures the jog
    /// screens' writer while deck 1 plays through the moves that change its time.
    extension AppState {
        /// Plays deck 1 (from a minute in, master muted) for about a minute: steady
        /// play, a tempo change, a beat jump back, a 4-beat loop, a pause, then a
        /// BPM with a half to read off the jog screen. The
        /// writer logs its timing every 5 s; each step is logged as it starts.
        /// Needs the FLX10 connected and a track loaded on deck 1.
        func runJogTimingTest() {
            masterVolume = 0
            screens.debugStartTiming()
            Task { @MainActor in
                let deck = decks[0]
                while !deck.isLoaded || deck.isLoading { try? await Task.sleep(for: .milliseconds(100)) }
                deck.syncEnabled = false
                deck.seek(to: 60)
                jogLog("steady play (15 s)")
                deck.play()
                try? await Task.sleep(for: .seconds(15))
                jogLog("tempo +3 % (5 s)")
                deck.setTempo(percent: deck.tempoPercent + 3)
                try? await Task.sleep(for: .seconds(5))
                jogLog("beat jump back 8 beats (5 s)")
                deck.beatJump(-8)
                try? await Task.sleep(for: .seconds(5))
                jogLog("4-beat loop (10 s)")
                deck.autoLoop(beats: 4)
                try? await Task.sleep(for: .seconds(10))
                deck.exitLoop()
                jogLog("pause (3 s), then play (7 s)")
                deck.pause()
                try? await Task.sleep(for: .seconds(3))
                deck.play()
                try? await Task.sleep(for: .seconds(7))
                deck.pause()
                deck.setTempo(percent: deck.tempoPercent - 3)
                await showHalfBPM(on: deck)
                jogLog("done")
            }
        }

        /// Sets the deck's tempo so it plays at a whole BPM and a half (126.50,
        /// say) for 10 s, and logs it: the jog screen's reading tells how it
        /// decodes the BPM's fraction. The community's sources disagree:
        /// sixteenths would show .5, tenths .8 (the half is sent as 8/16).
        private func showHalfBPM(on deck: Deck) async {
            let original = deck.originalBPM
            guard original > 0 else { return }
            let target = floor(original) + 0.5
            deck.setTempo(percent: (target / original - 1) * 100)
            deck.play()
            jogLog(
                String(
                    format: "BPM check (10 s): read the jog screen's BPM; Swiftbox shows %.2f",
                    deck.currentBPM,
                )
            )
            try? await Task.sleep(for: .seconds(10))
            deck.pause()
            deck.setTempo(percent: 0)
        }

        /// One line of the jog timing test's log, on stderr.
        private func jogLog(_ text: String) {
            FileHandle.standardError.write(Data("[jog] step: \(text)\n".utf8))
        }
    }
#endif
