import Foundation

/// Default DDJ-FLX10 mapping, from AlphaTheta's "DDJ-FLX10 List of MIDI
/// message" (E1).
///
/// Deck controls are on MIDI channels 1–4, the performance pads on 8/10/12/14
/// (with SHIFT: 9/11/13/15), the Beat FX section on channel 5 and the mixer
/// and Sound Color FX on channel 7. Every binding can be re-learned in
/// Settings › Controller.
enum FLX10Mapping {
    /// The BEAT LOOP pads' loop lengths, in beats (pads 1–8).
    static let beatLoopSizes: [Double] = [0.25, 0.5, 1, 2, 4, 8, 16, 32]
    /// The BEAT JUMP pads' jumps, in beats (pads 1–8: back and forward in pairs).
    static let beatJumps: [Double] = [-1, 1, -2, 2, -4, 4, -8, 8]

    /// MIDI channel indexes (0-based).
    static let effectChannel: UInt8 = 4  // channel 5: Beat FX
    static let mixerChannel: UInt8 = 6  // channel 7: mixer, Sound Color FX, FX Part Select
    static let displayChannel: UInt8 = 15  // channel 16: jog displays

    /// The MIDI channel (0-based) of a deck's pads: 7, 9, 11 and 13 (SHIFT adds one).
    static func padChannel(deck: Int) -> UInt8 { UInt8(7 + deck * 2) }

    /// The DDJ-FLX10's own mapping, as in rekordbox's `DDJ-FLX10.midi.csv`.
    static func defaults() -> [ControlBinding: MIDIAddress] {
        var builder = MappingBuilder()
        for deck in 0..<4 {
            addDeckControls(deck, to: &builder)
            addPads(deck, to: &builder)
        }
        addMixerControls(to: &builder)
        addBeatFXControls(to: &builder)
        addColorFXControls(to: &builder)
        return builder.map
    }

    // MARK: - The mapping, by section

    /// A deck's transport, jog, loop and channel controls, and its stem buttons.
    private static func addDeckControls(_ deck: Int, to builder: inout MappingBuilder) {
        let channel = deck  // decks 1–4 are MIDI channels 1–4
        builder.note(.play, deck, channel, 0x0B)
        builder.note(.cue, deck, channel, 0x0C)
        builder.note(.playStutter, deck, channel, 0x47)  // SHIFT + PLAY/PAUSE
        builder.note(.jumpToStart, deck, channel, 0x48)  // SHIFT + CUE
        builder.note(.sync, deck, channel, 0x58)
        builder.note(.keyLock, deck, channel, 0x1A)
        builder.note(.quantize, deck, channel, 0x35)
        builder.note(.jogTouch, deck, channel, 0x36)
        builder.cc(.jogScratch, deck, channel, 0x22)
        builder.cc(.jogNudge, deck, channel, 0x21)
        builder.cc(.jogNudge, deck, channel, 0x23, index: 1)
        builder.note(.jogTouch, deck, channel, 0x67, index: 1)
        builder.cc(.jogSearch, deck, channel, 0x26)
        builder.cc(.tempoSlider, deck, channel, 0x00)
        builder.note(.loopIn, deck, channel, 0x10)
        builder.note(.loopOut, deck, channel, 0x11)
        builder.note(.reloopExit, deck, channel, 0x4D)
        builder.note(.autoLoop, deck, channel, 0x14)
        builder.note(.loopHalve, deck, channel, 0x12)
        builder.note(.loopDouble, deck, channel, 0x13)
        builder.note(.headphoneCue, deck, channel, 0x54)
        builder.cc(.trim, deck, channel, 0x04)
        builder.cc(.eqHigh, deck, channel, 0x07)
        builder.cc(.eqMid, deck, channel, 0x0B)
        builder.cc(.eqLow, deck, channel, 0x0F)
        builder.cc(.fader, deck, channel, 0x13)
        builder.cc(.filter, deck, Int(mixerChannel), 0x17 + deck)  // COLOR knobs are on the mixer channel
        builder.note(.load, deck, Int(mixerChannel), 0x46 + deck)  // so are the LOAD buttons

        // ACTIVE PART: DRUMS 0x0D, VOCAL 0x0E, INST 0x0F on the deck's channel.
        // The FLX10 has no BASS button: INST mutes bass and the rest together.
        builder.note(.stemToggle, deck, channel, 0x0D, index: StemKind.drums.rawValue)
        builder.note(.stemToggle, deck, channel, 0x0E, index: StemKind.vocals.rawValue)
        builder.note(.stemToggle, deck, channel, 0x0F, index: StemKind.other.rawValue)
        builder.unassigned(
            .stemToggle,
            deck,
            index: StemKind.bass.rawValue,
            slot: deck * 4 + StemKind.bass.rawValue,
        )

        // CROSSFADER ASSIGN sends the side it moves to: A 0x16, THRU 0x1D, B 0x18.
        builder.note(.crossfaderAssign, deck, channel, 0x16, index: 0)
        builder.note(.crossfaderAssign, deck, channel, 0x1D, index: 1)
        builder.note(.crossfaderAssign, deck, channel, 0x18, index: 2)
    }

