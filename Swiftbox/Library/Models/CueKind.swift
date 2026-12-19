import Foundation

/// A memory cue, or hot cue A–H (0…7).
enum CueKind: Hashable, Sendable {
    case memory
    case hot(Int)
}
