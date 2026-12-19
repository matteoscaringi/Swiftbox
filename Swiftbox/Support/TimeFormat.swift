import Foundation

/// Times as Swiftbox shows them.
enum TimeFormat {
    /// "4:05".
    static func minutesSeconds(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let wholeSeconds = Int(seconds.rounded(.down))
        return String(format: "%d:%02d", wholeSeconds / 60, wholeSeconds % 60)
    }

    /// "04:05.3", to the tenth of a second.
    static func precise(_ seconds: Double) -> String {
        guard seconds.isFinite else { return "00:00.0" }
        let value = max(0, seconds)
        let minutes = Int(value) / 60
        let wholeSeconds = Int(value) % 60
        let tenths = Int((value - floor(value)) * 10)
        return String(format: "%02d:%02d.%d", minutes, wholeSeconds, tenths)
    }
}
