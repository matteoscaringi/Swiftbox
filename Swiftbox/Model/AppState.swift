import Foundation
import Observation
import SwiftUI

enum BrowserFocus { case playlists, tracks }

struct MIDILogEntry: Identifiable {
    let id = UUID()
    let date = Date()
    let message: MIDIMessage
    let binding: ControlBinding?
}

@Observable @MainActor
final class AppState {
    static let collectionID = "__collection__"

    let library = RekordboxLibrary()
    let decks: [Deck]
    @ObservationIgnored let audio: AudioOutput
    @ObservationIgnored let midi = MIDIManager()
    @ObservationIgnored let controller: FLX10Controller

    var settings = AppSettings.load() {
        didSet {
            settings.save()
            applySettings(old: oldValue)
        }
    }

    // Audio
    var devices: [AudioDevice] = []
    var currentDevice: AudioDevice?
    var audioError: String?
    var crossfader: Double = 0.5
    var masterVolume: Double = 0.85
    var headphoneMix: Double = 0.0

    // Beat FX (type and target live in settings)
    var beatFXOn = false
    var beatFXBeats: Double = 0.75
    var beatFXLevel: Double = 0.5
    /// Tempo set with TAP; nil = AUTO (follow the master deck).
    var beatFXTapBPM: Double?
    @ObservationIgnored var beatFXTapTimes: [Date] = []
    @ObservationIgnored var beatFXPhaseGeneration = 0

    // Controller
    var midiInputs: [String] = []
    var controllerConnected = false
    var midiLog: [MIDILogEntry] = []
    var monitorEnabled = false
    var learning: ControlBinding?
    var bindingsVersion = 0

    // Browser
    var sidebarSelection: String? = AppState.collectionID
    var selectedTrackID: Track.ID?
    var searchText = ""
    var sortOrder: [KeyPathComparator<Track>] = []
    var browserFocus: BrowserFocus = .tracks
    var toast: String?

    @ObservationIgnored private var started = false
    @ObservationIgnored private var libraryStamp: Date?
    @ObservationIgnored private var toastTask: Task<Void, Never>?

    init() {
        let decks = (0..<4).map { Deck(id: $0) }
        self.decks = decks
        audio = AudioOutput(voices: decks.map(\.voice))
        controller = FLX10Controller(voices: decks.map(\.voice), midi: midi)
        for deck in decks { deck.fxState = audio.fx }
        beatFXBeats = settings.beatFXType.defaultBeats
        pushColorFXSettings()
        pushBeatFX(resync: true)
    }

    var visibleDecks: [Deck] { Array(decks.prefix(settings.deckCount)) }
    var masterDeck: Deck? { decks.first { $0.isMaster } }

    var routingMode: RoutingMode {
        switch settings.routing {
        case .controllerMixer: return .controllerMixer
        case .softwareMixer: return .softwareMixer
        case .automatic:
            if let device = currentDevice, device.isFLX10, device.outputChannels >= 8 { return .controllerMixer }
            return .softwareMixer
        }
    }

    // MARK: Startup

