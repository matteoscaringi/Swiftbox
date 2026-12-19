import Foundation

/// Color FX and Beat FX: the user's choices, and handing them to the audio thread.
extension AppState {
    // MARK: - Color FX

    /// Selects a Color FX, or turns it off when it is the one already on (as
    /// pressing a lit button on the FLX10 does).
    func selectColorFX(_ type: ColorFXType) {
        if colorFXOn && settings.colorFXType == type {
            colorFXOn = false
        } else {
            settings.colorFXType = type
            colorFXOn = true
        }
    }

    /// Sends the Color FX type, its parameter and on/off to every deck's processor.
    func pushColorFXSettings() {
        let type = settings.colorFXType
        let parameter = Float(settings.colorFXParameter)
        for deck in decks {
            deck.colorFXSwitchedOn = colorFXOn
            audio.fx.setColorFX(deck.id) {
                $0.type = type
                $0.parameter = parameter
            }
        }
    }

    // MARK: - Beat FX

    /// The deck whose tempo and beat the Beat FX follow: the one CH SELECT
    /// picks, or the master deck on MASTER.
    var beatFXDeck: Deck? {
        let target = settings.beatFXTarget
        guard target != .master else { return masterDeck }
        return decks.first { $0.id == target.rawValue }
    }

    /// Tempo the Beat FX follows: TAP if set, else `beatFXDeck`'s tempo as it
    /// plays (after the tempo slider and SYNC). 120 when that deck has no BPM
    /// (empty, or no track playing on MASTER): a choice, so the effects keep
    /// a tempo.
    var beatFXBPM: Double {
        if let tapped = beatFXTapBPM { return tapped }
        if let bpm = beatFXDeck?.currentBPM, bpm > 0 { return bpm }
        return 120
    }

    /// Turns Beat FX on or off.
    func toggleBeatFX() { setBeatFX(on: !beatFXOn) }

    /// Turns Beat FX on or off; turning it on starts the effect on the beat.
    func setBeatFX(on: Bool) {
        beatFXOn = on
        pushBeatFX(resync: on)
    }

    /// Selects a Beat FX, with that effect's default beat length.
    func selectBeatFX(_ type: BeatFXType) {
        guard type != settings.beatFXType else { return }
        beatFXBeats = type.defaultBeats
        settings.beatFXType = type  // applySettings pushes with a resync
    }

    /// Selects the next (positive) or previous (negative) Beat FX, wrapping round.
    func stepBeatFXType(_ step: Int) {
        let all = BeatFXType.allCases
        let index = all.firstIndex(of: settings.beatFXType) ?? 0
        selectBeatFX(all[(index + step + all.count) % all.count])
    }

    /// Steps the Beat FX's beat length (BEAT ◀ ▶) through the effect's choices.
    func stepBeatFXBeats(_ step: Int) {
        let choices = settings.beatFXType.beatChoices
        let current =
            choices.enumerated().min { abs($0.element - beatFXBeats) < abs($1.element - beatFXBeats) }?.offset
            ?? 0
        beatFXBeats = choices[max(0, min(choices.count - 1, current + step))]
        pushBeatFX(resync: false)
    }

    /// Sets LEVEL/DEPTH (0…1).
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
            let first = beatFXTapTimes.first, let last = beatFXTapTimes.last
        else { return }
        let interval = last.timeIntervalSince(first) / Double(beatFXTapTimes.count - 1)
        guard interval > 0 else { return }
        beatFXTapBPM = min(220, max(60, 60 / interval))  // TAP's range: 60–220 BPM
        pushBeatFX(resync: true)
    }

    /// AUTO: follow the CH SELECT channel's tempo again (like SHIFT + BEAT ◀).
    func beatFXAuto() {
        beatFXTapBPM = nil
        beatFXTapTimes.removeAll()
        pushBeatFX(resync: true)
    }

    /// Selects the channel the Beat FX is on (CH SELECT: a deck or the master).
    /// The effect then follows that channel's tempo and beat (`applySettings`
    /// pushes the change, re-aligned to the new channel's beat).
    func setBeatFXTarget(_ target: BeatFXTarget) {
        settings.beatFXTarget = target
    }

    /// Sends the Beat FX settings to the engine. `resync` re-aligns the effect's
    /// LFO / gate to `beatFXDeck`'s beat grid.
    func pushBeatFX(resync: Bool) {
        var phase = 0.0
        if resync {
            beatFXPhaseGeneration += 1
            if let deck = beatFXDeck, let position = deck.beatPosition(at: deck.currentTime) {
                phase = position
            }
        }
        let generation = beatFXPhaseGeneration
        let type = settings.beatFXType
        let target = settings.beatFXTarget
        let beats = beatFXBeats
        let level = Float(beatFXLevel)
        let on = beatFXOn
        let bpm = beatFXBPM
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

    // MARK: - FX Part Select

    /// Turns a part's effects on or off. At least one part stays selected.
    func toggleFXPart(_ part: FXPart) {
        if fxParts.contains(part) {
            guard fxParts.count > 1 else { return }
            fxParts.remove(part)
        } else {
            fxParts.insert(part)
        }
        pushFXParts()
    }

    /// SHIFT + a part: effects on that part only (again: all parts).
    func soloFXPart(_ part: FXPart) {
        fxParts = fxParts == [part] ? Set(FXPart.allCases) : [part]
        pushFXParts()
    }

    /// Sends FX Part Select to every deck: which stems go through the effects.
    func pushFXParts() {
        var send = StemLevels(all: 0)
        for part in fxParts {
            for stem in part.stems { send[stem] = 1 }
        }
        for deck in decks { deck.voice.setFXSend(send) }
    }
}
