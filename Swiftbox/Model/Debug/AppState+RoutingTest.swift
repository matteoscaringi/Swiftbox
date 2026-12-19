#if DEBUG
    import Foundation

    /// The audio routing test (`SWIFTBOX_DEBUG_ROUTINGTEST`); needs the FLX10.
    extension AppState {
        // MARK: - The test

        /// Checks the position sync with the FLX10, the master and headphones
        /// outputs, the limiter and the meters. Measures what leaves for the
        /// device, then sends silence, so nothing is heard.
        func runRoutingTest() {
            audio.debugSilence = true
            Task { @MainActor in
                while !controllerConnected { try? await Task.sleep(for: .milliseconds(100)) }
                try? await Task.sleep(for: .seconds(2))
                logPositionSync()
                while decks.prefix(2).contains(where: { !$0.isLoaded || $0.isLoading }) {
                    try? await Task.sleep(for: .milliseconds(100))
                }
                resetFirstTwoDecks()
                await testCueRouting()
                await testMasterGain()
                await testMeters()
                await testOverload()
                logLaneWidths()
                await testZoom()
                routingLog("done")
            }
        }

        // MARK: - Steps

        /// Logs the controls as the FLX10 reported them when it connected.
        private func logPositionSync() {
            let firstFour = decks.prefix(4)
            routingLog(
                "position sync: faders \(firstFour.map { String(format: "%.2f", $0.fader) }), crossfader \(String(format: "%.2f", crossfader)), assign \(firstFour.map(\.crossfaderAssign.rawValue))"
            )
            routingLog(
                "  trim \(firstFour.map { String(format: "%.2f", $0.trim) }), EQ hi \(firstFour.map { String(format: "%.2f", $0.eqHigh) }), tempo \(decks.prefix(2).map { String(format: "%+.2f%%", $0.tempoPercent) })"
            )
            routingLog(
                "  Beat FX \(settings.beatFXType) on \(settings.beatFXTarget), FX parts \(fxParts.count) of 3 (must stay 3), master cue \(masterCue)"
            )
            routingLog(
                "routing: hardware monitoring \(hardwareMonitoring) (mix \(audio.mix.hardwareMonitor)), device \(currentDevice?.name ?? "-") with \(currentDevice?.outputChannels ?? 0) outputs"
            )
        }

        /// Puts decks 1 and 2 in a known state: fader up, no crossfader, TRIM and
        /// EQ at the centre, not cued.
        private func resetFirstTwoDecks() {
            for deck in decks.prefix(2) {
                deck.fader = 1
                deck.crossfaderAssign = .thru
                deck.trim = 0.5
                deck.eqHigh = 0.5
                deck.eqMid = 0.5
                deck.eqLow = 0.5
                deck.headphoneCue = false
            }
            masterCue = false
            masterVolume = 0.5  // must not matter with the FLX10
        }

        /// Plays deck 1 and checks what reaches the master and the headphones,
        /// cued or not, with its fader up or down, and with MASTER CUE.
        private func testCueRouting() async {
            decks[0].seek(to: 60)
            decks[0].play()
            await logOutputs("deck 1 playing, nothing cued: ", expecting: "phones must be silent")
            decks[0].headphoneCue = true
            await logOutputs("deck 1 cued:                  ", expecting: "phones ≈ deck 1")
            decks[0].fader = 0
            await logOutputs("deck 1 cued, fader down:      ", expecting: "master silent, phones unchanged")
            decks[0].fader = 1
            decks[0].headphoneCue = false
            masterCue = true
            await logOutputs("MASTER CUE only:              ", expecting: "phones = master")
            masterCue = false
        }

        /// Checks that Swiftbox's own master knob doesn't change the level: with
        /// the FLX10, its MASTER LEVEL sets it. Compares the master's level after
        /// Swiftbox's gain with its level before, in the same blocks.
        private func testMasterGain() async {
            for knob in [0.5, 1.0] {
                masterVolume = knob
                try? await Task.sleep(for: .milliseconds(300))
                var ratios: [Float] = []
                for _ in 0..<20 {
                    try? await Task.sleep(for: .milliseconds(25))
                    if audio.debugMaster > 0.001 {
                        ratios.append(audio.debugMasterOut / audio.debugMaster)
                    }
                }
                let ratio = ratios.isEmpty ? 0 : ratios.reduce(0, +) / Float(ratios.count)
                routingLog(
                    String(
                        format:
                            "Swiftbox master knob %.1f: master gain %.2f dB (must be 0: the FLX10's MASTER LEVEL sets it)",
                        knob,
                        20 * log10(max(ratio, 0.000001)),
                    )
                )
            }
        }

        /// Logs the meters and the values sent to the FLX10's meters while deck 1
        /// plays, then with its EQs killed (the meter is after the EQ).
        private func testMeters() async {
            try? await Task.sleep(for: .milliseconds(300))
            routingLog(
                String(
                    format: "meters: deck 1 %.1f dBFS → FLX10 CC value %d, deck 2 %.1f dBFS → %d",
                    decks[0].meterDB,
                    Int(controller.debugRaw(status: 0xB0, 0x02) ?? 255),
                    decks[1].meterDB,
                    Int(controller.debugRaw(status: 0xB1, 0x02) ?? 255),
                )
            )
            decks[0].eqLow = 0
            decks[0].eqMid = 0
            decks[0].eqHigh = 0
            try? await Task.sleep(for: .seconds(2.5))
            routingLog(
                String(
                    format:
                        "meters: deck 1 with all EQs killed %.1f dBFS → %d (falls: the meter is after the EQ)",
                    decks[0].meterDB,
                    Int(controller.debugRaw(status: 0xB0, 0x02) ?? 255),
                )
            )
            decks[0].eqLow = 0.5
            decks[0].eqMid = 0.5
            decks[0].eqHigh = 0.5
        }

        /// Plays both decks with TRIM fully up and checks that the limiter keeps
        /// the output under −0.3 dBFS.
        private func testOverload() async {
            decks[1].seek(to: 60)
            decks[1].play()
            decks[0].trim = 1
            decks[1].trim = 1
            audio.debugMasterOutPeak = 0
            try? await Task.sleep(for: .seconds(3))
            routingLog(
                String(
                    format:
                        "overload: master before the limiter peaks %.1f dBFS (meter), out peak %.2f dBFS (limit -0.30)",
                    masterMeterDB,
                    20 * log10(max(audio.debugMasterOutPeak, 0.000001)),
                )
            )
            for deck in decks { deck.pause() }
            decks[0].trim = 0.5
            decks[1].trim = 0.5
        }

        /// Sets deck 2 to deck 1's BPM and logs both lanes: they must show the
        /// same number of beats across.
        private func logLaneWidths() {
            decks[1].tempoPercent = (decks[0].originalBPM / decks[1].originalBPM - 1) * 100
            for deck in decks.prefix(2) {
                let span = settings.zoomSeconds * deck.tempoRate
                routingLog(
                    String(
                        format: "lane %d: %.1f BPM at %+.2f%%, %.2f s of track across, %.2f beats across",
                        deck.number,
                        deck.currentBPM,
                        deck.tempoPercent,
                        span,
                        span * deck.originalBPM / 60,
                    )
                )
            }
        }

        /// SHIFT + rotary selector: one tick right zooms in, one left zooms back out.
        private func testZoom() async {
            settings.zoomSeconds = 10
            // The rotary selector with SHIFT: CC 0x64 on channel 7, 01 right, 7F left.
            controller.handle(MIDIMessage(status: 0xB6, data1: 0x64, data2: 0x01))
            try? await Task.sleep(for: .milliseconds(200))
            let zoomedIn = settings.zoomSeconds
            controller.handle(MIDIMessage(status: 0xB6, data1: 0x64, data2: 0x7F))
            try? await Task.sleep(for: .milliseconds(200))
            routingLog(
                String(
                    format: "zoom: 10 s → SHIFT+turn right %.2f s → left %.2f s",
                    zoomedIn,
                    settings.zoomSeconds,
                )
            )
            settings.zoomSeconds = 10
        }

        // MARK: - Measuring and logging

        /// Writes a line of the test's results to stderr.
        private func routingLog(_ text: String) {
            FileHandle.standardError.write(Data("[routing] \(text)\n".utf8))
        }

        /// A linear level as dB, for the log.
        private func decibelText(_ level: Float) -> String {
            level > 0 ? String(format: "%6.1f dB", 20 * log10(level)) : "  silent"
        }

        /// Measures the outputs and logs them after `label`, with what they should be.
        private func logOutputs(_ label: String, expecting expectation: String) async {
            let levels = await measureOutputs()
            routingLog(
                "\(label) master \(decibelText(levels.master))  phones \(decibelText(levels.phones))   (\(expectation))"
            )
        }

        /// The master and headphone output peaks: the highest of 20 readings, 25 ms
        /// apart, after 400 ms for the change to settle.
        private func measureOutputs() async -> (master: Float, phones: Float) {
            try? await Task.sleep(for: .milliseconds(400))
            var master: Float = 0
            var phones: Float = 0
            for _ in 0..<20 {
                try? await Task.sleep(for: .milliseconds(25))
                master = max(master, audio.debugMasterOut)
                phones = max(phones, audio.debugPhonesOut)
            }
            return (master, phones)
        }
    }
#endif
