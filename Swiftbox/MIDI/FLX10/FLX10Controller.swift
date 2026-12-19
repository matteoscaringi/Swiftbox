import Foundation

/// Turns DDJ-FLX10 MIDI into deck actions and sends LED feedback.
///
/// Jog wheels are handled straight on the MIDI thread (they talk to the real-time
/// voice) so scratching never waits on the UI. Everything else hops to the main actor.
final class FLX10Controller: @unchecked Sendable {
    private let lock = UnfairLock()
    private var lookup: [MIDIAddress: ControlBinding] = [:]
    private(set) var bindings: [ControlBinding: MIDIAddress] = [:]
    private var msbValues: [MIDIAddress: UInt8] = [:]
    private var ledCache: [MIDIAddress: UInt8] = [:]
    /// The FLX10 echoes the FX PART SELECT lights back as if the buttons were
    /// pressed: when Swiftbox lights one, the same value comes straight back.
    /// Messages that repeat what was just sent to such a button are ignored.
    private var echoes: [MIDIAddress: (value: UInt8, time: UInt64)] = [:]
    private static let echoWindow: UInt64 = 250_000_000  // 250 ms
    /// Until this time (uptime ns), only position controls are applied: the
    /// controller is answering the position request with its knobs, faders
    /// and switches, and with button states that mustn't count as presses.
    private var positionSyncUntil: UInt64 = 0
    /// Last value sent per (status, data 1), for displays and colour LEDs.
    private var rawCache: [UInt16: UInt8] = [:]

    /// The decks' playback, which the jog wheels drive directly (no main-thread delay).
    let voices: [DeckVoice]
    /// MIDI in and out.
    let midi: MIDIManager

    // Settings mirrored for the MIDI thread.
    /// Touching the jog top scratches (from Settings).
    var vinylMode = true
    /// How many steps the jog wheel sends a turn (from Settings).
    var jogTicksPerRevolution: Double = 2048
    /// The control waiting for MIDI learn: the next control moved is assigned to it.
    var learnTarget: ControlBinding?
    /// Counting jog steps to calibrate the jog's resolution (Settings › Controller).
    var calibratingJog = false
    /// The jog steps counted while calibrating.
    var calibrationTicks: Double = 0

    /// Called on the main thread for every control (except the jogs), with its
    /// position 0…1 and the message.
    var onAction: ((ControlBinding, Double, MIDIMessage) -> Void)?
    /// Called on the main thread when MIDI learn has caught a control.
    var onLearned: ((ControlBinding, MIDIAddress) -> Void)?
    /// Called on the main thread with every message, for the MIDI monitor.
    var onMonitor: ((MIDIMessage, ControlBinding?) -> Void)?

    private static let overridesKey = "midiBindingOverrides"

    /// The controller, driving these decks' audio for the jog wheels directly.
    init(voices: [DeckVoice], midi: MIDIManager) {
        self.voices = voices
        self.midi = midi
        loadBindings()
    }

    // MARK: - Bindings

    /// The FLX10's mapping, with the controls the user re-learned on top.
    func loadBindings() {
        var map = FLX10Mapping.defaults()
        if let data = UserDefaults.standard.data(forKey: Self.overridesKey),
            // Unreadable overrides fall back to the default mapping.
            let overrides = try? JSONDecoder().decode([String: MIDIAddress].self, from: data)
        {
            for binding in map.keys {
                if let address = overrides[binding.id] { map[binding] = address }
            }
        }
        install(map)
    }

    /// MIDI learn: `binding` now answers to `address`, and anything that had that
    /// address loses it. Saved in `UserDefaults`.
    func assign(_ address: MIDIAddress, to binding: ControlBinding) {
        var map = lock.withLock { bindings }
        for (other, existing) in map where existing == address && other != binding {
            map[other] = MIDIAddress.unassigned(127)  // unassign the old one
        }
        map[binding] = address
        install(map)
        saveOverrides()
    }

    /// Forgets every learned control.
    func resetBindings() {
        UserDefaults.standard.removeObject(forKey: Self.overridesKey)
        install(FLX10Mapping.defaults())
    }

    /// Makes `map` the bindings in use, with the reverse map that input lookups use.
    private func install(_ map: [ControlBinding: MIDIAddress]) {
        var reverse: [MIDIAddress: ControlBinding] = [:]
        for (binding, address) in map where !address.isUnassigned { reverse[address] = binding }
        lock.withLock {
            bindings = map
            lookup = reverse
            ledCache.removeAll()
        }
    }

