import SwiftUI

/// Whether the DDJ-FLX10 is connected, in the toolbar.
struct ControllerBadge: View {
    @Environment(AppState.self) private var app

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(app.controllerConnected ? Color.green : Color.secondary.opacity(0.5))
                .frame(width: 7, height: 7)
                .shadow(color: app.controllerConnected ? .green : .clear, radius: 4)
            Text(app.controllerConnected ? "DDJ-FLX10" : "No Controller")
                .font(.callout)
                .foregroundStyle(app.controllerConnected ? .primary : .secondary)
        }
        .padding(.horizontal, 8)
        .help(
            app.midiInputs.isEmpty
                ? "No MIDI inputs" : "MIDI inputs: " + app.midiInputs.joined(separator: ", ")
        )
    }
}
