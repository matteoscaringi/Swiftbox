import Foundation

#if DEBUG
    /// The `SWIFTBOX_DEBUG_*` launch hooks (see CLAUDE.md): set the waveform
    /// style, deck count and panels, load tracks, seek, and start the
    /// automated tests.
    extension AppState {
        /// Applies the `SWIFTBOX_DEBUG_*` launch variables listed in CLAUDE.md.
        func runDebugHooks() {
            let environment = ProcessInfo.processInfo.environment
            if let style = environment["SWIFTBOX_DEBUG_STYLE"].flatMap(
                WaveformStyle.init(rawValue:)
            ) {
                settings.waveformStyle = style
            }
            if let count = environment["SWIFTBOX_DEBUG_DECKS"].flatMap(Int.init) {
                settings.deckCount = count
            }
            if let panel = environment["SWIFTBOX_DEBUG_PANEL"] {
                // e.g. "stems,beatloop,manual" for deck 1, the rest stay default
                for item in panel.split(separator: ",") {
                    switch item {
                    case "stems": decks[0].panelTab = .stems
                    case "beatloop": decks[1].padMode = .beatLoop
                    case "beatjump": decks[1].padMode = .beatJump
                    case "manual": decks[1].loopMode = .manual
                    default: break
                    }
                }
            }
            if let ids = environment["SWIFTBOX_DEBUG_LOAD"] {
                for (index, id) in ids.split(separator: ",").enumerated() {
                    load(trackID: String(id), into: index)
                }
            }
            if environment["SWIFTBOX_DEBUG_FXTEST"] != nil { runFXTest() }
            if environment["SWIFTBOX_DEBUG_PARTTEST"] != nil { runPartTest() }
            if environment["SWIFTBOX_DEBUG_TEMPOTEST"] != nil { runBeatFXTempoTest() }
            if environment["SWIFTBOX_DEBUG_JOGTIMING"] != nil { runJogTimingTest() }
            if environment["SWIFTBOX_DEBUG_BPMTEST"] != nil { runBPMTest() }
            if environment["SWIFTBOX_DEBUG_LIGHTTEST"] != nil {
                runTransportLightTest()
            }
            if environment["SWIFTBOX_DEBUG_ROUTINGTEST"] != nil { runRoutingTest() }
            if let beats = environment["SWIFTBOX_DEBUG_SEEK_BEATS"].flatMap(
                Double.init
            ) {
                // Move deck 1 this many beats past its first beat once it has loaded.
                let deck = decks[0]
                Task { @MainActor in
                    while !deck.isLoaded || deck.isLoading { try? await Task.sleep(for: .milliseconds(100)) }
                    try? await Task.sleep(for: .milliseconds(300))
                    deck.seek(to: deck.cuePoint + beats * deck.beatLength(at: deck.cuePoint))
                }
            }
        }
    }
#endif
