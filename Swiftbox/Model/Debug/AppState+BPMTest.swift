#if DEBUG
    import Foundation

    /// The jog screen BPM test (`SWIFTBOX_DEBUG_BPMTEST`): shows how the FLX10's
    /// jog screens read the state report's BPM bytes.
    extension AppState {
        /// With a track on deck 1, sends fixed BPM bytes for 8 s each (a 2 s blank
        /// before each), then the deck's own BPM at two tempos. Logs what to read.
        /// A high nibble of 5 reads .3 if the screen takes sixteenths and .5 if
        /// tenths; 11 reads .6 if it cuts the sixteenths to tenths, .7 if it rounds.
        func runBPMTest() {
            Task { @MainActor in
                let deck = decks[0]
                while !deck.isLoaded || deck.isLoading { try? await Task.sleep(for: .milliseconds(100)) }
                try? await Task.sleep(for: .seconds(4))  // let the waveform upload finish
                for (step, nibble) in [5, 11, 8].enumerated() {
                    screens.debugSetBPMBytes((0, 0))
                    try? await Task.sleep(for: .seconds(2))
                    screens.debugSetBPMBytes((120, UInt8(nibble << 4)))
                    bpmLog("step \(step + 1): sending 120 and \(nibble)/16; read the jog screen's BPM")
                    try? await Task.sleep(for: .seconds(8))
                }
                screens.debugSetBPMBytes(nil)
                for (step, fraction) in [0.47, 0.73].enumerated() {
                    let original = deck.originalBPM
                    guard original > 0 else { break }
                    deck.setTempo(percent: ((floor(original) + fraction) / original - 1) * 100)
                    try? await Task.sleep(for: .seconds(1))
                    bpmLog("step \(step + 4): the deck's own BPM; the Mac shows \(deck.bpmText)")
                    try? await Task.sleep(for: .seconds(8))
                }
                deck.setTempo(percent: 0)
                bpmLog("done")
            }
        }

        /// One line of the BPM test's log, on stderr.
        private func bpmLog(_ text: String) {
            FileHandle.standardError.write(Data("[bpm] \(text)\n".utf8))
        }
    }
#endif
