import CoreGraphics
import Foundation

/// Draws waveforms into images once per track, so the views only move them.
enum WaveformRenderer {
    /// Columns per tile, so no single image gets too wide to draw.
    static let tileColumns = 2048
    /// The detail tiles' height, in pixels.
    static let detailHeight = 160
    /// The overview image's width, in pixels: sharp across a wide window.
    static let overviewWidth = 1600
    /// The overview image's height, in pixels.
    static let overviewHeight = 72

    // MARK: - Rendering

    /// The waveform as image tiles (2048 columns each) for the lanes and one
    /// overview image, in `style`.
    static func render(_ waveform: WaveformData, style: WaveformStyle) -> WaveformImages {
        var tiles: [CGImage] = []
        var start = 0
        while start < waveform.count {
            let end = min(waveform.count, start + tileColumns)
            if let image = makeImage(
                width: end - start,
                height: detailHeight,
                fill: { pixels, width, height in
                    for x in 0..<width {
                        paint(
                            column: start + x,
                            of: waveform,
                            style: style,
                            x: x,
                            width: width,
                            height: height,
                            pixels: pixels,
                        )
                    }
                },
            ) {
                tiles.append(image)
            }
            start = end
        }
        return WaveformImages(
            tiles: tiles,
            tileColumns: tileColumns,
            overview: overview(waveform, style: style),
            style: style,
        )
    }

    // MARK: - Painting

    /// Paints one waveform column into image column `x`, in `style`.
    private static func paint(
        column index: Int,
        of waveform: WaveformData,
        style: WaveformStyle,
        x: Int,
        width: Int,
        height: Int,
        pixels: UnsafeMutablePointer<UInt32>,
    ) {
        switch style {
        case .rgb:
            paintRGB(
                amplitude: waveform.height[index],
                red: waveform.red[index],
                green: waveform.green[index],
                blue: waveform.blue[index],
                x: x,
                width: width,
                height: height,
                pixels: pixels,
            )
        case .threeBand:
            paintBands(
                low: waveform.low[index],
                mid: waveform.mid[index],
                high: waveform.high[index],
                x: x,
                width: width,
                height: height,
                pixels: pixels,
            )
        }
    }

    /// One pixel, premultiplied BGRA in a little-endian `UInt32` (as `makeImage` lays them out).
    @inline(__always)
    private static func pixel(red: Float, green: Float, blue: Float, alpha: Float = 1) -> UInt32 {
        /// A 0…1 value as a byte.
        func byte(_ value: Float) -> UInt32 { UInt32(max(0, min(255, value * 255))) }
        return byte(alpha) << 24 | byte(red * alpha) << 16 | byte(green * alpha) << 8 | byte(blue * alpha)
    }

    /// One RGB column: `amplitude` (0…1) high, mirrored round the centre, in
    /// the waveform's colour, a little darker toward its edges.
    private static func paintRGB(
        amplitude: Float,
        red: Float,
        green: Float,
        blue: Float,
        x: Int,
        width: Int,
        height: Int,
        pixels: UnsafeMutablePointer<UInt32>,
    ) {
        let center = Float(height) / 2
        let extent = amplitude * center * 0.96
        guard extent > 0.3 else { return }  // under a third of a pixel: nothing to draw
        // Slightly lift saturation so the colours read like rekordbox on a dark background.
        let liftedRed = 0.08 + 0.92 * red
        let liftedGreen = 0.08 + 0.92 * green
        let liftedBlue = 0.08 + 0.92 * blue
        let top = max(0, Int(center - extent))
        let bottom = min(height - 1, Int(center + extent))
        for y in top...bottom {
            let distanceFromCenter = abs(Float(y) + 0.5 - center) / max(extent, 1)
            let shade = 1.0 - 0.35 * distanceFromCenter * distanceFromCenter
            pixels[y * width + x] = pixel(
                red: liftedRed * shade,
                green: liftedGreen * shade,
                blue: liftedBlue * shade,
            )
        }
    }

