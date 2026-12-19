import SwiftUI

/// Effects strip between the waveforms and the decks, laid out like
/// rekordbox's FX panel: the Beat FX unit on the left, Color FX on the right.
struct FXBar: View {
    @Environment(AppState.self) private var app

    var body: some View {
        HStack(spacing: 0) {
            BeatFXPanel()
                .frame(maxWidth: .infinity, alignment: .leading)
            divider
            FXPartSelector()
            divider
            ColorFXPanel()
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .frame(height: 54)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 12))
    }

    private var divider: some View {
        Rectangle()
            .fill(Color.white.opacity(0.08))
            .frame(width: 1)
            .padding(.vertical, 8)
    }
}
