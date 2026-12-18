import SwiftUI

/// Metrics shared by the deck's controls, so everything lines up on one grid.
private struct DeckMetrics {
    let compact: Bool
    var jog: CGFloat { compact ? 112 : 168 }
    var transport: CGFloat { compact ? 36 : 50 }
    var row: CGFloat { compact ? 18 : 22 }
    var pad: CGFloat { compact ? 20 : 28 }
    var gap: CGFloat { compact ? 3 : 4 }
    var section: CGFloat { compact ? 5 : 8 }
}

/// One deck, laid out like rekordbox: header and overview on top; below them the
/// jog display, CUE/PLAY stacked CDJ-style, and a four-column control grid:
/// deck toggles, hot cues A–D / E–H, loops and beat jump, stems.
struct DeckView: View {
    @Environment(AppState.self) private var app
    @Bindable var deck: Deck
    var compact: Bool

    var body: some View {
        let m = DeckMetrics(compact: compact)

        VStack(alignment: .leading, spacing: compact ? 7 : 10) {
            DeckHeader(deck: deck, compact: compact)

            OverviewWaveform(deck: deck)
                .frame(height: compact ? 26 : 38)

            HStack(alignment: .bottom, spacing: compact ? 10 : 14) {
                JogDisplay(deck: deck, compact: compact)
                    .frame(width: m.jog, height: m.jog)

                TransportButtons(deck: deck, size: m.transport)

                VStack(spacing: m.section) {
                    DeckToggles(deck: deck, metrics: m, toggleSync: toggleSync)
                    HotCuePads(deck: deck, metrics: m)
                    LoopControls(deck: deck, metrics: m)
                    StemControls(deck: deck, metrics: m)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(compact ? 10 : 14)
        .frame(maxWidth: .infinity)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 14))
        .overlay(alignment: .topLeading) {
            // Thin deck-colour edge instead of a tinted panel.
            RoundedRectangle(cornerRadius: 1)
                .fill(deck.accent)
                .frame(width: 36, height: 2)
                .padding(.leading, 14)
        }
        .overlay {
            if deck.isLoading { ProgressView().controlSize(.small) }
        }
        .dropDestination(for: String.self) { ids, _ in
            guard let id = ids.first else { return false }
            app.load(trackID: id, into: deck.id)
            return true
        }
    }

    private func toggleSync() {
        if deck.syncEnabled {
            deck.syncEnabled = false
        } else if let master = app.masterDeck, master !== deck {
            deck.syncEnabled = true
            deck.sync(to: master)
        } else {
            app.setMaster(deck)
        }
    }
}

/// KEY · MASTER · SYNC · tempo range, one per grid column.
private struct DeckToggles: View {
    @Environment(AppState.self) private var app
    let deck: Deck
    let metrics: DeckMetrics
    let toggleSync: () -> Void

    var body: some View {
        HStack(spacing: metrics.gap) {
            CapsuleToggle(title: "KEY", isOn: deck.keyLock, tint: .cyan, height: metrics.row, fill: true) { deck.keyLock.toggle() }
                .help("Key lock (master tempo)")
            CapsuleToggle(title: "MASTER", isOn: deck.isMaster, tint: .orange, height: metrics.row, fill: true) { app.setMaster(deck) }
            CapsuleToggle(title: "SYNC", isOn: deck.syncEnabled, tint: deck.accent, height: metrics.row, fill: true) { toggleSync() }
            TempoRangeMenu(deck: deck, metrics: metrics)
        }
    }
}

private struct DeckHeader: View {
    let deck: Deck
    var compact: Bool

