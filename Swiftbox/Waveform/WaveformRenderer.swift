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
                fill: { canvas in
                    for x in 0..<canvas.width {
                        paint(column: start + x, of: waveform, style: style, x: x, on: canvas)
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
        on canvas: PixelCanvas,
    ) {
        switch style {
        case .rgb:
            paintRGB(
                amplitude: waveform.height[index],
                red: waveform.red[index],
                green: waveform.green[index],
                blue: waveform.blue[index],
                x: x,
                on: canvas,
            )
        case .threeBand:
            paintBands(
                low: waveform.low[index],
                mid: waveform.mid[index],
                high: waveform.high[index],
                x: x,
                on: canvas,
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
        on canvas: PixelCanvas,
    ) {
        let height = canvas.height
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
            canvas[x, y] = pixel(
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
        on canvas: PixelCanvas,
    ) {
        let height = canvas.height
        let center = Float(height) / 2
        /// Draws one column's band: `amplitude` (0…1) high, in `color`, mirrored round the centre.
        func fill(_ amplitude: Float, _ color: (Float, Float, Float), alpha: Float) {
            let extent = amplitude * center * 0.96
            guard extent > 0.3 else { return }
            let top = max(0, Int(center - extent))
            let bottom = min(height - 1, Int(center + extent))
            let value = pixel(red: color.0, green: color.1, blue: color.2, alpha: alpha)
            for y in top...bottom { canvas[x, y] = value }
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
        return makeImage(width: width, height: overviewHeight) { canvas in
            let columnsPerPixel = Double(waveform.count) / Double(width)
            for x in 0..<width {
                let first = Int(Double(x) * columnsPerPixel)
                let end = max(first + 1, min(waveform.count, Int(Double(x + 1) * columnsPerPixel)))
                switch style {
                case .rgb: paintRGBOverview(of: waveform, columns: first..<end, x: x, on: canvas)
                case .threeBand: paintBandsOverview(of: waveform, columns: first..<end, x: x, on: canvas)
                }
            }
        }
    }

    /// One RGB overview column: the tallest of `columns`, in their colour
    /// weighted by their height, at full brightness.
    private static func paintRGBOverview(
        of waveform: WaveformData,
        columns: Range<Int>,
        x: Int,
        on canvas: PixelCanvas,
    ) {
        var amplitude: Float = 0
        var red: Float = 0
        var green: Float = 0
        var blue: Float = 0
        var weight: Float = 0
        for column in columns {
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
            on: canvas,
        )
    }

    /// One 3-band overview column: each band's highest value in `columns`.
    private static func paintBandsOverview(
        of waveform: WaveformData,
        columns: Range<Int>,
        x: Int,
        on canvas: PixelCanvas,
    ) {
        var low: Float = 0
        var mid: Float = 0
        var high: Float = 0
        for column in columns {
            low = max(low, waveform.low[column])
            mid = max(mid, waveform.mid[column])
            high = max(high, waveform.high[column])
        }
        paintBands(low: low, mid: mid, high: high, x: x, on: canvas)
    }

    // MARK: - Images

    /// A `width` × `height` image whose pixels `fill` paints, in sRGB.
    private static func makeImage(
        width: Int,
        height: Int,
        fill: (PixelCanvas) -> Void,
    ) -> CGImage? {
        guard width > 0, height > 0,
            let sRGB = CGColorSpace(name: CGColorSpace.sRGB)
        else { return nil }
        var pixels = [UInt32](repeating: 0, count: width * height)
        pixels.withUnsafeMutableBufferPointer { fill(PixelCanvas(pixels: $0, width: width, height: height)) }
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
            space: sRGB,
            bitmapInfo: info,
            provider: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent,
        )
    }
}

/// An image's pixels while they are painted: premultiplied BGRA in
/// little-endian `UInt32`s, rows top to bottom.
private struct PixelCanvas {
    /// The pixels, `width` × `height` of them.
    let pixels: UnsafeMutableBufferPointer<UInt32>
    /// Pixels per row.
    let width: Int
    /// Rows.
    let height: Int

    /// The pixel at column `x` of row `y` (0 at the top).
    subscript(x: Int, y: Int) -> UInt32 {
        get { pixels[y * width + x] }
        nonmutating set { pixels[y * width + x] = newValue }
    }
}
