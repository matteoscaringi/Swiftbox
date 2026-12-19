import AppKit
import Observation
import SwiftUI

/// The whole app's state, and the one place the UI, the controller and the
/// audio engine meet. Its extensions (`AppState+…`) split it by area.
@Observable @MainActor
final class AppState {
    /// The sidebar's ID for the whole collection (not a real playlist ID).
    static let collectionID = "__collection__"

    /// The rekordbox library.
    let library = RekordboxLibrary()
    /// The four decks (two are hidden in 2-deck layout).
    let decks: [Deck]
    /// The audio engine.
    @ObservationIgnored let audio: AudioOutput
    /// MIDI in and out.
    @ObservationIgnored let midi = MIDIManager()
    /// The DDJ-FLX10: its mapping, input and lights.
    @ObservationIgnored let controller: FLX10Controller
    /// The FLX10's jog screens (waveform, artwork, BPM, key and time over USB HID).
    @ObservationIgnored let screens: FLX10Screens
    /// What each jog screen was last loaded with (track, waveform, artwork).
    @ObservationIgnored var screenLoads: [String?] = [nil, nil, nil, nil]

    /// The user's settings; saved and applied whenever they change.
    var settings = AppSettings.load() {
        didSet {
            settings.save()
            applySettings(old: oldValue)
        }
    }

    // Audio
    /// The audio output devices there are.
    var devices: [AudioDevice] = []
    /// The audio output in use.
    var currentDevice: AudioDevice?
    /// Why the audio couldn't start, if it couldn't.
    var audioError: String?
    /// The crossfader: 0 all A, 0.5 centre, 1 all B.
    var crossfader: Double = 0.5
    /// The master volume (0…1), when the FLX10 isn't setting it.
    var masterVolume: Double = 0.85
    /// The headphones' blend (0 cue only … 1 master only), when the FLX10 isn't setting it.
    var headphoneMix: Double = 0.0
    /// MASTER CUE: the master in the headphones.
    var masterCue = false
    /// Master meter, dBFS with meter ballistics.
    @ObservationIgnored var masterMeterDB: Float = MeterBallistics.floor
    /// When the meters were last updated (system uptime), for their fall-back rate.
    @ObservationIgnored var lastMeterUpdate: TimeInterval = 0

    /// The FLX10 sets the master volume and blends the headphones itself
    /// (MASTER LEVEL, HEADPHONES MIX and LEVEL aren't software controls), so
    /// Swiftbox's own master and headphones-mix knobs don't apply.
    var hardwareMonitoring: Bool { currentDevice?.isFLX10 == true }

    // Beat FX (type and target live in settings)
    /// Beat FX on (the FX ON/OFF button).
    var beatFXOn = false
    /// Sound Color FX on (one of the six buttons lit). Pressing the lit button
    /// on the FLX10, or in Swiftbox, turns it off: the COLOR knobs then do nothing.
    var colorFXOn = true {
        didSet { if colorFXOn != oldValue { pushColorFXSettings() } }
    }
    /// The Beat FX's length in beats (BEAT ◀ ▶).
    var beatFXBeats: Double = 0.75
    /// LEVEL/DEPTH, 0…1.
    var beatFXLevel: Double = 0.5
    /// Tempo set with TAP; nil = AUTO (follow the master deck).
    var beatFXTapBPM: Double?
    /// FX PART SELECT: the parts of stem-separated tracks the effects apply to.
    var fxParts: Set<FXPart> = Set(FXPart.allCases)
    /// The latest TAP presses (up to five), to work out the tempo from.
    @ObservationIgnored var beatFXTapTimes: [Date] = []
    /// Goes up each time the Beat FX is re-aligned to the beat, so the audio
    /// thread applies each new alignment once.
    @ObservationIgnored var beatFXPhaseGeneration = 0

    // Controller
    /// The names of the MIDI inputs connected.
    var midiInputs: [String] = []
    /// Whether the DDJ-FLX10 is connected.
    var controllerConnected = false
    /// The MIDI monitor's messages, newest first.
    var midiLog: [MIDILogEntry] = []
    /// Whether the MIDI monitor in Settings is recording.
    var monitorEnabled = false
    /// The control waiting for MIDI learn, if any.
    var learning: ControlBinding?
    /// Goes up whenever the mapping changes, so Settings shows it again.
    var bindingsVersion = 0

