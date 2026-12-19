import SwiftUI

/// Rotary knob: drag up/down to turn, double-click to centre.
struct Knob: View {
    @Binding var value: Double
    var label: String
    var tint: Color = .white
    var bipolar = true
    /// The knob's diameter in points; 34 is the mixer's knob size.
    var size: CGFloat = 34

    @State private var dragStart: Double?

    var body: some View {
        VStack(spacing: 3) {
            ZStack {
                Circle()
                    .fill(.black.opacity(0.35))
                Circle()
                    .trim(from: 0, to: 0.75)
                    .stroke(.white.opacity(0.12), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(135))
                    .padding(3)
                Circle()
                    .trim(from: arcFrom, to: arcTo)
                    .stroke(tint, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(135))
                    .padding(3)
                    .shadow(color: tint.opacity(0.6), radius: 3)
                Capsule()
                    .fill(.white)
                    .frame(width: size * 0.3, height: 2.5)
                    .offset(x: size * 0.16)
                    .rotationEffect(.degrees(135 + value * 270))
            }
            .frame(width: size, height: size)
            .glassEffect(.regular.interactive(), in: Circle())
            .contentShape(Circle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        if dragStart == nil { dragStart = value }
                        value = max(0, min(1, (dragStart ?? value) - gesture.translation.height / 160))
                    }
                    .onEnded { _ in dragStart = nil }
            )
            .onTapGesture(count: 2) { value = bipolar ? 0.5 : 0 }
            .help("\(label): drag to adjust, double-click to reset")

            Text(label)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.secondary)
        }
    }

    private var arcFrom: Double { bipolar ? min(0.375, value * 0.75) : 0 }
    private var arcTo: Double { bipolar ? max(0.375, value * 0.75) : value * 0.75 }
}
