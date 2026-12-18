import SwiftUI

/// One deck, laid out like rekordbox: header, overview, then jog display,
/// transport / pads / loops, and the vertical tempo fader.
struct DeckView: View {
    @Environment(AppState.self) private var app
    @Bindable var deck: Deck
    var compact: Bool

    var body: some View {
        let jog: CGFloat = compact ? 112 : 168

        VStack(alignment: .leading, spacing: compact ? 7 : 10) {
            DeckHeader(deck: deck, compact: compact)

            OverviewWaveform(deck: deck)
                .frame(height: compact ? 26 : 38)

            HStack(alignment: .center, spacing: compact ? 10 : 16) {
                JogDisplay(deck: deck, compact: compact)
                    .frame(width: jog, height: jog)

                VStack(alignment: .leading, spacing: compact ? 7 : 10) {
                    HStack(spacing: compact ? 8 : 10) {
                        TransportButtons(deck: deck, size: compact ? 34 : 44)
                        Spacer(minLength: 4)
                        VStack(alignment: .trailing, spacing: 6) {
                            HStack(spacing: 5) {
                                CapsuleToggle(title: "KEY", isOn: deck.keyLock, tint: .cyan) { deck.keyLock.toggle() }
                                    .help("Key lock (master tempo)")
                                CapsuleToggle(title: "MASTER", isOn: deck.isMaster, tint: .orange) { app.setMaster(deck) }
                                CapsuleToggle(title: "SYNC", isOn: deck.syncEnabled, tint: deck.accent) { toggleSync() }
                            }
                            if !compact { TempoRangeMenu(deck: deck) }
                        }
                    }
                    HotCuePads(deck: deck, padHeight: compact ? 22 : 30)
                    LoopControls(deck: deck)
                }

                TempoFader(deck: deck, compact: compact)
                    .frame(height: jog)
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
        HStack(spacing: 8) {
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

private struct HotCuePads: View {
    let deck: Deck
    var padHeight: CGFloat
    private let letters = ["A", "B", "C", "D", "E", "F", "G", "H"]

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<8, id: \.self) { slot in
                PadButton(label: letters[slot], color: deck.hotCues[slot]?.color, height: padHeight) {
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
    }
}

private struct TempoRangeMenu: View {
    let deck: Deck

    var body: some View {
        Menu {
            ForEach([6.0, 8, 10, 16, 100], id: \.self) { range in
                Button(range == 100 ? "WIDE" : "±\(Int(range))%") {
                    deck.tempoRange = range
                    deck.setTempo(percent: max(-range, min(range, deck.tempoPercent)))
                }
            }
        } label: {
            Text("TEMPO \(deck.tempoRange >= 100 ? "WIDE" : "±\(Int(deck.tempoRange))%")")
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(.secondary)
        }
        .menuStyle(.button)
        .buttonStyle(DeckButtonStyle())
        .fixedSize()
    }
}

private struct LoopControls: View {
    let deck: Deck

    var body: some View {
        HStack(spacing: 4) {
            Button("IN") { deck.loopIn() }
            Button("OUT") { deck.loopOut() }
            Button("EXIT") { deck.reloopExit() }
                .buttonStyle(DeckButtonStyle(active: deck.loopActive))

            Spacer(minLength: 6)

            Button { deck.resizeLoop(by: 0.5) } label: { Image(systemName: "chevron.left") }
            Button { deck.autoLoop(beats: deck.loopBeats) } label: {
                HStack(spacing: 4) {
                    Image(systemName: "repeat")
                    Text(deck.loopBeats.beatText).monospacedDigit()
                }
                .frame(minWidth: 40)
            }
            .buttonStyle(DeckButtonStyle(active: deck.loopActive))
            Button { deck.resizeLoop(by: 2) } label: { Image(systemName: "chevron.right") }

            Spacer(minLength: 6)

            Button { deck.beatJump(-4) } label: { Image(systemName: "backward.end") }
                .help("Beat jump −4")
            Button { deck.beatJump(4) } label: { Image(systemName: "forward.end") }
                .help("Beat jump +4")
        }
        .buttonStyle(DeckButtonStyle())
    }
}
