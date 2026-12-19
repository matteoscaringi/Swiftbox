import Foundation

/// Everything a control on the controller can do.
enum ControlAction: String, Codable, CaseIterable, Sendable {
    case play, cue, sync, keyLock, quantize
    case playStutter, jumpToStart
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
    case fxPartSelect, fxPartSolo
    case crossfaderAssign
    case masterCue, waveformZoom

    /// Controls that aren't on a deck: the browser's, the mixer's and the FX section's.
    var isGlobal: Bool {
        [
            .crossfader, .browse, .browsePress, .browsePlaylists,
            .colorFXSelect, .colorFXParameter,
            .beatFXOn, .beatFXSelect, .beatFXBeatDown, .beatFXBeatUp, .beatFXLevel, .beatFXTarget,
            .beatFXType, .beatFXSelectKnob, .beatFXTap, .beatFXAuto, .fxPartSelect, .fxPartSolo,
            .masterCue, .waveformZoom,
        ].contains(self)
    }

    /// Absolute knobs and faders that Pioneer sends as 14-bit MSB + LSB (LSB = CC + 0x20).
    var isHighResolution: Bool {
        [
            .tempoSlider, .trim, .eqHigh, .eqMid, .eqLow, .filter, .fader, .crossfader,
            .beatFXLevel, .colorFXParameter,
        ].contains(self)
    }

    /// Buttons whose light the FLX10 sends straight back as a press.
    var echoesLight: Bool { [.fxPartSelect, .fxPartSolo].contains(self) }

    /// Controls that report where they are (knobs, faders, switches), as
    /// opposed to buttons. Only these are applied from the controller's
    /// answer to the position request sent when it connects. Beat FX ON and
    /// the Sound Color FX buttons count too: the FLX10 keeps their state itself
    /// and reports it (7F on, 00 off), as rekordbox reads them.
    var isPosition: Bool {
        isHighResolution
            || [
                .crossfaderAssign, .beatFXType, .beatFXTarget, .beatFXSelectKnob,
                .beatFXOn, .colorFXSelect,
            ].contains(self)
    }

    /// The control's name in Settings › Controller.
    var title: String {
        switch self {
        case .play: return "Play / Pause"
        case .cue: return "Cue"
        case .playStutter: return "Stutter (Shift + Play)"
        case .jumpToStart: return "Track start (Shift + Cue)"
        case .sync: return "Beat Sync"
        case .keyLock: return "Key Lock (Master Tempo)"
        case .quantize: return "Quantize"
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
        case .autoLoop: return "4 Beat Loop / Exit"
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
        case .browsePlaylists: return "Browse (Playlists)"
        case .masterCue: return "Master Cue"
        case .waveformZoom: return "Waveform Zoom (Shift + Browse)"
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
        case .fxPartSelect: return "FX Part Select"
        case .fxPartSolo: return "FX Part Select only (Shift)"
        case .crossfaderAssign: return "Crossfader Assign"
        }
    }
}
