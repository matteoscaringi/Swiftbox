# Swiftbox

A native macOS DJ app (SwiftUI, Liquid Glass) that plays straight from the user's
**rekordbox library** and supports one controller: the **Pioneer DDJ-FLX10**.
It should look like an app Apple made, with rekordbox's Performance-mode layout.

- Private GitHub repo: `matteoscaringi/Swiftbox`. Releases are DMGs on GitHub.
- macOS 26+, Xcode 26+, Apple silicon only (`ARCHS = arm64`: the audio and stems
  use `Float16`, which Intel Macs lack). Bundle ID `app.swiftbox.Swiftbox`.
- Version: `MARKETING_VERSION` / `CURRENT_PROJECT_VERSION` in the project file
  (currently 1.3.1, build 11).
- `README.md` is the user-facing description of every feature. Keep it in step
  with the code.

---

## The rules

Every rule here is a **must**. A change that breaks one is not finished.

- **(checked)**: `Tools/check_rules.sh` fails when the rule is broken. It must
  print no problems before any change is called done. It runs on its own:
  - on every Xcode build, as the target's first phase ("Check the code rules"):
    a broken rule fails the build and shows as an error on its line;
  - before every commit, as `.githooks/pre-commit`: a broken rule stops the commit.

  Never get around either one (`--no-verify`, removing the phase): fix the code.
- The other rules are checked by reading the whole change before calling it done.

To change a rule, change it here and in `Tools/RuleCheck/RuleSettings.swift`
together, in the same change.

### 1. People must be able to maintain this code

The owner maintains Swiftbox alone. Every change must be easy for a Swift
developer to read, follow and change on first reading, without an AI to
explain it. When there are two ways to write something, use the plainer one.

**Names (checked)**

