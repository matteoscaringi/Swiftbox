import SwiftUI

/// Sizes for one deck panel. Everything in the control row is derived from the
/// jog size so the columns share a top and bottom edge.
private struct DeckMetrics {
    let compact: Bool
    var height: CGFloat { compact ? 116 : 168 }          // control row = jog size
    var gap: CGFloat { compact ? 3 : 4 }
    var spacing: CGFloat { compact ? 6 : 9 }
    var bar: CGFloat { compact ? 18 : 26 }                // menus, AU/MA, small buttons
    var tabs: CGFloat { compact ? 24 : 32 }
    var loopColumn: CGFloat { compact ? 92 : 116 }
    var transportColumn: CGFloat { compact ? 50 : 68 }
    var buttonColumn: CGFloat { compact ? 44 : 58 }
    var font: CGFloat { compact ? 9 : 11 }

    /// Height of one pad row: two rows plus the pad-mode bar fill the control row.
    var padRow: CGFloat { (height - bar - 2 * gap - 4) / 2 }
    var transport: CGFloat { min(transportColumn - 6, (height - bar - 2 * spacing) / 2) }
}

/// One deck, laid out like rekordbox: header and overview on top, then
/// pad/stem tabs · 2×4 pads with a mode menu · loop column · CUE/PLAY ·
/// jog display · SYNC / MASTER / Q / MT.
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

            HStack(alignment: .top, spacing: m.spacing) {
                PanelTabs(deck: deck, metrics: m)

                Group {
                    switch deck.panelTab {
                    case .pads: PadSection(deck: deck, metrics: m)
                    case .stems: StemSection(deck: deck, metrics: m)
                    }
                }
                .frame(maxWidth: .infinity)

                LoopColumn(deck: deck, metrics: m)
                    .frame(width: m.loopColumn)

                VStack(spacing: m.spacing) {
                    TempoRangeMenu(deck: deck, metrics: m)
                    Spacer(minLength: 0)
                    TransportButtons(deck: deck, size: m.transport)
                }
                .frame(width: m.transportColumn)

                JogDisplay(deck: deck, compact: compact)
                    .frame(width: m.height, height: m.height)

                DeckButtons(deck: deck, metrics: m, toggleSync: toggleSync)
                    .frame(width: m.buttonColumn)
            }
            .frame(height: m.height)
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

// MARK: - Building blocks

/// Dark square-cornered cell used across the panel.
private struct Cell<Label: View>: View {
    var active = false
    var tint: Color = .accentColor
    var height: CGFloat?
    var action: () -> Void
    @ViewBuilder var label: Label

    var body: some View {
        Button(action: action) {
            label
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .frame(height: height)
                .foregroundStyle(active ? Color.white : Color.primary.opacity(0.85))
                .background(RoundedRectangle(cornerRadius: 4)
                    .fill(active ? AnyShapeStyle(tint) : AnyShapeStyle(Color.black.opacity(0.32))))
                .overlay(RoundedRectangle(cornerRadius: 4)
                    .strokeBorder(Color.white.opacity(active ? 0 : 0.07)))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
    }
}

/// Small dark dropdown like rekordbox's "HOT CUE ⌄".
private struct DarkMenu<Content: View>: View {
    var title: String
    var metrics: DeckMetrics
    @ViewBuilder var content: Content

    var body: some View {
        Menu { content } label: {
            HStack(spacing: metrics.compact ? 4 : 8) {
                Text(title)
                    .font(.system(size: metrics.font, weight: .bold))
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: metrics.font - 1, weight: .bold))
            }
            .foregroundStyle(Color.primary.opacity(0.85))
            .padding(.horizontal, metrics.compact ? 6 : 10)
            .frame(height: metrics.bar)
            .background(RoundedRectangle(cornerRadius: 4).fill(Color.black.opacity(0.32)))
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color.white.opacity(0.07)))
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
    }
}

// MARK: - Tabs

private struct PanelTabs: View {
    let deck: Deck
    let metrics: DeckMetrics

