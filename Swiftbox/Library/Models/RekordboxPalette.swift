import SwiftUI

/// rekordbox's colours: track colours, hot cue colours and the deck accents.
enum RekordboxPalette {
    /// rekordbox track colours (djmdColor IDs 1…8).
    static func trackColor(_ id: Int) -> Color? {
        switch id {
        case 1: return Color(red: 0.97, green: 0.45, blue: 0.80)  // Pink
        case 2: return Color(red: 0.95, green: 0.20, blue: 0.24)  // Red
        case 3: return Color(red: 1.00, green: 0.55, blue: 0.10)  // Orange
        case 4: return Color(red: 0.98, green: 0.86, blue: 0.15)  // Yellow
        case 5: return Color(red: 0.25, green: 0.85, blue: 0.35)  // Green
        case 6: return Color(red: 0.20, green: 0.85, blue: 0.90)  // Aqua
        case 7: return Color(red: 0.20, green: 0.45, blue: 1.00)  // Blue
        case 8: return Color(red: 0.62, green: 0.35, blue: 0.95)  // Purple
        default: return nil
        }
    }

    /// rekordbox's hot cue colour palette, indexed by djmdCue.ColorTableIndex
    /// (1…62, the codes of the 4×4 palette grids in rekordbox's hot cue colour
    /// picker). Values from Deep Symmetry's Beat Link (CueList.findRekordboxColor).
    static let hotCuePalette: [UInt32] = [
        0x305AFF, 0x5073FF, 0x508CFF, 0x50A0FF, 0x50B4FF, 0x50B0F2, 0x50AEE8, 0x45ACDB,
        0x00E0FF, 0x19DAF0, 0x32D2E6, 0x21B4B9, 0x20AAA0, 0x1FA392, 0x19A08C, 0x14A584,
        0x14AA7D, 0x10B176, 0x30D26E, 0x37DE5A, 0x3CEB50, 0x28E214, 0x7DC13D, 0x8CC832,
        0x9BD723, 0xA5E116, 0xA5DC0A, 0xAAD208, 0xB4C805, 0xB4BE04, 0xBAB404, 0xC3AF04,
        0xE1AA00, 0xFFA000, 0xFF9600, 0xFF8C00, 0xFF7500, 0xE0641B, 0xE0461E, 0xE0301E,
        0xE02823, 0xE62828, 0xFF376F, 0xFF2D6F, 0xFF127B, 0xF51E8C, 0xEB2DA0, 0xE637B4,
        0xDE44CF, 0xDE448D, 0xE630B4, 0xE619DC, 0xE600FF, 0xDC00FF, 0xCC00FF, 0xB432FF,
        0xB93CFF, 0xC542FF, 0xAA5AFF, 0xAA72FF, 0x8272FF, 0x6473FF,
    ]

    /// rekordbox's default hot cue green (code 0 / no colour set).
    static let defaultHotCue: UInt32 = 0x28E214

    /// A colour from 0xRRGGBB.
    static func color(hex: UInt32) -> Color {
        Color(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
        )
    }

    /// A hot cue's colour (0xRRGGBB) from rekordbox's colour index (1…), or the
    /// default green when it has none.
    static func hotCueHex(colorIndex: Int?) -> UInt32 {
        guard let index = colorIndex, (1...hotCuePalette.count).contains(index) else { return defaultHotCue }
        return hotCuePalette[index - 1]
    }

    /// A hot cue's colour from rekordbox's colour index.
    static func hotCueColor(slot: Int, colorIndex: Int?) -> Color {
        color(hex: hotCueHex(colorIndex: colorIndex))
    }

    /// Whether dark text reads better than white on this hot cue colour.
    static func prefersDarkText(colorIndex: Int?) -> Bool {
        let hex = hotCueHex(colorIndex: colorIndex)
        let red = Double((hex >> 16) & 0xFF)
        let green = Double((hex >> 8) & 0xFF)
        let blue = Double(hex & 0xFF)
        // Perceived brightness (ITU-R BT.601 weights), 0–255.
        return 0.299 * red + 0.587 * green + 0.114 * blue > 150
    }

    /// Deck `deck`'s (0…3) accent colour.
    static func deckAccent(_ deck: Int) -> Color {
        switch deck {
        case 0: return Color(red: 0.25, green: 0.62, blue: 1.00)
        case 1: return Color(red: 1.00, green: 0.55, blue: 0.20)
        case 2: return Color(red: 0.30, green: 0.88, blue: 0.55)
        default: return Color(red: 0.93, green: 0.40, blue: 0.85)
        }
    }
}
