import SwiftUI

/// A hot cue: where it is, its colour, and its end if it's a saved loop.
struct HotCue: Hashable {
    /// Where the cue is, in seconds.
    var time: Double
    var color: Color
    /// Where a saved loop ends, in seconds; `nil` for a plain hot cue.
    var loopEnd: Double?
    /// Whether the pad's text is dark (on light colours) or light.
    var darkText = true
}
