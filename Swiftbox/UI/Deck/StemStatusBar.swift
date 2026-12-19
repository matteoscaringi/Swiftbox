import SwiftUI

/// Stem separation's progress, or why it failed.
struct StemStatusBar: View {
    let deck: Deck
    let metrics: DeckMetrics

    var body: some View {
        HStack(spacing: 6) {
            switch deck.stemStatus {
            case .off:
                Button {
                    deck.separateStems()
                } label: {
                    Label("SEPARATE STEMS", systemImage: "wand.and.stars")
                        .padding(.horizontal, metrics.compact ? 6 : 10)
                        .frame(maxHeight: .infinity)
                        .background(RoundedRectangle(cornerRadius: 4).fill(Color.black.opacity(0.32)))
                        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color.white.opacity(0.07)))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!deck.isLoaded)
                .opacity(deck.isLoaded ? 1 : 0.4)
            case .separating(let fraction):
                ProgressView(value: fraction)
                    .progressViewStyle(.linear)
                    .frame(maxWidth: 160)
                Text("Separating… \(Int(fraction * 100))%")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            case .ready:
                Label("Stems ready", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green.opacity(0.85))
            case .failed(let message):
                Button {
                    deck.separateStems()
                } label: {
                    Label("Stems failed — retry", systemImage: "exclamationmark.triangle.fill")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.orange)
                .help(message)
            }
            Spacer(minLength: 0)
        }
        .font(.system(size: metrics.font, weight: .bold))
        .foregroundStyle(Color.primary.opacity(0.85))
    }
}