    var body: some View {
        HStack(spacing: 10) {
            Text("\(deck.number)")
                .font(.system(size: compact ? 12 : 14, weight: .bold, design: .monospaced))
                .foregroundStyle(deck.accent)
                .frame(width: compact ? 20 : 24, height: compact ? 20 : 24)
                .background(RoundedRectangle(cornerRadius: 4).fill(deck.accent.opacity(0.14)))
                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(deck.accent.opacity(0.5), lineWidth: 1))

            if !compact {
                Group {
                    if let art = deck.artwork {
                        Image(nsImage: art).resizable().aspectRatio(contentMode: .fill)
                    } else {
                        Image(systemName: "music.note")
                            .font(.system(size: 12))
                            .foregroundStyle(.tertiary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(.white.opacity(0.05))
                    }
                }
                .frame(width: 34, height: 34)
                .clipShape(RoundedRectangle(cornerRadius: 4))
            }

            VStack(alignment: .leading, spacing: 1) {
                Text(deck.track?.displayTitle ?? "Not loaded")
                    .font(.system(size: compact ? 12 : 14, weight: .semibold))
                    .foregroundStyle(deck.track == nil ? .secondary : .primary)
                    .lineLimit(1)
                Text(deck.loadError ?? deck.track?.artist ?? "Drag a track here")
                    .font(.system(size: compact ? 10.5 : 12))
                    .foregroundStyle(deck.loadError != nil ? Color.red : Color.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 6)

            if let key = deck.track?.key, !key.isEmpty {
                Text(key)
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.green)
            }

            TimelineView(.periodic(from: .now, by: 0.05)) { _ in
                VStack(alignment: .trailing, spacing: 0) {
                    Text(deck.isLoaded ? "-" + TimeFormat.precise(deck.duration - deck.currentTime) : "--:--.-")
                        .font(.system(size: compact ? 13 : 16, weight: .semibold, design: .monospaced))
                        .foregroundStyle(remainingColor)
                    if !compact {
                        Text(deck.isLoaded ? TimeFormat.precise(deck.currentTime) : "--:--.-")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private var remainingColor: Color {
        deck.isLoaded && deck.isPlaying && deck.duration - deck.currentTime < 30 ? .red : .primary
    }
}

private struct TransportButtons: View {
    let deck: Deck
    var size: CGFloat
    @State private var cueHeld = false

    var body: some View {
        VStack(spacing: size * 0.2) {
            // CUE is press-and-hold, so it's a gesture rather than a Button.
            Text("CUE")
                .font(.system(size: size * 0.25, weight: .bold))
                .foregroundStyle(Color.orange)
                .frame(width: size, height: size)
                .background(Circle().fill(Color.orange.opacity(cueHeld ? 0.3 : 0.06)))
                .overlay(Circle().strokeBorder(Color.orange.opacity(deck.isLoaded && !deck.isPlaying ? 0.95 : 0.4), lineWidth: 1.5))
                .contentShape(Circle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { _ in if !cueHeld { cueHeld = true; deck.cueDown() } }
                        .onEnded { _ in cueHeld = false; deck.cueUp() }
                )

            Button { deck.togglePlay() } label: {
                Image(systemName: deck.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: size * 0.32, weight: .semibold))
                    .foregroundStyle(Color.green)
                    .frame(width: size, height: size)
                    .background(Circle().fill(Color.green.opacity(deck.isPlaying ? 0.22 : 0.06)))
                    .overlay(Circle().strokeBorder(Color.green.opacity(deck.isPlaying ? 0.95 : 0.4), lineWidth: 1.5))
                    .contentShape(Circle())
            }
            .buttonStyle(PressableStyle())
        }
    }
}

/// Hot cues in two banks of four: A–D above E–H.
private struct HotCuePads: View {
    let deck: Deck
    let metrics: DeckMetrics
    private let letters = ["A", "B", "C", "D", "E", "F", "G", "H"]

    var body: some View {
        VStack(spacing: metrics.gap) {
            ForEach(0..<2, id: \.self) { bank in
                HStack(spacing: metrics.gap) {
                    ForEach(bank * 4..<bank * 4 + 4, id: \.self) { slot in
                        pad(slot)
                    }
                }
            }
        }
    }

    private func pad(_ slot: Int) -> some View {
        PadButton(label: letters[slot], color: deck.hotCues[slot]?.color, height: metrics.pad) {
            if NSEvent.modifierFlags.contains(.shift) {
                deck.deleteHotCue(slot)
            } else {
                deck.triggerHotCue(slot)
            }
        }
        .contextMenu {
            Button("Delete Hot Cue \(letters[slot])", role: .destructive) { deck.deleteHotCue(slot) }
                .disabled(deck.hotCues[slot] == nil)
        }
        .help(deck.hotCues[slot] == nil ? "Set hot cue \(letters[slot])" : "Hot cue \(letters[slot]) — ⇧-click to delete")
    }
}

private struct TempoRangeMenu: View {
    let deck: Deck
    let metrics: DeckMetrics

    var body: some View {
        Menu {
            ForEach([6.0, 8, 10, 16, 100], id: \.self) { range in
                Button(range == 100 ? "WIDE" : "±\(Int(range))%") {
                    deck.tempoRange = range
                    deck.setTempo(percent: max(-range, min(range, deck.tempoPercent)))
                }
            }
        } label: {
            Text(deck.tempoRange >= 100 ? "WIDE" : "±\(Int(deck.tempoRange))%")
                .font(.system(size: metrics.compact ? 8.5 : 9.5, weight: .bold))
                .tracking(0.4)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .frame(height: metrics.row)
                .background(RoundedRectangle(cornerRadius: 5).fill(Color.white.opacity(0.06)))
                .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(.white.opacity(0.08)))
                .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .help("Tempo fader range")
    }
}

/// Loop in / out / exit, loop size, beat jump: eight equal cells, two per pad column.
private struct LoopControls: View {
    let deck: Deck
    let metrics: DeckMetrics

    var body: some View {
        HStack(spacing: metrics.gap) {
            Button("IN") { deck.loopIn() }
                .help("Loop in")
            Button("OUT") { deck.loopOut() }
                .help("Loop out")
            Button("EXIT") { deck.reloopExit() }
                .buttonStyle(style(active: deck.loopActive))
                .help("Reloop / exit")
            Button { deck.resizeLoop(by: 0.5) } label: { Image(systemName: "chevron.left") }
                .help("Halve loop")
            Button { deck.autoLoop(beats: deck.loopBeats) } label: {
                HStack(spacing: 3) {
                    if !metrics.compact { Image(systemName: "repeat").font(.system(size: 9)) }
                    Text(deck.loopBeats.beatText).monospacedDigit()
                }
            }
            .buttonStyle(style(active: deck.loopActive))
            .help("Auto loop")
            Button { deck.resizeLoop(by: 2) } label: { Image(systemName: "chevron.right") }
                .help("Double loop")
            Button { deck.beatJump(-4) } label: { Image(systemName: "backward.end") }
                .help("Beat jump −4")
            Button { deck.beatJump(4) } label: { Image(systemName: "forward.end") }
                .help("Beat jump +4")
        }
        .buttonStyle(style(active: false))
    }

    private func style(active: Bool) -> DeckButtonStyle {
        DeckButtonStyle(active: active, height: metrics.row, fill: true)
    }
}

extension StemKind {
    var color: Color {
        switch self {
        case .vocals: return Color(red: 1.0, green: 0.78, blue: 0.22)
        case .other: return Color(red: 0.36, green: 0.86, blue: 0.52)
        case .bass: return Color(red: 1.0, green: 0.38, blue: 0.36)
        case .drums: return Color(red: 0.36, green: 0.62, blue: 1.0)
        }
    }
}

/// Stem mute buttons (VOCAL / INST / BASS / DRUMS), one per pad column.
/// Until stems are ready, a status caption sits over the row.
private struct StemControls: View {
    let deck: Deck
    let metrics: DeckMetrics

    var body: some View {
        if deck.stemsReady {
            HStack(spacing: metrics.gap) {
                ForEach([StemKind.vocals, .other, .bass, .drums]) { kind in
                    let active = deck.stemActive[kind.rawValue]
                    Button { deck.toggleStem(kind) } label: {
                        Text(kind.title)
                            .font(.system(size: metrics.compact ? 8.5 : 9.5, weight: .bold))
                            .tracking(0.3)
                            .strikethrough(!active, color: .secondary)
                            .foregroundStyle(active ? Color.black.opacity(0.8) : Color.secondary)
                            .frame(maxWidth: .infinity)
                            .frame(height: metrics.row)
                            .background(RoundedRectangle(cornerRadius: 5)
                                .fill(active ? AnyShapeStyle(kind.color.opacity(0.85)) : AnyShapeStyle(Color.white.opacity(0.045))))
                            .overlay(RoundedRectangle(cornerRadius: 5)
                                .strokeBorder(kind.color.opacity(active ? 0 : 0.5)))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PressableStyle())
                    .help("\(active ? "Mute" : "Unmute") \(kind.title.lowercased())")
                }
            }
        } else {
            // One full-width status box until the stems exist.
            StemStatusOverlay(deck: deck, metrics: metrics)
                .frame(maxWidth: .infinity)
                .frame(height: metrics.row)
                .background(RoundedRectangle(cornerRadius: 5).fill(Color.white.opacity(0.03)))
                .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Color.white.opacity(0.06)))
                .clipShape(RoundedRectangle(cornerRadius: 5))
        }
    }
}

private struct StemStatusOverlay: View {
    let deck: Deck
    let metrics: DeckMetrics

    var body: some View {
        switch deck.stemStatus {
        case .ready:
            EmptyView()
        case .off:
            Button { deck.separateStems() } label: {
                Label(deck.isLoaded ? "Separate stems" : "Stems", systemImage: "square.stack.3d.up")
                    .labelStyle(.titleAndIcon)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .font(.system(size: metrics.compact ? 9 : 10, weight: .semibold))
            .foregroundStyle(deck.isLoaded ? Color.secondary : Color.secondary.opacity(0.5))
            .disabled(!deck.isLoaded)
            .help(deck.isLoaded ? "Separate this track into stems" : "Load a track to use stems")
        case .separating(let fraction):
            ZStack(alignment: .bottomLeading) {
                Text("Separating stems  \(Int(fraction * 100))%")
                    .font(.system(size: metrics.compact ? 9 : 10, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                GeometryReader { geo in
                    Capsule().fill(Color.accentColor.opacity(0.8))
                        .frame(width: geo.size.width * fraction, height: 2)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                }
            }
            .help("Separating stems on the GPU…")
        case .failed(let message):
            Button { deck.separateStems() } label: {
                Label("Stems failed — retry", systemImage: "exclamationmark.triangle.fill")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .font(.system(size: metrics.compact ? 9 : 10, weight: .semibold))
            .foregroundStyle(.orange)
            .help(message)
        }
    }
}
