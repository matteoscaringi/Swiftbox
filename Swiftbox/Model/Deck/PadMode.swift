import Foundation

/// What the deck's eight pads do.
enum PadMode: String, CaseIterable, Identifiable {
    case hotCue = "HOT CUE"
    case beatLoop = "BEAT LOOP"
    case beatJump = "BEAT JUMP"
    var id: String { rawValue }
}
