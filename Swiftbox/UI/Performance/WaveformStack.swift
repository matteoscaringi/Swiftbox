import SwiftUI

/// The enlarged waveforms of every deck, stacked around one shared playhead.
struct WaveformStack: View {
    @Environment(AppState.self) private var app
    let decks: [Deck]
    let laneHeight: CGFloat
    /// The zoom when a pinch began.
    @State private var pinchStart: Double?

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(decks.enumerated()), id: \.element.id) { index, deck in
                if index > 0 {
                    Rectangle().fill(.white.opacity(0.10)).frame(height: 1)
                }
                WaveformLane(deck: deck, zoomSeconds: app.settings.zoomSeconds) { id in
                    app.load(trackID: id, into: deck.id)
                }
                .frame(height: laneHeight)
            }
        }
        .background(Color.black)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.white.opacity(0.10)))
        .overlay(alignment: .bottomTrailing) { ZoomControl().padding(6) }
        // Zoom: pinch, or scroll up (in) and down (out) over the waveforms.
        .simultaneousGesture(
            MagnifyGesture()
                .onChanged { value in
                    let start = pinchStart ?? app.settings.zoomSeconds
                    pinchStart = start
                    app.zoomWaveforms(by: start / max(0.05, value.magnification) / app.settings.zoomSeconds)
                }
                .onEnded { _ in pinchStart = nil }
        )
        // Scrolling up zooms in; 100 points of scroll is a factor of e (about 2.7×).
        .background(ScrollWheelCatcher { delta in app.zoomWaveforms(by: exp(-Double(delta) * 0.01)) })
    }
}
