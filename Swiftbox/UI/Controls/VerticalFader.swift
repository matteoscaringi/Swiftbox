import SwiftUI

/// Vertical channel fader.
struct VerticalFader: View {
    @Binding var value: Double
    var tint: Color = .white
    /// The fader's height in points; 120 matches the level meter.
    var height: CGFloat = 120

    var body: some View {
        GeometryReader { geo in
            let travel = geo.size.height - 22
            ZStack(alignment: .top) {
                Capsule()
                    .fill(.black.opacity(0.45))
                    .frame(width: 5)
                    .frame(maxWidth: .infinity)
                Capsule()
                    .fill(tint.opacity(0.85))
                    .frame(width: 5, height: max(0, travel * value + 11))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                RoundedRectangle(cornerRadius: 6)
                    .fill(.white.opacity(0.9))
                    .frame(width: 30, height: 22)
                    .overlay(Rectangle().fill(.black.opacity(0.6)).frame(height: 1.5))
                    .glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: 6))
                    .offset(y: travel * (1 - value))
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        value = max(0, min(1, 1 - (drag.location.y - 11) / travel))
                    }
            )
        }
        .frame(width: 34, height: height)
    }
}
