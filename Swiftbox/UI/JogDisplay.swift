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

    private func scratchGesture(center: CGPoint) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { g in
                guard deck.isLoaded else { return }
                let angle = atan2(g.location.y - center.y, g.location.x - center.x) * 180 / .pi
                if let last = lastAngle {
                    var delta = angle - last
                    if delta > 180 { delta -= 360 }
                    if delta < -180 { delta += 360 }
                    // One turn of the platter = 1.8 s of audio at 33⅓ rpm.
                    deck.voice.jogScratch(seconds: delta / 360 * 1.8)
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

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        let side = min(size.width, size.height)
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let radius = side / 2
        let ringWidth: CGFloat = compact ? 3 : 4
        let ringRadius = radius - ringWidth / 2 - 1
        let duration = max(deck.duration, 0.001)
        let progress = deck.isLoaded ? min(1, deck.currentTime / duration) : 0
        let remaining = duration - deck.currentTime
        let warn = deck.isLoaded && deck.isPlaying && remaining < 30

        func arc(_ from: Double, _ to: Double, _ r: CGFloat) -> Path {
            var p = Path()
            p.addArc(center: center, radius: r,
                     startAngle: .degrees(-90 + from * 360), endAngle: .degrees(-90 + to * 360), clockwise: false)
            return p
        }
        func point(_ fraction: Double, _ r: CGFloat) -> CGPoint {
            let a = (-90 + fraction * 360) * .pi / 180
            return CGPoint(x: center.x + cos(a) * r, y: center.y + sin(a) * r)
        }

        // Progress ring
        context.stroke(arc(0, 1, ringRadius), with: .color(.white.opacity(0.08)), lineWidth: ringWidth)
        if progress > 0 {
            let color: Color = warn ? .red : .white.opacity(0.85)
            context.stroke(arc(0, progress, ringRadius), with: .color(color),
                           style: StrokeStyle(lineWidth: ringWidth, lineCap: .butt))
        }

        // Cue markers on the ring
        if deck.isLoaded {
            for cue in deck.hotCues.compactMap({ $0 }) {
                let f = cue.time / duration
                var tick = Path()
                tick.move(to: point(f, ringRadius - ringWidth))
                tick.addLine(to: point(f, ringRadius + ringWidth / 2))
                context.stroke(tick, with: .color(cue.color), lineWidth: 2)
            }
            for cue in deck.memoryCues {
                var tick = Path()
                tick.move(to: point(cue / duration, ringRadius - ringWidth))
                tick.addLine(to: point(cue / duration, ringRadius + ringWidth / 2))
                context.stroke(tick, with: .color(.red), lineWidth: 1.5)
            }
        }

        // Platter
        let platterRadius = ringRadius - ringWidth - (compact ? 3 : 5)
        let platter = Path(ellipseIn: CGRect(x: center.x - platterRadius, y: center.y - platterRadius,
                                             width: platterRadius * 2, height: platterRadius * 2))
        context.fill(platter, with: .radialGradient(
            Gradient(colors: [Color(white: 0.16), Color(white: 0.09), Color(white: 0.05)]),
            center: center, startRadius: 0, endRadius: platterRadius))
        context.stroke(platter, with: .color(.white.opacity(0.10)), lineWidth: 1)

        // Grooves
        for i in 1...4 {
            let r = platterRadius * (0.58 + CGFloat(i) * 0.09)
            context.stroke(Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)),
                           with: .color(.white.opacity(0.035)), lineWidth: 1)
        }

        // Rotation: 33⅓ rpm follows the playhead, so scratching turns it too.
        let turns = deck.currentTime * (100.0 / 3.0) / 60.0
        let rotation = turns - floor(turns)

        // Strobe dots
        let dotCount = compact ? 24 : 36
        let dotRadius = platterRadius - (compact ? 5 : 7)
        for i in 0..<dotCount {
            let f = rotation + Double(i) / Double(dotCount)
            let p = point(f, dotRadius)
            let s: CGFloat = compact ? 1.6 : 2.2
            context.fill(Path(ellipseIn: CGRect(x: p.x - s / 2, y: p.y - s / 2, width: s, height: s)),
                         with: .color(.white.opacity(0.22)))
        }

        // Position marker
        let accent = deck.accent
        var marker = Path()
        marker.move(to: point(rotation, platterRadius * 0.56))
        marker.addLine(to: point(rotation, platterRadius - 2))
        context.stroke(marker, with: .color(accent.opacity(0.35)), style: StrokeStyle(lineWidth: compact ? 5 : 7, lineCap: .round))
        context.stroke(marker, with: .color(accent), style: StrokeStyle(lineWidth: compact ? 2 : 2.5, lineCap: .round))

        // Centre disc
        let innerRadius = platterRadius * 0.52
        let inner = Path(ellipseIn: CGRect(x: center.x - innerRadius, y: center.y - innerRadius,
                                           width: innerRadius * 2, height: innerRadius * 2))
        context.fill(inner, with: .color(Color(white: 0.035)))
        context.stroke(inner, with: .color(.white.opacity(0.10)), lineWidth: 1)
    }
}

