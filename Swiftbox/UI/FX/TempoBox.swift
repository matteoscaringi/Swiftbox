import SwiftUI

/// BPM the Beat FX runs at: the CH SELECT channel's tempo. Click TAP in time to set it; AUTO follows the channel again.
struct TempoBox: View {
    @Environment(AppState.self) private var app

    var body: some View {
        let tapped = app.beatFXTapBPM != nil
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                Text(String(format: "%.1f", app.beatFXBPM))
                    .font(.system(size: 12, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(tapped ? Color.orange : Color.primary)
                Text("BPM")
                    .font(.system(size: 7.5, weight: .bold))
                    .foregroundStyle(.secondary)
            }
            .frame(width: 44)
            VStack(spacing: 2) {
                small("AUTO", on: !tapped) { app.beatFXAuto() }
                    .help("Follow the master deck's tempo")
                small("TAP", on: tapped) { app.tapBeatFX() }
                    .help("Tap in time to set the Beat FX tempo")
            }
            .padding(.trailing, 3)
        }
        .frame(height: 30)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.black.opacity(0.35)))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.white.opacity(0.08)))
    }

    /// A tiny toggle under the tempo, lit when on.
    private func small(_ title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 7.5, weight: .heavy))
                .foregroundStyle(on ? Color.white : Color.secondary)
                .frame(width: 30, height: 12)
                .background(
                    RoundedRectangle(cornerRadius: 3)
                        .fill(
                            on
                                ? AnyShapeStyle(Color.accentColor.opacity(0.8))
                                : AnyShapeStyle(Color.white.opacity(0.06))
                        )
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
