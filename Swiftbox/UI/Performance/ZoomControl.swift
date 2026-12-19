import SwiftUI

/// The − and + buttons that zoom the waveform stack.
struct ZoomControl: View {
    @Environment(AppState.self) private var app

    var body: some View {
        HStack(spacing: 3) {
            Button {
                app.zoomWaveforms(by: 1.4)
            } label: {
                Image(systemName: "minus")
            }
            Button {
                app.zoomWaveforms(by: 1 / 1.4)
            } label: {
                Image(systemName: "plus")
            }
        }
        .buttonStyle(DeckButtonStyle())
        .opacity(0.8)
        .help(
            "Waveform zoom: ⌘+ / ⌘−, pinch or scroll over the waveforms, or SHIFT + turn the FLX10's rotary selector"
        )
    }
}
