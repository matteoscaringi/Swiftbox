import SwiftUI

/// One deck, laid out like rekordbox: header and overview on top, then
/// pad/stem tabs · 2×4 pads with a mode menu · loop column · CUE/PLAY ·
/// jog display · SYNC / MASTER / Q / MT.
struct DeckView: View {
    @Environment(AppState.self) private var app
    @Bindable var deck: Deck
    var compact: Bool

    var body: some View {
        let metrics = DeckMetrics(compact: compact)

        VStack(alignment: .leading, spacing: compact ? 7 : 10) {
            DeckHeader(deck: deck, compact: compact)

            OverviewWaveform(deck: deck)
                .frame(height: compact ? 26 : 38)

            HStack(alignment: .top, spacing: metrics.spacing) {
                PanelTabs(deck: deck, metrics: metrics)

                Group {
                    switch deck.panelTab {
                    case .pads: PadSection(deck: deck, metrics: metrics)
                    case .stems: StemSection(deck: deck, metrics: metrics)
                    }
                }
                .frame(maxWidth: .infinity)

                LoopColumn(deck: deck, metrics: metrics)
                    .frame(width: metrics.loopColumn)

                TransportButtons(deck: deck, size: metrics.transport)
                    .frame(width: metrics.transportColumn, height: metrics.height)

                JogDisplay(deck: deck, compact: compact)
                    .frame(width: metrics.height, height: metrics.height)

                DeckButtons(deck: deck, metrics: metrics)
                    .frame(width: metrics.buttonColumn)
            }
            .frame(height: metrics.height)
        }
        .padding(compact ? 10 : 14)
        .frame(maxWidth: .infinity)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 14))
        .overlay(alignment: .topLeading) {
            // Thin deck-colour edge instead of a tinted panel.
            RoundedRectangle(cornerRadius: 1)
                .fill(deck.accent)
                .frame(width: 36, height: 2)
                .padding(.leading, 14)
        }
        .overlay {
            if deck.isLoading { ProgressView().controlSize(.small) }
        }
        .dropDestination(for: String.self) { ids, _ in
            guard let id = ids.first else { return false }
            app.load(trackID: id, into: deck.id)
            return true
        }
    }
}
