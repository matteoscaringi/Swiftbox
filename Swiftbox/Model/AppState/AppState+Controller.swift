import Foundation

/// The DDJ-FLX10: what each control does, MIDI learn, the MIDI log and the
/// controller's lights.
extension AppState {
    // MARK: - Controller

    /// Does what a control on the FLX10 asks: `binding` says which control,
    /// `value` is its position (0…1) and `message` the MIDI message itself.
    func perform(_ binding: ControlBinding, value: Double, message: MIDIMessage) {
        let input = ControlInput(binding: binding, value: value, message: message)
        let deck = decks[min(binding.deck, decks.count - 1)]
        if [.play, .cue, .playStutter, .jumpToStart].contains(binding.action) {
            controller.forgetLEDs(
                [.play, .cue, .playStutter, .jumpToStart].map {
                    ControlBinding(action: $0, deck: deck.id, index: 0)
                }
            )
        }
        switch binding.action {
        case .play, .cue, .playStutter, .jumpToStart, .sync, .keyLock, .quantize, .tempoSlider, .load:
            performTransport(input, on: deck)
        case .hotCue, .hotCueDelete, .beatLoop, .beatJump, .loopIn, .loopOut, .reloopExit, .autoLoop,
            .loopHalve, .loopDouble:
            performPadsAndLoops(input, on: deck)
        case .trim, .eqHigh, .eqMid, .eqLow, .filter, .fader, .headphoneCue, .crossfader,
            .crossfaderAssign, .masterCue:
            performMixer(input, on: deck)
        case .browse, .browsePlaylists, .browsePress, .waveformZoom:
            performBrowser(input)
        case .stemToggle, .fxPartSelect, .fxPartSolo:
            performStemsAndParts(input, on: deck)
        case .colorFXSelect, .colorFXParameter:
            performColorFX(input)
        case .beatFXOn, .beatFXSelect, .beatFXType, .beatFXSelectKnob, .beatFXTap, .beatFXAuto,
            .beatFXBeatDown, .beatFXBeatUp, .beatFXLevel, .beatFXTarget:
            performBeatFX(input)
        case .jogTouch, .jogScratch, .jogNudge, .jogSearch:
            break  // the controller hands the jogs straight to the audio thread
        }
    }

    /// One control's input, as `perform` reads it.
    private struct ControlInput {
        let action: ControlAction
        /// Which of several same controls (a pad, a Color FX button…).
        let index: Int
        /// The control's position, 0…1.
        let value: Double
        /// The MIDI message's data byte.
        let data: UInt8
        /// A button went down (or a CC button sent a value above 0).
        let pressed: Bool
        /// A button came up.
        let released: Bool
        /// Steps turned on a relative control (BROWSE, zoom): it sends 1…63 for
        /// steps one way and 127…65 for 1…63 the other (two's complement in seven bits).
        let relativeSteps: Int

        /// Reads the input from the binding and the message.
        init(binding: ControlBinding, value: Double, message: MIDIMessage) {
            action = binding.action
            index = binding.index
            self.value = value
            data = message.data2
            pressed = message.isPress || (message.isCC && message.data2 > 0)
            released = message.isNote && !message.isPress
            relativeSteps = Int(message.data2) < 64 ? Int(message.data2) : Int(message.data2) - 128
        }
    }

    /// PLAY, CUE and their SHIFT layers, SYNC, key lock, QUANTIZE, the tempo slider and LOAD.
    private func performTransport(_ input: ControlInput, on deck: Deck) {
        let pressed = input.pressed
        switch input.action {
        case .play: if pressed { deck.togglePlay() }
        case .cue:
            if pressed { deck.cueDown() } else if input.released { deck.cueUp() }
        case .playStutter: if pressed { deck.stutter() }
        case .jumpToStart: if pressed { deck.jumpToStart() }
        case .sync: if pressed { toggleSync(deck) }
        case .keyLock: if pressed { deck.keyLock.toggle() }
        case .quantize: if pressed { deck.quantize.toggle() }
        case .tempoSlider:
            let direction = settings.invertTempoSlider ? -1.0 : 1.0
            deck.syncEnabled = false
            // The fader's centre is 0 %; its ends are ± the tempo range.
            deck.setTempo(percent: (input.value - 0.5) * 2 * deck.tempoRange * direction)
        case .load:
            if pressed, let id = selectedTrackID { load(trackID: id, into: deck.id) }
        default: break
        }
    }

