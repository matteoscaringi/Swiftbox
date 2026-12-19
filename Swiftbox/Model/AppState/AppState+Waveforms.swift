import Foundation

/// Zoom for the stacked waveforms (the toolbar, ⌘+ / ⌘−, pinch, scroll and
/// SHIFT + the FLX10's rotary selector).
extension AppState {
    /// Zooms the enlarged waveforms of every deck: positive steps zoom in
    /// (fewer seconds across), as turning the FLX10's rotary selector right with SHIFT.
    func zoomWaveforms(steps: Int) {
        zoomWaveforms(by: pow(1.12, Double(-steps)))
    }

    /// Multiplies the seconds shown across the waveforms (2…40 s).
    func zoomWaveforms(by factor: Double) {
        let seconds = max(2, min(40, settings.zoomSeconds * factor))
        if abs(seconds - settings.zoomSeconds) > 0.0001 { settings.zoomSeconds = seconds }
    }
}
