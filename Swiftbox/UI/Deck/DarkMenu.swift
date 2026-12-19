import SwiftUI

/// Small dark dropdown like rekordbox's "HOT CUE ⌄".
struct DarkMenu<Content: View>: View {
    var title: String
    var metrics: DeckMetrics
    var fill = false
    @ViewBuilder var content: Content

    var body: some View {
        Menu {
            content
        } label: {
            HStack(spacing: metrics.compact ? 3 : 6) {
                Text(title)
                    .font(.system(size: metrics.font, weight: .bold))
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: metrics.font - 1, weight: .bold))
            }
            .foregroundStyle(Color.primary.opacity(0.85))
            .padding(.horizontal, fill ? 0 : (metrics.compact ? 6 : 10))
            .frame(maxWidth: fill ? .infinity : nil)
            .frame(height: metrics.bar)
            .background(RoundedRectangle(cornerRadius: 4).fill(Color.black.opacity(0.32)))
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color.white.opacity(0.07)))
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize(horizontal: !fill, vertical: true)
    }
}
