import SwiftUI

/// Performance pad (hot cues): flat, hardware-like.
struct PadButton: View {
    var label: String
    var color: Color?
    /// The pad's height in points, when the deck panel doesn't set one.
    var height: CGFloat = 30
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 5)
                    .fill(
                        color.map { AnyShapeStyle($0.opacity(0.88)) }
                            ?? AnyShapeStyle(Color.white.opacity(0.045))
                    )
                RoundedRectangle(cornerRadius: 5)
                    .strokeBorder(
                        color == nil ? Color.white.opacity(0.09) : Color.white.opacity(0.18),
                        lineWidth: 1,
                    )
                Text(label)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(color == nil ? Color.secondary : Color.black.opacity(0.75))
                    .padding(.leading, 6)
                    .padding(.top, 4)
            }
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
    }
}
