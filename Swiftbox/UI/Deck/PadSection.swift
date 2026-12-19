import SwiftUI

/// The deck's eight pads (2×4), doing what the pad mode says.
struct PadSection: View {
    @Bindable var deck: Deck
    let metrics: DeckMetrics

    var body: some View {
        VStack(alignment: .leading, spacing: metrics.gap) {
            ForEach(0..<2, id: \.self) { row in
                HStack(spacing: metrics.gap) {
                    ForEach(row * 4..<row * 4 + 4, id: \.self) { slot in
                        pad(slot)
                    }
                }
                .frame(height: metrics.padRow)
            }
            Spacer(minLength: 0)
            DarkMenu(title: deck.padMode.rawValue, metrics: metrics) {
                ForEach(PadMode.allCases) { mode in
                    Button(mode.rawValue.capitalized) { deck.padMode = mode }
                }
            }
        }
    }

    /// The pad in `slot` for the current pad mode.
    @ViewBuilder
    private func pad(_ slot: Int) -> some View {
        switch deck.padMode {
        case .hotCue:
            HotCuePad(deck: deck, slot: slot, metrics: metrics)
        case .beatLoop:
            let beats = FLX10Mapping.beatLoopSizes[slot]
            let on = deck.loopActive && deck.loopBeats == beats
            Cell(active: on, tint: .green.opacity(0.75), action: { deck.autoLoop(beats: beats) }) {
                Text(beats.beatText)
                    .font(.system(size: metrics.compact ? 12 : 15, weight: .semibold).monospacedDigit())
            }
            .help("\(beats.beatText)-beat loop")
        case .beatJump:
            let beats = FLX10Mapping.beatJumps[slot]
            Cell(action: { deck.beatJump(beats) }) {
                HStack(spacing: 3) {
                    Image(systemName: beats < 0 ? "chevron.left.2" : "chevron.right.2")
                        .font(.system(size: metrics.compact ? 8 : 10, weight: .bold))
                    Text(beats.beatText.replacingOccurrences(of: "-", with: ""))
                        .font(.system(size: metrics.compact ? 12 : 15, weight: .semibold).monospacedDigit())
                }
            }
            .help("Beat jump \(beats > 0 ? "+" : "")\(beats.beatText)")
        }
    }
}
