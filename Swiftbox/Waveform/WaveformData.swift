import Foundation

/// Waveform detail at 150 columns per second, the same resolution rekordbox uses.
/// Holds both representations so the RGB / 3-Band setting can be switched instantly.
struct WaveformData: Sendable {
    static let columnsPerSecond: Double = 150

    var count: Int
    // 3-band amplitudes, 0…1
    var low: [Float]
    var mid: [Float]
    var high: [Float]
    // RGB: amplitude 0…1 and colour (brightest channel normalised to 1)
    var height: [Float]
    var red: [Float]
    var green: [Float]
    var blue: [Float]

    static func fromRekordbox(rgb: [UInt16]?, bands: [UInt8]?) -> WaveformData? {
        let rgbCount = rgb?.count ?? 0
        let bandCount = (bands?.count ?? 0) / 3
        let count = max(rgbCount, bandCount)
        guard count > 0 else { return nil }

        var w = WaveformData(count: count,
                             low: .init(repeating: 0, count: count), mid: .init(repeating: 0, count: count),
                             high: .init(repeating: 0, count: count), height: .init(repeating: 0, count: count),
                             red: .init(repeating: 0, count: count), green: .init(repeating: 0, count: count),
                             blue: .init(repeating: 0, count: count))

        if let bands, bandCount > 0 {
            let peak = Float(max(bands.max() ?? 1, 1))
            for i in 0..<bandCount {
                w.low[i] = Float(bands[i * 3]) / peak
                w.mid[i] = Float(bands[i * 3 + 1]) / peak
                w.high[i] = Float(bands[i * 3 + 2]) / peak
            }
        }

        if let rgb, rgbCount > 0 {
            for i in 0..<rgbCount {
                let v = rgb[i]
                // Use rekordbox's own colour values (3 bits each) without re-normalising,
                // so pale mixes stay pale and only strong band content becomes saturated.
                let r = Float((v >> 13) & 7) / 7, g = Float((v >> 10) & 7) / 7, b = Float((v >> 7) & 7) / 7
                let brightest = max(r, g, b, 0.001)
                let lift = min(1.4, 0.85 / brightest)   // gentle brightening of dark columns
                w.height[i] = Float((v >> 2) & 31) / 31
                w.red[i] = min(1, r * lift); w.green[i] = min(1, g * lift); w.blue[i] = min(1, b * lift)
            }
        }

        if rgbCount == 0 { w.deriveRGBFromBands() }
        if bandCount == 0 { w.deriveBandsFromRGB() }
        return w
    }

    /// Fallback for tracks rekordbox hasn't analysed: compute bands from the audio.
    static func analyze(left: UnsafePointer<Float>, right: UnsafePointer<Float>, frames: Int, sampleRate: Double) -> WaveformData {
        let samplesPerColumn = max(1, Int(sampleRate / columnsPerSecond))
        let count = max(1, frames / samplesPerColumn)
        var low = [Float](repeating: 0, count: count)
        var mid = [Float](repeating: 0, count: count)
        var high = [Float](repeating: 0, count: count)
        var full = [Float](repeating: 0, count: count)

        let aLow = Float(1 - exp(-2 * Double.pi * 200 / sampleRate))
        let aHigh = Float(1 - exp(-2 * Double.pi * 2500 / sampleRate))
        var lp: Float = 0, lpHigh: Float = 0

        for c in 0..<count {
            var pl: Float = 0, pm: Float = 0, ph: Float = 0, pf: Float = 0
            let start = c * samplesPerColumn
            for i in start..<min(frames, start + samplesPerColumn) {
                let x = (left[i] + right[i]) * 0.5
                lp += aLow * (x - lp)
                lpHigh += aHigh * (x - lpHigh)
                let h = x - lpHigh
                let m = lpHigh - lp
                pl = max(pl, abs(lp)); pm = max(pm, abs(m)); ph = max(ph, abs(h)); pf = max(pf, abs(x))
            }
            low[c] = pl; mid[c] = pm; high[c] = ph; full[c] = pf
        }

        let bandPeak = max(low.max() ?? 1, mid.max() ?? 1, high.max() ?? 1, 0.0001)
        let fullPeak = max(full.max() ?? 1, 0.0001)
        var w = WaveformData(count: count,
                             low: low.map { $0 / bandPeak }, mid: mid.map { $0 / bandPeak }, high: high.map { $0 / bandPeak },
                             height: full.map { $0 / fullPeak },
                             red: .init(repeating: 0, count: count), green: .init(repeating: 0, count: count),
                             blue: .init(repeating: 0, count: count))
        for i in 0..<count {
            let brightest = max(w.low[i], w.mid[i], w.high[i], 0.0001)
            w.red[i] = w.low[i] / brightest
            w.green[i] = w.mid[i] / brightest
            w.blue[i] = w.high[i] / brightest
        }
        return w
    }

    private mutating func deriveRGBFromBands() {
        for i in 0..<count {
            let brightest = max(low[i], mid[i], high[i])
            height[i] = min(1, brightest * 1.1)
            if brightest > 0 {
                red[i] = low[i] / brightest; green[i] = mid[i] / brightest; blue[i] = high[i] / brightest
            }
        }
    }

    private mutating func deriveBandsFromRGB() {
        for i in 0..<count {
            // rekordbox RGB: red = low, green = mid, blue = high.
            low[i] = height[i] * red[i]
            mid[i] = height[i] * green[i] * 0.8
            high[i] = height[i] * blue[i] * 0.6
        }
    }
}