    /// A deck's eight performance pads in each pad mode.
    private static func addPads(_ deck: Int, to builder: inout MappingBuilder) {
        let pads = Int(padChannel(deck: deck))
        for pad in 0..<8 {
            builder.note(.hotCue, deck, pads, 0x00 + pad, index: pad)
            builder.note(.hotCueDelete, deck, pads + 1, 0x00 + pad, index: pad)  // SHIFT + pad
            builder.note(.beatLoop, deck, pads, 0x60 + pad, index: pad)
            builder.note(.beatJump, deck, pads, 0x20 + pad, index: pad)
        }
    }

    /// The crossfader, the rotary selector and MASTER CUE (channel 7).
    private static func addMixerControls(to builder: inout MappingBuilder) {
        let mixer = Int(mixerChannel)
        builder.cc(.crossfader, 0, mixer, 0x1F)
        builder.cc(.browse, 0, mixer, 0x40)
        builder.note(.browsePress, 0, mixer, 0x41)
        // SHIFT + turn zooms the enlarged waveforms, as in rekordbox.
        builder.cc(.waveformZoom, 0, mixer, 0x64)
        builder.unassigned(.browsePlaylists, 0, slot: 44)
        // MASTER CUE (with SHIFT too): the master in the headphones.
        builder.note(.masterCue, 0, mixer, 0x63, index: 0)
        builder.note(.masterCue, 0, mixer, 0x62, index: 1)
    }

    /// The Beat FX section (channel 5).
    private static func addBeatFXControls(to builder: inout MappingBuilder) {
        let beatFX = Int(effectChannel)
        // ON/OFF: the FLX10 switches the effect itself and reports its state on
        // 0x46 (rekordbox's BeatFXState), not as a press.
        builder.note(.beatFXOn, 0, beatFX, 0x46)
        builder.note(.beatFXBeatDown, 0, beatFX, 0x4A)
        builder.note(.beatFXBeatUp, 0, beatFX, 0x4B)
        builder.note(.beatFXAuto, 0, beatFX, 0x66)  // SHIFT + BEAT ◀
        builder.note(.beatFXTap, 0, beatFX, 0x6B)  // SHIFT + BEAT ▶
        builder.cc(.beatFXLevel, 0, beatFX, 0x02)
        // The FX select knob sends one note per position, 0x20 (LOW CUT ECHO) … 0x2D (MOBIUS TRI).
        for type in BeatFXType.allCases {
            builder.note(.beatFXType, 0, beatFX, 0x20 + type.rawValue, index: type.rawValue)
        }
        // CH SELECT: 0x10–0x13 = CH 1–4, 0x14 = MASTER (0x15 MIC and 0x16 SAMPLER aren't used).
        for target in BeatFXTarget.allCases {
            builder.note(.beatFXTarget, 0, beatFX, 0x10 + target.rawValue, index: target.rawValue)
        }
        builder.unassigned(.beatFXSelect, 0, slot: 42)
        builder.unassigned(.beatFXSelectKnob, 0, slot: 43)
    }

    /// The Sound Color FX buttons and FX Part Select (channel 7).
    private static func addColorFXControls(to builder: inout MappingBuilder) {
        let mixer = Int(mixerChannel)
        for type in ColorFXType.allCases {
            builder.note(.colorFXSelect, 0, mixer, 0x00 + type.rawValue, index: type.rawValue)
        }
        for part in FXPart.allCases {
            builder.note(.fxPartSelect, 0, mixer, 0x1B + part.rawValue, index: part.rawValue)
            builder.note(.fxPartSolo, 0, mixer, 0x1E + part.rawValue, index: part.rawValue)
        }
        // The FLX10 has no separate PARAMETER knob: learn one if you like.
        builder.unassigned(.colorFXParameter, 0, slot: 27)
    }
}

/// Collects the mapping's bindings, one control at a time.
private struct MappingBuilder {
    /// The bindings so far.
    var map: [ControlBinding: MIDIAddress] = [:]

    /// Maps `action` to note `number` on `channel` (0-based).
    mutating func note(_ action: ControlAction, _ deck: Int, _ channel: Int, _ number: Int, index: Int = 0) {
        map[ControlBinding(action: action, deck: deck, index: index)] = MIDIAddress(
            kind: .note,
            channel: UInt8(channel),
            number: UInt8(number),
        )
    }

    /// Maps `action` to control change (CC) `number` on `channel` (0-based).
    mutating func cc(_ action: ControlAction, _ deck: Int, _ channel: Int, _ number: Int, index: Int = 0) {
        map[ControlBinding(action: action, deck: deck, index: index)] = MIDIAddress(
            kind: .cc,
            channel: UInt8(channel),
            number: UInt8(number),
        )
    }

    /// Lists a control the FLX10 has no button for, so it can be learned.
    /// `slot` keeps each placeholder address different (see `MIDIAddress.unassigned`).
    mutating func unassigned(_ action: ControlAction, _ deck: Int, index: Int = 0, slot: Int) {
        map[ControlBinding(action: action, deck: deck, index: index)] = MIDIAddress.unassigned(slot)
    }
}
