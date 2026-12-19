import SwiftUI

/// The Beat FX section of the FX bar: effect, beat length, tempo, channel,
/// level/depth and ON/OFF, as on the FLX10.
struct BeatFXPanel: View {
    @Environment(AppState.self) private var app

    /// The selected effect.
    private var type: BeatFXType { app.settings.beatFXType }

    var body: some View {
        HStack(spacing: 10) {
            SectionLabel("BEAT FX")
            effectMenu
            beatLength
            // Tempo: AUTO follows the master deck, TAP sets it by hand.
            TempoBox()
            channelSelect
            levelSlider
            onOffButton
        }
        .padding(.horizontal, 12)
    }

    // MARK: - Parts

    /// The effect, chosen from a menu.
    private var effectMenu: some View {
        Menu {
            ForEach(BeatFXType.allCases) { effect in
                Button {
                    app.selectBeatFX(effect)
                } label: {
                    if effect == type {
                        Label(effect.title, systemImage: "checkmark")
                    } else {
                        Text(effect.title)
                    }
                }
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
            .frame(width: 132, height: 30)
            .background(RoundedRectangle(cornerRadius: 6).fill(Color.black.opacity(0.35)))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.white.opacity(0.08)))
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(type.help)
    }

    /// The beat length (SIZE for the reverb), stepped with ◀ and ▶.
    private var beatLength: some View {
        HStack(spacing: 2) {
            StepButton(systemImage: "chevron.left") { app.stepBeatFXBeats(-1) }
                .help("Shorter")
            VStack(spacing: 0) {
                Text(type.valueText(app.beatFXBeats))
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
    }

    /// CH SELECT: which deck the effect is on, or the master.
    private var channelSelect: some View {
        HStack(spacing: 2) {
            ForEach(targets) { target in
                let selected = app.settings.beatFXTarget == target
                Button {
                    app.setBeatFXTarget(target)
                } label: {
                    Text(target.title)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(selected ? Color.white : Color.secondary)
                        .frame(width: 24, height: 26)
                        .background(
                            RoundedRectangle(cornerRadius: 5)
                                .fill(
                                    selected
                                        ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(Color.clear)
                                )
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(target == .master ? "Apply to the master" : "Apply to deck \(target.title)")
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 7).fill(Color.black.opacity(0.35)))
        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Color.white.opacity(0.08)))
    }

    /// LEVEL/DEPTH.
    private var levelSlider: some View {
        LevelSlider(
            value: Binding(get: { app.beatFXLevel }, set: { app.setBeatFXLevel($0) }),
            title: type.levelTitle,
            active: app.beatFXOn,
        )
        .frame(width: 150)
    }

    /// ON/OFF, lit red while the effect is on.
    private var onOffButton: some View {
        Button {
            app.toggleBeatFX()
        } label: {
            Text(app.beatFXOn ? "ON" : "OFF")
                .font(.system(size: 12, weight: .heavy))
                .tracking(0.5)
                .foregroundStyle(app.beatFXOn ? Color.white : Color.secondary)
                .frame(width: 56, height: 30)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(
                            app.beatFXOn
                                ? AnyShapeStyle(Color.red.opacity(0.85))
                                : AnyShapeStyle(Color.black.opacity(0.35))
                        )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .strokeBorder(app.beatFXOn ? Color.red.opacity(0.9) : Color.white.opacity(0.1))
                )
                .shadow(color: app.beatFXOn ? Color.red.opacity(0.55) : .clear, radius: 6)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .help("Beat FX on / off")
    }

    private var targets: [BeatFXTarget] {
        Array(BeatFXTarget.allCases.prefix(app.settings.deckCount)) + [.master]
    }
}
