#if DEBUG
    import AppKit

    /// The PLAY/CUE light test (`SWIFTBOX_DEBUG_LIGHTTEST`); needs the FLX10.
    extension AppState {
        // MARK: - Deck 1's buttons (notes on channel 1, from FLX10Mapping)

        /// PLAY/PAUSE.
        private static let playNote: UInt8 = 0x0B
        /// CUE.
        private static let cueNote: UInt8 = 0x0C
        /// The jog's top, touched.
        private static let jogTouchNote: UInt8 = 0x36
        /// SHIFT + PLAY/PAUSE: stutter from the cue point.
        private static let shiftPlayNote: UInt8 = 0x47
        /// SHIFT + CUE: back to the track's start.
        private static let shiftCueNote: UInt8 = 0x48

        // MARK: - The test

        /// Drives deck 1 through every PLAY/CUE light state by pressing the
        /// controller's buttons (through its MIDI input) and logs the lights sent,
        /// sampled every 50 ms for a second: # lit, . dark.
        func runTransportLightTest() {
            masterVolume = 0
            Task { @MainActor in
                let deck = decks[0]
                while !controllerConnected { try? await Task.sleep(for: .milliseconds(100)) }
                await checkLights("no track", play: "off", cue: "off")
                while !deck.isLoaded || deck.isLoading { try? await Task.sleep(for: .milliseconds(100)) }
                try? await Task.sleep(for: .milliseconds(500))
                await checkLights("loaded, paused on cue", play: "slow", cue: "on")
                await testCueButton(on: deck)
                await testPlaying(on: deck)
                deck.seek(to: deck.duration - 1.5)
                await press(Self.playNote)
                try? await Task.sleep(for: .seconds(2.5))
                await checkLights("played to the end", play: "off", cue: "off")
                lightLog("done")
            }
        }

        /// Paused away from the cue: CUE blinks fast; pressing or holding it sets
        /// and previews the cue.
        private func testCueButton(on deck: Deck) async {
            deck.seek(to: 60)
            try? await Task.sleep(for: .milliseconds(200))
            await checkLights("paused elsewhere", play: "slow", cue: "fast")
            await press(Self.cueNote)
            await checkLights("CUE pressed: new cue here", play: "slow", cue: "on")
            hold(Self.cueNote, down: true)
            try? await Task.sleep(for: .milliseconds(150))
            await checkLights("CUE held: previewing", play: "slow", cue: "on")
            hold(Self.cueNote, down: false)
            try? await Task.sleep(for: .milliseconds(200))
            await checkLights("CUE let go: back on cue", play: "slow", cue: "on")
        }

        /// Playing: the platter held, SHIFT+CUE, pausing, SHIFT+PLAY and CUE as back cue.
        private func testPlaying(on deck: Deck) async {
            await press(Self.playNote)
            await checkLights("PLAY pressed: playing", play: "on", cue: "on")
            hold(Self.jogTouchNote, down: true)
            try? await Task.sleep(for: .milliseconds(150))
            await checkLights("playing, platter held", play: "on", cue: "fast")
            hold(Self.jogTouchNote, down: false)
            try? await Task.sleep(for: .milliseconds(150))
            await press(Self.shiftCueNote)
            await checkLights("SHIFT+CUE: track start, playing", play: "on", cue: "on")
            await press(Self.playNote)
            await checkLights("PLAY pressed: paused near start", play: "slow", cue: "fast")
            await press(Self.shiftPlayNote)
            await checkLights("SHIFT+PLAY: stutter from cue", play: "on", cue: "on")
            await press(Self.cueNote)
            await checkLights("CUE while playing: back cue", play: "slow", cue: "on")
        }

        // MARK: - Pressing and watching

        /// Writes a line of the test's results to stderr.
        private func lightLog(_ text: String) {
            FileHandle.standardError.write(Data("[lights] \(text)\n".utf8))
        }

        /// Sends deck 1's `note` pressed or let go, as the controller would.
        private func hold(_ note: UInt8, down: Bool) {
            controller.handle(MIDIMessage(status: 0x90, data1: note, data2: down ? 0x7F : 0x00))
        }

        /// Presses and releases a deck 1 button, as the controller would send it.
        private func press(_ note: UInt8, hold seconds: Double = 0.15) async {
            hold(note, down: true)
            try? await Task.sleep(for: .seconds(seconds))
            hold(note, down: false)
            try? await Task.sleep(for: .milliseconds(150))
        }

        /// One light's state now: "#" on, "." off.
        private func lightSample(_ action: ControlAction) -> String {
            controller.debugLED(ControlBinding(action: action, deck: 0, index: 0)) == 0x7F ? "#" : "."
        }

        /// Watches the PLAY and CUE lights (and their SHIFT layers, which must
        /// match) for a second, and logs how they behaved next to how they should.
        private func checkLights(_ state: String, play expectedPlay: String, cue expectedCue: String) async {
            let deck = decks[0]
            var play = ""
            var cue = ""
            var shiftPlay = ""
            var shiftCue = ""
            for _ in 0..<20 {
                play += lightSample(.play)
                cue += lightSample(.cue)
                shiftPlay += lightSample(.playStutter)
                shiftCue += lightSample(.jumpToStart)
                try? await Task.sleep(for: .milliseconds(50))
            }
            let shiftMatches = play == shiftPlay && cue == shiftCue
            let passed =
                lightPattern(play) == expectedPlay && lightPattern(cue) == expectedCue && shiftMatches
            lightLog(
                String(
                    format: "%@ %-34@ PLAY %@ %-5@ CUE %@ %-5@ (t %.2f, cue %.2f)",
                    passed ? "ok  " : "FAIL",
                    state as NSString,
                    play,
                    lightPattern(play) as NSString,
                    cue,
                    lightPattern(cue) as NSString,
                    deck.currentTime,
                    deck.cuePoint,
                ) + (shiftMatches ? "" : "  SHIFT lights differ: \(shiftPlay) \(shiftCue)")
            )
        }

        /// What a run of samples shows: "on", "off", or blinking "slow" or "fast".
        /// Runs of 10 samples (½ s) mean the slow blink, of 5 (¼ s) the fast one;
        /// the runs at either end are cut off by the window, so they don't count.
        private func lightPattern(_ samples: String) -> String {
            if !samples.contains(".") { return "on" }
            if !samples.contains("#") { return "off" }
            var runs: [Int] = []
            var last: Character = " "
            for sample in samples {
                if sample == last {
                    runs[runs.count - 1] += 1
                } else {
                    runs.append(1)
                    last = sample
                }
            }
            let inner = runs.dropFirst().dropLast()
            let longest = (inner.isEmpty ? runs : Array(inner)).max() ?? 0
            return longest >= 8 ? "slow" : longest <= 6 ? "fast" : "?"
        }
    }
#endif
