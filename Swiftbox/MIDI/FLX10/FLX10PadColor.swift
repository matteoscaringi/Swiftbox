import AppKit
import SwiftUI

/// The FLX10's RGB pads take a colour number, not RGB. The numbers run round
/// a hue wheel (as measured on the hardware): 1 blue, 17 cyan, 21 green,
/// 29 yellow, 37 orange, 41 red, 53 pink, 61 purple; 127 is the nearest to
/// white and 0 dims the pad.
enum FLX10PadColor {
    // The colour numbers, measured on the hardware (see above).
    static let off: UInt8 = 0
    static let white: UInt8 = 127
    static let blue: UInt8 = 1
    static let azure: UInt8 = 9
    static let cyan: UInt8 = 17
    static let green: UInt8 = 21
    static let yellow: UInt8 = 29
    static let orange: UInt8 = 37
    static let red: UInt8 = 41
    static let pink: UInt8 = 53
    static let purple: UInt8 = 61

    /// (colour number, hue in degrees) points on the pads' wheel.
    private static let wheel: [(UInt8, Double)] = [
        (1, 240), (5, 228), (9, 216), (13, 200), (17, 180), (21, 120), (25, 85), (29, 60),
        (33, 45), (37, 30), (41, 0), (45, 350), (49, 340), (53, 330), (57, 300), (61, 275),
    ]

    /// The pad colour number closest to a colour (by hue; greys → white).
    static func number(for color: Color) -> UInt8 {
        guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return white }
        if rgb.saturationComponent < 0.18 || rgb.brightnessComponent < 0.08 { return white }
        return number(hue: Double(rgb.hueComponent) * 360)
    }

    /// The pad colour number with the hue (degrees) closest to `hue`.
    static func number(hue: Double) -> UInt8 {
        var best = wheel[0]
        var bestDistance = Double.infinity
        for point in wheel {
            let difference = abs(point.1 - hue).truncatingRemainder(dividingBy: 360)
            let distance = min(difference, 360 - difference)  // the short way round the wheel
            if distance < bestDistance {
                bestDistance = distance
                best = point
            }
        }
        return best.0
    }
}
