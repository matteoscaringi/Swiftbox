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

    let voices: [DeckVoice]
    let midi: MIDIManager

    // Settings mirrored for the MIDI thread.
    var vinylMode = true
    var jogTicksPerRevolution: Double = 2048
    var learnTarget: ControlBinding?
    var calibratingJog = false
    var calibrationTicks: Double = 0

    var onAction: ((ControlBinding, Double, MIDIMessage) -> Void)?
    var onLearned: ((ControlBinding, MIDIAddress) -> Void)?
    var onMonitor: ((MIDIMessage, ControlBinding?) -> Void)?

    private static let overridesKey = "midiBindingOverrides"

    init(voices: [DeckVoice], midi: MIDIManager) {
        self.voices = voices
        self.midi = midi
        loadBindings()
    }

    // MARK: Bindings

    func loadBindings() {
        var map = FLX10Mapping.defaults()
        if let data = UserDefaults.standard.data(forKey: Self.overridesKey),
           let overrides = try? JSONDecoder().decode([String: MIDIAddress].self, from: data) {
            for binding in map.keys {
                if let address = overrides[binding.id] { map[binding] = address }
            }
        }
        install(map)
    }

    func assign(_ address: MIDIAddress, to binding: ControlBinding) {
        var map = lock.withLock { bindings }
        for (other, existing) in map where existing == address && other != binding {
            map[other] = MIDIAddress.unassigned(127) // unassign the old one
        }
        map[binding] = address
        install(map)
        saveOverrides()
    }

    func resetBindings() {
        UserDefaults.standard.removeObject(forKey: Self.overridesKey)
        install(FLX10Mapping.defaults())
    }

    private func install(_ map: [ControlBinding: MIDIAddress]) {
        var reverse: [MIDIAddress: ControlBinding] = [:]
        for (binding, address) in map where !address.isUnassigned { reverse[address] = binding }
        lock.withLock {
            bindings = map
            lookup = reverse
            ledCache.removeAll()
        }
    }

    private func saveOverrides() {
        let defaults = FLX10Mapping.defaults()
        var overrides: [String: MIDIAddress] = [:]
        for (binding, address) in lock.withLock({ bindings }) where defaults[binding] != address {
            overrides[binding.id] = address
        }
        if let data = try? JSONEncoder().encode(overrides) {
            UserDefaults.standard.set(data, forKey: Self.overridesKey)
        }
    }

    func address(for binding: ControlBinding) -> MIDIAddress? {
        lock.withLock { bindings[binding] }
    }

    // MARK: Input (CoreMIDI thread)

    func handle(_ message: MIDIMessage) {
        guard message.isNote || message.isCC else { return }
        let address = MIDIAddress(message)

        if let target = learnTarget, message.isCC || message.isPress {
            learnTarget = nil
            DispatchQueue.main.async { self.onLearned?(target, address) }
            return
        }

        var binding = lock.withLock { lookup[address] }
        var value = Double(message.data2) / 127

        // 14-bit LSB (CC n + 0x20) refines the matching MSB control.
        if binding == nil, message.isCC, message.data1 >= 0x20, message.data1 < 0x40 {
            let msbAddress = MIDIAddress(kind: .cc, channel: message.channel, number: message.data1 - 0x20)
            if let msbBinding = lock.withLock({ lookup[msbAddress] }), msbBinding.action.isHighResolution {
                let msb = lock.withLock { msbValues[msbAddress] } ?? 0
                binding = msbBinding
                value = Double(Int(msb) << 7 | Int(message.data2)) / 16383
            }
        } else if let b = binding, b.action.isHighResolution {
            lock.withLock { msbValues[address] = message.data2 }
        }

        DispatchQueue.main.async { self.onMonitor?(message, binding) }
        guard let binding else { return }

        if handleJog(binding, message) { return }
        DispatchQueue.main.async { self.onAction?(binding, value, message) }
    }

    private func handleJog(_ binding: ControlBinding, _ message: MIDIMessage) -> Bool {
        guard binding.deck < voices.count else { return false }
        let voice = voices[binding.deck]
        let ticks = Double(Int(message.data2) - 64)
        let secondsPerTick = (60.0 / 33.333) / max(64, jogTicksPerRevolution)

        switch binding.action {
        case .jogTouch:
            voice.jogTouch(message.isPress, vinylMode: vinylMode)
            return true
        case .jogScratch, .jogNudge:
            if calibratingJog { calibrationTicks += ticks; return true }
            if voice.scratching {
                voice.jogScratch(seconds: ticks * secondsPerTick)
            } else {
                voice.jogNudge(ticks: ticks, searchSecondsPerTick: secondsPerTick)
            }
            return true
        case .jogSearch:
            voice.jogNudge(ticks: ticks * 8, searchSecondsPerTick: secondsPerTick * 8)
            if voice.playing { voice.seek(seconds: voice.seconds + ticks * secondsPerTick * 8) }
            return true
        default:
            return false
        }
    }

    // MARK: LED feedback (main thread)

    func setLED(_ binding: ControlBinding, on: Bool) {
        guard let address = address(for: binding), address.kind == .note, !address.isUnassigned else { return }
        let value: UInt8 = on ? 0x7F : 0x00
        let changed = lock.withLock { () -> Bool in
            if ledCache[address] == value { return false }
            ledCache[address] = value
            return true
        }
        if changed {
            midi.send(MIDIMessage(status: 0x90 | address.channel, data1: address.number, data2: value))
        }
    }

    func resendLEDs() {
        lock.withLock { ledCache.removeAll() }
    }
}
