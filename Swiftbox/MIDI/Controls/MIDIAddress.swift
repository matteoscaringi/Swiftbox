import Foundation

/// Where a control sends: a note or CC number on a MIDI channel.
struct MIDIAddress: Hashable, Codable, Sendable {
    /// Note on/off (buttons, pads) or control change (knobs, faders, jogs).
    enum Kind: String, Codable, Sendable { case note, cc }
    var kind: Kind
    /// The MIDI channel, 0-based (channel 1 is 0).
    var channel: UInt8
    /// The note or CC number.
    var number: UInt8

    /// An address from its parts (`channel` 0–15).
    init(kind: Kind, channel: UInt8, number: UInt8) {
        self.kind = kind
        self.channel = channel
        self.number = number
    }

    /// The address a message came from.
    init(_ message: MIDIMessage) {
        kind = message.isNote ? .note : .cc
        channel = message.channel
        number = message.data1
    }

    /// Placeholder for controls with no default message (learn them in Settings).
    static func unassigned(_ slot: Int) -> MIDIAddress {
        MIDIAddress(kind: .note, channel: 15, number: UInt8(0x60 + slot % 32))
    }

    /// Whether this is an `unassigned` placeholder (channel 16, notes 0x60 and up,
    /// which the FLX10 never sends).
    var isUnassigned: Bool { channel == 15 && number >= 0x60 }

    /// "Note ch1 0x0B", for Settings.
    var text: String {
        if isUnassigned { return "Not assigned" }
        return String(format: "%@ ch%d 0x%02X", kind == .note ? "Note" : "CC", Int(channel) + 1, number)
    }
}
