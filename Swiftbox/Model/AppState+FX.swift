import Foundation

/// Color FX and Beat FX: what the UI and the controller call.
extension AppState {
    // MARK: Color FX

    func selectColorFX(_ type: ColorFXType) {
        settings.colorFXType = type
    }

    func pushColorFXSettings() {
        let type = settings.colorFXType
        let parameter = Float(settings.colorFXParameter)
        for deck in decks {
            audio.fx.setColorFX(deck.id) {
                $0.type = type
                $0.parameter = parameter
            }
        }
    }

    // MARK: Beat FX

    /// Tempo the Beat FX follows: TAP if set, else the master deck, else any
    /// playing deck, else 120.
    var beatFXBPM: Double {
        if let tapped = beatFXTapBPM { return tapped }
        if let bpm = masterDeck?.currentBPM, bpm > 0 { return bpm }
        if let bpm = decks.first(where: { $0.isPlaying && $0.currentBPM > 0 })?.currentBPM { return bpm }
        return 120
    }

    func toggleBeatFX() { setBeatFX(on: !beatFXOn) }

    func setBeatFX(on: Bool) {
        beatFXOn = on
        pushBeatFX(resync: on)
    }

    func selectBeatFX(_ type: BeatFXType) {
        guard type != settings.beatFXType else { return }
        beatFXBeats = type.defaultBeats
        settings.beatFXType = type          // applySettings pushes with a resync
    }

    func stepBeatFXType(_ step: Int) {
        let all = BeatFXType.allCases
        let index = all.firstIndex(of: settings.beatFXType) ?? 0
        selectBeatFX(all[(index + step + all.count) % all.count])
    }

    func stepBeatFXBeats(_ step: Int) {
        let choices = settings.beatFXType.beatChoices
        let current = choices.enumerated().min { abs($0.element - beatFXBeats) < abs($1.element - beatFXBeats) }?.offset ?? 0
        beatFXBeats = choices[max(0, min(choices.count - 1, current + step))]
        pushBeatFX(resync: false)
    }

    func setBeatFXLevel(_ value: Double) {
        beatFXLevel = max(0, min(1, value))
        pushBeatFX(resync: false)
    }

    /// TAP: set the Beat FX tempo from the last few taps (like SHIFT + BEAT ▶).
    func tapBeatFX() {
        let now = Date()
        if let last = beatFXTapTimes.last, now.timeIntervalSince(last) > 2 { beatFXTapTimes.removeAll() }
        beatFXTapTimes.append(now)
        if beatFXTapTimes.count > 5 { beatFXTapTimes.removeFirst(beatFXTapTimes.count - 5) }
        guard beatFXTapTimes.count >= 2,
              let first = beatFXTapTimes.first, let last = beatFXTapTimes.last else { return }
        let interval = last.timeIntervalSince(first) / Double(beatFXTapTimes.count - 1)
        guard interval > 0 else { return }
        beatFXTapBPM = min(220, max(60, 60 / interval))
        pushBeatFX(resync: true)
    }

    /// AUTO: follow the master deck's tempo again (like SHIFT + BEAT ◀).
    func beatFXAuto() {
        beatFXTapBPM = nil
        beatFXTapTimes.removeAll()
        pushBeatFX(resync: true)
    }

    func setBeatFXTarget(_ target: BeatFXTarget) {
        settings.beatFXTarget = target
    }

    /// Sends the Beat FX settings to the engine. `resync` re-aligns the effect's
    /// LFO / gate to the master deck's beat grid.
    func pushBeatFX(resync: Bool) {
        var phase = 0.0
        if resync {
            beatFXPhaseGeneration += 1
            if let master = masterDeck, let position = master.beatPosition(at: master.currentTime) {
                phase = position
            }
        }
        let generation = beatFXPhaseGeneration
        let type = settings.beatFXType, target = settings.beatFXTarget
        let beats = beatFXBeats, level = Float(beatFXLevel), on = beatFXOn, bpm = beatFXBPM
        audio.fx.setBeatFX {
            $0.type = type
            $0.beats = beats
            $0.level = level
            $0.on = on
            $0.target = target
            $0.bpm = bpm
            if resync {
                $0.phaseGeneration = generation
                $0.phase = phase
            }
        }
    }

    /// Called every tick: follow tempo changes.
    func updateFXTempo() {
        let bpm = beatFXBPM
        audio.fx.setBeatFX { $0.bpm = bpm }
        for deck in decks {
            let deckBPM = Float(deck.currentBPM > 0 ? deck.currentBPM : bpm)
            audio.fx.setColorFX(deck.id) { $0.bpm = deckBPM }
        }
    }
}

#if DEBUG
extension AppState {
    /// End-to-end check of the FX in the real engine, with the master muted.
    /// Plays deck 1 silently and logs RMS meters to stderr.
    func runFXTest() {
        masterVolume = 0
        Task { @MainActor in
            let deck = decks[0]
            while !deck.isLoaded || deck.isLoading { try? await Task.sleep(for: .milliseconds(100)) }
            func log(_ text: String) { FileHandle.standardError.write(Data("[fx] \(text)\n".utf8)) }
            func meters() async -> (pre: Float, post: Float, master: Float) {
                var pre: Float = 0, post: Float = 0, master: Float = 0
                for _ in 0..<10 {
                    try? await Task.sleep(for: .milliseconds(30))
                    pre += audio.debugDeckPre; post += audio.debugDeckPost; master += audio.debugMaster
                }
                return (pre / 10, post / 10, master / 10)
            }
            log("routing \(routingMode.rawValue), device \(currentDevice?.name ?? "none")")
            deck.seek(to: 60)
            deck.play()
            try? await Task.sleep(for: .seconds(1))
            var m = await meters()
            log(String(format: "dry           deck pre %.4f post %.4f  master %.4f", m.pre, m.post, m.master))

            for type in ColorFXType.allCases {
                settings.colorFXType = type
                for amount in [0.1, 0.9] {
                    deck.filter = amount
                    try? await Task.sleep(for: .milliseconds(400))
                    m = await meters()
                    log(String(format: "CFX %-8@ %+.1f deck pre %.4f post %.4f  (%+.1f dB)", type.title, (amount - 0.5) * 2, m.pre, m.post, 20 * log10(max(m.post, 1e-6) / max(m.pre, 1e-6))))
                }
            }
            deck.filter = 0.5
            settings.colorFXType = .filter
            try? await Task.sleep(for: .milliseconds(300))

            settings.beatFXTarget = .master
            for type in BeatFXType.allCases {
                selectBeatFX(type)
                setBeatFXLevel(1)
                setBeatFX(on: true)
                try? await Task.sleep(for: .milliseconds(900))
                m = await meters()
                setBeatFX(on: false)
                log(String(format: "BFX %-9@ on  master %.4f", type.title, m.master))
            }

            // Tails: echo on, stop the deck, the master should keep ringing.
            selectBeatFX(.echo)
            setBeatFX(on: true)
            try? await Task.sleep(for: .milliseconds(1500))
            setBeatFX(on: false)
            deck.pause()
            try? await Task.sleep(for: .milliseconds(200))
            m = await meters()
            log(String(format: "ECHO tail after stop: master %.4f (deck %.4f)", m.master, m.pre))
            try? await Task.sleep(for: .seconds(6))
            m = await meters()
            log(String(format: "ECHO tail 6 s later: master %.5f", m.master))
            log("done")
        }
    }
}
#endif
