// The limits and lists the checks use. Each one is a rule in CLAUDE.md:
// change them together.

// MARK: - Limits

/// The longest a source file may be, in lines.
let maximumFileLines = 400
/// The longest a function, initializer or view body may be, in lines.
let maximumFunctionLines = 60
/// The most parameters a function or initializer may take; more belong in a type.
let maximumParameters = 6
/// A file longer than this must group its members with `// MARK: -` sections.
let markRequiredAbove = 150

// MARK: - Names

/// One- and two-letter names that are allowed: coordinates (`x`, `y`), real
/// words (`id`, `on`, `in`…, which are argument labels too), standard terms
/// (`dB`, `fx`, `eq`, MIDI's `cc`, a filter's `q`), and names copied from a
/// paper (StereoSVF's `a1`–`a3`).
let allowedShortNames: Set<String> = [
    "x", "y",
    "id", "on", "to", "up", "at", "by", "of", "ok", "in", "as", "is",
    "dB", "fx", "eq", "cc", "q",
    "a1", "a2", "a3",
]

/// Abbreviations that may not be a name, or a name's last word (as in `saltPtr`).
let bannedAbbreviations: Set<String> = [
    "addr", "amp", "arr", "attr", "btn", "buf", "calc", "cfg", "cnt", "coef", "ctx", "cur", "curr",
    "desc", "dict", "dst", "dur", "elem", "err", "freq", "hdr", "idx", "img", "len", "lvl", "mgr",
    "msg", "num", "obj", "param", "params", "pos", "prev", "ptr", "res", "ret", "seg", "seq", "src", "str",
    "tmp", "val", "vol",
]

// MARK: - Frameworks and exceptions

/// The frameworks a file may import: Apple's only, plus the app itself, which
/// the tests import (`@testable import Swiftbox`).
let appleModules: Set<String> = [
    "Accelerate", "AppKit", "AudioToolbox", "AVFoundation", "CommonCrypto", "CoreAudio",
    "CoreGraphics", "CoreML", "CoreMIDI", "Foundation", "ImageIO", "IOKit.hid", "Observation",
    "os", "SQLite3", "Swiftbox", "SwiftUI", "Testing", "UniformTypeIdentifiers",
]

/// The app's files that may use threads or Grand Central Dispatch, and why.
let threadFiles: Set<String> = [
    "Stems/StemService.swift",  // the stem model's long, blocking Core ML work
    "MIDI/MIDIManager.swift",  // CoreMIDI notifications arrive on CoreMIDI's thread
    "MIDI/FLX10/FLX10Controller.swift",  // MIDI input arrives on CoreMIDI's thread
    "MIDI/FLX10/Screens/FLX10Screens.swift",  // the HID writer thread
    "Audio/Engine/AudioDevices.swift",  // Core Audio's property listener takes a queue
]

/// The app's files that may use AppKit views, because SwiftUI can't do the job.
let appKitViewFiles: Set<String> = [
    "UI/Performance/ScrollWheelCatcher.swift"  // scroll-wheel events without taking clicks
]
