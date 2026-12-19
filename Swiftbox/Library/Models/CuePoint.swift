import Foundation

/// A cue point saved in rekordbox (`djmdCue`).
struct CuePoint: Hashable, Sendable {
    var kind: CueKind
    var time: Double
    var loopEnd: Double?
    /// rekordbox's hot cue colour index, if the cue has one.
    var colorIndex: Int?
    var comment: String
}
