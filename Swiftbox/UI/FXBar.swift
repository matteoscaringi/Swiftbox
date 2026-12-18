import SwiftUI

/// Effects strip between the waveforms and the decks, laid out like
/// rekordbox's FX panel: the Beat FX unit on the left, Color FX on the right.
struct FXBar: View {
    @Environment(AppState.self) private var app

    var body: some View {
        HStack(spacing: 0) {
            BeatFXPanel()
                .frame(maxWidth: .infinity, alignment: .leading)
            Rectangle()
                .fill(Color.white.opacity(0.08))
                .frame(width: 1)
                .padding(.vertical, 8)
            ColorFXPanel()
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .frame(height: 54)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 12))
    }
}

// MARK: - Beat FX

private struct BeatFXPanel: View {
    @Environment(AppState.self) private var app

    var body: some View {
        let type = app.settings.beatFXType
        HStack(spacing: 10) {
            SectionLabel("BEAT FX")

            // Effect
            Menu {
                ForEach(BeatFXType.allCases) { fx in
                    Button(fx.title) { app.selectBeatFX(fx) }
                }
            } label: {
                HStack(spacing: 6) {
                    Text(type.title)
                        .font(.system(size: 12, weight: .bold))
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 10)
                .frame(width: 118, height: 30)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.black.opacity(0.35)))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.white.opacity(0.08)))
                .contentShape(Rectangle())
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Beat FX type")

            // Beat length
            HStack(spacing: 2) {
                StepButton(systemImage: "chevron.left") { app.stepBeatFXBeats(-1) }
                    .help("Shorter")
                VStack(spacing: 0) {
                    Text(Self.beatText(app.beatFXBeats))
                        .font(.system(size: 15, weight: .semibold, design: .rounded).monospacedDigit())
                    Text(type == .reverb ? "SIZE" : "BEAT")
                        .font(.system(size: 7.5, weight: .bold))
                        .foregroundStyle(.secondary)
                }
                .frame(width: 46)
                StepButton(systemImage: "chevron.right") { app.stepBeatFXBeats(1) }
                    .help("Longer")
            }
            .frame(height: 30)
            .background(RoundedRectangle(cornerRadius: 6).fill(Color.black.opacity(0.35)))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.white.opacity(0.08)))

            // Channel
            HStack(spacing: 2) {
                ForEach(targets) { target in
                    let selected = app.settings.beatFXTarget == target
                    Button { app.setBeatFXTarget(target) } label: {
                        Text(target.title)
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(selected ? Color.white : Color.secondary)
                            .frame(width: 24, height: 26)
                            .background(RoundedRectangle(cornerRadius: 5)
                                .fill(selected ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(Color.clear)))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(target == .master ? "Apply to the master" : "Apply to deck \(target.title)")
                }
            }
            .padding(2)
            .background(RoundedRectangle(cornerRadius: 7).fill(Color.black.opacity(0.35)))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Color.white.opacity(0.08)))

            // Level / depth
            LevelSlider(value: Binding(get: { app.beatFXLevel }, set: { app.setBeatFXLevel($0) }),
                        title: type.levelTitle, active: app.beatFXOn)
                .frame(width: 150)

            // On / off
            Button { app.toggleBeatFX() } label: {
                Text(app.beatFXOn ? "ON" : "OFF")
                    .font(.system(size: 12, weight: .heavy))
                    .tracking(0.5)
                    .foregroundStyle(app.beatFXOn ? Color.white : Color.secondary)
                    .frame(width: 56, height: 30)
                    .background(RoundedRectangle(cornerRadius: 6)
                        .fill(app.beatFXOn ? AnyShapeStyle(Color.red.opacity(0.85)) : AnyShapeStyle(Color.black.opacity(0.35))))
                    .overlay(RoundedRectangle(cornerRadius: 6)
                        .strokeBorder(app.beatFXOn ? Color.red.opacity(0.9) : Color.white.opacity(0.1)))
                    .shadow(color: app.beatFXOn ? Color.red.opacity(0.55) : .clear, radius: 6)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
            .help("Beat FX on / off")
        }
        .padding(.horizontal, 12)
    }

    private var targets: [BeatFXTarget] {
        Array(BeatFXTarget.allCases.prefix(app.settings.deckCount)) + [.master]
    }

    static func beatText(_ beats: Double) -> String {
        switch beats {
        case 1.0 / 16: return "1/16"
        case 1.0 / 8: return "1/8"
        case 0.25: return "1/4"
        case 0.5: return "1/2"
        case 0.75: return "3/4"
        default: return beats == beats.rounded() ? String(Int(beats)) : String(format: "%.2f", beats)
        }
    }
}

// MARK: - Color FX

private struct ColorFXPanel: View {
    @Environment(AppState.self) private var app

    var body: some View {
        HStack(spacing: 10) {
            SectionLabel("COLOR FX")

            HStack(spacing: 3) {
                ForEach(ColorFXType.allCases) { type in
                    let selected = app.settings.colorFXType == type
                    Button { app.selectColorFX(type) } label: {
                        Text(type.title)
                            .font(.system(size: 10, weight: .bold))
                            .lineLimit(1)
                            .foregroundStyle(selected ? Color.black.opacity(0.85) : Color.secondary)
                            .padding(.horizontal, 8)
                            .frame(height: 28)
                            .background(RoundedRectangle(cornerRadius: 5)
                                .fill(selected ? AnyShapeStyle(type.tint) : AnyShapeStyle(Color.black.opacity(0.35))))
                            .overlay(RoundedRectangle(cornerRadius: 5)
                                .strokeBorder(selected ? Color.clear : Color.white.opacity(0.08)))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PressableStyle())
                    .help(type.help)
                }
            }

            Knob(value: Binding(get: { app.settings.colorFXParameter }, set: { app.settings.colorFXParameter = $0 }),
                 label: "PARAM", tint: app.settings.colorFXType.tint, bipolar: false, size: 26)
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

extension ColorFXType {
    var tint: Color {
        switch self {
        case .space: return Color(red: 0.45, green: 0.62, blue: 1.0)
        case .dubEcho: return Color(red: 0.62, green: 0.48, blue: 1.0)
        case .sweep: return Color(red: 0.3, green: 0.85, blue: 0.85)
        case .noise: return Color(red: 0.95, green: 0.85, blue: 0.4)
        case .crush: return Color(red: 1.0, green: 0.5, blue: 0.35)
        case .filter: return Color(red: 0.4, green: 0.9, blue: 0.5)
        }
    }
}

// MARK: - Pieces

private struct SectionLabel: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.system(size: 9, weight: .heavy))
            .tracking(0.8)
            .foregroundStyle(.secondary)
            .fixedSize()
            .rotationEffect(.degrees(-90))
            .frame(width: 12)
    }
}

private struct StepButton: View {
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 11, weight: .bold))
                .frame(width: 24, height: 30)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
    }
}

/// Horizontal level/depth control: drag or click anywhere, double-click for 50 %.
private struct LevelSlider: View {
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
                        .onChanged { g in value = max(0, min(1, g.location.x / geo.size.width)) }
                )
                .onTapGesture(count: 2) { value = 0.5 }
            }
            .frame(height: 8)
        }
        .help("\(title): drag to set, double-click for 50 %")
    }
}
