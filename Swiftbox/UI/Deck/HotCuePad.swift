import AppKit
import SwiftUI

/// One hot cue pad: its letter and time in the cue's colour, or empty.
struct HotCuePad: View {
    let deck: Deck
    let slot: Int
    let metrics: DeckMetrics
    private static let letters = ["A", "B", "C", "D", "E", "F", "G", "H"]

    var body: some View {
        let letter = Self.letters[slot]
        let color = deck.hotCues[slot]?.color
        let textColor = deck.hotCues[slot]?.darkText == false ? Color.white : Color.black.opacity(0.75)
        Button {
            if NSEvent.modifierFlags.contains(.shift) {
                deck.deleteHotCue(slot)
            } else {
                deck.triggerHotCue(slot)
            }
        } label: {
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 4)
                    .fill(
                        color.map { AnyShapeStyle($0.opacity(0.9)) }
                            ?? AnyShapeStyle(Color.black.opacity(0.32))
                    )
                RoundedRectangle(cornerRadius: 4)
                    .strokeBorder(Color.white.opacity(color == nil ? 0.07 : 0.2))
                Text(letter)
                    .font(.system(size: metrics.compact ? 10 : 13, weight: color == nil ? .regular : .bold))
                    .foregroundStyle(color == nil ? Color.secondary.opacity(0.7) : textColor)
                    .padding(.leading, metrics.compact ? 6 : 9)
                    .padding(.top, metrics.compact ? 3 : 6)
                if let cue = deck.hotCues[slot], !metrics.compact {
                    HStack(spacing: 3) {
                        if cue.loopEnd != nil {
                            Image(systemName: "repeat").font(.system(size: 8, weight: .bold))
                        }
                        Text(TimeFormat.minutesSeconds(cue.time))
                            .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                    }
                    .foregroundStyle(textColor.opacity(0.7))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                    .padding(.leading, 9)
                    .padding(.bottom, 6)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .contextMenu {
            Button("Delete Hot Cue \(letter)", role: .destructive) { deck.deleteHotCue(slot) }
                .disabled(color == nil)
        }
        .help(color == nil ? "Set hot cue \(letter)" : "Hot cue \(letter) — ⇧-click to delete")
    }
}
