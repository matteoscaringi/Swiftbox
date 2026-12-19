import Foundation

/// The worst case for the CPU: four decks with Color FX SPACE and Beat FX
/// REVERB on the master. Prints how much of one core 10 s of audio takes.
func testPerformance() {
    print("Performance (worst case: 4 decks × Color FX SPACE + Beat FX REVERB on master)")
    let colorFX = (0..<4).map { _ in ColorFXProcessor(sampleRate: sampleRate) }
    let beatFX = BeatFXProcessor(sampleRate: sampleRate)
    var left = sine(220, count: blockLength)
    var right = left
    var beatFXSettings = BeatFXParameters()
    beatFXSettings.type = .reverb
    beatFXSettings.level = 1
    let colorFXSettings = ColorFXParameters(type: .space, amount: 0.7, parameter: 0.5, bpm: 128)
    let seconds = 10.0  // long enough for a steady figure, quick enough to wait for
    let blockCount = Int(seconds * sampleRate) / blockLength
    let start = DispatchTime.now()
    for _ in 0..<blockCount {
        for processor in colorFX {
            processor.process(left: &left, right: &right, frames: blockLength, parameters: colorFXSettings)
        }
        beatFX.process(left: &left, right: &right, frames: blockLength, parameters: beatFXSettings, on: true)
        // Keep the level from building up over the 10 s.
        for index in 0..<blockLength {
            left[index] *= 0.2
            right[index] *= 0.2
        }
    }
    let elapsed = Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1e9
    print(String(format: "  %.1f%% of one core for 10 s of audio", elapsed / seconds * 100))
}