    var body: some View {
        VStack(spacing: 0) {
            tab(.pads, icon: "square.grid.2x2.fill", help: "Performance pads")
            tab(.stems, icon: "square.stack.3d.up.fill", help: "Stems")
            Spacer(minLength: 0)
        }
        .frame(width: metrics.tabs)
        .frame(maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 5).fill(Color.black.opacity(0.28)))
    }

    private func tab(_ tab: DeckPanelTab, icon: String, help: String) -> some View {
        let selected = deck.panelTab == tab
        return Button { deck.panelTab = tab } label: {
            Image(systemName: icon)
                .font(.system(size: metrics.compact ? 11 : 15, weight: .semibold))
                .foregroundStyle(selected ? Color.primary : Color.secondary.opacity(0.6))
                .frame(width: metrics.tabs, height: metrics.tabs + (metrics.compact ? 6 : 12))
                .background(RoundedRectangle(cornerRadius: 5).fill(selected ? Color.white.opacity(0.1) : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

// MARK: - Pads

private struct PadSection: View {
    @Bindable var deck: Deck
    let metrics: DeckMetrics

    var body: some View {
        VStack(alignment: .leading, spacing: metrics.gap) {
            ForEach(0..<2, id: \.self) { row in
                HStack(spacing: metrics.gap) {
                    ForEach(row * 4..<row * 4 + 4, id: \.self) { slot in
                        pad(slot)
                    }
                }
                .frame(height: metrics.padRow)
            }
            Spacer(minLength: 0)
            DarkMenu(title: deck.padMode.rawValue, metrics: metrics) {
                ForEach(PadMode.allCases) { mode in
                    Button(mode.rawValue.capitalized) { deck.padMode = mode }
                }
            }
        }
    }

    @ViewBuilder
    private func pad(_ slot: Int) -> some View {
        switch deck.padMode {
        case .hotCue:
            HotCuePad(deck: deck, slot: slot, metrics: metrics)
        case .beatLoop:
            let beats = FLX10Mapping.beatLoopSizes[slot]
            let on = deck.loopActive && deck.loopBeats == beats
            Cell(active: on, tint: .green.opacity(0.75), action: { deck.autoLoop(beats: beats) }) {
                Text(beats.beatText)
                    .font(.system(size: metrics.compact ? 12 : 15, weight: .semibold).monospacedDigit())
            }
            .help("\(beats.beatText)-beat loop")
        case .beatJump:
            let beats = FLX10Mapping.beatJumps[slot]
            Cell(action: { deck.beatJump(beats) }) {
                HStack(spacing: 3) {
                    Image(systemName: beats < 0 ? "chevron.left.2" : "chevron.right.2")
                        .font(.system(size: metrics.compact ? 8 : 10, weight: .bold))
                    Text(beats.beatText.replacingOccurrences(of: "-", with: ""))
                        .font(.system(size: metrics.compact ? 12 : 15, weight: .semibold).monospacedDigit())
                }
            }
            .help("Beat jump \(beats > 0 ? "+" : "")\(beats.beatText)")
        }
    }
}

private struct HotCuePad: View {
    let deck: Deck
    let slot: Int
    let metrics: DeckMetrics
    private static let letters = ["A", "B", "C", "D", "E", "F", "G", "H"]

    var body: some View {
        let letter = Self.letters[slot]
        let color = deck.hotCues[slot]?.color
        Button {
            if NSEvent.modifierFlags.contains(.shift) {
                deck.deleteHotCue(slot)
            } else {
                deck.triggerHotCue(slot)
            }
        } label: {
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 4)
                    .fill(color.map { AnyShapeStyle($0.opacity(0.9)) } ?? AnyShapeStyle(Color.black.opacity(0.32)))
                RoundedRectangle(cornerRadius: 4)
                    .strokeBorder(Color.white.opacity(color == nil ? 0.07 : 0.2))
                Text(letter)
                    .font(.system(size: metrics.compact ? 10 : 13, weight: color == nil ? .regular : .bold))
                    .foregroundStyle(color == nil ? Color.secondary : Color.black.opacity(0.75))
                    .padding(.leading, metrics.compact ? 6 : 9)
                    .padding(.top, metrics.compact ? 3 : 6)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .contextMenu {
            Button("Delete Hot Cue \(letter)", role: .destructive) { deck.deleteHotCue(slot) }
                .disabled(color == nil)
        }
        .help(color == nil ? "Set hot cue \(letter)" : "Hot cue \(letter) — ⇧-click to delete")
    }
}

// MARK: - Stems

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

/// Stem tab: four tall stem pads, separation status underneath.
private struct StemSection: View {
    let deck: Deck
    let metrics: DeckMetrics

    var body: some View {
        VStack(alignment: .leading, spacing: metrics.gap) {
            HStack(spacing: metrics.gap) {
                ForEach([StemKind.vocals, .other, .bass, .drums]) { kind in
                    stemPad(kind)
                }
            }
            .frame(height: metrics.padRow * 2 + metrics.gap)
            Spacer(minLength: 0)
            StemStatusBar(deck: deck, metrics: metrics)
                .frame(height: metrics.bar)
        }
    }

    private func stemPad(_ kind: StemKind) -> some View {
        let ready = deck.stemsReady
        let on = ready && deck.stemActive[kind.rawValue]
        return Button { deck.toggleStem(kind) } label: {
            VStack(spacing: metrics.compact ? 2 : 5) {
                Image(systemName: on ? "speaker.wave.2.fill" : "speaker.slash.fill")
                    .font(.system(size: metrics.compact ? 10 : 14))
                Text(kind.title)
                    .font(.system(size: metrics.font, weight: .bold))
                    .tracking(0.4)
            }
            .foregroundStyle(on ? Color.black.opacity(0.78) : (ready ? kind.color : Color.secondary.opacity(0.5)))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 4)
                .fill(on ? AnyShapeStyle(kind.color.opacity(0.88)) : AnyShapeStyle(Color.black.opacity(0.32))))
            .overlay(RoundedRectangle(cornerRadius: 4)
                .strokeBorder(ready && !on ? kind.color.opacity(0.55) : Color.white.opacity(0.07)))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .disabled(!ready)
        .help(ready ? "\(on ? "Mute" : "Unmute") \(kind.title.lowercased())" : "Stems aren't ready yet")
    }
}

private struct StemStatusBar: View {
    let deck: Deck
    let metrics: DeckMetrics

    var body: some View {
        HStack(spacing: 6) {
            switch deck.stemStatus {
            case .off:
                Button { deck.separateStems() } label: {
                    Label("SEPARATE STEMS", systemImage: "wand.and.stars")
                        .padding(.horizontal, metrics.compact ? 6 : 10)
                        .frame(maxHeight: .infinity)
                        .background(RoundedRectangle(cornerRadius: 4).fill(Color.black.opacity(0.32)))
                        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color.white.opacity(0.07)))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!deck.isLoaded)
                .opacity(deck.isLoaded ? 1 : 0.4)
            case .separating(let fraction):
                ProgressView(value: fraction)
                    .progressViewStyle(.linear)
                    .frame(maxWidth: 160)
                Text("Separating… \(Int(fraction * 100))%")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            case .ready:
                Label("Stems ready", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green.opacity(0.85))
            case .failed(let message):
                Button { deck.separateStems() } label: {
                    Label("Stems failed — retry", systemImage: "exclamationmark.triangle.fill")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.orange)
                .help(message)
            }
            Spacer(minLength: 0)
        }
        .font(.system(size: metrics.font, weight: .bold))
        .foregroundStyle(Color.primary.opacity(0.85))
    }
}

// MARK: - Loop column

/// AU: loop size (press to loop) and ‹ › halve/double.
/// MA: manual IN / OUT, ‹ RELOOP/EXIT ›.
private struct LoopColumn: View {
    @Bindable var deck: Deck
    let metrics: DeckMetrics

    var body: some View {
        let big = (metrics.height - metrics.bar - 2 * metrics.gap) / 2
        VStack(spacing: metrics.gap) {
            switch deck.loopMode {
            case .auto:
                Cell(active: deck.loopActive, tint: .green.opacity(0.75), height: big,
                     action: { deck.autoLoop(beats: deck.loopBeats) }) {
                    Text(deck.loopBeats.beatText)
                        .font(.system(size: metrics.compact ? 15 : 20, weight: .semibold).monospacedDigit())
                }
                .help(deck.loopActive ? "Exit loop" : "\(deck.loopBeats.beatText)-beat auto loop")
                HStack(spacing: metrics.gap) {
                    halve
                    double
                }
                .frame(height: big)
            case .manual:
                HStack(spacing: metrics.gap) {
                    Cell(height: big, action: { deck.loopIn() }) { label("IN") }
                        .help("Loop in")
                    Cell(height: big, action: { deck.loopOut() }) { label("OUT") }
                        .help("Loop out")
                }
                HStack(spacing: metrics.gap) {
                    halve
                    Cell(active: deck.loopActive, tint: .green.opacity(0.75), action: { deck.reloopExit() }) {
                        label(deck.loopActive ? "EXIT" : "RELOOP")
                    }
                    double
                }
                .frame(height: big)
            }
            HStack(spacing: metrics.gap) {
                modeButton("AU", .auto, help: "Auto beat loop")
                modeButton("MA", .manual, help: "Manual loop")
            }
            .frame(height: metrics.bar)
        }
    }

    private var halve: some View {
        Cell(action: { deck.resizeLoop(by: 0.5) }) {
            Image(systemName: "chevron.left").font(.system(size: metrics.compact ? 11 : 15, weight: .semibold))
        }
        .help("Halve loop")
    }

    private var double: some View {
        Cell(action: { deck.resizeLoop(by: 2) }) {
            Image(systemName: "chevron.right").font(.system(size: metrics.compact ? 11 : 15, weight: .semibold))
        }
        .help("Double loop")
    }

    private func label(_ text: String) -> some View {
        Text(text)
            .font(.system(size: metrics.font, weight: .bold))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }

    private func modeButton(_ title: String, _ mode: LoopMode, help: String) -> some View {
        Cell(active: deck.loopMode == mode, action: { deck.loopMode = mode }) { label(title) }
            .help(help)
    }
}

// MARK: - Transport

private struct TempoRangeMenu: View {
    let deck: Deck
    let metrics: DeckMetrics

    var body: some View {
        DarkMenu(title: deck.tempoRange >= 100 ? "WIDE" : "±\(Int(deck.tempoRange))", metrics: metrics) {
            ForEach([6.0, 8, 10, 16, 100], id: \.self) { range in
                Button(range == 100 ? "WIDE" : "±\(Int(range))%") {
                    deck.tempoRange = range
                    deck.setTempo(percent: max(-range, min(range, deck.tempoPercent)))
                }
            }
        }
        .help("Tempo fader range")
    }
}

private struct TransportButtons: View {
    let deck: Deck
    var size: CGFloat
    @State private var cueHeld = false

    var body: some View {
        VStack(spacing: size * 0.18) {
            // CUE is press-and-hold, so it's a gesture rather than a Button.
            Text("CUE")
                .font(.system(size: size * 0.24, weight: .semibold))
                .foregroundStyle(Color.orange.opacity(deck.isLoaded ? 0.95 : 0.5))
                .frame(width: size, height: size)
                .background(Circle().fill(Color.orange.opacity(cueHeld ? 0.3 : 0.04)))
                .overlay(Circle().strokeBorder(Color.orange.opacity(deck.isLoaded && !deck.isPlaying ? 0.9 : 0.4), lineWidth: 2))
                .contentShape(Circle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { _ in if !cueHeld { cueHeld = true; deck.cueDown() } }
                        .onEnded { _ in cueHeld = false; deck.cueUp() }
                )

            Button { deck.togglePlay() } label: {
                Image(systemName: deck.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: size * 0.28, weight: .semibold))
                    .foregroundStyle(Color.green.opacity(deck.isLoaded ? 0.95 : 0.5))
                    .frame(width: size, height: size)
                    .background(Circle().fill(Color.green.opacity(deck.isPlaying ? 0.2 : 0.04)))
                    .overlay(Circle().strokeBorder(Color.green.opacity(deck.isPlaying ? 0.95 : 0.4), lineWidth: 2))
                    .contentShape(Circle())
            }
            .buttonStyle(PressableStyle())
        }
    }
}

