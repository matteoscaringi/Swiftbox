import SwiftUI

/// The top half: stacked zoomed waveforms, then the decks (with an optional
/// software mixer in the middle), like rekordbox's Performance layout.
struct PerformanceView: View {
    @Environment(AppState.self) private var app

    var body: some View {
        let decks = app.visibleDecks
        let four = decks.count > 2
        let showMixer = app.settings.showMixer

        VStack(spacing: 8) {
            WaveformStack(
                decks: four ? [app.decks[2], app.decks[0], app.decks[1], app.decks[3]] : decks,
                laneHeight: four ? (app.settings.showFX ? 52 : 64) : 104,
            )

            if app.settings.showFX {
                FXBar()
            }

            HStack(alignment: .top, spacing: 8) {
                if four {
                    VStack(spacing: 8) {
                        DeckView(deck: app.decks[0], compact: true)
                        DeckView(deck: app.decks[2], compact: true)
                    }
                    if showMixer {
                        MixerView(decks: [app.decks[2], app.decks[0], app.decks[1], app.decks[3]])
                    }
                    VStack(spacing: 8) {
                        DeckView(deck: app.decks[1], compact: true)
                        DeckView(deck: app.decks[3], compact: true)
                    }
                } else {
                    DeckView(deck: app.decks[0], compact: false)
                    if showMixer {
                        MixerView(decks: [app.decks[0], app.decks[1]])
                    }
                    DeckView(deck: app.decks[1], compact: false)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 10)
        .padding(.top, 6)
        .padding(.bottom, 8)
    }
}
