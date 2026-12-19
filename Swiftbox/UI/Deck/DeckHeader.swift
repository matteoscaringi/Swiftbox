import SwiftUI

/// The deck's top line: its number, the track's artwork, title, artist and key, and the time left and played.
struct DeckHeader: View {
    let deck: Deck
    var compact: Bool

    var body: some View {
        HStack(spacing: 10) {
            Text("\(deck.number)")
                .font(.system(size: compact ? 12 : 14, weight: .bold, design: .monospaced))
                .foregroundStyle(deck.accent)
                .frame(width: compact ? 20 : 24, height: compact ? 20 : 24)
                .background(RoundedRectangle(cornerRadius: 4).fill(deck.accent.opacity(0.14)))
                .overlay(
                    RoundedRectangle(cornerRadius: 4).strokeBorder(deck.accent.opacity(0.5), lineWidth: 1)
                )

            if !compact {
                Group {
                    if let art = deck.artwork {
                        Image(nsImage: art).resizable().aspectRatio(contentMode: .fill)
                    } else {
                        Image(systemName: "music.note")
                            .font(.system(size: 12))
                            .foregroundStyle(.tertiary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(.white.opacity(0.05))
                    }
                }
                .frame(width: 34, height: 34)
                .clipShape(RoundedRectangle(cornerRadius: 4))
            }

            VStack(alignment: .leading, spacing: 1) {
                Text(deck.track?.displayTitle ?? "Not loaded")
                    .font(.system(size: compact ? 12 : 14, weight: .semibold))
                    .foregroundStyle(deck.track == nil ? .secondary : .primary)
                    .lineLimit(1)
                Text(deck.loadError ?? deck.track?.artist ?? "Drag a track here")
                    .font(.system(size: compact ? 10.5 : 12))
                    .foregroundStyle(deck.loadError != nil ? Color.red : Color.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 6)

            if let key = deck.track?.key, !key.isEmpty {
                Text(key)
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(CamelotKey.color(key))
            }

            TimelineView(.periodic(from: .now, by: 0.05)) { _ in
                VStack(alignment: .trailing, spacing: 0) {
                    Text(
                        deck.isLoaded ? "-" + TimeFormat.precise(deck.duration - deck.currentTime) : "--:--.-"
                    )
                    .font(.system(size: compact ? 13 : 16, weight: .semibold, design: .monospaced))
                    .foregroundStyle(remainingColor)
                    if !compact {
                        Text(deck.isLoaded ? TimeFormat.precise(deck.currentTime) : "--:--.-")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private var remainingColor: Color {
        deck.isLoaded && deck.isPlaying && deck.duration - deck.currentTime < 30 ? .red : .primary
    }
}
