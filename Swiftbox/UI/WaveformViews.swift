import SwiftUI

/// Zoomed, scrolling waveform for one deck (the big lanes at the top, like rekordbox).
struct WaveformLane: View {
    let deck: Deck
    let zoomSeconds: Double
    var onDropTrack: (String) -> Void = { _ in }
    @State private var dragOrigin: Double?

    var body: some View {
        GeometryReader { geo in
            TimelineView(.animation) { timeline in
                Canvas(opaque: false, rendersAsynchronously: false) { context, size in
                    _ = timeline.date
                    draw(in: &context, size: size)
                }
            }
            .contentShape(Rectangle())
            .gesture(
                // Drag the waveform like a record while paused.
                DragGesture(minimumDistance: 1)
                    .onChanged { g in
                        guard deck.isLoaded, !deck.isPlaying else { return }
                        if dragOrigin == nil { dragOrigin = deck.currentTime }
                        let seconds = -g.translation.width / max(1, geo.size.width) * zoomSeconds
                        deck.seek(to: (dragOrigin ?? 0) + seconds)
                    }
                    .onEnded { _ in dragOrigin = nil }
            )
        }
        .overlay(alignment: .topLeading) { LaneLabel(deck: deck) }
        .dropDestination(for: String.self) { ids, _ in
            guard let id = ids.first else { return false }
            onDropTrack(id)
            return true
        }
    }

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        let t = deck.currentTime
        let pps = size.width / zoomSeconds
        let centerX = size.width / 2
        let rect = CGRect(origin: .zero, size: size)

        context.fill(Path(rect), with: .color(Color(white: 0.02)))

        guard deck.isLoaded else {
            let text = Text(deck.isLoading ? "Loading…" : "Drop a track on Deck \(deck.number)")
                .font(.callout).foregroundStyle(.secondary)
            context.draw(text, at: CGPoint(x: size.width / 2, y: size.height / 2))
            return
        }

        func x(_ seconds: Double) -> CGFloat { centerX + (seconds - t) * pps }
        let visibleStart = t - zoomSeconds / 2 - 0.5
        let visibleEnd = t + zoomSeconds / 2 + 0.5

        // Loop region (behind the waveform)
        if deck.loopActive {
            let loopRect = CGRect(x: x(deck.loopStart), y: 0, width: (deck.loopEnd - deck.loopStart) * pps, height: size.height)
            context.fill(Path(loopRect), with: .color(.orange.opacity(0.18)))
        }

        // Waveform tiles
        if let images = deck.images {
            let tileSeconds = Double(images.tileColumns) / WaveformData.columnsPerSecond
            for (index, tile) in images.tiles.enumerated() {
                let start = Double(index) * tileSeconds
                let seconds = Double(tile.width) / WaveformData.columnsPerSecond
                guard start + seconds >= visibleStart, start <= visibleEnd else { continue }
                let tileRect = CGRect(x: x(start), y: 8, width: seconds * pps, height: size.height - 16)
                context.draw(Image(decorative: tile, scale: 1).interpolation(.medium), in: tileRect)
            }
        }

        // Beat grid — drawn over the waveform so it stays readable.
        let beats = deck.analysis.beats
        if let first = deck.beatIndex(at: max(0, visibleStart)) {
            var i = first
            let tick: CGFloat = 7
            while i < beats.count, beats[i].time <= visibleEnd {
                let bx = (x(beats[i].time) * 2).rounded() / 2
                let downbeat = beats[i].number == 1
                var line = Path()
                line.move(to: CGPoint(x: bx, y: 0))
                line.addLine(to: CGPoint(x: bx, y: size.height))
                context.stroke(line, with: .color(.white.opacity(downbeat ? 0.75 : 0.42)), lineWidth: downbeat ? 1.5 : 1)
                // Edge ticks like rekordbox: red on the first beat of every bar.
                let tickColor: Color = downbeat ? .red : .white.opacity(0.8)
                context.fill(Path(CGRect(x: bx - 1, y: 0, width: 2, height: downbeat ? tick + 2 : tick)), with: .color(tickColor))
                context.fill(Path(CGRect(x: bx - 1, y: size.height - (downbeat ? tick + 2 : tick), width: 2, height: downbeat ? tick + 2 : tick)),
                             with: .color(tickColor))
                i += 1
            }
        }

        // Memory cues
        for cue in deck.memoryCues where cue >= visibleStart && cue <= visibleEnd {
            let cx = x(cue)
            var tri = Path()
            tri.move(to: CGPoint(x: cx - 5, y: 0))
            tri.addLine(to: CGPoint(x: cx + 5, y: 0))
            tri.addLine(to: CGPoint(x: cx, y: 7))
            tri.closeSubpath()
            context.fill(tri, with: .color(.red))
        }

        // Cue point
        if deck.cuePoint >= visibleStart && deck.cuePoint <= visibleEnd {
            let cx = x(deck.cuePoint)
            var tri = Path()
            tri.move(to: CGPoint(x: cx - 6, y: size.height))
            tri.addLine(to: CGPoint(x: cx + 6, y: size.height))
            tri.addLine(to: CGPoint(x: cx, y: size.height - 8))
            tri.closeSubpath()
            context.fill(tri, with: .color(.orange))
        }

