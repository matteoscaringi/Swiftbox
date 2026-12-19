import SwiftUI

/// The Sound Color FX section: the six effect buttons and the parameter knob.
struct ColorFXPanel: View {
    @Environment(AppState.self) private var app

    var body: some View {
        HStack(spacing: 10) {
            SectionLabel("COLOR FX")

            HStack(spacing: 3) {
                ForEach(ColorFXType.allCases) { type in
                    let selected = app.colorFXOn && app.settings.colorFXType == type
                    Button {
                        app.selectColorFX(type)
                    } label: {
                        Text(type.title)
                            .font(.system(size: 10, weight: .bold))
                            .lineLimit(1)
                            .foregroundStyle(selected ? Color.black.opacity(0.85) : Color.secondary)
                            .padding(.horizontal, 8)
                            .frame(height: 28)
                            .background(
                                RoundedRectangle(cornerRadius: 5)
                                    .fill(
                                        selected
                                            ? AnyShapeStyle(type.tint)
                                            : AnyShapeStyle(Color.black.opacity(0.35))
                                    )
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 5)
                                    .strokeBorder(selected ? Color.clear : Color.white.opacity(0.08))
                            )
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PressableStyle())
                    .help(type.help)
                }
            }

            Knob(
                value: Binding(
                    get: { app.settings.colorFXParameter },
                    set: { app.settings.colorFXParameter = $0 },
                ),
                label: "PARAM",
                tint: app.settings.colorFXType.tint,
                bipolar: false,
                size: 26,
            )
            .help("Color FX parameter (e.g. filter resonance, reverb size)")

            HStack(spacing: 8) {
                ForEach(app.visibleDecks) { deck in
                    DeckCFXKnob(deck: deck, tint: app.settings.colorFXType.tint)
                }
            }
        }
        .padding(.horizontal, 12)
    }
}

/// The deck's CFX knob (the same value the FLX10's CFX knob sets).
private struct DeckCFXKnob: View {
    @Bindable var deck: Deck
    var tint: Color

    var body: some View {
        Knob(value: $deck.filter, label: "CFX \(deck.number)", tint: tint, bipolar: true, size: 26)
            .overlay(alignment: .topTrailing) {
                Circle().fill(deck.accent).frame(width: 5, height: 5).offset(x: 2, y: -1)
            }
    }
}
