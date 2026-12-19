import CoreGraphics
import Foundation

/// Pre-rendered waveform bitmaps. The zoomed view draws these tiles with an offset each
/// frame, which keeps scrolling smooth at 120 Hz without re-drawing thousands of bars.
struct WaveformImages: @unchecked Sendable {
    /// The detail waveform, in tiles of `tileColumns` columns.
    var tiles: [CGImage]
    var tileColumns: Int
    /// The whole track, small, for the overview strip.
    var overview: CGImage?
    var style: WaveformStyle
}