    // Browser
    /// The list selected in the sidebar (a playlist ID or `collectionID`).
    var sidebarSelection: String? = AppState.collectionID
    /// The track selected in the track list.
    var selectedTrackID: Track.ID?
    /// The browser's search text.
    var searchText = ""
    /// How the track list is sorted.
    var sortOrder: [KeyPathComparator<Track>] = []
    /// Which list the BROWSE knob moves through.
    var browserFocus: BrowserFocus = .tracks
    /// The message shown at the bottom of the window, if any.
    var toast: String?

    @ObservationIgnored private var started = false
    /// When rekordbox last wrote the library we read (to notice changes).
    @ObservationIgnored var libraryStamp: Date?
    @ObservationIgnored private var toastTask: Task<Void, Never>?

    /// Creates the four decks and the audio engine, controller and jog screens that
    /// drive them. Nothing starts until `start()`.
    init() {
        let decks = (0..<4).map { Deck(id: $0) }
        self.decks = decks
        audio = AudioOutput(voices: decks.map(\.voice))
        controller = FLX10Controller(voices: decks.map(\.voice), midi: midi)
        screens = FLX10Screens(midi: midi)
        for deck in decks { deck.fxState = audio.fx }
        beatFXBeats = settings.beatFXType.defaultBeats
        pushColorFXSettings()
        pushBeatFX(resync: true)
        pushFXParts()
    }

    /// The decks on screen (2 or 4).
    var visibleDecks: [Deck] { Array(decks.prefix(settings.deckCount)) }
    /// The master deck, if there is one.
    var masterDeck: Deck? { decks.first { $0.isMaster } }

    // MARK: - Startup

    /// Starts everything once, when the window first appears: settings, MIDI, the
    /// FLX10, audio, the library and the update loops.
    func start() async {
        guard !started else { return }
        started = true
        #if DEBUG
            // Hosting the unit tests (SwiftboxTests): no library, audio, MIDI or
            // jog screens, so a test run never drives the FLX10.
            if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil { return }
        #endif

        for deck in decks {
            deck.tempoRange = settings.defaultTempoRange
            deck.keyLock = settings.keyLockDefault
            deck.quantize = settings.quantize
            deck.autoStems = settings.autoSeparateStems
            deck.stemComputeUnits = settings.stemCompute.computeUnits
        }

        connectController()
        do {
            try midi.start()
        } catch {
            showToast("The controller can't be used: \(error.localizedDescription)")
        }

        refreshDevices()
        startAudio()
        AudioDevices.observeDeviceChanges { [weak self] in
            Task { @MainActor in self?.devicesChanged() }
        }

        await reloadLibrary()
        runLoops()
        #if DEBUG
            runDebugHooks()
        #endif
    }

