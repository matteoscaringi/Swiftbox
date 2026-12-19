import Foundation

/// What the FLX10's jog screens show, sent over MIDI channel 16 as in
/// AlphaTheta's "DDJ-FLX10 List of MIDI message" (Illumination Control).
enum FLX10JogDisplay {
    private static let display: UInt8 = FLX10Mapping.displayChannel
    private static var noteStatus: UInt8 { 0x90 | display }
    private static var ccStatus: UInt8 { 0xB0 | display }

    /// How far round its current turn (0 ≤ fraction < 1) a record turning at
    /// 33⅓ rpm is after `seconds`. The jog screens' platter turns at this speed.
    static func platterFraction(_ seconds: Double) -> Double {
        let turns = max(0, seconds) * (100.0 / 3.0) / 60
        return turns - floor(turns)
    }

    /// Degrees (0–359) round a record turning at 33⅓ rpm after `seconds`.
    static func degrees(_ seconds: Double) -> Int {
        Int(platterFraction(seconds) * 360) % 360
    }

    /// The display's key number: 1 C, 2 Am, 3 D♭, 4 B♭m … 23 B, 24 A♭m (each
    /// major followed by its relative minor, a semitone up each time); 0 = none.
    static func keyNumber(_ key: String) -> UInt8 {
        guard let position = CamelotKey.position(key) else { return 0 }
        // Camelot 8B is C major; each step round the wheel is a fifth (7 semitones).
        let major = ((position.number - 8) * 7 % 12 + 12) % 12
        return UInt8(major * 2 + (position.minor ? 2 : 1))
    }

    /// Turns the information on (or off, when Swiftbox quits) on all four screens.
    static func show(_ visible: Bool, controller: FLX10Controller) {
        for deck in 0..<4 {
            // Per deck: notes 0x5D–0x60 (00 shows, 7F hides) and CCs 0x09–0x0C (01 on).
            controller.send(status: noteStatus, 0x5D + UInt8(deck), visible ? 0x00 : 0x7F, force: true)
            controller.send(status: ccStatus, 0x09 + UInt8(deck), visible ? 0x01 : 0x00, force: true)
        }
        // Keys as C, Am, D♭… (the display's Camelot labels don't follow the usual wheel).
        controller.send(status: noteStatus, 0x5B, 0x00, force: true)
    }

    /// Sends what changed for one deck (0–3). Call ~25 times a second.
    /// With `hidScreens`, the jog screens show the waveform over USB HID and
    /// take their BPM, time and key from there: only the lights go over MIDI.
    @MainActor
    static func update(
        deck: Deck,
        index deckIndex: Int,
        controller: FLX10Controller,
        hidScreens: Bool = false,
    ) {
        let deckOffset = UInt8(deckIndex)  // each deck's messages are one number apart
        let loaded = deck.isLoaded
        let now = deck.currentTime

        // MASTER TEMPO, MASTER and SYNC.
        controller.send(status: noteStatus, 0x20 + deckOffset, deck.keyLock ? 0x7F : 0x00)
        controller.send(status: noteStatus, 0x18 + deckOffset, deck.isMaster && loaded ? 0x7F : 0x00)
        controller.send(status: noteStatus, 0x1C + deckOffset, deck.syncEnabled ? 0x7F : 0x00)
        guard !hidScreens else { return }

        // Platter marker and cue point (0x7F/0x7F hides the cue point).
        controller.send14(channel: display, msb: 0x10 + deckOffset, loaded ? degrees(now) : 0)
        controller.send14(channel: display, msb: 0x1C + deckOffset, loaded ? degrees(deck.cuePoint) : 0x3FFF)

        // BPM in tenths (0.0–999.9) and tempo in tenths of a percent above −100 %.
        let bpm = loaded ? Int((deck.displayedBPM * 10).rounded()) : 0
        controller.send14(channel: display, msb: 0x14 + deckOffset, min(9999, max(0, bpm)))
        let percent = max(-100, min(100, deck.tempoPercent))
        controller.send14(channel: display, msb: 0x18 + deckOffset, Int(((percent + 100) * 10).rounded()))

        // Time left, as Swiftbox shows it.
        controller.send(status: noteStatus, 0x14 + deckOffset, 0x7F)
        let secondsLeft = loaded ? max(0, Int(deck.duration - now)) : 0
        controller.send(status: ccStatus, 0x42 + deckOffset * 2, UInt8(min(99, secondsLeft / 60)))
        controller.send(status: ccStatus, 0x43 + deckOffset * 2, UInt8(secondsLeft % 60))

        // Key (on the deck's own channel), with no key shift.
        controller.send(status: 0xB0 | deckOffset, 0x49, loaded ? keyNumber(deck.track?.key ?? "") : 0)
        controller.send(status: 0xB0 | deckOffset, 0x4A, 0x0D)
    }
}