    func start() async {
        guard !started else { return }
        started = true

        for deck in decks {
            deck.tempoRange = settings.defaultTempoRange
            deck.keyLock = settings.keyLockDefault
            deck.quantize = settings.quantize
            deck.autoStems = settings.autoSeparateStems
            deck.stemComputeUnits = settings.stemCompute.computeUnits
        }

        midi.onMessage = { [controller] message in controller.handle(message) }
        midi.onDevicesChanged = { [weak self] names, connected in
            Task { @MainActor in
                guard let self else { return }
                self.midiInputs = names
                if connected && !self.controllerConnected { self.controller.resendLEDs() }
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
        controller.onLearned = { [weak self] binding, address in
            Task { @MainActor in
                guard let self else { return }
                self.controller.assign(address, to: binding)
                self.learning = nil
                self.bindingsVersion += 1
                self.showToast("\(binding.title) → \(address.text)")
            }
        }
        midi.start()

        refreshDevices()
        startAudio()
        AudioDevices.observeDeviceChanges { [weak self] in
            Task { @MainActor in self?.devicesChanged() }
        }

        await reloadLibrary()
        runLoops()
        #if DEBUG
        if let style = ProcessInfo.processInfo.environment["SWIFTBOX_DEBUG_STYLE"].flatMap(WaveformStyle.init(rawValue:)) {
            settings.waveformStyle = style
        }
        if let count = ProcessInfo.processInfo.environment["SWIFTBOX_DEBUG_DECKS"].flatMap(Int.init) {
            settings.deckCount = count
        }
        if let panel = ProcessInfo.processInfo.environment["SWIFTBOX_DEBUG_PANEL"] {
            // e.g. "stems,beatloop,manual" for deck 1, the rest stay default
            for item in panel.split(separator: ",") {
                switch item {
                case "stems": decks[0].panelTab = .stems
                case "beatloop": decks[1].padMode = .beatLoop
                case "beatjump": decks[1].padMode = .beatJump
                case "manual": decks[1].loopMode = .manual
                default: break
                }
            }
        }
        if let ids = ProcessInfo.processInfo.environment["SWIFTBOX_DEBUG_LOAD"] {
            for (index, id) in ids.split(separator: ",").enumerated() { load(trackID: String(id), into: index) }
        }
        if ProcessInfo.processInfo.environment["SWIFTBOX_DEBUG_FXTEST"] != nil { runFXTest() }
        if let beats = ProcessInfo.processInfo.environment["SWIFTBOX_DEBUG_SEEK_BEATS"].flatMap(Double.init) {
            // Move deck 1 this many beats past its first beat once it has loaded.
            let deck = decks[0]
            Task { @MainActor in
                while !deck.isLoaded || deck.isLoading { try? await Task.sleep(for: .milliseconds(100)) }
                try? await Task.sleep(for: .milliseconds(300))
                deck.seek(to: deck.cuePoint + beats * deck.beatLength(at: deck.cuePoint))
            }
        }
        #endif
    }

    private func runLoops() {
        // UI / LED refresh
        Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(40))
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

    private func tick() {
        for deck in decks { deck.syncPlayState() }

        // Master deck: keep the current one while it plays, else first playing deck.
        if masterDeck?.isPlaying != true, let playing = decks.first(where: { $0.isPlaying && $0.isLoaded }) {
            setMaster(playing)
        }
        if let master = masterDeck {
            for deck in decks where deck.syncEnabled && deck !== master && deck.isLoaded {
                let base = deck.originalBPM
                guard base > 0 else { continue }
                var target = master.currentBPM
                while target / base > 1.5 { target /= 2 }
                while target / base < 0.67 { target *= 2 }
                let percent = (target / base - 1) * 100
                if abs(percent - deck.tempoPercent) > 0.001 { deck.tempoPercent = percent }
            }
        }
        updateMixer()
        updateFXTempo()
        updateLEDs()
    }

    func setMaster(_ deck: Deck) {
        for d in decks { d.isMaster = d === deck }
    }

    // MARK: Library

    func reloadLibrary() async {
        let root = URL(fileURLWithPath: settings.rekordboxPath)
        libraryStamp = Self.modificationDate(root)
        await library.reload(root: root, passphrase: settings.databaseKey)
        if case .failed(let message) = library.state { showToast(message) }
    }

    private func checkLibraryChanged() async {
        guard settings.autoReload, library.state != .loading else { return }
        let stamp = Self.modificationDate(URL(fileURLWithPath: settings.rekordboxPath))
        if let stamp, stamp != libraryStamp {
            await reloadLibrary()
        }
    }

    private static func modificationDate(_ root: URL) -> Date? {
        let files = ["master.db", "master.db-wal"].map { root.appendingPathComponent($0).path }
        return files.compactMap { (try? FileManager.default.attributesOfItem(atPath: $0))?[.modificationDate] as? Date }.max()
    }

    var currentTracks: [Track] {
        var tracks: [Track]
        let selection = sidebarSelection ?? Self.collectionID
        if selection == Self.collectionID {
            tracks = library.tracks
        } else if let node = library.playlist(selection) {
            tracks = node.trackIDs.compactMap { library.tracksByID[$0] }
        } else {
            tracks = []
        }
        let query = searchText.trimmingCharacters(in: .whitespaces)
        if !query.isEmpty {
            tracks = tracks.filter {
                $0.displayTitle.localizedCaseInsensitiveContains(query)
                    || $0.artist.localizedCaseInsensitiveContains(query)
                    || $0.album.localizedCaseInsensitiveContains(query)
                    || $0.genre.localizedCaseInsensitiveContains(query)
                    || $0.key.localizedCaseInsensitiveContains(query)
            }
        }
        if !sortOrder.isEmpty { tracks.sort(using: sortOrder) }
        return tracks
    }

    var currentListTitle: String {
        let selection = sidebarSelection ?? Self.collectionID
        if selection == Self.collectionID { return "Collection" }
        return library.playlist(selection)?.name ?? "Collection"
    }

    func load(trackID: Track.ID, into index: Int) {
        guard let track = library.tracksByID[trackID], index < decks.count else { return }
        let deck = decks[index]
        if deck.isPlaying {
            showToast("Deck \(deck.number) is playing — pause it before loading.")
            return
        }
        deck.load(track, cues: library.cues[track.id] ?? [], style: settings.waveformStyle)
        if let error = deck.loadError { showToast(error) }
    }

    /// Double-click / Return: first visible deck that isn't playing.
    func loadToFreeDeck(_ trackID: Track.ID) {
        if let deck = visibleDecks.first(where: { !$0.isPlaying && !$0.isLoaded }) ?? visibleDecks.first(where: { !$0.isPlaying }) {
            load(trackID: trackID, into: deck.id)
        } else {
            showToast("All decks are playing.")
        }
    }

    // MARK: Audio

    func refreshDevices() {
        devices = AudioDevices.outputDevices()
    }

    private func devicesChanged() {
        let previous = currentDevice
        refreshDevices()
        let preferredAvailable = devices.contains { $0.uid == settings.preferredDeviceUID }
        let flxArrived = devices.contains { $0.isFLX10 } && previous?.isFLX10 != true
        if previous == nil || !devices.contains(where: { $0.uid == previous?.uid }) || preferredAvailable && previous?.uid != settings.preferredDeviceUID || flxArrived {
            startAudio()
        }
    }

    func selectDevice(_ device: AudioDevice) {
        settings.preferredDeviceUID = device.uid
        startAudio()
    }

    func startAudio() {
        let device = devices.first { $0.uid == settings.preferredDeviceUID }
            ?? devices.first { $0.isFLX10 }
            ?? devices.first { $0.id == AudioDevices.defaultOutputID() }
            ?? devices.first
        guard let device else {
            audioError = "No audio output device found."
            return
        }
        let wasPlaying = decks.map(\.isPlaying)
        decks.forEach { $0.pause() }
        do {
            try audio.start(device: device, bufferFrames: UInt32(settings.bufferFrames))
            currentDevice = device
            audioError = nil
            for (deck, chain) in zip(decks, audio.chains) { deck.chain = chain }
            configureRouting()
            for (deck, playing) in zip(decks, wasPlaying) where playing { deck.play() }
        } catch {
            audioError = "\(device.name): \(error.localizedDescription)"
        }
    }

    private func configureRouting() {
        let mode = routingMode
        audio.mix.mode = mode
        let channels = currentDevice?.outputChannels ?? 2
        audio.mix.masterChannel = 0
        audio.mix.cueChannel = channels >= 4 ? 2 : 0
        audio.mix.deckChannels = [0, 2, 4, 6]
        for deck in decks {
            deck.softwareMixing = mode == .softwareMixer
            deck.colorFXActive = mode == .softwareMixer || settings.colorFXWithControllerMixer
        }
    }

    private func updateMixer() {
        let mix = audio.mix
        for deck in decks {
            let xf: Double
            switch deck.crossfaderAssign {
            case .thru: xf = 1
            case .a: xf = min(1, sqrt(2) * cos(crossfader * .pi / 2))
            case .b: xf = min(1, sqrt(2) * sin(crossfader * .pi / 2))
            }
            let visible = deck.id < settings.deckCount || deck.isPlaying
            let trim = deck.trimGain
            mix.deckGain[deck.id] = visible ? trim * Float(deck.fader * deck.fader * xf) : 0
            mix.deckCueGain[deck.id] = trim
            mix.deckCue[deck.id] = deck.headphoneCue
        }
        mix.masterGain = Float(masterVolume * masterVolume)
        mix.headphoneMix = Float(headphoneMix)
    }

    // MARK: Settings

    private func applySettings(old: AppSettings) {
        if old.waveformStyle != settings.waveformStyle {
            decks.forEach { $0.rerenderWaveform(style: settings.waveformStyle) }
        }
        if old.quantize != settings.quantize {
            decks.forEach { $0.quantize = settings.quantize }
        }
        if old.routing != settings.routing || old.colorFXWithControllerMixer != settings.colorFXWithControllerMixer {
            configureRouting()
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

    // MARK: Controller

    func perform(_ binding: ControlBinding, value: Double, message: MIDIMessage) {
        let pressed = message.isPress || (message.isCC && message.data2 > 0)
        let released = message.isNote && !message.isPress
        let deck = decks[min(binding.deck, decks.count - 1)]
        let relative = Int(message.data2) < 64 ? Int(message.data2) : Int(message.data2) - 128

        switch binding.action {
        case .play: if pressed { deck.togglePlay() }
        case .cue:
            if pressed { deck.cueDown() } else if released { deck.cueUp() }
        case .sync:
            if pressed {
                if deck.syncEnabled {
                    deck.syncEnabled = false
                } else if let master = masterDeck, master !== deck {
                    deck.syncEnabled = true
                    deck.sync(to: master)
                } else {
                    setMaster(deck)
                }
            }
        case .keyLock: if pressed { deck.keyLock.toggle() }
        case .tempoSlider:
            let direction = settings.invertTempoSlider ? -1.0 : 1.0
            deck.syncEnabled = false
            deck.setTempo(percent: (value - 0.5) * 2 * deck.tempoRange * direction)
        case .hotCue: if pressed { deck.triggerHotCue(binding.index) }
        case .hotCueDelete: if pressed { deck.deleteHotCue(binding.index) }
        case .beatLoop: if pressed { deck.autoLoop(beats: FLX10Mapping.beatLoopSizes[binding.index % 8]) }
        case .beatJump: if pressed { deck.beatJump(FLX10Mapping.beatJumps[binding.index % 8]) }
        case .loopIn: if pressed { deck.loopIn() }
        case .loopOut: if pressed { deck.loopOut() }
        case .reloopExit: if pressed { deck.reloopExit() }
        case .autoLoop: if pressed { deck.autoLoop(beats: 4) }
        case .loopHalve: if pressed { deck.resizeLoop(by: 0.5) }
        case .loopDouble: if pressed { deck.resizeLoop(by: 2) }
        case .load:
            if pressed, let id = selectedTrackID { load(trackID: id, into: deck.id) }
        case .trim: deck.trim = value
        case .eqHigh: deck.eqHigh = value
        case .eqMid: deck.eqMid = value
        case .eqLow: deck.eqLow = value
        case .filter: deck.filter = value
        case .fader: deck.fader = value
        case .headphoneCue: if pressed { deck.headphoneCue.toggle() }
        case .crossfader: crossfader = value
        case .browse:
            if browserFocus == .playlists { movePlaylistSelection(relative) } else { moveTrackSelection(relative) }
        case .browsePlaylists: movePlaylistSelection(relative)
        case .browsePress:
            if pressed { browserFocus = browserFocus == .tracks ? .playlists : .tracks }
        case .stemToggle:
            if pressed, let kind = StemKind(rawValue: binding.index) { deck.toggleStem(kind) }
        case .colorFXSelect:
            if pressed, let type = ColorFXType(rawValue: binding.index) { settings.colorFXType = type }
        case .colorFXParameter: settings.colorFXParameter = value
        case .beatFXOn: if pressed { toggleBeatFX() }
        case .beatFXSelect: if pressed { stepBeatFXType(1) }
        case .beatFXType:
            if pressed, let type = BeatFXType(rawValue: binding.index) { selectBeatFX(type) }
        case .beatFXSelectKnob:
            // A selector knob sending one CC: values 0…13 are positions; anything
            // larger is treated as a 0…127 sweep across the 14 effects.
            let raw = Int(message.data2)
            let count = BeatFXType.allCases.count
            let index = raw < count ? raw : min(count - 1, raw * count / 128)
            if let type = BeatFXType(rawValue: index) { selectBeatFX(type) }
        case .beatFXTap: if pressed { tapBeatFX() }
        case .beatFXAuto: if pressed { beatFXAuto() }
        case .beatFXBeatDown: if pressed { stepBeatFXBeats(-1) }
        case .beatFXBeatUp: if pressed { stepBeatFXBeats(1) }
        case .beatFXLevel: setBeatFXLevel(value)
        case .beatFXTarget:
            if pressed, let target = BeatFXTarget(rawValue: binding.index) { settings.beatFXTarget = target }
        case .jogTouch, .jogScratch, .jogNudge, .jogSearch:
            break
        }
    }

    private func moveTrackSelection(_ delta: Int) {
        let tracks = currentTracks
        guard !tracks.isEmpty else { return }
        let current = tracks.firstIndex { $0.id == selectedTrackID } ?? -1
        let next = max(0, min(tracks.count - 1, current + delta))
        selectedTrackID = tracks[next].id
    }

    private func movePlaylistSelection(_ delta: Int) {
        let ids = [Self.collectionID] + library.flattenedPlaylists.map(\.id)
        let current = ids.firstIndex { $0 == sidebarSelection } ?? 0
        sidebarSelection = ids[max(0, min(ids.count - 1, current + delta))]
    }

    func startLearning(_ binding: ControlBinding?) {
        learning = binding
        controller.learnTarget = binding
    }

    func resetMapping() {
        controller.resetBindings()
        bindingsVersion += 1
    }

    private func logMIDI(_ message: MIDIMessage, _ binding: ControlBinding?) {
        guard monitorEnabled else { return }
        midiLog.insert(MIDILogEntry(message: message, binding: binding), at: 0)
        if midiLog.count > 60 { midiLog.removeLast(midiLog.count - 60) }
    }

    private func updateLEDs() {
        guard controllerConnected else { return }
        controller.setLED(ControlBinding(action: .beatFXOn, deck: 0, index: 0), on: beatFXOn)
        for type in ColorFXType.allCases {
            controller.setLED(ControlBinding(action: .colorFXSelect, deck: 0, index: type.rawValue), on: settings.colorFXType == type)
        }
        for target in BeatFXTarget.allCases {
            controller.setLED(ControlBinding(action: .beatFXTarget, deck: 0, index: target.rawValue), on: settings.beatFXTarget == target)
        }
        for deck in decks {
            controller.setLED(ControlBinding(action: .play, deck: deck.id, index: 0), on: deck.isPlaying)
            controller.setLED(ControlBinding(action: .cue, deck: deck.id, index: 0), on: deck.isLoaded && !deck.isPlaying)
            controller.setLED(ControlBinding(action: .sync, deck: deck.id, index: 0), on: deck.syncEnabled)
            controller.setLED(ControlBinding(action: .keyLock, deck: deck.id, index: 0), on: deck.keyLock)
            controller.setLED(ControlBinding(action: .headphoneCue, deck: deck.id, index: 0), on: deck.headphoneCue)
            controller.setLED(ControlBinding(action: .reloopExit, deck: deck.id, index: 0), on: deck.loopActive)
            for slot in 0..<8 {
                controller.setLED(ControlBinding(action: .hotCue, deck: deck.id, index: slot), on: deck.hotCues[slot] != nil)
            }
            for kind in StemKind.allCases {
                controller.setLED(ControlBinding(action: .stemToggle, deck: deck.id, index: kind.rawValue),
                                  on: deck.stemsReady && deck.stemActive[kind.rawValue])
            }
        }
    }

    // MARK: Toasts

    func showToast(_ message: String) {
        toast = message
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3.5))
            if !Task.isCancelled { self?.toast = nil }
        }
    }
}
