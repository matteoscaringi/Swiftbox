import SwiftUI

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
                DragGesture(minimumDistance: 0).onChanged { drag in
                    guard deck.isLoaded, deck.duration > 0 else { return }
                    deck.seek(to: Double(max(0, min(1, drag.location.x / geo.size.width))) * deck.duration)
                }
            )
        }
        .clipShape(RoundedRectangle(cornerRadius: 4))
    }

    /// Draws the whole track: the part already played darkened, the active loop,
    /// the cues and the playhead.
    private func draw(in context: inout GraphicsContext, size: CGSize) {
        let rect = CGRect(origin: .zero, size: size)
        context.fill(Path(roundedRect: rect, cornerRadius: 4), with: .color(Color(white: 0.03)))
        guard deck.isLoaded, deck.duration > 0 else { return }
        let duration = deck.duration
        /// Where `seconds` into the track is drawn across the overview.
        func x(_ seconds: Double) -> CGFloat { CGFloat(seconds / duration) * size.width }

        if let overview = deck.images?.overview {
            let columns = Double(deck.waveform?.count ?? 1) / WaveformData.columnsPerSecond
            context.draw(
                Image(decorative: overview, scale: 1).interpolation(.high),
                in: CGRect(x: 0, y: 2, width: x(columns), height: size.height - 4),
            )
        }

        let now = deck.currentTime
        context.fill(
            Path(CGRect(x: 0, y: 0, width: x(now), height: size.height)),
            with: .color(.black.opacity(0.5)),
        )

        if deck.loopActive {
            context.fill(
                Path(
                    CGRect(
                        x: x(deck.loopStart),
                        y: 0,
                        width: max(2, x(deck.loopEnd) - x(deck.loopStart)),
                        height: size.height,
                    )
                ),
                with: .color(.orange.opacity(0.35)),
            )
        }
        for cue in deck.memoryCues {
            context.fill(Path(CGRect(x: x(cue) - 1, y: 0, width: 2, height: 6)), with: .color(.red))
        }
        for cue in deck.hotCues.compactMap({ $0 }) {
            context.fill(
                Path(CGRect(x: x(cue.time) - 1.5, y: size.height - 7, width: 3, height: 7)),
                with: .color(cue.color),
            )
        }

        // Last minute warning: playhead turns red like rekordbox.
        let remaining = duration - now
        let color: Color = remaining < 30 && deck.isPlaying ? .red : .white
        context.fill(Path(CGRect(x: x(now) - 1, y: 0, width: 2, height: size.height)), with: .color(color))
    }
}
