import SwiftUI

// MARK: - Loop column

/// AU: loop size (press to loop) and ‹ › halve/double.
/// MA: manual IN / OUT, ‹ RELOOP/EXIT ›.
struct LoopColumn: View {
    @Bindable var deck: Deck
    let metrics: DeckMetrics

    var body: some View {
        let big = (metrics.height - metrics.bar - 2 * metrics.gap) / 2
        VStack(spacing: metrics.gap) {
            switch deck.loopMode {
            case .auto:
                Cell(
                    active: deck.loopActive,
                    tint: .green.opacity(0.75),
                    height: big,
                    action: { deck.autoLoop(beats: deck.loopBeats) },
                ) {
                    VStack(spacing: metrics.compact ? 0 : 2) {
                        Text(deck.loopBeats.beatText)
                            .font(
                                .system(size: metrics.compact ? 15 : 22, weight: .semibold).monospacedDigit()
                            )
                        if !metrics.compact {
                            Text(deck.loopActive ? "LOOP ON" : "BEAT LOOP")
                                .font(.system(size: 8.5, weight: .bold))
                                .tracking(0.6)
                                .opacity(0.6)
                        }
                    }
                }
                .help(deck.loopActive ? "Exit loop" : "\(deck.loopBeats.beatText)-beat auto loop")
                HStack(spacing: metrics.gap) {
                    halve
                    double
                }
                .frame(height: big)
            case .manual:
                HStack(spacing: metrics.gap) {
                    Cell(height: big, action: { deck.loopIn() }) { label("IN") }
                        .help("Loop in")
                    Cell(height: big, action: { deck.loopOut() }) { label("OUT") }
                        .help("Loop out")
                }
                HStack(spacing: metrics.gap) {
                    halve
                    Cell(active: deck.loopActive, tint: .green.opacity(0.75), action: { deck.reloopExit() }) {
                        label(deck.loopActive ? "EXIT" : "RELOOP")
                    }
                    double
                }
                .frame(height: big)
            }
            HStack(spacing: metrics.gap) {
                modeButton("AU", .auto, help: "Auto beat loop")
                modeButton("MA", .manual, help: "Manual loop")
            }
            .frame(height: metrics.bar)
        }
    }

    private var halve: some View {
        Cell(action: { deck.resizeLoop(by: 0.5) }) {
            Image(systemName: "chevron.left").font(
                .system(size: metrics.compact ? 11 : 15, weight: .semibold)
            )
        }
        .help("Halve loop")
    }

    private var double: some View {
        Cell(action: { deck.resizeLoop(by: 2) }) {
            Image(systemName: "chevron.right").font(
                .system(size: metrics.compact ? 11 : 15, weight: .semibold)
            )
        }
        .help("Double loop")
    }

    /// A loop button's label.
    private func label(_ text: String) -> some View {
        Text(text)
            .font(.system(size: metrics.font, weight: .bold))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }

    /// A button that switches the loop column to `mode`.
    private func modeButton(_ title: String, _ mode: LoopMode, help: String) -> some View {
        Cell(active: deck.loopMode == mode, action: { deck.loopMode = mode }) { label(title) }
            .help(help)
    }
}