    /// The 3-band colours (red, green, blue), as rekordbox's 3Band waveform:
    /// blue lows, orange mids, white highs.
    private static let lowColor: (Float, Float, Float) = (0.12, 0.38, 1.00)
    private static let midColor: (Float, Float, Float) = (1.00, 0.62, 0.16)
    private static let highColor: (Float, Float, Float) = (0.96, 0.96, 1.00)

    /// One 3-band column: the lows, then the mids and highs drawn over them.
    private static func paintBands(
        low: Float,
        mid: Float,
        high: Float,
        x: Int,
        width: Int,
        height: Int,
        pixels: UnsafeMutablePointer<UInt32>,
    ) {
        let center = Float(height) / 2
        /// Draws one column's band: `amplitude` (0…1) high, in `color`, mirrored round the centre.
        func fill(_ amplitude: Float, _ color: (Float, Float, Float), alpha: Float) {
            let extent = amplitude * center * 0.96
            guard extent > 0.3 else { return }
            let top = max(0, Int(center - extent))
            let bottom = min(height - 1, Int(center + extent))
            let value = pixel(red: color.0, green: color.1, blue: color.2, alpha: alpha)
            for y in top...bottom { pixels[y * width + x] = value }
        }
        fill(low, lowColor, alpha: 1)
        fill(mid, midColor, alpha: 1)
        fill(high, highColor, alpha: 1)
    }

    // MARK: - Overview

    /// The whole track in one small image: each pixel column sums up the
    /// waveform columns under it.
    private static func overview(_ waveform: WaveformData, style: WaveformStyle) -> CGImage? {
        let width = min(overviewWidth, max(1, waveform.count))
        let height = overviewHeight
        return makeImage(width: width, height: height) { pixels, width, height in
            let columnsPerPixel = Double(waveform.count) / Double(width)
            for x in 0..<width {
                let first = Int(Double(x) * columnsPerPixel)
                let end = max(first + 1, min(waveform.count, Int(Double(x + 1) * columnsPerPixel)))
                switch style {
                case .rgb:
                    // The tallest column, in the columns' colour weighted by their height.
                    var amplitude: Float = 0
                    var red: Float = 0
                    var green: Float = 0
                    var blue: Float = 0
                    var weight: Float = 0
                    for column in first..<end {
                        let columnHeight = waveform.height[column]
                        amplitude = max(amplitude, columnHeight)
                        red += waveform.red[column] * columnHeight
                        green += waveform.green[column] * columnHeight
                        blue += waveform.blue[column] * columnHeight
                        weight += columnHeight
                    }
                    if weight > 0 {
                        red /= weight
                        green /= weight
                        blue /= weight
                    }
                    let brightest = max(red, green, blue, 0.001)
                    paintRGB(
                        amplitude: amplitude,
                        red: red / brightest,
                        green: green / brightest,
                        blue: blue / brightest,
                        x: x,
                        width: width,
                        height: height,
                        pixels: pixels,
                    )
                case .threeBand:
                    var low: Float = 0
                    var mid: Float = 0
                    var high: Float = 0
                    for column in first..<end {
                        low = max(low, waveform.low[column])
                        mid = max(mid, waveform.mid[column])
                        high = max(high, waveform.high[column])
                    }
                    paintBands(
                        low: low,
                        mid: mid,
                        high: high,
                        x: x,
                        width: width,
                        height: height,
                        pixels: pixels,
                    )
                }
            }
        }
    }

    // MARK: - Images

    /// A `width` × `height` image whose pixels `fill` sets (premultiplied
    /// BGRA, rows top to bottom), in sRGB.
    private static func makeImage(
        width: Int,
        height: Int,
        fill: (UnsafeMutablePointer<UInt32>, Int, Int) -> Void,
    ) -> CGImage? {
        guard width > 0, height > 0 else { return nil }
        var pixels = [UInt32](repeating: 0, count: width * height)
        pixels.withUnsafeMutableBufferPointer { fill($0.baseAddress!, width, height) }
        let data = pixels.withUnsafeBufferPointer { Data(buffer: $0) }
        guard let provider = CGDataProvider(data: data as CFData) else { return nil }
        let info = CGBitmapInfo(
            rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        )
        return CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: info,
            provider: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent,
        )
    }
}
