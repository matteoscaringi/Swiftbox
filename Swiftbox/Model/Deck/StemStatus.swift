import Foundation

/// Where a deck's stem separation is.
enum StemStatus: Equatable {
    case off
    case separating(Double)
    case ready
    case failed(String)
}