    /// Saves the bindings that differ from `FLX10Mapping.defaults()` (MIDI learn).
    private func saveOverrides() {
        let defaults = FLX10Mapping.defaults()
        var overrides: [String: MIDIAddress] = [:]
        for (binding, address) in lock.withLock({ bindings }) where defaults[binding] != address {
            overrides[binding.id] = address
        }
        // Encoding a dictionary of plain values can't fail.
        if let data = try? JSONEncoder().encode(overrides) {
            UserDefaults.standard.set(data, forKey: Self.overridesKey)
        }
    }

    /// The MIDI address `binding` answers to.
    func address(for binding: ControlBinding) -> MIDIAddress? {
        lock.withLock { bindings[binding] }
    }

    // MARK: - Input (CoreMIDI thread)

    /// Every MIDI message from the controller (CoreMIDI's thread). The jog wheels
    /// go straight to the decks' audio; everything else goes to the main thread
    /// through `onAction`.
    func handle(_ message: MIDIMessage) {
        guard message.isNote || message.isCC else { return }
        let address = MIDIAddress(message)

        if let target = learnTarget, message.isCC || message.isPress {
            learnTarget = nil
            DispatchQueue.main.async { self.onLearned?(target, address) }
            return
        }

        let ownBinding = lock.withLock { lookup[address] }
        let refined = ownBinding == nil ? highResolutionControl(refinedBy: message) : nil
        let syncing = DispatchTime.now().uptimeNanoseconds < lock.withLock({ positionSyncUntil })
        if syncing && ownBinding?.action.isPosition != true && refined == nil {
            // While syncing positions, only knobs, faders and switches count.
            monitor(message, nil)
            return
        }
        if message.isNote, ownBinding?.action.echoesLight == true, isEchoOfLight(message, at: address) {
            monitor(message, nil)
            return
        }

        var binding = ownBinding
        var value = Double(message.data2) / 127  // 7-bit: 0…127 → 0…1
        if let refined {
            let msbValue = lock.withLock { msbValues[refined.msbAddress] } ?? 0
            binding = refined.binding
            value = Double(Int(msbValue) << 7 | Int(message.data2)) / 16383  // 14-bit: 0…16383 → 0…1
        } else if ownBinding?.action.isHighResolution == true {
            lock.withLock { msbValues[address] = message.data2 }
        }

        // Hand fixed copies to the main thread, not the variables above.
        let resolved = binding
        let resolvedValue = value
        monitor(message, resolved)
        guard let resolved else { return }

        if handleJog(resolved, message) { return }
        DispatchQueue.main.async { self.onAction?(resolved, resolvedValue, message) }
    }

    /// For a CC that is a 14-bit LSB (CC n + 0x20, so 0x20–0x3F): the
    /// high-resolution knob or fader it refines, and that control's MSB address.
    private func highResolutionControl(
        refinedBy message: MIDIMessage
    ) -> (binding: ControlBinding, msbAddress: MIDIAddress)? {
        guard message.isCC, message.data1 >= 0x20, message.data1 < 0x40 else { return nil }
        let msbAddress = MIDIAddress(kind: .cc, channel: message.channel, number: message.data1 - 0x20)
        guard let binding = lock.withLock({ lookup[msbAddress] }), binding.action.isHighResolution else {
            return nil
        }
        return (binding, msbAddress)
    }

    /// Whether a note is the FLX10 echoing a light Swiftbox just set (within
    /// `echoWindow`), not a press. An echo is only matched once.
    private func isEchoOfLight(_ message: MIDIMessage, at address: MIDIAddress) -> Bool {
        let now = DispatchTime.now().uptimeNanoseconds
        return lock.withLock {
            guard let sent = echoes[address], sent.value == message.data2,
                now &- sent.time < Self.echoWindow
            else { return false }
            echoes[address] = nil
            return true
        }
    }

    /// Shows a message in Settings' MIDI monitor, with the control it was bound to.
    private func monitor(_ message: MIDIMessage, _ binding: ControlBinding?) {
        DispatchQueue.main.async { self.onMonitor?(message, binding) }
    }

    /// Turns a jog message into scratch, pitch bend or calibration ticks.
    /// Returns false when the message isn't a jog's or the deck doesn't exist.
    private func handleJog(_ binding: ControlBinding, _ message: MIDIMessage) -> Bool {
        guard binding.deck < voices.count else { return false }
        let voice = voices[binding.deck]
        // Jogs send 64 ± the steps moved since the last message.
        let ticks = Double(Int(message.data2) - 64)
        let ticksPerTurn = max(64, jogTicksPerRevolution)
        // One turn of the platter is one turn of a record at 33⅓ rpm: 1.8 s.
        let secondsPerTick = (60.0 / 33.333) / ticksPerTurn

        switch binding.action {
        case .jogTouch:
            voice.jogTouch(message.isPress, vinylMode: vinylMode)
            return true
        case .jogScratch, .jogNudge:
            if calibratingJog {
                calibrationTicks += ticks
                return true
            }
            if voice.scratching {
                voice.jogScratch(seconds: ticks * secondsPerTick, turns: ticks / ticksPerTurn)
            } else if binding.action == .jogScratch {
                voice.jogScratch(seconds: ticks * secondsPerTick, turns: ticks / ticksPerTurn)
            } else {
                voice.jogNudge(turns: ticks / ticksPerTurn, searchSeconds: ticks * secondsPerTick)
            }
            return true
        case .jogSearch:
            voice.jogNudge(turns: 0, searchSeconds: ticks * secondsPerTick * 8)
            if voice.playing { voice.seek(seconds: voice.seconds + ticks * secondsPerTick * 8) }
            return true
        default:
            return false
        }
    }

