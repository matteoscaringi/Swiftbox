import SwiftUI

/// Colours keys like the Camelot wheel: one hue per wheel position (1–12),
/// with minor keys (A, the inner ring) a lighter tint of their major (B).
enum CamelotKey {
    /// Outer-ring (B) colours, 1…12, sampled from the Camelot wheel.
    private static let wheel: [UInt32] = [
        0x6FF2C8, // 1  B major / A♭ minor
        0x8EEC8E, // 2  F♯ major / E♭ minor
        0xB5E87A, // 3  D♭ major / B♭ minor
        0xDCD06C, // 4  A♭ major / F minor
        0xF2A57A, // 5  E♭ major / C minor
        0xFB8B97, // 6  B♭ major / G minor
        0xF07EBE, // 7  F major / D minor
        0xD884D8, // 8  C major / A minor
        0xB485EE, // 9  G major / E minor
        0x9B8EF6, // 10 D major / B minor
        0x84B4F8, // 11 A major / F♯ minor
        0x62E4F0, // 12 E major / D♭ minor
    ]

    private static let majors: [String: Int] = [
        "B": 1, "CB": 1, "F#": 2, "GB": 2, "DB": 3, "C#": 3, "AB": 4, "G#": 4,
        "EB": 5, "D#": 5, "BB": 6, "A#": 6, "F": 7, "E#": 7, "C": 8, "B#": 8,
        "G": 9, "D": 10, "A": 11, "E": 12, "FB": 12,
    ]
    private static let minors: [String: Int] = [
        "AB": 1, "G#": 1, "EB": 2, "D#": 2, "BB": 3, "A#": 3, "F": 4, "E#": 4,
        "C": 5, "B#": 5, "G": 6, "D": 7, "A": 8, "E": 9, "FB": 9, "B": 10, "CB": 10,
        "F#": 11, "GB": 11, "DB": 12, "C#": 12,
    ]

    /// Camelot position for a key in Camelot ("8A"), Open Key ("1m") or
    /// musical ("Am", "F#m", "D♭", "Bb minor") notation.
    static func position(_ key: String) -> (number: Int, minor: Bool)? {
        var k = key.trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: "♯", with: "#")
            .replacingOccurrences(of: "♭", with: "b")
        guard !k.isEmpty else { return nil }

        // Camelot / Open Key: digits then a letter.
        let digits = k.prefix { $0.isNumber }
        if let n = Int(digits), (1...12).contains(n), let letter = k.dropFirst(digits.count).first {
            switch letter.uppercased() {
            case "A": return (n, true)
            case "B": return (n, false)
            case "M": return ((n + 6) % 12 + 1, true)     // Open Key 1m = 8A
            case "D": return ((n + 6) % 12 + 1, false)    // Open Key 1d = 8B
            default: return nil
            }
        }

        // Musical notation.
        var minor = false
        for suffix in [" minor", "minor", " min", "min", "m"] where k.lowercased().hasSuffix(suffix) {
            minor = true
            k = String(k.dropLast(suffix.count))
            break
        }
        if !minor {
            for suffix in [" major", "major", " maj", "maj"] where k.lowercased().hasSuffix(suffix) {
                k = String(k.dropLast(suffix.count))
                break
            }
        }
        let root = k.trimmingCharacters(in: .whitespaces).uppercased()
        guard let n = (minor ? minors : majors)[root] else { return nil }
        return (n, minor)
    }

    /// Text colour for a key; secondary if it isn't recognised.
    static func color(_ key: String) -> Color {
        guard let position = position(key) else { return .secondary }
        let hex = wheel[position.number - 1]
        var r = Double((hex >> 16) & 0xFF) / 255
        var g = Double((hex >> 8) & 0xFF) / 255
        var b = Double(hex & 0xFF) / 255
        if position.minor {
            // Inner ring: a lighter tint of the same hue.
            r += (1 - r) * 0.35; g += (1 - g) * 0.35; b += (1 - b) * 0.35
        }
        return Color(red: r, green: g, blue: b)
    }
}