        // Hot cues
        for (slot, cue) in deck.hotCues.enumerated() {
            guard let cue, cue.time >= visibleStart, cue.time <= visibleEnd else { continue }
            let hx = x(cue.time)
            var line = Path()
            line.move(to: CGPoint(x: hx, y: 0))
            line.addLine(to: CGPoint(x: hx, y: size.height))
            context.stroke(line, with: .color(cue.color.opacity(0.9)), lineWidth: 1.2)
            let tag = CGRect(x: hx, y: 0, width: 14, height: 13)
            context.fill(Path(roundedRect: tag, cornerRadius: 3), with: .color(cue.color))
            context.draw(Text(["A", "B", "C", "D", "E", "F", "G", "H"][slot]).font(.system(size: 9, weight: .heavy)).foregroundStyle(.black),
                         at: CGPoint(x: tag.midX, y: tag.midY))
        }

        // Playhead
        var playhead = Path()
        playhead.move(to: CGPoint(x: centerX, y: 0))
        playhead.addLine(to: CGPoint(x: centerX, y: size.height))
        context.stroke(playhead, with: .color(.black.opacity(0.6)), lineWidth: 4)
        context.stroke(playhead, with: .color(.red), lineWidth: 2)
    }
}

private struct LaneLabel: View {
    let deck: Deck

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.1)) { _ in
            HStack(spacing: 6) {
                Text("\(deck.number)")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(deck.accent)
                    .frame(width: 16, height: 16)
                    .background(RoundedRectangle(cornerRadius: 3).fill(.black.opacity(0.75)))
                    .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(deck.accent.opacity(0.7)))
                if deck.isLoaded {
                    Text(String(format: "%.1f", deck.currentBPM))
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    if deck.isMaster {
                        Text("MASTER").font(.system(size: 8, weight: .bold)).foregroundStyle(.orange)
                    }
                    MemoryCueCountdown(deck: deck)
                }
            }
            .padding(.horizontal, 5)
            .padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: 4).fill(.black.opacity(0.55)))
            .padding(.leading, 6)
            .padding(.top, 10)
        }
        .allowsHitTesting(false)
    }
}

/// Countdown to the next memory cue, like rekordbox: "▼ 16.0 Bars".
/// Turns orange in the last 4 bars and red in the last bar.
private struct MemoryCueCountdown: View {
    let deck: Deck

    var body: some View {
        if let countdown = deck.nextMemoryCueCountdown() {
            let bars = countdown.bars
            let urgency = bars ?? countdown.seconds / 8
            HStack(spacing: 3) {
                Image(systemName: "arrowtriangle.down.fill")
                    .font(.system(size: 7))
                    .foregroundStyle(.red)
                Text(bars.map { String(format: "%.1f Bars", $0) } ?? String(format: "%.1f s", countdown.seconds))
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(urgency < 1 ? Color.red : urgency < 4 ? Color.orange : Color.primary.opacity(0.85))
            }
            .padding(.leading, 4)
            .help("Next memory cue")
        }
    }
}

/// Whole-track waveform with played region, cues and playhead. Click or drag to seek.
struct OverviewWaveform: View {
    let deck: Deck

    var body: some View {
        GeometryReader { geo in
            TimelineView(.animation(minimumInterval: 1 / 30)) { timeline in
                Canvas { context, size in
                    _ = timeline.date
                    draw(in: &context, size: size)
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0).onChanged { g in
                    guard deck.isLoaded, deck.duration > 0 else { return }
                    deck.seek(to: Double(max(0, min(1, g.location.x / geo.size.width))) * deck.duration)
                }
            )
        }
        .clipShape(RoundedRectangle(cornerRadius: 4))
    }

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        let rect = CGRect(origin: .zero, size: size)
        context.fill(Path(roundedRect: rect, cornerRadius: 4), with: .color(Color(white: 0.03)))
        guard deck.isLoaded, deck.duration > 0 else { return }
        let duration = deck.duration
        func x(_ t: Double) -> CGFloat { CGFloat(t / duration) * size.width }

        if let overview = deck.images?.overview {
            let columns = Double(deck.waveform?.count ?? 1) / WaveformData.columnsPerSecond
            context.draw(Image(decorative: overview, scale: 1).interpolation(.high),
                         in: CGRect(x: 0, y: 2, width: x(columns), height: size.height - 4))
        }

        let now = deck.currentTime
        context.fill(Path(CGRect(x: 0, y: 0, width: x(now), height: size.height)), with: .color(.black.opacity(0.5)))

        if deck.loopActive {
            context.fill(Path(CGRect(x: x(deck.loopStart), y: 0, width: max(2, x(deck.loopEnd) - x(deck.loopStart)), height: size.height)),
                         with: .color(.orange.opacity(0.35)))
        }
        for cue in deck.memoryCues {
            context.fill(Path(CGRect(x: x(cue) - 1, y: 0, width: 2, height: 6)), with: .color(.red))
        }
        for cue in deck.hotCues.compactMap({ $0 }) {
            context.fill(Path(CGRect(x: x(cue.time) - 1.5, y: size.height - 7, width: 3, height: 7)), with: .color(cue.color))
        }

        // Last minute warning: playhead turns red like rekordbox.
        let remaining = duration - now
        let color: Color = remaining < 30 && deck.isPlaying ? .red : .white
        context.fill(Path(CGRect(x: x(now) - 1, y: 0, width: 2, height: size.height)), with: .color(color))
    }
}
