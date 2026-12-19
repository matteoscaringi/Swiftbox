import SwiftUI

/// Stem tab: four tall stem pads, separation status underneath.
struct StemSection: View {
    let deck: Deck
    let metrics: DeckMetrics

    var body: some View {
        VStack(alignment: .leading, spacing: metrics.gap) {
            HStack(spacing: metrics.gap) {
                ForEach([StemKind.vocals, .other, .bass, .drums]) { kind in
                    stemPad(kind)
                }
            }
            .frame(height: metrics.padRow * 2 + metrics.gap)
            Spacer(minLength: 0)
            StemStatusBar(deck: deck, metrics: metrics)
                .frame(height: metrics.bar)
        }
    }

    /// The pad that mutes or unmutes one stem.
    private func stemPad(_ kind: StemKind) -> some View {
        let ready = deck.stemsReady
        let on = ready && deck.stemActive[kind.rawValue]
        return Button {
            deck.toggleStem(kind)
        } label: {
            VStack(spacing: metrics.compact ? 2 : 5) {
                Image(systemName: on ? "speaker.wave.2.fill" : "speaker.slash.fill")
                    .font(.system(size: metrics.compact ? 10 : 14))
                Text(kind.title)
                    .font(.system(size: metrics.font, weight: .bold))
                    .tracking(0.4)
            }
            .foregroundStyle(
                on ? Color.black.opacity(0.78) : (ready ? kind.color : Color.secondary.opacity(0.5))
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 4)
                    .fill(
                        on
                            ? AnyShapeStyle(kind.color.opacity(0.88))
                            : AnyShapeStyle(Color.black.opacity(0.32))
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 4)
                    .strokeBorder(ready && !on ? kind.color.opacity(0.55) : Color.white.opacity(0.07))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .disabled(!ready)
        .help(ready ? "\(on ? "Mute" : "Unmute") \(kind.title.lowercased())" : "Stems aren't ready yet")
    }
}