- Every name is in full words, following Apple's
  [Swift API Design Guidelines](https://www.swift.org/documentation/api-design-guidelines/).
  That covers types, functions, parameters, properties, local variables,
  closure parameters and loop variables.
- No name is one or two letters long, except:
  - `x` and `y`, for coordinates only;
  - the words `id`, `on`, `to`, `up`, `at`, `by`, `of`, `ok`, `in`, `as`, `is`;
  - the terms `dB`, `fx`, `eq`, `cc` (a MIDI control change) and `q` (a filter's Q);
  - names copied from a paper or spec, which say so (`StereoSVF`'s `a1`–`a3`).
- No abbreviations, except these standard ones: dB, BPM, MIDI, CC, MSB, LSB,
  SysEx, HID, USB, FX, EQ, RGB, FFT, STFT, PCM, JPEG, ANLZ, CDJ, URL, ID, UI.
  The checker rejects the common ones, such as `src`, `ptr`, `buf`, `idx`,
  `len`, `msg` and `params`, both as a name and as a name's last word
  (`saltPtr`). The full list is in `RuleSettings.swift`.
- A name says what the thing is (`inputLeft`, `frame`, `drag`, `column`), not
  how it is stored.

**Formatting (checked)**

- Formatting is Apple's `swift-format`, configured in `.swift-format`: 4 spaces,
  110 columns, one argument per line when a call wraps, trailing commas.
- Format before every build. `swift-format lint --strict` must print nothing:

  ```
  xcrun swift-format format -i -r Swiftbox Tools/FXSelfTest Tools/RuleCheck
  ```

- One statement per line: no `;`, no `var a = 0, b = 0`.

**Size and structure (checked)**

- A function, initializer or view `body` is at most **60 lines**. Split a
  longer one into named steps (`drawBeatGrid`, `processEcho`, `performTransport`).
  A view's `body` names its parts (`deckNumber`, `artwork`, `times`) instead
  of nesting them.
- A function or initializer takes at most **6 parameters**. More belong
  together in a type (`StereoBuffer` for a left and right channel,
  `BeatFXSample` for what an effect needs, `PixelCanvas` for an image's pixels).
- A file is at most **400 lines**.
- A file over **150 lines** groups its members under `// MARK: - Section` comments.
- **One type per file**, and the file is named after the type.
  - A small `private` helper type used only in that file may stay in it
    (`MappingBuilder` in `FLX10Mapping.swift`).
  - Extensions go in `Type+Area.swift` files, which hold only extensions
    (`AppState+FX.swift`, `Deck+Loops.swift`). A file may also extend another
    type privately, for its own use.

**Comments (doc comments checked)**

- Every type, extension, function and initializer has a `///` doc comment. It
  says in plain English what the thing is or does.
- A property gets a `///` doc comment when its name and type don't say
  everything: its unit, range or meaning (`/// Seconds of the track played`).
- Comments explain *why*: hardware quirks, measured values, choices made. They
  never repeat what the code says.
- **No magic numbers.** Every number that comes from somewhere says where, on
  its line, on the line above, or once above a group of values or in the doc
  comment of the function they are in. Sources are rekordbox's mapping CSV, the
  FLX10's MIDI message list, a measurement on the hardware, a paper, the
  community's captures, or "a choice" / "tuned by ear". This covers MIDI notes
  and CCs, report bytes, dB thresholds, timings, DSP constants and buffer
  sizes. Bytes copied from a capture whose meaning isn't known say so. The
  checker enforces this for properties set to a number other than 0 or 1.
  UI layout values (padding, font sizes, corner radii) need no comment.

**One rule, one place**

- The same logic is never written twice. Call one function: for example
  `AppState.toggleSync(_:)` for SYNC from the FLX10 and from the screen,
  `Deck.tempoPercent(matching:)` for matching tempos,
  `Array.bigEndianUInt32(at:)` for reading file bytes,
  `Array.add(_:count:at:)` for adding samples into part of an array and
  `SystemStatusError.check(_:_:)` for Core Audio, CoreMIDI and IOKit results.

**Errors (checked where marked)**

- Errors are handled or shown to the user. They are never dropped silently.
- No `try!` (checked).
- Every `try?` has a comment, on its line or the line above, saying why the
  error can be ignored (checked). `try? await Task.sleep` needs none.
- A result code from a C API (`OSStatus`, `CCCryptorStatus`, `IOReturn`) is
  checked, or a comment says why it can be ignored.
- No force unwrap or force cast (`!`) that could crash: unwrap with `guard let`
  or `if let`, or pass the array itself where a C function takes a pointer.
  The few left (constant data) have a comment, on their line or the line
  above, saying why they can't be nil (checked).

**DSP**

- Gains, feedback and cutoffs inside the effects are tuned by ear, and each
  effect file says so at the top. Change them only by listening, then run
  `Tools/fx_selftest.sh`.
- A change that isn't meant to change the sound must leave the output bit
  for bit the same. Compare the old and new code on the same input before
  calling it done.

**What the code may contain**

- **No dead code, no commented-out code, no TODO/FIXME notes, no leftover
  experiments** (commented-out code and notes are checked). Delete probe tools
  and scratch files once they have served their purpose. Debt goes under
  "Known debt" below, not in the code.
- **No third-party dependencies** (checked: Apple frameworks only). The only
  thing vendored is the HT-Demucs Core ML model. A dependency is one more
  thing the owner must keep alive.
- **Debug-only code stays inside `#if DEBUG`** (checked). That covers
  `print`, the `SWIFTBOX_DEBUG_*` hooks, `debug…` members and everything in
  `Model/Debug/`, whose files are wrapped in `#if DEBUG` as a whole. Release
  builds must not contain any of it.
- **Leave the code better than you found it.** Fix what you touch, and never
  add to a problem listed under "Known debt".

### 2. Follow Apple's documentation and conventions

Use Apple's frameworks the way Apple documents them. Use the modern,
recommended API, not older or hand-rolled alternatives. Check
[developer.apple.com/documentation](https://developer.apple.com/documentation)
when unsure. When Apple's docs and the code disagree, follow the docs and fix
the code, unless a comment explains a measured hardware reason.

- **UI:** SwiftUI, following the
  [Human Interface Guidelines](https://developer.apple.com/design/human-interface-guidelines/)
  and macOS 26's Liquid Glass design:
  - `glassEffect` and system materials;
  - SF Symbols and system fonts;
  - standard controls;
  - the `Settings` scene;
  - menu commands with keyboard shortcuts.

  AppKit views (`NSViewRepresentable`) only where SwiftUI can't do the job,
  with a comment saying why. Today that is only `ScrollWheelCatcher` (checked).
- **State:** the Observation framework (`@Observable`, `@Environment`,
  `@Bindable`). Never `ObservableObject`, `@Published`, `@StateObject` or
  `@ObservedObject` (checked). Values that change too often to drive the UI
  are `@ObservationIgnored`.
- **Concurrency:** Swift Concurrency (`async`/`await`, `Task`, `@MainActor`).
  Threads, Grand Central Dispatch and locks only where real-time code or a C
  callback needs them. Those files are listed in `RuleSettings.swift`
  (checked):
  - the audio render thread;
  - CoreMIDI's callbacks;
  - the HID writer;
  - Core Audio's device listener;
  - the stem separation queue.
- **Audio:** Core Audio and AVFoundation. **The audio render thread never
  allocates, blocks, takes a contended lock or calls Objective-C or
  runtime-heavy Swift.** That work happens outside the render callback.
- **Other frameworks:**
  - MIDI: CoreMIDI.
  - USB HID: IOKit's `IOHIDManager`.
  - Stems: Core ML.
  - Images: ImageIO and Core Graphics.
- **Settings, caches and paths:**
  - `UserDefaults` for preferences.
  - `~/Library/Caches/<bundle id>` for caches.
  - `FileManager` for paths. Never hard-code a home folder (checked).

### 3. How to work in this project

- **Never write to rekordbox's files.** The library (`master.db`, SQLCipher 4)
  is decrypted into a temporary snapshot and read only. Delete any decrypted
  copies made while debugging.
- **Do not commit, push, tag or release unless the owner asks.** A release is:
  1. bump the version and build number;
  2. make a Release build;
  3. put `Swiftbox.app` and an `Applications` link in a UDZO DMG
     (`hdiutil create`);
  4. publish it with `gh release create vX.Y.Z <dmg> --title …`.
- **The installed build lives in `/Applications/Swiftbox.app`.** After a change:
  1. make a Release build into a scratch DerivedData folder;
  2. replace `/Applications/Swiftbox.app` with it (`ditto`);
  3. open it;
  4. delete every other build.

  Ask before quitting the owner's running copy.
- **Hardware tests need the owner.** Ask before running anything that drives
  the FLX10 (lights, screens, meters), and say what to watch. Never claim a
  hardware behaviour works unless the owner has seen it, or a test on the
  device has measured it.
- **Check before claiming.** Before saying something is done, all of these
  must pass:
  1. `Tools/check_rules.sh` prints no problems;
  2. the build (`xcodebuild -project Swiftbox.xcodeproj -scheme Swiftbox`)
     has zero warnings;
  3. the relevant check:
     - DSP: `Tools/fx_selftest.sh` prints ALL PASSED;
     - code with tests: `xcodebuild test -project Swiftbox.xcodeproj -scheme Swiftbox` passes;
     - everything else: a debug run with the `SWIFTBOX_DEBUG_*` hooks.
- **First checkout:**
  1. run `Tools/fetch_model.sh` to get `Swiftbox/Resources/HTDemucs.mlpackage`,
     which is too big for git;
  2. run `git config core.hooksPath .githooks`, so git uses the pre-commit check.

---

## Layout

One main type per file, named after it; extensions are `Type+Area.swift`.
Folders group files by area, and anything specific to one controller lives in
that controller's folder, so a second controller gets a folder of its own
beside `MIDI/FLX10/`.

```
Swiftbox/
  App/                SwiftboxApp: scenes, menu commands
  Model/
    AppState/         AppState (the single source of truth, @Observable, main
                      actor) and its extensions by area: +Library, +Audio,
                      +Controller, +FX, +Meters, +JogScreens, +Waveforms;
                      MeterBallistics, BrowserFocus, MIDILogEntry
    Deck/             Deck and its extensions (+Loading, +Transport, +Tempo,
                      +Stems, +BeatGrid, +Loops, +Mixer), and the deck's small
                      types (HotCue, StemStatus, CrossfaderAssign, DeckPanelTab,
                      PadMode, LoopMode)
    Settings/         AppSettings
    Debug/            DEBUG-only: the launch hooks (AppState+DebugHooks) and the
                      test routines (+FXTest, +LightTest, +RoutingTest)
  Audio/
    Engine/           AudioOutput (render callback, the decks' mix), OutputBuses
                      (master and headphones), OutputUnit (the AUHAL unit),
                      StereoBuffer, MeterPeaks, MixState, PeakLimiter,
                      DeckChain (key lock, EQ), AudioDevice(s)
    Playback/         DeckVoice (playback, scratch, jog bend, loops; audio
                      thread) and +Samples (its per-sample maths), PCMData,
                      StemLevels (a value per stem)
    FX/               ColorFXProcessor, BeatFXProcessor, BeatFXSample,
                      RollAndStretch (Beat FX capture buffer), FXState,
                      ColorFXParameters, BeatFXParameters
    FX/DSP/           filter, delay line, reverb, flanger, phaser, pitch
                      shifter, noise, smoother
    FX/Types/         ColorFXType, BeatFXType, BeatFXTarget, FXPart
  MIDI/               MIDIManager (CoreMIDI, SysEx), MIDIMessage
    Controls/         controller-independent: ControlAction, ControlBinding,
                      MIDIAddress, TransportLight (CDJ PLAY/CUE light rules)
    FLX10/            the DDJ-FLX10: FLX10Mapping (every control's MIDI
                      address), FLX10Controller (input → actions, lights),
                      FLX10JogDisplay, FLX10DeckIndicators (LOADED, LOOP
                      ACTIVE), FLX10Meter, FLX10PadColor
    FLX10/Screens/    jog screen waveforms over USB HID: FLX10Screens (device,
                      writer thread) and +Reports (the protocol's reports);
                      FLX10ScreenTiming (DEBUG: the writer's timing)
  Library/            RekordboxLibrary, LibraryLoader, LibrarySnapshot
    Database/         SQLCipherDecryptor, SQLiteDatabase, SQLiteError
    Analysis/         ANLZParser (beat grids, waveforms), TrackAnalysis, Beat
    Models/           Track, CuePoint, CueKind, PlaylistNode, PlaylistKind,
                      SmartList, SmartCondition, CamelotKey, RekordboxPalette
  Waveform/           WaveformData (150 columns/s), WaveformRenderer,
                      WaveformStyle, WaveformImages
  Stems/              StemSeparator (HT-Demucs, Core ML) and +STFT, StemService
                      (cache), StemData, StemKind, Resampler, MultiArrayReader…
  Support/            small shared helpers: UnfairLock, TimeFormat,
                      Double+BeatText, Array+BigEndian, Array+Samples,
                      SystemStatusError
  UI/
    Main/             ContentView, Backdrop, MainToolbar and its badges
    Performance/      PerformanceView, WaveformStack, ZoomControl, ScrollWheelCatcher
    Waveforms/        WaveformLane, OverviewWaveform, MemoryCueCountdown
    Deck/             DeckView and one file per part of the deck panel
    Jog/              JogDisplay, CenterReadout
    Mixer/            MixerView, ChannelStrip
    FX/               FXBar, its panels and their small controls
    Browser/          BrowserView, PlaylistSidebar, BrowserHeader, TrackTable
    Settings/         SettingsView and one file per tab
    Controls/         Knob, VerticalFader, LevelMeter, PadButton, CapsuleToggle,
                      button styles
SwiftboxTests/        Swift Testing tests, hosted by the app (`xcodebuild test`;
                      the app skips its start-up under a test run)
.githooks/pre-commit  runs check_rules.sh before every commit
Tools/
  check_rules.sh      the rules check: swift-format lint + RuleCheck/ (also an
                      Xcode build phase)
  RuleCheck/          the checker for CLAUDE.md's rules (RuleSettings.swift
                      holds its limits and lists)
  fx_selftest.sh      the DSP checks: FXSelfTest/ (one file per area)
  fetch_model.sh, convert_htdemucs.py   the stem model
```

**Threads:**
- main actor: UI and `AppState`;
- Core Audio render thread: `AudioOutput`, `DeckVoice`, FX;
- CoreMIDI's thread: `FLX10Controller.handle`, which hops to main for actions;
- "FLX10 jog screens": the HID writer thread in `FLX10Screens`.

Shared state between them goes through `UnfairLock` (`Support/UnfairLock.swift`)
or `FXState`.

---

## DDJ-FLX10 facts (measured or from rekordbox's mapping)

rekordbox's own mapping is the reference:
`/Applications/rekordbox 7/rekordbox.app/Contents/Resources/MidiMappings/DDJ-FLX10.midi.csv`.
Check it before guessing at any MIDI message.

- **MIDI channels:**
  - decks: ch 1–4 (with SHIFT: the same notes + offsets, see `FLX10Mapping`)
  - Beat FX: ch 5
  - mixer, Sound Color FX, FX Part Select: ch 7
  - jog displays: ch 16
- **Software mixer:** faders, TRIM, EQ, COLOR knobs and the crossfader are MIDI
  controls Swiftbox applies itself. MASTER LEVEL, BOOTH, HEADPHONES MIX and
  HEADPHONES LEVEL are applied in hardware.
- **Audio:** USB outputs 1–2 are the master and 3–4 the headphones. The
  headphones carry only the cue bus, or the master too with MASTER CUE.
- **Positions on connect:** SysEx `F0 00 40 05 00 00 04 01 00 03 01 F7` makes
  the FLX10 report every knob, fader and switch, and its FX states. Only
  `isPosition` controls are applied from that reply.
- **Hardware-owned states:** the FLX10 switches these itself and reports the
  result as 7F (on) / 00 (off), and Swiftbox follows them:
  - Beat FX ON/OFF: `94 46` (not 0x47)
  - Sound Color FX buttons: `96 00–05`
  - FX Part Select: `96 1B–1D`
  - Beat FX type: `94 20–2D`
  - CH SELECT: `94 10–16`
- **Deck state sent to the FLX10** (rekordbox's "illumination" indicators,
  notes on ch 16): LOADED `9F00–03`, LOOP ACTIVE `9F04–07`
  (`FLX10DeckIndicators`), 7F on / 00 off. The values are inferred (the
  mapping doesn't give them). LOOP IN·1/2X and LOOP OUT·2X send `9n 10/11`
  with no loop and `9n 12/13` (halve / double) while one plays, most likely
  picked from LOOP ACTIVE: not yet seen on the hardware.
- **PLAY/CUE lights:** CDJ behaviour (`TransportLight`).
  - PLAY blinks slowly (½ s) when paused.
  - CUE blinks fast (¼ s) where a press would set a new cue.
  - **CUE stays on while playing** (the owner's decision).
- **Channel meters:** CC `Bn 02`, values 0–127. Measured on the hardware: the
  first orange LED lights at 73–76 and the first red one at 116–118.
  - Scale (`FLX10Meter`): green up to −9 dBFS, orange from −9 to 0 dBFS, red
    only above 0 dBFS.
  - Ballistics: IEC peak meter, falling 20 dB in 1.7 s.
- **Jog pitch bend:** follows how fast the ring turns, like a CDJ. One full turn
  nudges by `DeckVoice.nudgeSecondsPerTurn` (0.25 s), smoothed over about 60 ms.
  The resolution is set in Settings (default 2048 ticks per revolution).
- **Jog ring colour:** can't be set over MIDI (tested exhaustively). The
  owner's decision: **keep the ring white.** Don't spend time on it again.
- **Jog screens (`FLX10Screens`):**
  - USB HID: VID 0x2B73, PID 0x41, usage page 0xFFA0; 128-byte output reports
    with no report ID.
  - Byte 0 is the deck (0x10/0x20/0x30/0x40), byte 1 the report type (see the
    file's header comment).
  - SysEx handshake, then a keepalive every 340 ms.
  - Reverse-engineered by the community (Veezuhz, Loui1979, openDJ's FLX10
    screens mapping).
  - The screen **scrolls the waveform by the platter angle** in the state
    report (xx27) bytes 21–22: tenths of a degree, 0–3599, low byte then high
    byte, turning at 33⅓ rpm. Measured on the hardware: with both bytes 0 the
    waveform stands still; two counters at slightly different speeds made it
    skip several times a second; a turn of 3840 skipped once per turn.
  - The screen redraws the waveform whenever the time played goes backwards,
    so while a deck plays that time only ever moves forward.
  - Reports go out every 5 ms on a steady clock (200 a second, as the
    community's mappings send them).
  - The time sub-second field is milliseconds 0–999, never more.
  - BPM (state report bytes 13–14): the whole BPM, then the fraction in
    sixteenths in the high nibble of byte 14. Measured on the hardware: the
    screen rounds it to a tenth (5/16 shows .3, 11/16 .7, 8/16 .5).
  - Beat grid: not sent. With xx2f empty the screen draws green lines of its
    own; rekordbox's are white with red bar starts. Tried on the hardware:
    RPi-DJ's xx2f beat layout (type byte + 24-bit sample position at 22 050 Hz,
    30 a report) changed nothing. Next step: a USB capture of rekordbox on
    Windows (USBPcap + Wireshark); this Mac can't capture USB with SIP on.
  - No driver is needed on macOS.

## Debug hooks (DEBUG builds only)

Launch with environment variables, for example:

```
open -n -a <Debug build>/Swiftbox.app --env SWIFTBOX_DEBUG_DECKS=2 --env SWIFTBOX_DEBUG_LOAD=<trackID>,<trackID>
```

| Hook | What it does |
|---|---|
| `SWIFTBOX_DEBUG_DECKS` | number of decks |
| `SWIFTBOX_DEBUG_LOAD` | rekordbox track IDs to load |
| `SWIFTBOX_DEBUG_SEEK_BEATS` | once deck 1 has loaded, move it this many beats past its cue point |
| `SWIFTBOX_DEBUG_STYLE` | waveform style (`RGB` or `3-Band`) |
| `SWIFTBOX_DEBUG_PANEL` | panels to open, comma-separated: `stems` (deck 1), `beatloop`, `beatjump`, `manual` (deck 2) |
| `SWIFTBOX_DEBUG_FXTEST`, `SWIFTBOX_DEBUG_PARTTEST`, `SWIFTBOX_DEBUG_LIGHTTEST`, `SWIFTBOX_DEBUG_ROUTINGTEST` | automated FX, FX Part Select, light and audio-routing tests (the light and routing tests need the FLX10) |
| `SWIFTBOX_DEBUG_JOGTIMING` | plays deck 1 through steady play, a tempo change, a beat jump, a loop and a pause, and logs the jog screens' report timing (needs the FLX10) |
| `SWIFTBOX_DEBUG_BPMTEST` | sends fixed BPM bytes to the jog screens, then deck 1's own BPM at two tempos, to read how the screen decodes them (needs the FLX10) |
| `SWIFTBOX_DEBUG_TEMPOTEST` | the Beat FX tempo follows CH SELECT (two tracks loaded; unplug the FLX10 to test every channel, as it owns CH SELECT and the tempo sliders) |

---

## Known debt (fix when touching the area; don't make it worse)

- `SWIFT_VERSION = 5.0`. Complete concurrency checking is on and clean (keep it
  at zero warnings); the next step is Swift 6 language mode. Several classes
  are `@unchecked Sendable` and rely on manual locks.
- The audio thread takes `os_unfair_lock`s (`DeckVoice`, `AudioOutput`,
  `FXState`) for short sections. Apple's real-time guidance is to avoid locks
  there; a lock-free hand-over (atomics or a ring buffer) would be better.
- No VoiceOver labels on the custom controls (knobs, faders, jogs, pads).
- Releases are ad-hoc signed without Hardened Runtime; Developer ID signing
  and notarization need the owner's Apple developer account.
- The UI uses about 50–65 % CPU while playing, mostly redrawing. Waveforms and
  meters should redraw less often (for example with `TimelineView` or a Metal /
  Core Animation layer).
- Swift Testing covers only the jog screens' report bytes so far
  (`SwiftboxTests`, run with `xcodebuild test`). Other logic that can be tested
  offline (MIDI decoding, light rules, meter scale) should get tests there.
