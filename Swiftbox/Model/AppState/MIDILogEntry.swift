import Foundation

/// One message in the MIDI monitor, with the control it was matched to.
struct MIDILogEntry: Identifiable {
    let id = UUID()
    let date = Date()
    let message: MIDIMessage
    let binding: ControlBinding?
}