    /// The performance pads (hot cues, beat loops, beat jumps) and the loop buttons.
    private func performPadsAndLoops(_ input: ControlInput, on deck: Deck) {
        guard input.pressed else { return }
        switch input.action {
        case .hotCue: deck.triggerHotCue(input.index)
        case .hotCueDelete: deck.deleteHotCue(input.index)
        case .beatLoop: deck.autoLoop(beats: FLX10Mapping.beatLoopSizes[input.index % 8])
        case .beatJump: deck.beatJump(FLX10Mapping.beatJumps[input.index % 8])
        case .loopIn: deck.loopIn()
        case .loopOut: deck.loopOut()
        case .reloopExit: deck.reloopExit()
        case .autoLoop: deck.fourBeatLoopOrExit()
        case .loopHalve: deck.resizeLoop(by: 0.5)
        case .loopDouble: deck.resizeLoop(by: 2)
        default: break
        }
    }

    /// The channel's knobs, fader and CUE, the crossfader and MASTER CUE.
    private func performMixer(_ input: ControlInput, on deck: Deck) {
        switch input.action {
        case .trim: deck.trim = input.value
        case .eqHigh: deck.eqHigh = input.value
        case .eqMid: deck.eqMid = input.value
        case .eqLow: deck.eqLow = input.value
        case .filter: deck.filter = input.value
        case .fader: deck.fader = input.value
        case .headphoneCue: if input.pressed { deck.headphoneCue.toggle() }
        case .crossfader: crossfader = input.value
        case .crossfaderAssign:
            // The switch's three positions, left to right.
            if input.pressed { deck.crossfaderAssign = [.sideA, .thru, .sideB][input.index % 3] }
        case .masterCue: if input.pressed { masterCue.toggle() }
        default: break
        }
    }

    /// The rotary selector: browsing, its push, and zooming with SHIFT.
    private func performBrowser(_ input: ControlInput) {
        switch input.action {
        case .browse:
            if browserFocus == .playlists {
                movePlaylistSelection(input.relativeSteps)
            } else {
                moveTrackSelection(input.relativeSteps)
            }
        case .browsePlaylists: movePlaylistSelection(input.relativeSteps)
        case .waveformZoom: zoomWaveforms(steps: input.relativeSteps)
        case .browsePress:
            if input.pressed { browserFocus = browserFocus == .tracks ? .playlists : .tracks }
        default: break
        }
    }

    /// The stem pads and FX Part Select.
    private func performStemsAndParts(_ input: ControlInput, on deck: Deck) {
        guard input.pressed else { return }
        switch input.action {
        case .stemToggle:
            guard let kind = StemKind(rawValue: input.index) else { return }
            if kind == .other {
                // The FLX10's INST button: everything but drums and vocals.
                let active = !deck.stemActive[StemKind.other.rawValue]
                deck.setStem(.other, active: active)
                deck.setStem(.bass, active: active)
            } else {
                deck.toggleStem(kind)
            }
        case .fxPartSelect:
            if let part = FXPart(rawValue: input.index) { toggleFXPart(part) }
        case .fxPartSolo:
            if let part = FXPart(rawValue: input.index) { soloFXPart(part) }
        default: break
        }
    }

    /// The Sound Color FX buttons and the COLOR parameter knob.
    private func performColorFX(_ input: ControlInput) {
        switch input.action {
        case .colorFXSelect:
            // The FLX10 keeps the state: 7F when a button lights, 00 when it goes out.
            if let type = ColorFXType(rawValue: input.index) {
                if input.pressed {
                    settings.colorFXType = type
                    colorFXOn = true
                } else if settings.colorFXType == type {
                    colorFXOn = false
                }
            }
        case .colorFXParameter: settings.colorFXParameter = input.value
        default: break
        }
    }

