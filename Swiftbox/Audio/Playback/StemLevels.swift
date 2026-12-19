import Foundation

/// One value for each of a track's four parts (drums, bass, other, vocals):
/// their gains, or how much of each goes through the effects.
///
/// A plain struct, so the audio thread can copy and change it without allocating.
struct StemLevels: Equatable, Sendable {
    var drums: Float
    var bass: Float
    var other: Float
    var vocals: Float

    /// All four parts at `value`.
    init(all value: Float) {
        drums = value
        bass = value
        other = value
        vocals = value
    }

    /// The value for one part.
    subscript(kind: StemKind) -> Float {
        get {
            switch kind {
            case .drums: return drums
            case .bass: return bass
            case .other: return other
            case .vocals: return vocals
            }
        }
        set {
            switch kind {
            case .drums: drums = newValue
            case .bass: bass = newValue
            case .other: other = newValue
            case .vocals: vocals = newValue
            }
        }
    }

    /// Every part is at 1 (to within 0.0001, below anything audible).
    var isAllOne: Bool {
        abs(drums - 1) <= 0.0001 && abs(bass - 1) <= 0.0001
            && abs(other - 1) <= 0.0001 && abs(vocals - 1) <= 0.0001
    }

    /// Moves each value `amount` (0…1) of the way toward `target`.
    @inline(__always)
    mutating func glide(toward target: StemLevels, by amount: Float) {
        drums += (target.drums - drums) * amount
        bass += (target.bass - bass) * amount
        other += (target.other - other) * amount
        vocals += (target.vocals - vocals) * amount
    }

    /// The four parts' samples, each scaled by its value, added together.
    @inline(__always)
    func mix(
        drums drumsSample: Float,
        bass bassSample: Float,
        other otherSample: Float,
        vocals vocalsSample: Float,
    ) -> Float {
        drums * drumsSample + bass * bassSample + other * otherSample + vocals * vocalsSample
    }

    /// Each part's value times the same part's value in `rhs`.
    static func * (lhs: StemLevels, rhs: StemLevels) -> StemLevels {
        var result = lhs
        result.drums *= rhs.drums
        result.bass *= rhs.bass
        result.other *= rhs.other
        result.vocals *= rhs.vocals
        return result
    }

    /// Each part's value minus the same part's value in `rhs`.
    static func - (lhs: StemLevels, rhs: StemLevels) -> StemLevels {
        var result = lhs
        result.drums -= rhs.drums
        result.bass -= rhs.bass
        result.other -= rhs.other
        result.vocals -= rhs.vocals
        return result
    }
}
