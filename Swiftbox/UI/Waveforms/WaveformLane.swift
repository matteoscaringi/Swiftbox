import SwiftUI

/// Zoomed, scrolling waveform for one deck (the big lanes at the top, like rekordbox).
/// The lane spans `zoomSeconds` of playing time, so it shows more of the track
/// the faster the deck plays: decks at the same tempo show their beats equally
/// far apart, whatever their tracks' own BPM.
struct WaveformLane: View {
    let deck: Deck
    let zoomSeconds: Double

    /// Seconds of the track across the lane at the deck's tempo.
    private var trackSpan: Double { zoomSeconds * max(0.05, deck.tempoRate) }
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
                    .onChanged { drag in
                        guard deck.isLoaded, !deck.isPlaying else { return }
                        if dragOrigin == nil { dragOrigin = deck.currentTime }
                        let seconds = -drag.translation.width / max(1, geo.size.width) * trackSpan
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

    // MARK: - Drawing

    /// Turns track time into an x position across the lane, the playhead in the middle.
    private struct TimeScale {
        let centerX: CGFloat
        let currentTime: Double
        let pointsPerSecond: CGFloat
        /// The first and last second of the track that are (nearly) on screen.
        let visibleStart: Double
        let visibleEnd: Double

        /// Where `seconds` of the track is drawn.
        func x(_ seconds: Double) -> CGFloat { centerX + (seconds - currentTime) * pointsPerSecond }

        /// Whether `seconds` of the track is on screen.
        func isVisible(_ seconds: Double) -> Bool { seconds >= visibleStart && seconds <= visibleEnd }
    }

    /// Draws the lane: background, loop, waveform, beat grid, cues and playhead.
    private func draw(in context: inout GraphicsContext, size: CGSize) {
        context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(white: 0.02)))

        guard deck.isLoaded else {
            let text = Text(deck.isLoading ? "Loading…" : "Drop a track on Deck \(deck.number)")
                .font(.callout).foregroundStyle(.secondary)
            context.draw(text, at: CGPoint(x: size.width / 2, y: size.height / 2))
            return
        }

        let currentTime = deck.currentTime
        let span = trackSpan
        // Half a second's margin each side, so things slide in instead of popping up.
        let scale = TimeScale(
            centerX: size.width / 2,
            currentTime: currentTime,
            pointsPerSecond: size.width / span,
            visibleStart: currentTime - span / 2 - 0.5,
            visibleEnd: currentTime + span / 2 + 0.5,
        )