    /// The Beat FX section.
    private func performBeatFX(_ input: ControlInput) {
        let pressed = input.pressed
        switch input.action {
        case .beatFXOn: if beatFXOn != pressed { setBeatFX(on: pressed) }
        case .beatFXSelect: if pressed { stepBeatFXType(1) }
        case .beatFXType:
            if pressed, let type = BeatFXType(rawValue: input.index) { selectBeatFX(type) }
        case .beatFXSelectKnob:
            // A selector knob sending one CC: values 0…13 are positions; anything
            // larger is treated as a 0…127 sweep across the 14 effects.
            let position = Int(input.data)
            let count = BeatFXType.allCases.count
            let index = position < count ? position : min(count - 1, position * count / 128)
            if let type = BeatFXType(rawValue: index) { selectBeatFX(type) }
        case .beatFXTap: if pressed { tapBeatFX() }
        case .beatFXAuto: if pressed { beatFXAuto() }
        case .beatFXBeatDown: if pressed { stepBeatFXBeats(-1) }
        case .beatFXBeatUp: if pressed { stepBeatFXBeats(1) }
        case .beatFXLevel: setBeatFXLevel(input.value)
        case .beatFXTarget:
            if pressed, let target = BeatFXTarget(rawValue: input.index) { setBeatFXTarget(target) }
        default: break
        }
    }

    /// Moves the selected track up (negative) or down (positive) in the list.
    func moveTrackSelection(_ delta: Int) {
        let tracks = currentTracks
        guard !tracks.isEmpty else { return }
        let current = tracks.firstIndex { $0.id == selectedTrackID } ?? -1
        let next = max(0, min(tracks.count - 1, current + delta))
        selectedTrackID = tracks[next].id
    }

    /// Moves the selection in the sidebar (Collection, then the playlists).
    func movePlaylistSelection(_ delta: Int) {
        let ids = [Self.collectionID] + library.flattenedPlaylists.map(\.id)
        let current = ids.firstIndex { $0 == sidebarSelection } ?? 0
        sidebarSelection = ids[max(0, min(ids.count - 1, current + delta))]
    }

    /// Waits for the next control moved on the controller and assigns it to
    /// `binding` (MIDI learn). `nil` cancels.
    func startLearning(_ binding: ControlBinding?) {
        learning = binding
        controller.learnTarget = binding
    }

    /// Forgets every learned control and goes back to the FLX10's own mapping.
    func resetMapping() {
        controller.resetBindings()
        bindingsVersion += 1
    }

    /// Adds a message to the MIDI monitor in Settings (the latest 60).
    func logMIDI(_ message: MIDIMessage, _ binding: ControlBinding?) {
        guard monitorEnabled else { return }
        midiLog.insert(MIDILogEntry(message: message, binding: binding), at: 0)
        let kept = 60  // the monitor's length, a choice (see the doc comment)
        if midiLog.count > kept { midiLog.removeLast(midiLog.count - kept) }
    }

    /// Sets the controller's lights from the app's state. Runs every tick; the
    /// controller only sends lights that changed.
    func updateLEDs() {
        guard controllerConnected else { return }
        // One clock for every blinking light, so they blink together.
        let now = ProcessInfo.processInfo.systemUptime
        updateFXLEDs()
        for deck in decks {
            updateTransportLEDs(deck, now: now)
            updatePadLEDs(deck)
            for kind in StemKind.allCases {
                controller.setLED(
                    ControlBinding(action: .stemToggle, deck: deck.id, index: kind.rawValue),
                    on: deck.stemsReady && deck.stemActive[kind.rawValue],
                )
            }
            if deck.id < 4 {
                FLX10DeckIndicators.update(deck: deck, index: deck.id, controller: controller)
                FLX10JogDisplay.update(
                    deck: deck,
                    index: deck.id,
                    controller: controller,
                    hidScreens: screens.isConnected,
                )
                updateJogScreen(deck)
            }
        }
    }

