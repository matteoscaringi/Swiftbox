import Foundation

/// Waveform detail at 150 columns per second, the same resolution rekordbox uses.
/// Holds both representations so the RGB / 3-Band setting can be switched instantly.
struct WaveformData: Sendable {
    /// rekordbox's waveform resolution.
    static let columnsPerSecond: Double = 150

    /// How many columns there are.
    var count: Int
    /// The 3-band amplitudes (0…1) of each column.
    var low: [Float]
    var mid: [Float]
    var high: [Float]
    /// The RGB waveform: each column's height (0…1) and colour (brightest
    /// channel normalised to 1).
    var height: [Float]
    var red: [Float]
    var green: [Float]
    var blue: [Float]
    /// rekordbox's own colour waveform entries (PWV5: red, green and blue in 3 bits
    /// each, then height in 5), kept as they are for the FLX10's jog screens.
    var rekordboxEntries: [UInt16]? = nil

    // MARK: - Making a waveform

    /// The waveform from rekordbox's analysis: `rgb` from PWV5, `bands` from PWV7
    /// (three bytes a column). Either can be missing; the other is derived from it.
    static func fromRekordbox(rgb: [UInt16]?, bands: [UInt8]?) -> WaveformData? {
        let rgbCount = rgb?.count ?? 0
        let bandCount = (bands?.count ?? 0) / 3
        let count = max(rgbCount, bandCount)
        guard count > 0 else { return nil }

        var waveform = WaveformData(
            count: count,
            low: .init(repeating: 0, count: count),
            mid: .init(repeating: 0, count: count),
            high: .init(repeating: 0, count: count),
            height: .init(repeating: 0, count: count),
            red: .init(repeating: 0, count: count),
            green: .init(repeating: 0, count: count),
            blue: .init(repeating: 0, count: count),
        )

        if let bands, bandCount > 0 {
            let peak = Float(max(bands.max() ?? 1, 1))
            for column in 0..<bandCount {
                waveform.low[column] = Float(bands[column * 3]) / peak
                waveform.mid[column] = Float(bands[column * 3 + 1]) / peak
                waveform.high[column] = Float(bands[column * 3 + 2]) / peak
            }
        }

        if let rgb, rgbCount > 0 {
            for column in 0..<rgbCount {
                let entry = rgb[column]
                // Use rekordbox's own colour values (3 bits each) without re-normalising,
                // so pale mixes stay pale and only strong band content becomes saturated.
                let red = Float((entry >> 13) & 7) / 7
                let green = Float((entry >> 10) & 7) / 7
                let blue = Float((entry >> 7) & 7) / 7
                let brightest = max(red, green, blue, 0.001)
                let lift = min(1.4, 0.85 / brightest)  // gentle brightening of dark columns
                waveform.height[column] = Float((entry >> 2) & 31) / 31
                waveform.red[column] = min(1, red * lift)
                waveform.green[column] = min(1, green * lift)
                waveform.blue[column] = min(1, blue * lift)
            }
        }

        if let rgb, rgbCount > 0 { waveform.rekordboxEntries = rgb }
        if rgbCount == 0 { waveform.deriveRGBFromBands() }
        if bandCount == 0 { waveform.deriveBandsFromRGB() }
        return waveform
    }

    /// Fallback for tracks rekordbox hasn't analysed: compute bands from the audio.
    static func analyze(
        left: UnsafePointer<Float>,
        right: UnsafePointer<Float>,
        frames: Int,
        sampleRate: Double,
    ) -> WaveformData {
        let (low, mid, high, full) = measureBands(
            left: left,
            right: right,
            frames: frames,
            sampleRate: sampleRate,
        )
        let count = low.count
        let bandPeak = max(low.max() ?? 1, mid.max() ?? 1, high.max() ?? 1, 0.0001)
        let fullPeak = max(full.max() ?? 1, 0.0001)
        var waveform = WaveformData(
            count: count,
            low: low.map { $0 / bandPeak },
            mid: mid.map { $0 / bandPeak },
            high: high.map { $0 / bandPeak },
            height: full.map { $0 / fullPeak },
            red: .init(repeating: 0, count: count),
            green: .init(repeating: 0, count: count),
            blue: .init(repeating: 0, count: count),
        )
        for column in 0..<count {
            let brightest = max(waveform.low[column], waveform.mid[column], waveform.high[column], 0.0001)
            waveform.red[column] = waveform.low[column] / brightest
            waveform.green[column] = waveform.mid[column] / brightest
            waveform.blue[column] = waveform.high[column] / brightest
        }
        return waveform
    }

