import SwiftUI

// MARK: - Tabs

/// Pads / stems switcher: a slim vertical segmented control with a sliding
/// highlight. The stems icon shows separation progress and a ready dot.
struct PanelTabs: View {
    let deck: Deck
    let metrics: DeckMetrics
    @Namespace private var highlight

    var body: some View {
        VStack(spacing: 2) {
            tab(.pads, icon: "square.grid.2x2", help: "Performance pads")
            tab(.stems, icon: "square.stack.3d.up", help: "Stems")
        }
        .padding(3)
        .background(Capsule().fill(Color.black.opacity(0.3)))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.06)))
        .frame(width: metrics.tabs + 6)
        .frame(maxHeight: .infinity)
        .animation(.snappy(duration: 0.22), value: deck.panelTab)
    }

    /// A button that shows `tab` in the deck panel.
    private func tab(_ tab: DeckPanelTab, icon: String, help: String) -> some View {
        let selected = deck.panelTab == tab
        return Button {
            deck.panelTab = tab
        } label: {
            Image(systemName: selected ? icon + ".fill" : icon)
                .font(.system(size: metrics.compact ? 10 : 13, weight: .medium))
                .foregroundStyle(selected ? Color.primary : Color.secondary)
                .frame(width: metrics.tabs, height: metrics.tabs)
                .background {
                    if selected {
                        Circle()
                            .fill(Color.white.opacity(0.14))
                            .overlay(Circle().strokeBorder(Color.white.opacity(0.1)))
                            .matchedGeometryEffect(id: "tab", in: highlight)
                    }
                }
                .overlay { if tab == .stems { stemBadge } }
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(help)
    }

    @ViewBuilder
    private var stemBadge: some View {
        switch deck.stemStatus {
        case .separating(let fraction):
            Circle()
                .trim(from: 0, to: fraction)
                .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .padding(1)
        case .ready:
            Circle()
                .fill(Color.green)
                .frame(width: 5, height: 5)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .padding(metrics.compact ? 2 : 3)
        case .failed:
            Circle()
                .fill(Color.orange)
                .frame(width: 5, height: 5)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .padding(metrics.compact ? 2 : 3)
        case .off:
            EmptyView()
        }
    }
}