    // MARK: - LED feedback (main thread)

    /// Turns a button's light on or off.
    func setLED(_ binding: ControlBinding, on: Bool) {
        setLED(binding, value: on ? 0x7F : 0x00)
    }

    /// Lights a button with a value: 0x7F/0x00 for on/off, or a colour number
    /// (1–127) for the FLX10's RGB pads.
    func setLED(_ binding: ControlBinding, value: UInt8) {
        guard let address = address(for: binding), address.kind == .note, !address.isUnassigned else {
            return
        }
        let changed = lock.withLock { () -> Bool in
            if ledCache[address] == value { return false }
            ledCache[address] = value
            return true
        }
        if changed {
            if binding.action.echoesLight {
                let now = DispatchTime.now().uptimeNanoseconds
                lock.withLock { echoes[address] = (value, now) }
            }
            midi.send(MIDIMessage(status: 0x90 | address.channel, data1: address.number, data2: value))
        }
    }

    /// Sends these lights again on the next update, whatever was sent before:
    /// the controller may have changed them itself while a button was pressed.
    func forgetLEDs(_ bindings: [ControlBinding]) {
        let addresses = bindings.compactMap { address(for: $0) }
        lock.withLock {
            for address in addresses { ledCache[address] = nil }
        }
    }

    #if DEBUG
        /// The value last sent for a status and data 1 (DEBUG tests).
        func debugRaw(status: UInt8, _ data1: UInt8) -> UInt8? {
            lock.withLock { rawCache[UInt16(status) << 8 | UInt16(data1)] }
        }

        /// The value last sent to a light (DEBUG tests).
        func debugLED(_ binding: ControlBinding) -> UInt8? {
            guard let address = address(for: binding) else { return nil }
            return lock.withLock { ledCache[address] }
        }
    #endif

    /// Asks the FLX10 where all its knobs, faders and switches are (AlphaTheta
    /// SysEx 03 01). It answers at once, so Swiftbox matches the hardware
    /// instead of assuming defaults until each control moves.
    func requestPositions() {
        lock.withLock { positionSyncUntil = DispatchTime.now().uptimeNanoseconds + 1_000_000_000 }
        midi.sendSysEx([0xF0, 0x00, 0x40, 0x05, 0x00, 0x00, 0x04, 0x01, 0x00, 0x03, 0x01, 0xF7])
    }

    /// Sends every light again on the next update (after the controller reconnects).
    func resendLEDs() {
        lock.withLock {
            ledCache.removeAll()
            rawCache.removeAll()
        }
    }

    /// Sends a message unless the same value went out last time for this
    /// status and data 1.
    func send(status: UInt8, _ data1: UInt8, _ data2: UInt8, force: Bool = false) {
        let key = UInt16(status) << 8 | UInt16(data1)
        let changed = lock.withLock { () -> Bool in
            if !force, rawCache[key] == data2 { return false }
            rawCache[key] = data2
            return true
        }
        if changed { midi.send(MIDIMessage(status: status, data1: data1, data2: data2)) }
    }

    /// A 14-bit value as CC `msb` and CC `msb + 0x20`; both go out when it changes.
    func send14(channel: UInt8, msb: UInt8, _ value: Int) {
        let clamped = max(0, min(0x3FFF, value))
        let mostSignificant = UInt8(clamped >> 7)
        let leastSignificant = UInt8(clamped & 0x7F)
        let status = 0xB0 | channel
        let key = UInt16(status) << 8 | UInt16(msb)
        let lsbKey = UInt16(status) << 8 | UInt16(msb + 0x20)
        let changed = lock.withLock { () -> Bool in
            if rawCache[key] == mostSignificant, rawCache[lsbKey] == leastSignificant { return false }
            rawCache[key] = mostSignificant
            rawCache[lsbKey] = leastSignificant
            return true
        }
        if changed {
            midi.send(MIDIMessage(status: status, data1: msb, data2: mostSignificant))
            midi.send(MIDIMessage(status: status, data1: msb + 0x20, data2: leastSignificant))
        }
    }
}
