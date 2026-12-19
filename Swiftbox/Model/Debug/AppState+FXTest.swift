#if DEBUG
    import Foundation

    /// The automated FX tests (`SWIFTBOX_DEBUG_FXTEST` and `SWIFTBOX_DEBUG_PARTTEST`).
    extension AppState {
        // MARK: - FX test

        /// End-to-end check of the FX in the real engine, with the master muted.
        /// Plays deck 1 silently and logs RMS meters to stderr.
        func runFXTest() {
            masterVolume = 0
            Task { @MainActor in
                let deck = decks[0]
                while !deck.isLoaded || deck.isLoading { try? await Task.sleep(for: .milliseconds(100)) }
                fxLog("device \(currentDevice?.name ?? "none")")
                deck.seek(to: 60)
                deck.play()
                try? await Task.sleep(for: .seconds(1))
                let levels = await fxMeters()
                fxLog(
                    String(
                        format: "dry           deck pre %.4f post %.4f  master %.4f",
                        levels.pre,
                        levels.post,
                        levels.master,
                    )
                )
                await testColorFX(on: deck)
                await testBeatFX()
                await testEchoTail(on: deck)
                fxLog("done")
            }
        }

        /// Every Color FX at both ends of the knob: deck 1's level before and after it.
        private func testColorFX(on deck: Deck) async {
            for type in ColorFXType.allCases {
                settings.colorFXType = type
                for amount in [0.1, 0.9] {
                    deck.filter = amount
                    try? await Task.sleep(for: .milliseconds(400))
                    let levels = await fxMeters()
                    fxLog(
                        String(
                            format: "CFX %-8@ %+.1f deck pre %.4f post %.4f  (%+.1f dB)",
                            type.title,
                            (amount - 0.5) * 2,
                            levels.pre,
                            levels.post,
                            20 * log10(max(levels.post, 1e-6) / max(levels.pre, 1e-6)),
                        )
                    )
                }
            }
            deck.filter = 0.5
            settings.colorFXType = .filter
            try? await Task.sleep(for: .milliseconds(300))
        }

        /// Every Beat FX on the master, fully up: the master's level while it is on.
        private func testBeatFX() async {
            settings.beatFXTarget = .master
            for type in BeatFXType.allCases {
                selectBeatFX(type)
                setBeatFXLevel(1)
                setBeatFX(on: true)
                try? await Task.sleep(for: .milliseconds(900))
                let levels = await fxMeters()
                setBeatFX(on: false)
                fxLog(String(format: "BFX %-9@ on  master %.4f", type.title, levels.master))
            }
        }

        /// Tails: echo on, stop the deck, the master should keep ringing and then fade.
        private func testEchoTail(on deck: Deck) async {
            selectBeatFX(.echo)
            setBeatFX(on: true)
            try? await Task.sleep(for: .milliseconds(1500))
            setBeatFX(on: false)
            deck.pause()
            try? await Task.sleep(for: .milliseconds(200))
            var levels = await fxMeters()
            fxLog(
                String(
                    format: "ECHO tail after stop: master %.4f (deck %.4f)",
                    levels.master,
                    levels.pre,
                )
            )
            try? await Task.sleep(for: .seconds(6))
            levels = await fxMeters()
            fxLog(String(format: "ECHO tail 6 s later: master %.5f", levels.master))
        }

        /// Writes a line of the FX test's results to stderr.
        private func fxLog(_ text: String) {
            FileHandle.standardError.write(Data("[fx] \(text)\n".utf8))
        }

        /// Average levels over 300 ms: deck 1 before and after its FX, and the master.
        private func fxMeters() async -> (pre: Float, post: Float, master: Float) {
            var pre: Float = 0
            var post: Float = 0
            var master: Float = 0
            for _ in 0..<10 {
                try? await Task.sleep(for: .milliseconds(30))
                pre += audio.debugDeckPre
                post += audio.debugDeckPost
                master += audio.debugMaster
            }
            return (pre / 10, post / 10, master / 10)
        }

        // MARK: - FX Part Select test

        /// FX Part Select on real stems (`SWIFTBOX_DEBUG_PARTTEST`): how the deck
        /// splits between the effects bus and the dry bus for each selection.
        func runPartTest() {
            masterVolume = 0
            Task { @MainActor in
                let deck = decks[0]
                while !deck.isLoaded || deck.isLoading { try? await Task.sleep(for: .milliseconds(100)) }
                while !deck.stemsReady { try? await Task.sleep(for: .milliseconds(200)) }
                deck.seek(to: 60)
                deck.play()
                try? await Task.sleep(for: .seconds(1))
                await testPartSelections(on: deck)
                await testHighPassOnVocal(on: deck)
                fxParts = Set(FXPart.allCases)
                pushFXParts()
                deck.pause()
                partLog("done")
            }
        }

        /// Each FX Part selection: the levels on the FX and dry buses.
        private func testPartSelections(on deck: Deck) async {
            let selections: [(String, Set<FXPart>)] = [
                ("ALL", Set(FXPart.allCases)), ("VOCAL", [.vocal]), ("DRUMS", [.drums]),
                ("INST", [.inst]), ("VOCAL+DRUMS", [.vocal, .drums]),
            ]
            for (name, parts) in selections {
                fxParts = parts
                pushFXParts()
                try? await Task.sleep(for: .milliseconds(400))
                let levels = await partMeters()
                partLog(
                    String(
                        format: "%-12@ fx bus %.4f  dry bus %.4f  after FX %.4f  master %.4f",
                        name,
                        levels.fx,
                        levels.dry,
                        levels.post,
                        levels.master,
                    ) + "  " + deck.voice.debugFXSend + " stems \(deck.voice.stemGains)"
                )
            }
        }

        /// A strong high-pass on VOCAL only: the dry parts keep the master full.
        private func testHighPassOnVocal(on deck: Deck) async {
            settings.colorFXType = .filter
            for (name, parts) in [("ALL", Set(FXPart.allCases)), ("VOCAL", [FXPart.vocal])] {
                fxParts = parts
                pushFXParts()
                deck.filter = 0.97
                try? await Task.sleep(for: .milliseconds(500))
                let levels = await partMeters()
                partLog(
                    String(
                        format: "HPF on %-6@ fx bus %.4f  dry bus %.4f  after FX %.4f  master %.4f",
                        name,
                        levels.fx,
                        levels.dry,
                        levels.post,
                        levels.master,
                    )
                )
                deck.filter = 0.5
            }
        }

        /// Writes a line of the FX Part Select test's results to stderr.
        private func partLog(_ text: String) {
            FileHandle.standardError.write(Data("[part] \(text)\n".utf8))
        }

        /// Average levels over 600 ms: deck 1's FX and dry buses, after its FX, and the master.
        private func partMeters() async -> (fx: Float, dry: Float, post: Float, master: Float) {
            var fx: Float = 0
            var dry: Float = 0
            var post: Float = 0
            var master: Float = 0
            for _ in 0..<20 {
                try? await Task.sleep(for: .milliseconds(30))
                fx += audio.debugDeckPre
                dry += audio.debugDeckDry
                post += audio.debugDeckPost
                master += audio.debugMaster
            }
            return (fx / 20, dry / 20, post / 20, master / 20)
        }
    }
#endif
