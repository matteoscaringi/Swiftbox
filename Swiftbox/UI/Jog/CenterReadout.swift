import SwiftUI

/// The middle of the jog: BPM, tempo change, tempo range and key lock.
struct CenterReadout: View {
    let deck: Deck
    var compact: Bool

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.1)) { _ in
            VStack(spacing: compact ? 0 : 1) {
                Text(deck.isLoaded ? String(format: "%.1f", deck.currentBPM) : "---.-")
                    .font(
                        .system(size: compact ? 14 : 20, weight: .semibold, design: .rounded)
                            .monospacedDigit()
                    )
                    .foregroundStyle(.primary)
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                Text(String(format: "%+.2f%%", deck.tempoPercent))
                    .font(.system(size: compact ? 8.5 : 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(abs(deck.tempoPercent) < 0.005 ? Color.secondary : deck.accent)
                HStack(spacing: 4) {
                    Text(deck.tempoRange >= 100 ? "WIDE" : "±\(Int(deck.tempoRange))%")
                    if deck.keyLock { Text("KEY").foregroundStyle(.cyan) }
                }
                .font(.system(size: compact ? 7.5 : 9, weight: .semibold))
                .foregroundStyle(.secondary)
            }
        }
        .allowsHitTesting(false)
    }
}