private struct CenterReadout: View {
    let deck: Deck
    var compact: Bool

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.1)) { _ in
            VStack(spacing: compact ? 0 : 1) {
                Text(deck.isLoaded ? String(format: "%.1f", deck.currentBPM) : "---.-")
                    .font(.system(size: compact ? 14 : 20, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(.primary)
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                Text(String(format: "%+.2f%%", deck.tempoPercent))
                    .font(.system(size: compact ? 8.5 : 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(abs(deck.tempoPercent) < 0.005 ? Color.secondary : deck.accent)
                HStack(spacing: 4) {
                    Text(deck.tempoRange >= 100 ? "WIDE" : "±\(Int(deck.tempoRange))%")
                    if deck.keyLock { Text("KEY").foregroundStyle(.cyan) }
                }
                .font(.system(size: compact ? 7.5 : 9, weight: .semibold))
                .foregroundStyle(.secondary)
            }
        }
        .allowsHitTesting(false)
    }
}

/// Vertical pitch fader like the hardware: up = slower, down = faster, centre detent.
struct TempoFader: View {
    @Bindable var deck: Deck
    var compact = false

    var body: some View {
        GeometryReader { geo in
            let height = geo.size.height
            let handle: CGFloat = compact ? 14 : 18
            let travel = height - handle
            let fraction = (deck.tempoPercent / deck.tempoRange + 1) / 2
            ZStack(alignment: .top) {
                // Scale
                ForEach(0...8, id: \.self) { i in
                    Rectangle()
                        .fill(.white.opacity(i == 4 ? 0.6 : 0.18))
                        .frame(width: i == 4 ? 14 : 8, height: 1)
                        .offset(y: handle / 2 + travel * CGFloat(i) / 8)
                }
                Capsule()
                    .fill(.black.opacity(0.6))
                    .overlay(Capsule().strokeBorder(.white.opacity(0.08)))
                    .frame(width: 4)
                    .padding(.vertical, handle / 2)
                RoundedRectangle(cornerRadius: 3)
                    .fill(LinearGradient(colors: [Color(white: 0.82), Color(white: 0.6)], startPoint: .top, endPoint: .bottom))
                    .overlay(Rectangle().fill(deck.accent).frame(height: 2))
                    .frame(width: compact ? 22 : 26, height: handle)
                    .shadow(color: .black.opacity(0.5), radius: 2, y: 1)
                    .offset(y: travel * CGFloat(max(0, min(1, fraction))))
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0).onChanged { g in
                    let f = max(0, min(1, (g.location.y - handle / 2) / travel))
                    var percent = (f * 2 - 1) * deck.tempoRange
                    if abs(percent) < deck.tempoRange * 0.015 { percent = 0 }  // centre detent
                    deck.syncEnabled = false
                    deck.setTempo(percent: percent)
                }
            )
            .onTapGesture(count: 2) { deck.setTempo(percent: 0) }
        }
        .frame(width: compact ? 26 : 32)
        .help("Tempo — double-click to reset")
    }
}
