import Testing

@testable import Swiftbox

/// The FLX10 jog screens' report bytes, built offline from known values.
struct FLX10ScreenReportTests {
    /// A whole BPM sends no fraction.
    @Test func wholeBPM() {
        #expect(FLX10Screens.bpmBytes(128) == (128, 0x00))
    }

    /// The fraction goes in sixteenths, rounded, in the high nibble of byte 14.
    @Test func bpmFractionInSixteenths() {
        #expect(FLX10Screens.bpmBytes(128.5) == (128, 0x80))  // 8/16
        #expect(FLX10Screens.bpmBytes(128.1) == (128, 0x20))  // 1.6/16 rounds to 2/16
        #expect(FLX10Screens.bpmBytes(126.7) == (126, 0xB0))  // 11.2/16 rounds to 11/16
    }

    /// The jog screen reads the fraction as sixteenths and rounds it to a tenth
    /// (measured on the FLX10: 5/16 showed .3, 11/16 .7, 8/16 .5). Every tenth
    /// Swiftbox shows must come back as the same tenth on the screen.
    @Test func everyTenthShowsTheSameOnTheScreen() {
        for tenth in 0..<10 {
            let bytes = FLX10Screens.bpmBytes(120 + Double(tenth) / 10)
            let sixteenths = Double(bytes.fraction >> 4)
            #expect(bytes.whole == 120)
            #expect(Int((sixteenths / 16 * 10).rounded()) == tenth)
        }
    }

    /// A fraction that rounds up to a whole sixteenth count carries into the BPM.
    @Test func bpmFractionCarries() {
        #expect(FLX10Screens.bpmBytes(127.98) == (128, 0x00))
    }

    /// No BPM leaves the field blank; the one byte holds at most 255.
    @Test func bpmLimits() {
        #expect(FLX10Screens.bpmBytes(0) == (0, 0x00))
        #expect(FLX10Screens.bpmBytes(300) == (255, 0x00))
    }

    /// The state report carries the BPM in bytes 13 and 14.
    @Test func stateReportBPM() {
        var state = FLX10Screens.DeckState()
        state.bpm = 126.5
        let report = FLX10Screens.stateReport(deck: 0, state)
        #expect(report[13] == 126)
        #expect(report[14] == 0x80)
    }

    /// Bytes 21 and 22 are the platter's angle in tenths of a degree, turning at
    /// 33⅓ rpm: half a turn after 0.9 s is 1800.
    @Test func platterAngle() {
        var state = FLX10Screens.DeckState()
        state.played = 0.9
        let report = FLX10Screens.stateReport(deck: 0, state)
        let angle = Int(report[22]) << 8 | Int(report[21])
        #expect(abs(angle - 1800) <= 1)
        state.played = 0
        #expect(FLX10Screens.stateReport(deck: 0, state)[21] == 0)
    }

    /// The jog screen shows the same BPM as the Mac: both come from
    /// `Deck.displayedBPM`.
    @Test @MainActor func jogScreenShowsTheMacsBPM() {
        let deck = Deck(id: 0)
        deck.analysis.beats = [Beat(time: 0, number: 1, bpm: 126.47)]
        let state = AppState.jogScreenState(of: deck)
        #expect(state.bpm == deck.displayedBPM)
        #expect(deck.bpmText == "126.5")
        #expect(FLX10Screens.stateReport(deck: 0, state)[14] == 0x80)
    }
}
