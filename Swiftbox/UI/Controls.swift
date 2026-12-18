import SwiftUI

/// Rotary knob: drag up/down to turn, double-click to centre.
struct Knob: View {
    @Binding var value: Double
    var label: String
    var tint: Color = .white
    var bipolar = true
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

/// Vertical channel fader.
struct VerticalFader: View {
    @Binding var value: Double
    var tint: Color = .white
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
                    .onChanged { g in
                        value = max(0, min(1, 1 - (g.location.y - 11) / travel))
                    }
            )
        }
        .frame(width: 34, height: height)
    }
}

/// Level meter reading a deck voice's peak.
struct LevelMeter: View {
    let deck: Deck
    var height: CGFloat = 120

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { _ in
            let peak = deck.voice.peak * Float(deck.trimGain)
            let db = 20 * log10(max(peak, 0.0001))
            let level = CGFloat(max(0, min(1, (db + 48) / 54)))
            let segments = 15
            VStack(spacing: 2) {
                ForEach(0..<segments, id: \.self) { i in
                    let threshold = CGFloat(segments - i) / CGFloat(segments)
                    RoundedRectangle(cornerRadius: 1)
                        .fill(color(for: i, of: segments).opacity(level >= threshold - 0.0001 ? 1 : 0.12))
                }
            }
            .frame(width: 5, height: height)
        }
    }

    private func color(for index: Int, of count: Int) -> Color {
        if index < 2 { return .red }
        if index < 5 { return .orange }
        return .green
    }
}

/// Performance pad (hot cues): flat, hardware-like.
struct PadButton: View {
    var label: String
    var color: Color?
    var height: CGFloat = 30
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 5)
                    .fill(color.map { AnyShapeStyle($0.opacity(0.88)) } ?? AnyShapeStyle(Color.white.opacity(0.045)))
                RoundedRectangle(cornerRadius: 5)
                    .strokeBorder(color == nil ? Color.white.opacity(0.09) : Color.white.opacity(0.18), lineWidth: 1)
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

/// Small rectangular toggle (KEY, MASTER, SYNC…).
struct CapsuleToggle: View {
    var title: String
    var isOn: Bool
    var tint: Color = .orange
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
                .background(RoundedRectangle(cornerRadius: 5).fill(isOn ? AnyShapeStyle(tint) : AnyShapeStyle(Color.white.opacity(0.06))))
                .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(.white.opacity(isOn ? 0 : 0.08)))
        }
        .buttonStyle(PressableStyle())
    }
}

/// Flat dark deck button.
struct DeckButtonStyle: ButtonStyle {
    var active = false
    var tint: Color = .orange
    var height: CGFloat = 22
    var fill = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: height < 20 ? 9 : 10, weight: .semibold))
            .foregroundStyle(active ? tint : Color.primary.opacity(0.85))
            .padding(.horizontal, fill ? 2 : 8)
            .frame(minWidth: 26, maxWidth: fill ? .infinity : nil, minHeight: height, maxHeight: height)
            .contentShape(Rectangle())
            .background(RoundedRectangle(cornerRadius: 5).fill(.white.opacity(configuration.isPressed ? 0.16 : 0.06)))
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(active ? tint.opacity(0.7) : .white.opacity(0.08)))
    }
}

struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .brightness(configuration.isPressed ? 0.12 : 0)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
    }
}
