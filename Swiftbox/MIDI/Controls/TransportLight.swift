import Foundation

/// The PLAY/PAUSE and CUE lights as on Pioneer's CDJs (and rekordbox): PLAY on
/// while playing and blinking (½ s) while paused; CUE on at the cue point and
/// blinking fast (¼ s) where pressing it would set a new cue point, and on
/// while the track plays. Both off with no track and at the end of the track,
/// where play isn't possible.
enum TransportLight: Equatable {
    case off, on, slowBlink, fastBlink

    /// The PLAY/PAUSE light for a deck in this state.
    static func play(loaded: Bool, playing: Bool, previewing: Bool, atEnd: Bool) -> TransportLight {
        guard loaded else { return .off }
        if playing && !previewing { return .on }
        return atEnd ? .off : .slowBlink
    }

    /// The CUE light for a deck in this state.
    static func cue(
        loaded: Bool,
        playing: Bool,
        previewing: Bool,
        scratching: Bool,
        atCue: Bool,
        atEnd: Bool,
    ) -> TransportLight {
        guard loaded else { return .off }
        if previewing { return .on }  // holding CUE on the cue point
        if playing && !scratching { return .on }  // playing freely
        if atEnd { return .off }
        return atCue ? .on : .fastBlink
    }

    /// The light's MIDI value at `time` (seconds, one clock for all lights).
    func value(at time: Double) -> UInt8 {
        switch self {
        case .off: return 0x00
        case .on: return 0x7F
        case .slowBlink: return time.truncatingRemainder(dividingBy: 1.0) < 0.5 ? 0x7F : 0x00
        case .fastBlink: return time.truncatingRemainder(dividingBy: 0.5) < 0.25 ? 0x7F : 0x00
        }
    }
}
