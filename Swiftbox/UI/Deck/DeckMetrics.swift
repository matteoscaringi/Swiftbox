import CoreGraphics
import Foundation

/// Sizes for one deck panel. Everything in the control row is derived from the
/// jog size so the columns share a top and bottom edge. Sizes are in points,
/// for the 4-deck (compact) and 2-deck layouts.
struct DeckMetrics {
    let compact: Bool
    var height: CGFloat { compact ? 116 : 168 }  // control row = jog size
    var gap: CGFloat { compact ? 3 : 4 }
    var spacing: CGFloat { compact ? 6 : 9 }
    var bar: CGFloat { compact ? 18 : 26 }  // menus, AU/MA, small buttons
    var tabs: CGFloat { compact ? 24 : 32 }
    var loopColumn: CGFloat { compact ? 92 : 116 }
    var transportColumn: CGFloat { compact ? 52 : 72 }
    var buttonColumn: CGFloat { compact ? 44 : 58 }
    var font: CGFloat { compact ? 9 : 11 }

    /// Height of one pad row: two rows plus the pad-mode bar fill the control row.
    var padRow: CGFloat { (height - bar - 2 * gap - 4) / 2 }
    var transport: CGFloat { min(transportColumn - 4, (height - spacing) / 2) }
}
