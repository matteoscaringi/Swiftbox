import CoreMIDI
import Foundation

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

    // MARK: - Connecting

    /// Connects to CoreMIDI and to every MIDI source, and keeps doing so as
    /// devices come and go. Throws when CoreMIDI refuses the client or a port.
    func start() throws {
        let clientStatus = MIDIClientCreateWithBlock("Swiftbox" as CFString, &client) {
            [weak self] notification in
            guard notification.pointee.messageID == .msgSetupChanged, let manager = self else { return }
            DispatchQueue.main.async { manager.rescan() }
        }
        try SystemStatusError.check(clientStatus, "Connecting to CoreMIDI")
        let inputStatus = MIDIInputPortCreateWithProtocol(
            client,
            "Swiftbox In" as CFString,
            ._1_0,
            &inputPort,
        ) {
            [weak self] list, _ in
            self?.receive(list)
        }
        try SystemStatusError.check(inputStatus, "Opening the MIDI input")
        try SystemStatusError.check(
            MIDIOutputPortCreate(client, "Swiftbox Out" as CFString, &outputPort),
            "Opening the MIDI output",
        )
        rescan()
    }

    /// Connects to the sources and destinations there are now.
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

    // MARK: - Sending

    /// Sends a System Exclusive message (F0 … F7) to the controller.
    func sendSysEx(_ bytes: [UInt8]) {
        let targets = lock.withLock { destinations }
        for destination in targets {
            let data = UnsafeMutablePointer<UInt8>.allocate(capacity: bytes.count)
            data.initialize(from: bytes, count: bytes.count)
            let request = UnsafeMutablePointer<MIDISysexSendRequest>.allocate(capacity: 1)
            request.initialize(
                to: MIDISysexSendRequest(
                    destination: destination,
                    data: UnsafePointer(data),
                    bytesToSend: UInt32(bytes.count),
                    complete: false,
                    reserved: (0, 0, 0),
                    completionProc: { request in
                        // CoreMIDI is done: free the bytes (from where they began, as
                        // CoreMIDI moves `data` along while it sends) and the request.
                        request.pointee.completionRefCon?.assumingMemoryBound(to: UInt8.self).deallocate()
                        request.deinitialize(count: 1).deallocate()
                    },
                    completionRefCon: UnsafeMutableRawPointer(data),
                )
            )
            if MIDISendSysex(request) != noErr {
                data.deallocate()
                request.deinitialize(count: 1).deallocate()
            }
        }
    }

    /// Sends a message to the controller.
    func send(_ message: MIDIMessage) {
        let targets = lock.withLock { destinations }
        guard !targets.isEmpty else { return }
        var list = MIDIEventList()
        let packet = MIDIEventListInit(&list, ._1_0)
        var word: UInt32 =
            0x2000_0000 | UInt32(message.status) << 16 | UInt32(message.data1) << 8 | UInt32(message.data2)
        // One word always fits in an empty list, so adding it can't fail.
        _ = MIDIEventListAdd(&list, MemoryLayout<MIDIEventList>.size, packet, 0, 1, &word)
        // A send only fails when the controller has just gone; when it comes back,
        // AppState calls `resendLEDs()`, which sends every light again.
        for destination in targets { MIDISendEventList(outputPort, destination, &list) }
    }

    // MARK: - Receiving

    /// Splits a CoreMIDI event list into MIDI 1.0 messages and hands each to
    /// `onMessage`. Called on CoreMIDI's thread.
    private func receive(_ list: UnsafePointer<MIDIEventList>) {
        guard let handler = onMessage else { return }
        for packet in list.unsafeSequence() {
            let count = Int(packet.pointee.wordCount)
            withUnsafeBytes(of: packet.pointee.words) { wordBytes in
                let words = wordBytes.bindMemory(to: UInt32.self)
                var wordIndex = 0
                while wordIndex < count && wordIndex < words.count {
                    let word = words[wordIndex]
                    let messageType = Int(word >> 28)
                    // Type 2: a MIDI 1.0 channel voice message (status, data 1, data 2).
                    if messageType == 0x2 {
                        handler(
                            MIDIMessage(
                                status: UInt8((word >> 16) & 0xFF),
                                data1: UInt8((word >> 8) & 0x7F),
                                data2: UInt8(word & 0x7F),
                            )
                        )
                    }
                    wordIndex += Self.universalPacketWords[messageType]
                }
            }
        }
    }

    /// How many 32-bit words a Universal MIDI Packet of each message type
    /// (0x0–0xF) takes, from the MIDI 2.0 UMP specification.
    private static let universalPacketWords = [1, 1, 1, 2, 2, 4, 1, 1, 2, 2, 2, 3, 3, 4, 4, 4]

    // MARK: - Endpoints

    /// Whether a MIDI device's name is the FLX10's.
    static func isController(_ name: String) -> Bool {
        let upperName = name.uppercased()
        return upperName.contains("FLX10") || upperName.contains("FLX-10") || upperName.contains("DDJ")
    }

    /// The endpoint's display name, or "MIDI" when it has none.
    private static func name(of endpoint: MIDIEndpointRef) -> String {
        var value: Unmanaged<CFString>?
        guard MIDIObjectGetStringProperty(endpoint, kMIDIPropertyDisplayName, &value) == noErr, let value
        else { return "MIDI" }
        return value.takeRetainedValue() as String
    }
}
