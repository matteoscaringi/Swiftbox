import CoreMIDI
import Foundation

struct MIDIMessage: Hashable, Sendable {
    var status: UInt8
    var data1: UInt8
    var data2: UInt8

    var channel: UInt8 { status & 0x0F }
    var kind: UInt8 { status & 0xF0 }
    var isNote: Bool { kind == 0x90 || kind == 0x80 }
    var isCC: Bool { kind == 0xB0 }
    /// Note-on with velocity > 0.
    var isPress: Bool { kind == 0x90 && data2 > 0 }

    var text: String {
        let type = isNote ? "Note" : isCC ? "CC" : String(format: "0x%02X", kind)
        return String(format: "%@  ch %d  #0x%02X  val %d", type, Int(channel) + 1, data1, data2)
    }
}

/// CoreMIDI input/output. Listens to every MIDI source and sends LED feedback to
/// controllers whose name contains "FLX10" (or "DDJ").
final class MIDIManager: @unchecked Sendable {
    private var client = MIDIClientRef()
    private var inputPort = MIDIPortRef()
    private var outputPort = MIDIPortRef()
    private var connectedSources: [MIDIEndpointRef] = []
    private var destinations: [MIDIEndpointRef] = []
    private let lock = UnfairLock()

    /// Called on the CoreMIDI thread for every channel message.
    var onMessage: ((MIDIMessage) -> Void)?
    /// Called on the main thread with (input names, controller connected).
    var onDevicesChanged: (([String], Bool) -> Void)?

    func start() {
        MIDIClientCreateWithBlock("Swiftbox" as CFString, &client) { [weak self] notification in
            if notification.pointee.messageID == .msgSetupChanged {
                DispatchQueue.main.async { self?.rescan() }
            }
        }
        MIDIInputPortCreateWithProtocol(client, "Swiftbox In" as CFString, ._1_0, &inputPort) { [weak self] list, _ in
            self?.receive(list)
        }
        MIDIOutputPortCreate(client, "Swiftbox Out" as CFString, &outputPort)
        rescan()
    }

    func rescan() {
        for source in connectedSources { MIDIPortDisconnectSource(inputPort, source) }
        connectedSources.removeAll()

        var names: [String] = []
        var controllerFound = false
        for index in 0..<MIDIGetNumberOfSources() {
            let source = MIDIGetSource(index)
            let name = Self.name(of: source)
            guard !name.localizedCaseInsensitiveContains("Swiftbox") else { continue }
            if MIDIPortConnectSource(inputPort, source, nil) == noErr {
                connectedSources.append(source)
                names.append(name)
                if Self.isController(name) { controllerFound = true }
            }
        }

        var newDestinations: [MIDIEndpointRef] = []
        for index in 0..<MIDIGetNumberOfDestinations() {
            let destination = MIDIGetDestination(index)
            if Self.isController(Self.name(of: destination)) { newDestinations.append(destination) }
        }
        lock.withLock { destinations = newDestinations }
        onDevicesChanged?(names, controllerFound)
    }

    func send(_ message: MIDIMessage) {
        let targets = lock.withLock { destinations }
        guard !targets.isEmpty else { return }
        var list = MIDIEventList()
        let packet = MIDIEventListInit(&list, ._1_0)
        var word: UInt32 = 0x2000_0000 | UInt32(message.status) << 16 | UInt32(message.data1) << 8 | UInt32(message.data2)
        _ = MIDIEventListAdd(&list, MemoryLayout<MIDIEventList>.size, packet, 0, 1, &word)
        for destination in targets { MIDISendEventList(outputPort, destination, &list) }
    }

    private func receive(_ list: UnsafePointer<MIDIEventList>) {
        guard let handler = onMessage else { return }
        for packet in list.unsafeSequence() {
            let count = Int(packet.pointee.wordCount)
            withUnsafeBytes(of: packet.pointee.words) { raw in
                let words = raw.bindMemory(to: UInt32.self)
                var i = 0
                while i < count && i < words.count {
                    let word = words[i]
                    let type = Int(word >> 28)
                    if type == 0x2 {
                        handler(MIDIMessage(status: UInt8((word >> 16) & 0xFF),
                                            data1: UInt8((word >> 8) & 0x7F),
                                            data2: UInt8(word & 0x7F)))
                    }
                    let sizes = [1, 1, 1, 2, 2, 4, 1, 1, 2, 2, 2, 3, 3, 4, 4, 4]
                    i += sizes[type]
                }
            }
        }
    }

    static func isController(_ name: String) -> Bool {
        let n = name.uppercased()
        return n.contains("FLX10") || n.contains("FLX-10") || n.contains("DDJ")
    }

    private static func name(of endpoint: MIDIEndpointRef) -> String {
        var value: Unmanaged<CFString>?
        guard MIDIObjectGetStringProperty(endpoint, kMIDIPropertyDisplayName, &value) == noErr, let value else { return "MIDI" }
        return value.takeRetainedValue() as String
    }
}
