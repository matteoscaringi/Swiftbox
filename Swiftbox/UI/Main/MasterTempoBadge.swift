import SwiftUI

/// The master deck's number and BPM, in the toolbar.
struct MasterTempoBadge: View {
    @Environment(AppState.self) private var app

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.1)) { _ in
            HStack(spacing: 6) {
                Text("MASTER").font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary)
                if let master = app.masterDeck, master.isLoaded {
                    Text(String(format: "%.1f", master.currentBPM))
                        .font(.system(.callout, design: .rounded).weight(.semibold).monospacedDigit())
                    Text("\(master.number)")
                        .font(.caption2.bold())
                        .padding(.horizontal, 5)
                        .background(master.accent.opacity(0.8), in: Capsule())
                } else {
                    Text("—").font(.callout.monospacedDigit())
                }
            }
            .padding(.horizontal, 8)
        }
    }
}