// MARK: - Right-hand buttons

/// SYNC / MASTER on top, Q / MT at the bottom, like rekordbox's SLIP / Q / MT column.
private struct DeckButtons: View {
    @Environment(AppState.self) private var app
    let deck: Deck
    let metrics: DeckMetrics
    let toggleSync: () -> Void

    var body: some View {
        VStack(spacing: metrics.gap + 2) {
            button("SYNC", on: deck.syncEnabled, tint: .accentColor, action: toggleSync)
                .help("Beat sync to the master deck")
            button("MASTER", on: deck.isMaster, tint: .orange) { app.setMaster(deck) }
                .help("Make this the master deck")
            Spacer(minLength: 0)
            button("Q", on: app.settings.quantize, tint: .accentColor) { app.settings.quantize.toggle() }
                .help("Quantize (all decks)")
            button("MT", on: deck.keyLock, tint: .accentColor) { deck.keyLock.toggle() }
                .help("Master tempo (key lock)")
        }
    }

    private func button(_ title: String, on: Bool, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: metrics.compact ? 8.5 : 10.5, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .foregroundStyle(on ? Color.white : Color.primary.opacity(0.8))
                .frame(maxWidth: .infinity)
                .frame(height: metrics.bar)
                .background(RoundedRectangle(cornerRadius: 4).fill(on ? AnyShapeStyle(tint) : AnyShapeStyle(Color.black.opacity(0.32))))
                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color.white.opacity(on ? 0 : 0.07)))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
    }
}

// MARK: - Header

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
