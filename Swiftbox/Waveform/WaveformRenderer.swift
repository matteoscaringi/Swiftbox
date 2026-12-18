import CoreGraphics
import Foundation

enum WaveformStyle: String, CaseIterable, Identifiable, Codable, Sendable {
    case rgb = "RGB"
    case threeBand = "3-Band"
    var id: String { rawValue }
}

/// Pre-rendered waveform bitmaps. The zoomed view draws these tiles with an offset each
/// frame, which keeps scrolling smooth at 120 Hz without re-drawing thousands of bars.
struct WaveformImages: @unchecked Sendable {
    var tiles: [CGImage]
    var tileColumns: Int
    var overview: CGImage?
    var style: WaveformStyle
}

enum WaveformRenderer {
    static let tileColumns = 2048
    static let detailHeight = 160
    static let overviewWidth = 1600
    static let overviewHeight = 72

    static func render(_ w: WaveformData, style: WaveformStyle) -> WaveformImages {
        var tiles: [CGImage] = []
        var start = 0
        while start < w.count {
            let end = min(w.count, start + tileColumns)
            if let image = makeImage(width: end - start, height: detailHeight, fill: { pixels, width, height in
                for x in 0..<width {
                    paint(column: start + x, of: w, style: style, x: x, width: width, height: height, pixels: pixels)
                }
            }) {
                tiles.append(image)
            }
            start = end
        }
        return WaveformImages(tiles: tiles, tileColumns: tileColumns, overview: overview(w, style: style), style: style)
    }

    // MARK: - Painting

    private static func paint(column i: Int, of w: WaveformData, style: WaveformStyle,
                              x: Int, width: Int, height: Int, pixels: UnsafeMutablePointer<UInt32>) {
        switch style {
        case .rgb:
            paintRGB(amp: w.height[i], r: w.red[i], g: w.green[i], b: w.blue[i],
                     x: x, width: width, height: height, pixels: pixels)
        case .threeBand:
            paintBands(low: w.low[i], mid: w.mid[i], high: w.high[i],
                       x: x, width: width, height: height, pixels: pixels)
        }
    }

    @inline(__always)
    private static func pixel(_ r: Float, _ g: Float, _ b: Float, _ a: Float = 1) -> UInt32 {
        let ai = UInt32(max(0, min(255, a * 255)))
        let ri = UInt32(max(0, min(255, r * a * 255)))
        let gi = UInt32(max(0, min(255, g * a * 255)))
        let bi = UInt32(max(0, min(255, b * a * 255)))
        return ai << 24 | ri << 16 | gi << 8 | bi
    }

    private static func paintRGB(amp: Float, r: Float, g: Float, b: Float,
                                 x: Int, width: Int, height: Int, pixels: UnsafeMutablePointer<UInt32>) {
        let center = Float(height) / 2
        let extent = amp * center * 0.96
        guard extent > 0.3 else { return }
        // Slightly lift saturation so the colours read like rekordbox on a dark background.
        let lr = 0.08 + 0.92 * r, lg = 0.08 + 0.92 * g, lb = 0.08 + 0.92 * b
        let top = max(0, Int(center - extent)), bottom = min(height - 1, Int(center + extent))
        for y in top...bottom {
            let d = abs(Float(y) + 0.5 - center) / max(extent, 1)
            let shade = 1.0 - 0.35 * d * d
            pixels[y * width + x] = pixel(lr * shade, lg * shade, lb * shade)
        }
    }

    private static let lowColor: (Float, Float, Float) = (0.12, 0.38, 1.00)
    private static let midColor: (Float, Float, Float) = (1.00, 0.62, 0.16)
    private static let highColor: (Float, Float, Float) = (0.96, 0.96, 1.00)

    private static func paintBands(low: Float, mid: Float, high: Float,
                                   x: Int, width: Int, height: Int, pixels: UnsafeMutablePointer<UInt32>) {
        let center = Float(height) / 2
        func fill(_ amp: Float, _ color: (Float, Float, Float), alpha: Float) {
            let extent = amp * center * 0.96
            guard extent > 0.3 else { return }
            let top = max(0, Int(center - extent)), bottom = min(height - 1, Int(center + extent))
            let p = pixel(color.0, color.1, color.2, alpha)
            for y in top...bottom { pixels[y * width + x] = p }
        }
        fill(low, lowColor, alpha: 1)
        fill(mid, midColor, alpha: 1)
        fill(high, highColor, alpha: 1)
    }

    private static func overview(_ w: WaveformData, style: WaveformStyle) -> CGImage? {
        let width = min(overviewWidth, max(1, w.count))
        let height = overviewHeight
        return makeImage(width: width, height: height) { pixels, width, height in
            let perPixel = Double(w.count) / Double(width)
            for x in 0..<width {
                let a = Int(Double(x) * perPixel)
                let b = max(a + 1, min(w.count, Int(Double(x + 1) * perPixel)))
                switch style {
                case .rgb:
                    var amp: Float = 0, r: Float = 0, g: Float = 0, bl: Float = 0, weight: Float = 0
                    for i in a..<b {
                        amp = max(amp, w.height[i])
                        r += w.red[i] * w.height[i]; g += w.green[i] * w.height[i]; bl += w.blue[i] * w.height[i]
                        weight += w.height[i]
                    }
                    if weight > 0 { r /= weight; g /= weight; bl /= weight }
                    let brightest = max(r, g, bl, 0.001)
                    paintRGB(amp: amp, r: r / brightest, g: g / brightest, b: bl / brightest,
                             x: x, width: width, height: height, pixels: pixels)
                case .threeBand:
                    var lo: Float = 0, mi: Float = 0, hi: Float = 0
                    for i in a..<b { lo = max(lo, w.low[i]); mi = max(mi, w.mid[i]); hi = max(hi, w.high[i]) }
                    paintBands(low: lo, mid: mi, high: hi, x: x, width: width, height: height, pixels: pixels)
                }
            }
        }
    }

    private static func makeImage(width: Int, height: Int,
                                  fill: (UnsafeMutablePointer<UInt32>, Int, Int) -> Void) -> CGImage? {
        guard width > 0, height > 0 else { return nil }
        var pixels = [UInt32](repeating: 0, count: width * height)
        pixels.withUnsafeMutableBufferPointer { fill($0.baseAddress!, width, height) }
        let data = pixels.withUnsafeBufferPointer { Data(buffer: $0) }
        guard let provider = CGDataProvider(data: data as CFData) else { return nil }
        let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                       bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: info, provider: provider, decode: nil,
                       shouldInterpolate: true, intent: .defaultIntent)
    }
}
