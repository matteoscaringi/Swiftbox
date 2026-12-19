import SwiftUI

/// The tempo fader's range (±6, 8, 10, 16 % or WIDE), as a menu.
struct TempoRangeMenu: View {
    let deck: Deck
    let metrics: DeckMetrics

    var body: some View {
        DarkMenu(
            title: deck.tempoRange >= 100 ? "WIDE" : "±\(Int(deck.tempoRange))",
            metrics: metrics,
            fill: true,
        ) {
            ForEach([6.0, 8, 10, 16, 100], id: \.self) { range in
                Button(range == 100 ? "WIDE" : "±\(Int(range))%") {
                    deck.tempoRange = range
                    deck.setTempo(percent: max(-range, min(range, deck.tempoPercent)))
                }
            }
        }
        .help("Tempo fader range")
    }
}
