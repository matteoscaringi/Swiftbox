import SwiftUI

/// Live countdown to the next memory cue, rekordbox style: -15.4, -15.3,
/// -15.2, -15.1, -14.4 … one step per beat, where the number after the dot is
/// the beats left in the current bar (4…1). Orange in the last 4 bars, red in
/// the last bar. Without a beat grid it counts seconds.
struct MemoryCueCountdown: View {
    let deck: Deck
    let now: Double

    var body: some View {
        if let countdown = deck.nextMemoryCueCountdown(at: now) {
            HStack(spacing: 4) {
                Image(systemName: "arrowtriangle.down.fill")
                    .font(.system(size: 7))
                    .foregroundStyle(.red)
                if let beats = countdown.beats, beats > 0 {
                    Text("-\((beats - 1) / 4).\((beats - 1) % 4 + 1)")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(beats <= 4 ? Color.red : beats <= 16 ? Color.orange : Color.primary)
                } else {
                    Text(String(format: "-%.1f s", countdown.seconds))
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(countdown.seconds < 8 ? Color.red : Color.primary)
                }
            }
            .padding(.leading, 4)
            .help("Bars and beats to the next memory cue")
        }
    }
}
