import SwiftUI

/// A channel's level meter, as on a DJ mixer: after EQ and FX, before the
/// fader (the FLX10's channel level indicators show the same). 15 segments
/// 3 dB apart from −42 dBFS: green, orange from −6 dBFS (where a mastered
/// track's peaks belong; set TRIM so they reach it), red only over 0 dBFS.
struct LevelMeter: View {
    let deck: Deck
    /// The meter's height in points; 120 matches the channel fader.
    var height: CGFloat = 120

    /// The dB at which each segment lights, top first.
    /// The top segment lights over 0 dBFS (+0.1 dB, so a full-scale peak stays orange).
    static let thresholds: [Float] = [0.1] + (1..<15).map { -3 * Float($0) }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { _ in
            let decibels = deck.meterDB
            VStack(spacing: 2) {
                ForEach(Array(Self.thresholds.enumerated()), id: \.offset) { index, threshold in
                    RoundedRectangle(cornerRadius: 1)
                        .fill(color(for: index).opacity(decibels >= threshold - 0.0001 ? 1 : 0.12))
                }
            }
            .frame(width: 5, height: height)
        }
    }

    /// The colour of segment `index`, counted from the top.
    private func color(for index: Int) -> Color {
        if index < 1 { return .red }  // over 0 dBFS
        if index < 4 { return .orange }  // −9, −6 and −3 dBFS
        return .green
    }
}
