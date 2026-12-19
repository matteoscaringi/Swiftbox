import Foundation

/// One MIDI 1.0 channel message.
struct MIDIMessage: Hashable, Sendable {
    /// The status byte: the message kind (high four bits) and channel (low four).
    var status: UInt8
    var data1: UInt8
    var data2: UInt8

    /// The MIDI channel, 0-based.
    /// The message kind: 0x90 note on, 0x80 note off, 0xB0 control change.
    var channel: UInt8 { status & 0x0F }
    var kind: UInt8 { status & 0xF0 }
    /// A note on or off (buttons and pads).
    var isNote: Bool { kind == 0x90 || kind == 0x80 }
    /// A control change (knobs, faders, jogs).
    var isCC: Bool { kind == 0xB0 }
    /// Note-on with velocity > 0.
    var isPress: Bool { kind == 0x90 && data2 > 0 }

    /// The message for the MIDI monitor: kind, channel, number and value.
    var text: String {
        let type = isNote ? "Note" : isCC ? "CC" : String(format: "0x%02X", kind)
        return String(format: "%@  ch %d  #0x%02X  val %d", type, Int(channel) + 1, data1, data2)
    }
}
