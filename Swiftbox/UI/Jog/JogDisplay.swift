import SwiftUI

/// rekordbox-style jog display: a platter that turns at 33⅓ rpm with the track,
/// a progress ring with cue markers, and BPM / tempo / tempo range in the centre.
/// Drag the platter with the mouse to scratch.
struct JogDisplay: View {
    let deck: Deck
    var compact = false

    @State private var lastAngle: Double?

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            ZStack {
                TimelineView(.animation) { timeline in
                    Canvas { context, size in
                        _ = timeline.date
                        draw(in: &context, size: size)
                    }
                }
                CenterReadout(deck: deck, compact: compact)
                    .frame(width: side * 0.5)
            }
            .frame(width: side, height: side)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Circle())
            .gesture(scratchGesture(center: CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)))
        }
        .aspectRatio(1, contentMode: .fit)
    }

    /// Dragging round the platter scratches, as touching the jog top in vinyl mode.
    private func scratchGesture(center: CGPoint) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { drag in
                guard deck.isLoaded else { return }
                let angle = atan2(drag.location.y - center.y, drag.location.x - center.x) * 180 / .pi
                if let last = lastAngle {
                    var delta = angle - last
                    if delta > 180 { delta -= 360 }
                    if delta < -180 { delta += 360 }
                    // One turn of the platter = 1.8 s of audio at 33⅓ rpm.
                    deck.voice.jogScratch(seconds: delta / 360 * 1.8, turns: delta / 360)
                } else {
                    deck.voice.jogTouch(true, vinylMode: true)
                }
                lastAngle = angle
            }
            .onEnded { _ in
                lastAngle = nil
                deck.voice.jogTouch(false, vinylMode: true)
            }
    }

    // MARK: - Drawing

    /// The display's sizes and the deck's place in the track, for one frame.
    private struct Layout {
        let center: CGPoint
        let compact: Bool
        /// The ON AIR ring's line width and radius (the outermost ring).
        let airWidth: CGFloat
        let airRadius: CGFloat
        /// The progress ring's line width and radius, inside the ON AIR ring.
        let ringWidth: CGFloat
        let ringRadius: CGFloat
        let platterRadius: CGFloat
        /// The track's length (at least 1 ms, so fractions never divide by zero).
        let duration: Double
        /// How far the platter has turned, as a fraction of a turn.
        let rotation: Double

        /// An arc from `from` to `to` (fractions of a turn from the top) at `radius`.
        func arc(_ from: Double, _ to: Double, radius: CGFloat) -> Path {
            var path = Path()
            path.addArc(
                center: center,
                radius: radius,
                startAngle: .degrees(-90 + from * 360),
                endAngle: .degrees(-90 + to * 360),
                clockwise: false,
            )
            return path
        }

        /// The point a `fraction` of a turn round from the top, at `radius`.
        func point(_ fraction: Double, radius: CGFloat) -> CGPoint {
            let angle = (-90 + fraction * 360) * .pi / 180
            return CGPoint(x: center.x + cos(angle) * radius, y: center.y + sin(angle) * radius)
        }

        /// A circle round the centre.
        func circle(radius: CGFloat) -> Path {
            Path(
                ellipseIn: CGRect(
                    x: center.x - radius,
                    y: center.y - radius,
                    width: radius * 2,
                    height: radius * 2,
                )
            )
        }
    }

    /// Draws the display, from the outside in.
    private func draw(in context: inout GraphicsContext, size: CGSize) {
        let side = min(size.width, size.height)
        let ringWidth: CGFloat = compact ? 3 : 4
        let airWidth: CGFloat = compact ? 2 : 2.5
        let airRadius = side / 2 - airWidth / 2 - 1
        let ringRadius = airRadius - airWidth / 2 - (compact ? 2 : 3) - ringWidth / 2
        // 33⅓ rpm, following the playhead, so scratching turns it too.
        let turns = deck.currentTime * (100.0 / 3.0) / 60.0
        let layout = Layout(
            center: CGPoint(x: size.width / 2, y: size.height / 2),
            compact: compact,
            airWidth: airWidth,
            airRadius: airRadius,
            ringWidth: ringWidth,
            ringRadius: ringRadius,
            platterRadius: ringRadius - ringWidth - (compact ? 3 : 5),
            duration: max(deck.duration, 0.001),
            rotation: turns - floor(turns),
        )

        drawOnAirRing(in: &context, layout: layout)
        drawProgressRing(in: &context, layout: layout)
        drawCueMarkers(in: &context, layout: layout)
        drawPlatter(in: &context, layout: layout)
    }

    /// The ON AIR ring on the outside: red while the deck can be heard (as on CDJs).
    private func drawOnAirRing(in context: inout GraphicsContext, layout: Layout) {
        let circle = layout.circle(radius: layout.airRadius)
        if deck.onAir {
            var glow = context
            glow.addFilter(.blur(radius: compact ? 2.5 : 4))
            glow.stroke(
                circle,
                with: .color(Color(red: 1, green: 0.13, blue: 0.1).opacity(0.85)),
                lineWidth: layout.airWidth + 2,
            )
            context.stroke(
                circle,
                with: .color(Color(red: 1, green: 0.22, blue: 0.18)),
                lineWidth: layout.airWidth,
            )
        } else {
            context.stroke(circle, with: .color(.white.opacity(0.06)), lineWidth: layout.airWidth)
        }
    }

    /// The progress ring: how much of the track has played, red in the last 30 s.
    private func drawProgressRing(in context: inout GraphicsContext, layout: Layout) {
        let progress = deck.isLoaded ? min(1, deck.currentTime / layout.duration) : 0
        let isEnding = deck.isLoaded && deck.isPlaying && layout.duration - deck.currentTime < 30
        context.stroke(
            layout.arc(0, 1, radius: layout.ringRadius),
            with: .color(.white.opacity(0.08)),
            lineWidth: layout.ringWidth,
        )
        guard progress > 0 else { return }
        context.stroke(
            layout.arc(0, progress, radius: layout.ringRadius),
            with: .color(isEnding ? .red : .white.opacity(0.85)),
            style: StrokeStyle(lineWidth: layout.ringWidth, lineCap: .butt),
        )
    }

    /// Hot cues (in their colours) and memory cues (red) as ticks across the progress ring.
    private func drawCueMarkers(in context: inout GraphicsContext, layout: Layout) {
        guard deck.isLoaded else { return }
        /// A tick across the ring at `seconds` into the track.
        func tick(at seconds: Double) -> Path {
            let fraction = seconds / layout.duration
            var path = Path()
            path.move(to: layout.point(fraction, radius: layout.ringRadius - layout.ringWidth))
            path.addLine(to: layout.point(fraction, radius: layout.ringRadius + layout.ringWidth / 2))
            return path
        }
        for cue in deck.hotCues.compactMap({ $0 }) {
            context.stroke(tick(at: cue.time), with: .color(cue.color), lineWidth: 2)
        }
        for cue in deck.memoryCues {
            context.stroke(tick(at: cue), with: .color(.red), lineWidth: 1.5)
        }
    }

    /// The platter: grooves, turning strobe dots, the position marker and the centre disc.
    private func drawPlatter(in context: inout GraphicsContext, layout: Layout) {
        let platterRadius = layout.platterRadius
        let platter = layout.circle(radius: platterRadius)
        context.fill(
            platter,
            with: .radialGradient(
                Gradient(colors: [Color(white: 0.16), Color(white: 0.09), Color(white: 0.05)]),
                center: layout.center,
                startRadius: 0,
                endRadius: platterRadius,
            ),
        )
        context.stroke(platter, with: .color(.white.opacity(0.10)), lineWidth: 1)

        // Four faint grooves.
        for groove in 1...4 {
            context.stroke(
                layout.circle(radius: platterRadius * (0.58 + CGFloat(groove) * 0.09)),
                with: .color(.white.opacity(0.035)),
                lineWidth: 1,
            )
        }
        drawStrobeDots(in: &context, layout: layout)
        drawPositionMarker(in: &context, layout: layout)

        // Centre disc, under the BPM readout.
        let centerDisc = layout.circle(radius: platterRadius * 0.52)
        context.fill(centerDisc, with: .color(Color(white: 0.035)))
        context.stroke(centerDisc, with: .color(.white.opacity(0.10)), lineWidth: 1)
    }

    /// Strobe dots round the platter's edge, turning with it.
    private func drawStrobeDots(in context: inout GraphicsContext, layout: Layout) {
        let dotCount = compact ? 24 : 36
        let dotRadius = layout.platterRadius - (compact ? 5 : 7)
        let dotSize: CGFloat = compact ? 1.6 : 2.2
        for dot in 0..<dotCount {
            let position = layout.point(layout.rotation + Double(dot) / Double(dotCount), radius: dotRadius)
            let bounds = CGRect(
                x: position.x - dotSize / 2,
                y: position.y - dotSize / 2,
                width: dotSize,
                height: dotSize,
            )
            context.fill(Path(ellipseIn: bounds), with: .color(.white.opacity(0.22)))
        }
    }

    /// The platter's position marker, in the deck's colour with a soft glow.
    private func drawPositionMarker(in context: inout GraphicsContext, layout: Layout) {
        var marker = Path()
        marker.move(to: layout.point(layout.rotation, radius: layout.platterRadius * 0.56))
        marker.addLine(to: layout.point(layout.rotation, radius: layout.platterRadius - 2))
        context.stroke(
            marker,
            with: .color(deck.accent.opacity(0.35)),
            style: StrokeStyle(lineWidth: compact ? 5 : 7, lineCap: .round),
        )
        context.stroke(
            marker,
            with: .color(deck.accent),
            style: StrokeStyle(lineWidth: compact ? 2 : 2.5, lineCap: .round),
        )
    }
}