    /// The Beat FX ON/OFF, Sound Color FX, MASTER CUE and FX Part Select lights.
    private func updateFXLEDs() {
        controller.setLED(ControlBinding(action: .beatFXOn, deck: 0, index: 0), on: beatFXOn)
        for type in ColorFXType.allCases {
            controller.setLED(
                ControlBinding(action: .colorFXSelect, deck: 0, index: type.rawValue),
                on: colorFXOn && settings.colorFXType == type,
            )
        }
        // MASTER CUE has two bindings (with and without SHIFT); both light.
        for index in 0..<2 {
            controller.setLED(ControlBinding(action: .masterCue, deck: 0, index: index), on: masterCue)
        }
        for part in FXPart.allCases {
            controller.setLED(
                ControlBinding(action: .fxPartSelect, deck: 0, index: part.rawValue),
                on: fxParts.contains(part),
            )
        }
    }

    /// A deck's PLAY, CUE, SYNC, key lock, QUANTIZE, headphones CUE and RELOOP lights.
    /// PLAY and CUE are as on CDJs (see TransportLight); the SHIFT layer
    /// (Stutter, track start) shows the same lights while SHIFT is held.
    private func updateTransportLEDs(_ deck: Deck, now: TimeInterval) {
        let atEnd = deck.isAtEnd
        let play = TransportLight.play(
            loaded: deck.isLoaded,
            playing: deck.isPlaying,
            previewing: deck.cuePreviewing,
            atEnd: atEnd,
        ).value(at: now)
        let cue = TransportLight.cue(
            loaded: deck.isLoaded,
            playing: deck.isPlaying,
            previewing: deck.cuePreviewing,
            scratching: deck.isScratching,
            atCue: deck.isAtCue,
            atEnd: atEnd,
        ).value(at: now)
        controller.setLED(ControlBinding(action: .play, deck: deck.id, index: 0), value: play)
        controller.setLED(ControlBinding(action: .playStutter, deck: deck.id, index: 0), value: play)
        controller.setLED(ControlBinding(action: .cue, deck: deck.id, index: 0), value: cue)
        controller.setLED(ControlBinding(action: .jumpToStart, deck: deck.id, index: 0), value: cue)
        controller.setLED(ControlBinding(action: .sync, deck: deck.id, index: 0), on: deck.syncEnabled)
        controller.setLED(ControlBinding(action: .keyLock, deck: deck.id, index: 0), on: deck.keyLock)
        controller.setLED(ControlBinding(action: .quantize, deck: deck.id, index: 0), on: deck.quantize)
        controller.setLED(
            ControlBinding(action: .headphoneCue, deck: deck.id, index: 0),
            on: deck.headphoneCue,
        )
        controller.setLED(
            ControlBinding(action: .reloopExit, deck: deck.id, index: 0),
            on: deck.loopActive,
        )
    }

    /// A deck's eight pads in each pad mode: hot cues in the cue's colour (empty
    /// pads dark), beat loops orange with the running loop's size white, beat
    /// jumps azure.
    private func updatePadLEDs(_ deck: Deck) {
        for slot in 0..<8 {
            let color = deck.hotCues[slot].map { FLX10PadColor.number(for: $0.color) } ?? FLX10PadColor.off
            controller.setLED(ControlBinding(action: .hotCue, deck: deck.id, index: slot), value: color)
            let size = FLX10Mapping.beatLoopSizes[slot]
            let looping = deck.loopActive && abs(deck.loopBeats - size) < 0.001
            controller.setLED(
                ControlBinding(action: .beatLoop, deck: deck.id, index: slot),
                value: deck.isLoaded
                    ? (looping ? FLX10PadColor.white : FLX10PadColor.orange) : FLX10PadColor.off,
            )
            controller.setLED(
                ControlBinding(action: .beatJump, deck: deck.id, index: slot),
                value: deck.isLoaded ? FLX10PadColor.azure : FLX10PadColor.off,
            )
        }
    }
}
