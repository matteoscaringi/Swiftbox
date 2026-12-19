import Foundation

/// Shared between the main thread (writes) and the audio thread (reads a copy each buffer).
final class FXState: @unchecked Sendable {
    private let lock = UnfairLock()
    private var colorFX = [ColorFXParameters](repeating: ColorFXParameters(), count: 4)
    private var beatFX = BeatFXParameters()

    /// Changes deck `deck`'s Color FX values (main thread).
    func setColorFX(_ deck: Int, _ update: (inout ColorFXParameters) -> Void) {
        lock.withLock { update(&colorFX[deck]) }
    }

    /// Changes the Beat FX values (main thread).
    func setBeatFX(_ update: (inout BeatFXParameters) -> Void) {
        lock.withLock { update(&beatFX) }
    }

    #if DEBUG
        /// The Beat FX values the audio thread gets next (DEBUG tests).
        func debugBeatFX() -> BeatFXParameters {
            lock.withLock { beatFX }
        }
    #endif

    /// Audio thread: copies the current values (short critical section, no allocation).
    @inline(__always) func snapshot(
        colorFX destination: UnsafeMutablePointer<ColorFXParameters>,
        beatFX: inout BeatFXParameters,
    ) {
        lock.lock()
        for deck in 0..<4 { destination[deck] = colorFX[deck] }
        beatFX = self.beatFX
        lock.unlock()
    }
}
