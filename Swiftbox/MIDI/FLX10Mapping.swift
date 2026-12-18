import Foundation

enum ControlAction: String, Codable, CaseIterable, Sendable {
    case play, cue, sync, keyLock
    case jogTouch, jogScratch, jogNudge, jogSearch
    case tempoSlider
    case hotCue, hotCueDelete, beatLoop, beatJump
    case loopIn, loopOut, reloopExit, autoLoop, loopHalve, loopDouble
    case load
    case trim, eqHigh, eqMid, eqLow, filter, fader, headphoneCue
    case crossfader, browse, browsePress, browsePlaylists
    case stemToggle
    case colorFXSelect, colorFXParameter
    case beatFXOn, beatFXSelect, beatFXBeatDown, beatFXBeatUp, beatFXLevel, beatFXTarget
    case beatFXType, beatFXSelectKnob, beatFXTap, beatFXAuto

    var isGlobal: Bool {
        [.crossfader, .browse, .browsePress, .browsePlaylists,
         .colorFXSelect, .colorFXParameter,
         .beatFXOn, .beatFXSelect, .beatFXBeatDown, .beatFXBeatUp, .beatFXLevel, .beatFXTarget,
         .beatFXType, .beatFXSelectKnob, .beatFXTap, .beatFXAuto].contains(self)
    }

    /// Absolute knobs and faders that Pioneer sends as 14-bit MSB + LSB (LSB = CC + 0x20).
    var isHighResolution: Bool {
        [.tempoSlider, .trim, .eqHigh, .eqMid, .eqLow, .filter, .fader, .crossfader,
         .beatFXLevel, .colorFXParameter].contains(self)
    }

    var isRelative: Bool { [.jogScratch, .jogNudge, .jogSearch, .browse, .browsePlaylists].contains(self) }

    var title: String {
        switch self {
        case .play: return "Play / Pause"
        case .cue: return "Cue"
        case .sync: return "Beat Sync"
        case .keyLock: return "Key Lock (Master Tempo)"
        case .jogTouch: return "Jog Touch"
        case .jogScratch: return "Jog Top (Scratch)"
        case .jogNudge: return "Jog Side (Pitch Bend)"
        case .jogSearch: return "Jog Search (Shift)"
        case .tempoSlider: return "Tempo Slider"
        case .hotCue: return "Hot Cue"
        case .hotCueDelete: return "Delete Hot Cue (Shift)"
        case .beatLoop: return "Beat Loop Pad"
        case .beatJump: return "Beat Jump Pad"
        case .loopIn: return "Loop In"
        case .loopOut: return "Loop Out"
        case .reloopExit: return "Reloop / Exit"
        case .autoLoop: return "4-Beat Loop"
        case .loopHalve: return "Loop ½×"
        case .loopDouble: return "Loop 2×"
        case .load: return "Load"
        case .trim: return "Trim"
        case .eqHigh: return "EQ High"
        case .eqMid: return "EQ Mid"
        case .eqLow: return "EQ Low"
        case .filter: return "Color FX / Filter"
        case .fader: return "Channel Fader"
        case .headphoneCue: return "Headphone Cue"
        case .crossfader: return "Crossfader"
        case .browse: return "Browse (Tracks)"
        case .browsePress: return "Browse Push"
        case .browsePlaylists: return "Browse (Playlists, Shift)"
        case .stemToggle: return "Stem"
        case .colorFXSelect: return "Color FX Select"
        case .colorFXParameter: return "Color FX Parameter"
        case .beatFXOn: return "Beat FX On / Off"
        case .beatFXSelect: return "Beat FX Select (next)"
        case .beatFXBeatDown: return "Beat FX Beat ◀"
        case .beatFXBeatUp: return "Beat FX Beat ▶"
        case .beatFXLevel: return "Beat FX Level / Depth"
        case .beatFXTarget: return "Beat FX Channel"
        case .beatFXType: return "Beat FX Select"
        case .beatFXSelectKnob: return "Beat FX Select Knob (one CC)"
        case .beatFXTap: return "Beat FX TAP (Shift + Beat ▶)"
        case .beatFXAuto: return "Beat FX AUTO (Shift + Beat ◀)"
        }
    }
}

