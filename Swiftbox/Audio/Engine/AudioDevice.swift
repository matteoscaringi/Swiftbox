import CoreAudio
import Foundation

/// An audio output device, as Core Audio reports it.
struct AudioDevice: Identifiable, Hashable, Sendable {
    /// Core Audio's ID for the device (changes between launches).
    let id: AudioDeviceID
    /// Core Audio's lasting ID for the device (kept in Settings).
    let uid: String
    let name: String
    /// How many output channels the device has.
    let outputChannels: Int
    /// The device's sample rate, in Hz.
    let sampleRate: Double

    /// Whether this is the DDJ-FLX10's USB audio.
    var isFLX10: Bool {
        let upperName = name.uppercased()
        return upperName.contains("FLX10") || upperName.contains("FLX-10") || upperName.contains("FLX 10")
    }

    /// "4 ch · 48 kHz", for the output menu.
    var summary: String { "\(outputChannels) ch · \(Int(sampleRate / 1000)) kHz" }
}
