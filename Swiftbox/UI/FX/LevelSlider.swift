import SwiftUI

/// Horizontal level/depth control: drag or click anywhere, double-click for 50 %.
struct LevelSlider: View {
    @Binding var value: Double
    var title: String
    var active: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(title)
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(Int((value * 100).rounded()))%")
                    .font(.system(size: 9.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(active ? .primary : .secondary)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.black.opacity(0.4))
                    Capsule()
                        .fill(active ? Color.red.opacity(0.85) : Color.white.opacity(0.35))
                        .frame(width: max(8, geo.size.width * value))
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { drag in value = max(0, min(1, drag.location.x / geo.size.width)) }
                )
                .onTapGesture(count: 2) { value = 0.5 }
            }
            .frame(height: 8)
        }
        .help("\(title): drag to set, double-click for 50 %")
    }
}
