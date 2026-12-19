import AppKit
import SwiftUI

/// VOCAL / DRUMS / INST, as on the FLX10: which parts of stem-separated
/// tracks the Color FX and Beat FX apply to. Click to toggle, ⌥-click for
/// that part only.
struct FXPartSelector: View {
    @Environment(AppState.self) private var app

    var body: some View {
        HStack(spacing: 8) {
            SectionLabel("PART")
            HStack(spacing: 3) {
                ForEach(FXPart.allCases) { part in
                    let on = app.fxParts.contains(part)
                    Button {
                        if NSEvent.modifierFlags.contains(.option) {
                            app.soloFXPart(part)
                        } else {
                            app.toggleFXPart(part)
                        }
                    } label: {
                        Text(part.title)
                            .font(.system(size: 9.5, weight: .heavy))
                            .foregroundStyle(on ? part.tint : Color.secondary.opacity(0.7))
                            .frame(width: 46, height: 28)
                            .background(RoundedRectangle(cornerRadius: 5).fill(Color.black.opacity(0.35)))
                            .overlay(
                                RoundedRectangle(cornerRadius: 5)
                                    .strokeBorder(
                                        on ? part.tint.opacity(0.9) : Color.white.opacity(0.08),
                                        lineWidth: on ? 1.5 : 1,
                                    )
                            )
                            .shadow(color: on ? part.tint.opacity(0.45) : .clear, radius: 4)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PressableStyle())
                    .help(
                        "Effects on the \(part.title.lowercased()) of stem-separated tracks. ⌥-click: only this part."
                    )
                }
            }
        }
        .padding(.horizontal, 12)
    }
}
