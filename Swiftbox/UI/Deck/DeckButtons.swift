import SwiftUI

/// SYNC / MASTER on top, Q / MT at the bottom, like rekordbox's SLIP / Q / MT column.
struct DeckButtons: View {
    @Environment(AppState.self) private var app
    let deck: Deck
    let metrics: DeckMetrics

    var body: some View {
        VStack(spacing: metrics.gap + 2) {
            button("SYNC", on: deck.syncEnabled, tint: .accentColor) { app.toggleSync(deck) }
                .help("Beat sync to the master deck")
            button("MASTER", on: deck.isMaster, tint: .orange) { app.setMaster(deck) }
                .help("Make this the master deck")
            Spacer(minLength: 0)
            TempoRangeMenu(deck: deck, metrics: metrics)
            Spacer(minLength: 0)
            button("Q", on: deck.quantize, tint: .accentColor) { deck.quantize.toggle() }
                .help("Quantize cues and loops on this deck to the beat grid")
            button("MT", on: deck.keyLock, tint: .accentColor) { deck.keyLock.toggle() }
                .help("Master tempo (key lock)")
        }
    }

    /// One of the deck's buttons (SYNC, MASTER, Q, MT), lit in `tint` when on.
    private func button(_ title: String, on: Bool, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: metrics.compact ? 8.5 : 10.5, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .foregroundStyle(on ? Color.white : Color.primary.opacity(0.8))
                .frame(maxWidth: .infinity)
                .frame(height: metrics.bar)
                .background(
                    RoundedRectangle(cornerRadius: 4).fill(
                        on ? AnyShapeStyle(tint) : AnyShapeStyle(Color.black.opacity(0.32))
                    )
                )
                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color.white.opacity(on ? 0 : 0.07)))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
    }
}