        drawLoop(in: &context, size: size, scale: scale)
        drawWaveform(in: &context, size: size, scale: scale)
        drawBeatGrid(in: &context, size: size, scale: scale)
        drawMemoryCues(in: &context, scale: scale)
        drawCuePoint(in: &context, size: size, scale: scale)
        drawHotCues(in: &context, size: size, scale: scale)
        drawPlayhead(in: &context, size: size)
    }

    /// The loop region, behind the waveform.
    private func drawLoop(in context: inout GraphicsContext, size: CGSize, scale: TimeScale) {
        guard deck.loopActive else { return }
        let loopRect = CGRect(
            x: scale.x(deck.loopStart),
            y: 0,
            width: (deck.loopEnd - deck.loopStart) * scale.pointsPerSecond,
            height: size.height,
        )
        context.fill(Path(loopRect), with: .color(.orange.opacity(0.18)))
    }

    /// The waveform's image tiles that are on screen, 8 points in from top and bottom.
    private func drawWaveform(in context: inout GraphicsContext, size: CGSize, scale: TimeScale) {
        guard let images = deck.images else { return }
        let tileSeconds = Double(images.tileColumns) / WaveformData.columnsPerSecond
        for (index, tile) in images.tiles.enumerated() {
            let start = Double(index) * tileSeconds
            let seconds = Double(tile.width) / WaveformData.columnsPerSecond
            guard start + seconds >= scale.visibleStart, start <= scale.visibleEnd else { continue }
            let tileRect = CGRect(
                x: scale.x(start),
                y: 8,
                width: seconds * scale.pointsPerSecond,
                height: size.height - 16,
            )
            context.draw(Image(decorative: tile, scale: 1).interpolation(.medium), in: tileRect)
        }
    }

    /// The beat grid, drawn over the waveform so it stays readable, with edge
    /// ticks like rekordbox: red on the first beat of every bar.
    private func drawBeatGrid(in context: inout GraphicsContext, size: CGSize, scale: TimeScale) {
        let beats = deck.analysis.beats
        guard let first = deck.beatIndex(at: max(0, scale.visibleStart)) else { return }
        let tickLength: CGFloat = 7  // points, at the lane's top and bottom edges
        var index = first
        while index < beats.count, beats[index].time <= scale.visibleEnd {
            // On a half point, so one-point lines stay sharp.
            let beatX = (scale.x(beats[index].time) * 2).rounded() / 2
            let isDownbeat = beats[index].number == 1
            var line = Path()
            line.move(to: CGPoint(x: beatX, y: 0))
            line.addLine(to: CGPoint(x: beatX, y: size.height))
            context.stroke(
                line,
                with: .color(.white.opacity(isDownbeat ? 0.75 : 0.42)),
                lineWidth: isDownbeat ? 1.5 : 1,
            )
            let tickColor: Color = isDownbeat ? .red : .white.opacity(0.8)
            let tickHeight = isDownbeat ? tickLength + 2 : tickLength
            context.fill(
                Path(CGRect(x: beatX - 1, y: 0, width: 2, height: tickHeight)),
                with: .color(tickColor),
            )
            context.fill(
                Path(CGRect(x: beatX - 1, y: size.height - tickHeight, width: 2, height: tickHeight)),
                with: .color(tickColor),
            )
            index += 1
        }
    }

    /// Memory cues: small red triangles along the top.
    private func drawMemoryCues(in context: inout GraphicsContext, scale: TimeScale) {
        for cue in deck.memoryCues where scale.isVisible(cue) {
            let cueX = scale.x(cue)
            var triangle = Path()
            triangle.move(to: CGPoint(x: cueX - 5, y: 0))
            triangle.addLine(to: CGPoint(x: cueX + 5, y: 0))
            triangle.addLine(to: CGPoint(x: cueX, y: 7))
            triangle.closeSubpath()
            context.fill(triangle, with: .color(.red))
        }
    }

    /// The cue point: an orange triangle along the bottom.
    private func drawCuePoint(in context: inout GraphicsContext, size: CGSize, scale: TimeScale) {
        guard scale.isVisible(deck.cuePoint) else { return }
        let cueX = scale.x(deck.cuePoint)
        var triangle = Path()
        triangle.move(to: CGPoint(x: cueX - 6, y: size.height))
        triangle.addLine(to: CGPoint(x: cueX + 6, y: size.height))
        triangle.addLine(to: CGPoint(x: cueX, y: size.height - 8))
        triangle.closeSubpath()
        context.fill(triangle, with: .color(.orange))
    }

    /// Hot cues: a line in the cue's colour with its letter in a tag.
    private func drawHotCues(in context: inout GraphicsContext, size: CGSize, scale: TimeScale) {
        let letters = ["A", "B", "C", "D", "E", "F", "G", "H"]
        for (slot, cue) in deck.hotCues.enumerated() {
            guard let cue, scale.isVisible(cue.time) else { continue }
            let cueX = scale.x(cue.time)
            var line = Path()
            line.move(to: CGPoint(x: cueX, y: 0))
            line.addLine(to: CGPoint(x: cueX, y: size.height))
            context.stroke(line, with: .color(cue.color.opacity(0.9)), lineWidth: 1.2)
            let tag = CGRect(x: cueX, y: 0, width: 14, height: 13)
            context.fill(Path(roundedRect: tag, cornerRadius: 3), with: .color(cue.color))
            context.draw(
                Text(letters[slot]).font(.system(size: 9, weight: .heavy)).foregroundStyle(.black),
                at: CGPoint(x: tag.midX, y: tag.midY),
            )
        }
    }

    /// The playhead: a red line down the middle, with a dark edge.
    private func drawPlayhead(in context: inout GraphicsContext, size: CGSize) {
        var playhead = Path()
        playhead.move(to: CGPoint(x: size.width / 2, y: 0))
        playhead.addLine(to: CGPoint(x: size.width / 2, y: size.height))
        context.stroke(playhead, with: .color(.black.opacity(0.6)), lineWidth: 4)
        context.stroke(playhead, with: .color(.red), lineWidth: 2)
    }
}

/// The deck number, BPM, MASTER and the memory-cue countdown, over the lane's top left.
private struct LaneLabel: View {
    let deck: Deck

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { _ in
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
                    // Pass the time as a value so the countdown re-renders every frame.
                    MemoryCueCountdown(deck: deck, now: deck.currentTime)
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
