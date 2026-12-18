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
            WaveformStack(decks: four ? [app.decks[2], app.decks[0], app.decks[1], app.decks[3]] : decks,
                          laneHeight: four ? (app.settings.showFX ? 52 : 64) : 104)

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

/// The enlarged waveforms of every deck, stacked around one shared playhead.
struct WaveformStack: View {
    @Environment(AppState.self) private var app
    let decks: [Deck]
    let laneHeight: CGFloat

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(decks.enumerated()), id: \.element.id) { index, deck in
                if index > 0 {
                    Rectangle().fill(.white.opacity(0.10)).frame(height: 1)
                }
                WaveformLane(deck: deck, zoomSeconds: app.settings.zoomSeconds) { id in
                    app.load(trackID: id, into: deck.id)
                }
                .frame(height: laneHeight)
            }
        }
        .background(Color.black)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.white.opacity(0.10)))
        .overlay(alignment: .bottomTrailing) { ZoomControl().padding(6) }
    }
}

private struct ZoomControl: View {
    @Environment(AppState.self) private var app

    var body: some View {
        HStack(spacing: 3) {
            Button { app.settings.zoomSeconds = min(40, app.settings.zoomSeconds * 1.4) } label: {
                Image(systemName: "minus")
            }
            Button { app.settings.zoomSeconds = max(2, app.settings.zoomSeconds / 1.4) } label: {
                Image(systemName: "plus")
            }
        }
        .buttonStyle(DeckButtonStyle())
        .opacity(0.8)
        .help("Waveform zoom (⌘+ / ⌘−)")
    }
}