    /// Wires MIDI to the FLX10 controller and the controller to the app:
    /// actions, the MIDI monitor, MIDI learn, the jog screens, and what to do
    /// when the FLX10 is plugged in.
    private func connectController() {
        midi.onMessage = { [controller] message in controller.handle(message) }
        screens.onNeedsReload = { [weak self] in self?.screenLoads = [nil, nil, nil, nil] }
        do {
            try screens.start()
        } catch {
            showToast("The jog screens can't show waveforms: \(error.localizedDescription)")
        }
        midi.onDevicesChanged = { [weak self] names, connected in
            Task { @MainActor in
                guard let self else { return }
                self.midiInputs = names
                if connected && !self.controllerConnected {
                    self.controller.resendLEDs()
                    FLX10JogDisplay.show(true, controller: self.controller)
                    // Match the hardware's knobs, faders and switches straight away.
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(300))
                        self.controller.requestPositions()
                        // Switch the jog screens to the waveforms (needs the MIDI side).
                        try? await Task.sleep(for: .milliseconds(300))
                        self.screens.handshake()
                    }
                }
                self.controllerConnected = connected
            }
        }
        controller.vinylMode = settings.vinylMode
        controller.jogTicksPerRevolution = settings.jogTicksPerRevolution
        controller.onAction = { [weak self] binding, value, message in
            Task { @MainActor in self?.perform(binding, value: value, message: message) }
        }
        controller.onMonitor = { [weak self] message, binding in
            Task { @MainActor in self?.logMIDI(message, binding) }
        }
        // Leave the FLX10's jog screens blank when Swiftbox quits.
        NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main,
        ) { [controller] _ in
            FLX10JogDisplay.show(false, controller: controller)
        }
        controller.onLearned = { [weak self] binding, address in
            Task { @MainActor in
                guard let self else { return }
                self.controller.assign(address, to: binding)
                self.learning = nil
                self.bindingsVersion += 1
                self.showToast("\(binding.title) → \(address.text)")
            }
        }
    }

    /// Starts the app's two timers: the 25-a-second tick and the library check.
    private func runLoops() {
        // UI / LED refresh
        Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(40))  // 25 times a second
                self?.tick()
            }
        }
        // Pick up changes rekordbox writes to the library.
        Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(4))
                await self?.checkLibraryChanged()
            }
        }
    }

    /// Runs 25 times a second: play states, meters, the master deck and SYNC, the
    /// mixer, FX tempo and the controller's lights.
    private func tick() {
        for deck in decks { deck.syncPlayState() }
        updateMeters()

        // Master deck: keep the current one while it plays, else first playing deck.
        if masterDeck?.isPlaying != true, let playing = decks.first(where: { $0.isPlaying && $0.isLoaded }) {
            setMaster(playing)
        }
        if let master = masterDeck {
            // Synced decks follow the master's tempo as it changes.
            for deck in decks where deck.syncEnabled && deck !== master && deck.isLoaded {
                guard let percent = deck.tempoPercent(matching: master.currentBPM) else { continue }
                if abs(percent - deck.tempoPercent) > 0.001 { deck.tempoPercent = percent }
            }
        }
        updateMixer()
        updateFXTempo()
        updateLEDs()
    }

    /// Makes `deck` the master deck (the one SYNC follows).
    func setMaster(_ deck: Deck) {
        for other in decks { other.isMaster = other === deck }
    }

    /// SYNC pressed on `deck`: turns it off, or on and matches the master deck.
    /// With no other deck as master, this deck becomes the master instead.
    func toggleSync(_ deck: Deck) {
        if deck.syncEnabled {
            deck.syncEnabled = false
        } else if let master = masterDeck, master !== deck {
            deck.syncEnabled = true
            deck.sync(to: master)
        } else {
            setMaster(deck)
        }
    }

    // MARK: - Settings

    /// Applies the settings that changed since `old`.
    private func applySettings(old: AppSettings) {
        if old.waveformStyle != settings.waveformStyle {
            for deck in decks { deck.rerenderWaveform(style: settings.waveformStyle) }
        }
        if old.quantize != settings.quantize {
            for deck in decks { deck.quantize = settings.quantize }
        }
        if old.colorFXType != settings.colorFXType || old.colorFXParameter != settings.colorFXParameter {
            pushColorFXSettings()
        }
        if old.beatFXType != settings.beatFXType || old.beatFXTarget != settings.beatFXTarget {
            pushBeatFX(resync: true)
        }
        if old.bufferFrames != settings.bufferFrames { startAudio() }
        controller.vinylMode = settings.vinylMode
        controller.jogTicksPerRevolution = settings.jogTicksPerRevolution
        for deck in decks {
            deck.autoStems = settings.autoSeparateStems
            deck.stemComputeUnits = settings.stemCompute.computeUnits
        }
        if old.rekordboxPath != settings.rekordboxPath || old.databaseKey != settings.databaseKey {
            Task { await reloadLibrary() }
        }
    }

    // MARK: - Toasts

    /// Shows a short message at the bottom of the window for 3.5 s.
    func showToast(_ message: String) {
        toast = message
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3.5))
            if !Task.isCancelled { self?.toast = nil }
        }
    }
}