    /// Each column's peak in three bands and in the full signal, not yet
    /// scaled. Two one-pole low-passes split the mono signal into bands: under
    /// 200 Hz is "low", 200 Hz–2.5 kHz "mid", the rest "high".
    private static func measureBands(
        left: UnsafePointer<Float>,
        right: UnsafePointer<Float>,
        frames: Int,
        sampleRate: Double,
    ) -> (low: [Float], mid: [Float], high: [Float], full: [Float]) {
        let samplesPerColumn = max(1, Int(sampleRate / columnsPerSecond))
        let count = max(1, frames / samplesPerColumn)
        var low = [Float](repeating: 0, count: count)
        var mid = [Float](repeating: 0, count: count)
        var high = [Float](repeating: 0, count: count)
        var full = [Float](repeating: 0, count: count)
        let lowCoefficient = Float(1 - exp(-2 * Double.pi * 200 / sampleRate))
        let midCoefficient = Float(1 - exp(-2 * Double.pi * 2500 / sampleRate))
        var belowLow: Float = 0
        var belowHigh: Float = 0

        for column in 0..<count {
            let start = column * samplesPerColumn
            for frame in start..<min(frames, start + samplesPerColumn) {
                let mono = (left[frame] + right[frame]) * 0.5
                belowLow += lowCoefficient * (mono - belowLow)
                belowHigh += midCoefficient * (mono - belowHigh)
                low[column] = max(low[column], abs(belowLow))
                mid[column] = max(mid[column], abs(belowHigh - belowLow))
                high[column] = max(high[column], abs(mono - belowHigh))
                full[column] = max(full[column], abs(mono))
            }
        }
        return (low, mid, high, full)
    }

    // MARK: - Filling in what rekordbox didn't store

    /// Fills the RGB waveform from the 3 bands (red = low, green = mid, blue = high).
    private mutating func deriveRGBFromBands() {
        for column in 0..<count {
            let brightest = max(low[column], mid[column], high[column])
            height[column] = min(1, brightest * 1.1)
            if brightest > 0 {
                red[column] = low[column] / brightest
                green[column] = mid[column] / brightest
                blue[column] = high[column] / brightest
            }
        }
    }

    /// Fills the 3 bands from the RGB waveform. The mids and highs are scaled
    /// down (by eye) so the 3-band view isn't mostly white.
    private mutating func deriveBandsFromRGB() {
        for column in 0..<count {
            // rekordbox RGB: red = low, green = mid, blue = high.
            low[column] = height[column] * red[column]
            mid[column] = height[column] * green[column] * 0.8
            high[column] = height[column] * blue[column] * 0.6
        }
    }
}

/// The waveform in the format the FLX10's jog screens take.
extension WaveformData {
    /// The waveform as the FLX10's jog screens take it, 150 entries a second:
    /// red, green and blue in 3 bits each (bits 13–15, 10–12, 7–9) and the
    /// height in 5 (bits 2–6). rekordbox's own entries when there are some.
    var jogScreenEntries: [UInt16] {
        if let rekordboxEntries { return rekordboxEntries }
        /// `value` (0…1) as a whole number from 0 to `largest`.
        func bits(_ value: Float, _ largest: Float) -> UInt16 {
            UInt16((min(1, max(0, value)) * largest).rounded())
        }
        return (0..<count).map { column in
            let redBits = bits(red[column], 7) << 13
            let greenBits = bits(green[column], 7) << 10
            let blueBits = bits(blue[column], 7) << 7
            let heightBits = bits(height[column], 31) << 2
            return redBits | greenBits | blueBits | heightBits
        }
    }
}
