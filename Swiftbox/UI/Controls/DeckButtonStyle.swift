import SwiftUI

/// Flat dark deck button.
struct DeckButtonStyle: ButtonStyle {
    var active = false
    var tint: Color = .orange
    /// The button's height in points; 22 is the deck panel's small button size.
    var height: CGFloat = 22
    var fill = false

    /// The button's label in the deck's style: lit in `tint` when active.
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: height < 20 ? 9 : 10, weight: .semibold))
            .foregroundStyle(active ? tint : Color.primary.opacity(0.85))
            .padding(.horizontal, fill ? 2 : 8)
            .frame(minWidth: 26, maxWidth: fill ? .infinity : nil, minHeight: height, maxHeight: height)
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: 5).fill(.white.opacity(configuration.isPressed ? 0.16 : 0.06))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 5).strokeBorder(
                    active ? tint.opacity(0.7) : .white.opacity(0.08)
                )
            )
    }
}
