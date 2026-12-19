import SwiftUI

/// Dark square-cornered cell used across the panel.
struct Cell<Label: View>: View {
    var active = false
    var tint: Color = .accentColor
    var height: CGFloat?
    var action: () -> Void
    @ViewBuilder var label: Label

    var body: some View {
        Button(action: action) {
            label
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .frame(height: height)
                .foregroundStyle(active ? Color.white : Color.primary.opacity(0.85))
                .background(
                    RoundedRectangle(cornerRadius: 4)
                        .fill(active ? AnyShapeStyle(tint) : AnyShapeStyle(Color.black.opacity(0.32)))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 4)
                        .strokeBorder(Color.white.opacity(active ? 0 : 0.07))
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
    }
}
