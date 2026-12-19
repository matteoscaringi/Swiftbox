import Foundation

/// The deck state rekordbox tells the FLX10: its mapping's "illumination"
/// indicators, notes on MIDI channel 16, one per deck. LOADED (0x00–0x03) is
/// rekordbox's "Trigger for Load illumination"; LOOP ACTIVE (0x04–0x07) is its
/// LoopState. AlphaTheta's hardware diagram gives LOOP IN·1/2X and LOOP OUT·2X
/// two jobs, loop in / out with no loop and halve / double while one plays, and
/// rekordbox's mapping lists both notes for each button (9n 10 and 9n 12,
/// 9n 11 and 9n 13), so the FLX10 most likely picks one from this state.
///
/// The values aren't in the mapping: 7F for on and 00 for off are the ones the
/// FLX10's own state messages use (Beat FX ON, the Sound Color FX buttons).
enum FLX10DeckIndicators {
    /// The indicators' status byte: a note on channel 16.
    private static let status: UInt8 = 0x90 | FLX10Mapping.displayChannel

    /// Sends what changed for deck `deckIndex` (0–3). A deck isn't loaded while
    /// a track loads, so LOADED goes off and on again for every new track.
    @MainActor
    static func update(deck: Deck, index deckIndex: Int, controller: FLX10Controller) {
        let deckOffset = UInt8(deckIndex)
        controller.send(status: status, 0x00 + deckOffset, deck.isLoaded ? 0x7F : 0x00)
        controller.send(status: status, 0x04 + deckOffset, deck.loopActive ? 0x7F : 0x00)
    }
}
