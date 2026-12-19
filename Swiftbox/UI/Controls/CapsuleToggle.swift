import SwiftUI

/// Small rectangular toggle (KEY, MASTER, SYNC…).
struct CapsuleToggle: View {
    var title: String
    var isOn: Bool
    var tint: Color = .orange
    /// The toggle's height in points; 22 matches the deck panel's small buttons.
    var height: CGFloat = 22
    var fill = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: height < 20 ? 8.5 : 9.5, weight: .bold))
                .tracking(0.4)
                .foregroundStyle(isOn ? Color.black : Color.secondary)
                .padding(.horizontal, fill ? 2 : 9)
                .frame(maxWidth: fill ? .infinity : nil)
                .frame(height: height)
                .contentShape(Rectangle())
                .background(
                    RoundedRectangle(cornerRadius: 5).fill(
                        isOn ? AnyShapeStyle(tint) : AnyShapeStyle(Color.white.opacity(0.06))
                    )
                )
                .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(.white.opacity(isOn ? 0 : 0.08)))
        }
        .buttonStyle(PressableStyle())
    }
}
