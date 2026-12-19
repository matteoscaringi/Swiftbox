import SwiftUI

/// The main window: the stacked waveforms, the decks, the FX strip, the mixer
/// and the browser.
struct ContentView: View {
    @Environment(AppState.self) private var app

    var body: some View {
        VStack(spacing: 0) {
            PerformanceView()
                .fixedSize(horizontal: false, vertical: true)
            BrowserView()
                .frame(minHeight: 150, maxHeight: .infinity)
        }
        .background(Backdrop())
        .toolbar { MainToolbar() }
        .navigationTitle("")
        .overlay(alignment: .top) {
            if let toast = app.toast {
                Text(toast)
                    .font(.callout.weight(.medium))
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .glassEffect(.regular, in: Capsule())
                    .padding(.top, 10)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.smooth, value: app.toast)
    }
}