struct ControlBinding: Hashable, Codable, Identifiable, Sendable {
    var action: ControlAction
    var deck: Int   // 0…3, ignored for global actions
    var index: Int  // pad number for pad actions

    var id: String { "\(action.rawValue).\(deck).\(index)" }

    var title: String {
        var text = action.title
        if [.hotCue, .hotCueDelete].contains(action) { text += " \(["A", "B", "C", "D", "E", "F", "G", "H"][index % 8])" }
        if action == .stemToggle { text += " \(StemKind(rawValue: index)?.title ?? "")" }
        if action == .colorFXSelect { text += " \(ColorFXType(rawValue: index)?.title ?? "")" }
        if action == .beatFXType { text += " \(BeatFXType(rawValue: index)?.title ?? "")" }
        if action == .beatFXTarget { text += " \(BeatFXTarget(rawValue: index).map { $0 == .master ? "MASTER" : $0.title } ?? "")" }
        if action == .beatLoop { text += " \(FLX10Mapping.beatLoopSizes[index % 8].beatText)" }
        if action == .beatJump { text += " \(FLX10Mapping.beatJumps[index % 8] > 0 ? "+" : "")\(FLX10Mapping.beatJumps[index % 8].beatText)" }
        return text
    }
}

struct MIDIAddress: Hashable, Codable, Sendable {
    enum Kind: String, Codable, Sendable { case note, cc }
    var kind: Kind
    var channel: UInt8
    var number: UInt8

    init(kind: Kind, channel: UInt8, number: UInt8) {
        self.kind = kind; self.channel = channel; self.number = number
    }

    init(_ message: MIDIMessage) {
        kind = message.isNote ? .note : .cc
        channel = message.channel
        number = message.data1
    }

    /// Placeholder for controls with no default message (learn them in Settings).
    static func unassigned(_ slot: Int) -> MIDIAddress {
        MIDIAddress(kind: .note, channel: 15, number: UInt8(0x60 + slot % 32))
    }

    var isUnassigned: Bool { channel == 15 && number >= 0x60 }

    var text: String {
        if isUnassigned { return "Not assigned" }
        return String(format: "%@ ch%d 0x%02X", kind == .note ? "Note" : "CC", Int(channel) + 1, number)
    }
}

/// Default DDJ-FLX10 mapping.
///
/// Pioneer DDJ controllers share one layout: deck controls on MIDI channels 1–4,
/// performance pads on channels 8/10/12/14 (shifted +1), global controls on channel 7.
/// Every binding can be re-learned in Settings › Controller if your firmware differs.
enum FLX10Mapping {
    static let beatLoopSizes: [Double] = [0.25, 0.5, 1, 2, 4, 8, 16, 32]
    static let beatJumps: [Double] = [-1, 1, -2, 2, -4, 4, -8, 8]

    static func defaults() -> [ControlBinding: MIDIAddress] {
        var map: [ControlBinding: MIDIAddress] = [:]
        func note(_ action: ControlAction, _ deck: Int, _ ch: Int, _ n: Int, index: Int = 0) {
            map[ControlBinding(action: action, deck: deck, index: index)] = MIDIAddress(kind: .note, channel: UInt8(ch), number: UInt8(n))
        }
        func cc(_ action: ControlAction, _ deck: Int, _ ch: Int, _ n: Int, index: Int = 0) {
            map[ControlBinding(action: action, deck: deck, index: index)] = MIDIAddress(kind: .cc, channel: UInt8(ch), number: UInt8(n))
        }

        for deck in 0..<4 {
            let ch = deck
            note(.play, deck, ch, 0x0B)
            note(.cue, deck, ch, 0x0C)
            note(.sync, deck, ch, 0x58)
            note(.keyLock, deck, ch, 0x1A)
            note(.jogTouch, deck, ch, 0x36)
            cc(.jogScratch, deck, ch, 0x22)
            cc(.jogNudge, deck, ch, 0x21)
            cc(.jogNudge, deck, ch, 0x23, index: 1)
            note(.jogTouch, deck, ch, 0x67, index: 1)
            cc(.jogSearch, deck, ch, 0x26)
            cc(.tempoSlider, deck, ch, 0x00)
            note(.loopIn, deck, ch, 0x10)
            note(.loopOut, deck, ch, 0x11)
            note(.reloopExit, deck, ch, 0x4D)
            note(.autoLoop, deck, ch, 0x14)
            note(.loopHalve, deck, ch, 0x12)
            note(.loopDouble, deck, ch, 0x13)
            note(.headphoneCue, deck, ch, 0x54)
            cc(.trim, deck, ch, 0x04)
            cc(.eqHigh, deck, ch, 0x07)
            cc(.eqMid, deck, ch, 0x0B)
            cc(.eqLow, deck, ch, 0x0F)
            cc(.fader, deck, ch, 0x13)
            cc(.filter, deck, 6, 0x17 + deck)
            note(.load, deck, 6, 0x46 + deck)

            // Stem buttons: the FLX10's stem messages aren't documented here — learn them.
            for kind in StemKind.allCases {
                map[ControlBinding(action: .stemToggle, deck: deck, index: kind.rawValue)] =
                    MIDIAddress.unassigned(deck * 4 + kind.rawValue)
            }

            let pads = 7 + deck * 2
            for i in 0..<8 {
                note(.hotCue, deck, pads, 0x00 + i, index: i)
                note(.hotCueDelete, deck, pads + 1, 0x00 + i, index: i)
                note(.beatLoop, deck, pads, 0x60 + i, index: i)
                note(.beatJump, deck, pads, 0x20 + i, index: i)
            }
        }
        cc(.crossfader, 0, 6, 0x1F)
        cc(.browse, 0, 6, 0x40)
        note(.browsePress, 0, 6, 0x41)
        cc(.browsePlaylists, 0, 6, 0x64)

        // Beat FX section on MIDI channel 5, following Pioneer's DDJ layout
        // (unverified on the FLX10: re-learn in Settings › Controller if needed).
        note(.beatFXOn, 0, 4, 0x47)
        note(.beatFXBeatDown, 0, 4, 0x4A)
        note(.beatFXBeatUp, 0, 4, 0x4B)
        note(.beatFXSelect, 0, 4, 0x63)
        cc(.beatFXLevel, 0, 4, 0x02)
        // No known default messages: learn these.
        for type in ColorFXType.allCases {
            map[ControlBinding(action: .colorFXSelect, deck: 0, index: type.rawValue)] = MIDIAddress.unassigned(16 + type.rawValue)
        }
        for target in BeatFXTarget.allCases {
            map[ControlBinding(action: .beatFXTarget, deck: 0, index: target.rawValue)] = MIDIAddress.unassigned(22 + target.rawValue)
        }
        map[ControlBinding(action: .colorFXParameter, deck: 0, index: 0)] = MIDIAddress.unassigned(27)
        // The FLX10's FX select is a 14-position knob: learn either each position
        // (Beat FX Select …) or the knob's single CC (Beat FX Select Knob).
        for type in BeatFXType.allCases {
            map[ControlBinding(action: .beatFXType, deck: 0, index: type.rawValue)] = MIDIAddress.unassigned(28 + type.rawValue)
        }
        map[ControlBinding(action: .beatFXSelectKnob, deck: 0, index: 0)] = MIDIAddress.unassigned(42)
        map[ControlBinding(action: .beatFXTap, deck: 0, index: 0)] = MIDIAddress.unassigned(43)
        map[ControlBinding(action: .beatFXAuto, deck: 0, index: 0)] = MIDIAddress.unassigned(44)
        return map
    }
}

extension Double {
    var beatText: String {
        switch abs(self) {
        case 0.25: return "¼"
        case 0.5: return "½"
        default: return String(Int(abs(self)) * (self < 0 ? -1 : 1))
        }
    }
}
