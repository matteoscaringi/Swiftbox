import AppKit
import IOKit.hid

/// The FLX10's jog screens over USB HID: each deck's colour waveform, artwork,
/// BPM, tempo, key and time, as DJ software shows them.
///
/// The controller's HID interface (usage page 0xFFA0) takes 128-byte output
/// reports with no report ID: byte 0 is the deck (0x10, 0x20, 0x30, 0x40),
/// byte 1 what the report is. AlphaTheta SysEx messages over MIDI switch the
/// screens to it, and a keepalive every 340 ms keeps them there. The layout
/// comes from what DJ apps send, worked out by the community (Veezuhz,
/// Loui1979; openDJ's FLX10 screens mapping) and checked on this FLX10:
///
/// - xx27: the deck's state, 200 times a second: time played and the track's
///   length (both at the deck's tempo), BPM, tempo, key.
/// - xx30: a track is loaded, with its length.
/// - xx39: the hot cue labels.
/// - xx33: the artwork, a 240×240 JPEG over as many reports as it takes.
/// - xx35: how many waveform entries the track has (three times).
/// - xx36: waveform entries, 19 a report, 150 a second of the track.
/// - xx2f: cue data (empty).
///
/// After loading, entries at the playhead go out now and then, or the screen
/// forgets the waveform.
final class FLX10Screens: @unchecked Sendable {
    /// What the screens show for one deck; written by the app each tick.
    struct DeckState: Equatable {
        var loaded = false
        var playing = false
        /// Seconds of the track played and its length, at the deck's tempo (wall time).
        var played: Double = 0
        var length: Double = 0
        var bpm: Double = 0
        var tempoPercent: Double = 0
        /// The key as `keyByte(_:)` encodes it; 0x80 shows no key.
        var keyByte: UInt8 = 0x80
        /// Waveform entries a second of wall time (150 at the track's own tempo).
        var entriesPerWallSecond: Double = 150
    }

    private let midi: MIDIManager
    private let lock = UnfairLock()
    private var manager: IOHIDManager?
    private var device: IOHIDDevice?
    /// Each deck's latest state, and when it was set (system uptime, seconds).
    private var decks = [DeckState](repeating: DeckState(), count: 4)
    private var stateTimes = [Double](repeating: 0, count: 4)
    /// Each deck's waveform entries.
    private var entries = [[UInt16]](repeating: [], count: 4)
    /// A newly loaded track's reports still to send, a few at a time.
    private var pendingLoadReports = [[[UInt8]]](repeating: [], count: 4)
    /// The first entry of the last playhead report sent (−1: none yet), and when.
    private var lastPlayheadEntry = [Int](repeating: -1, count: 4)
    private var lastPlayheadTime = [Double](repeating: 0, count: 4)
    private var lastKeepalive: Double = 0
    /// The time played last sent per deck, and when: the clock the screens see.
    private var sentPlayed = [Double](repeating: 0, count: 4)
    private var sentAt = [Double](repeating: 0, count: 4)
    private var worker: Thread?
    private var failures = 0
    #if DEBUG
        /// The writer's timing measurements, when a test turned them on.
        private var debugTiming: FLX10ScreenTiming?

        /// BPM bytes (13 and 14) sent instead of the deck's, for the BPM test.
        private var debugBPMBytes: (whole: UInt8, fraction: UInt8)?

        /// Sends `bytes` as every deck's BPM bytes, or the decks' own with `nil`
        /// (`SWIFTBOX_DEBUG_BPMTEST`).
        func debugSetBPMBytes(_ bytes: (whole: UInt8, fraction: UInt8)?) {
            lock.withLock { debugBPMBytes = bytes }
        }

        /// Starts measuring the writer's timing (`SWIFTBOX_DEBUG_JOGTIMING`).
        func debugStartTiming() {
            lock.withLock { debugTiming = FLX10ScreenTiming() }
        }
    #endif

    /// True while the screens' HID interface is there.
    var isConnected: Bool { lock.withLock { device != nil } }

    /// The jog screens, switched over with SysEx through `midi`.
    init(midi: MIDIManager) {
        self.midi = midi
    }

    // MARK: - Device (main thread)

    /// Starts watching for the FLX10's screen interface and the thread that
    /// feeds it. Throws when IOKit can't open the HID manager.
    func start() throws {
        guard manager == nil else { return }
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        IOHIDManagerSetDeviceMatching(
            manager,
            [
                kIOHIDVendorIDKey: 0x2B73, kIOHIDProductIDKey: 0x41,
                kIOHIDPrimaryUsagePageKey: 0xFFA0,
            ] as CFDictionary,
        )
        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(
            manager,
            { context, _, _, device in
                guard let context else { return }
                Unmanaged<FLX10Screens>.fromOpaque(context).takeUnretainedValue().attach(device)
            },
            context,
        )
        IOHIDManagerRegisterDeviceRemovalCallback(
            manager,
            { context, _, _, device in
                guard let context else { return }
                Unmanaged<FLX10Screens>.fromOpaque(context).takeUnretainedValue().detach(device)
            },
            context,
        )
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        try SystemStatusError.check(
            IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone)),
            "Opening the jog screens' USB connection",
        )
        self.manager = manager

        let worker = Thread { [weak self] in self?.run() }
        worker.name = "FLX10 jog screens"
        worker.qualityOfService = .userInteractive
        worker.start()
        self.worker = worker
    }

    /// Opens the controller's HID interface when it appears, and sends the handshake.
    private func attach(_ device: IOHIDDevice) {
        guard IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else { return }
        lock.withLock {
            self.device = device
            failures = 0
        }
        handshake()
    }

    /// Forgets the device when it is unplugged.
    private func detach(_ device: IOHIDDevice) {
        lock.withLock {
            if self.device === device { self.device = nil }
        }
    }

    /// Switches the screens to HID (as DJ apps do) and sends every loaded deck again.
    func handshake() {
        // The SysEx messages DJ apps send to switch the screens to HID, byte for
        // byte from the community's captures (see above).
        let head: [UInt8] = [0xF0, 0x00, 0x40, 0x05, 0x00, 0x00, 0x04, 0x01, 0x00]
        /// An AlphaTheta SysEx message with this body.
        func message(_ body: [UInt8]) -> [UInt8] { head + body + [0xF7] }
        midi.sendSysEx([
            0xF0, 0x00, 0x20, 0x7F, 0x01, 0x02, 0x01, 0x01, 0x22, 0x0F, 0x0C, 0x06, 0x08,
            0x04, 0x0A, 0x02, 0x02, 0x05, 0x00, 0x00, 0x0E, 0x0A, 0x0E, 0x03, 0x04, 0xF7,
        ])
        midi.sendSysEx(message([0x03, 0x01]))
        for deck in 0..<4 {
            midi.sendSysEx(message([0x11 + UInt8(deck), 0x00, 0x00, 0x02, 0x0E, 0x0E, 0x05]))
        }
        midi.sendSysEx(message([0x0B, 0x31, 0x00, 0x00, 0x00, 0x00, 0x00]))
        midi.sendSysEx(message([0x0C, 0x00, 0x00, 0x02, 0x0E, 0x0E, 0x05, 0x00, 0x01]))
        onNeedsReload?()
    }

    /// Called (main thread) when every loaded deck must be sent again.
    var onNeedsReload: (() -> Void)?

    // MARK: - Decks (main thread)

    /// What deck `index` shows now (called every tick).
    func setState(_ state: DeckState, deck index: Int) {
        guard index < 4 else { return }
        let now = ProcessInfo.processInfo.systemUptime
        lock.withLock {
            decks[index] = state
            stateTimes[index] = now
            #if DEBUG
                debugTiming?.recordStateUpdate(deck: index, now: now)
            #endif
        }
    }

    /// A newly loaded track: its waveform entries, length (wall seconds) and artwork.
    func load(deck index: Int, entries newEntries: [UInt16], state: DeckState, artwork: NSImage?) {
        guard index < 4 else { return }
        let reports = Self.loadReports(
            deck: index,
            entries: newEntries,
            state: state,
            jpeg: artwork.flatMap(Self.jpeg),
        )
        let now = ProcessInfo.processInfo.systemUptime
        lock.withLock {
            decks[index] = state
            stateTimes[index] = now
            entries[index] = newEntries
            pendingLoadReports[index] = reports
            lastPlayheadEntry[index] = -1
        }
    }

    // MARK: - Sending (worker thread)

    /// The keepalive's interval, in seconds: 340 ms, as DJ apps send it (the
    /// community's captures).
    private static let keepaliveInterval = 0.34
    /// Seconds between passes of the writer, each sending every loaded deck's
    /// state: 5 ms, 200 a second, as the community's mappings send them.
    private static let reportInterval = 0.005

    /// The writer thread's loop: sends the keepalive, each deck's state and any
    /// track reports waiting, every 5 ms on a steady clock. Runs until the app quits.
    private func run() {
        while true {
            let device = lock.withLock { self.device }
            guard let device else {
                Thread.sleep(forTimeInterval: 0.05)
                continue
            }
            let now = ProcessInfo.processInfo.systemUptime
            let sendsKeepalive = now - lastKeepalive >= Self.keepaliveInterval
            if sendsKeepalive {
                lastKeepalive = now
                // The keepalive, from the same captures as the handshake.
                midi.sendSysEx([0xF0, 0x00, 0x40, 0x05, 0x00, 0x00, 0x04, 0x01, 0x00, 0x50, 0x31, 0xF7])
            }
            let batch = lock.withLock {
                (0..<4).flatMap { deck in
                    decks[deck].loaded
                        ? nextReports(deck: deck, now: now, afterKeepalive: sendsKeepalive) : []
                }
            }
            send(batch, to: device)
            #if DEBUG
                lock.withLock { debugTiming?.logIfDue(now: now) }
            #endif
            // Sleep to the next tick of a steady 5 ms clock (200 reports a second, the
            // rate the community's mappings use), however long this pass took.
            let nextTick =
                (now / Self.reportInterval).rounded(.down) * Self.reportInterval + Self.reportInterval
            Thread.sleep(forTimeInterval: max(0, nextTick - ProcessInfo.processInfo.systemUptime))
        }
    }

    /// Deck `deck`'s reports for this pass (call under `lock`): its state, then
    /// a few of a new track's reports, or now and then the waveform entries at
    /// the playhead.
    private func nextReports(deck: Int, now: Double, afterKeepalive: Bool) -> [[UInt8]] {
        var state = decks[deck]
        state.played = smoothPlayed(deck: deck, state, now: now)
        var reports = [Self.stateReport(deck: deck, state)]
        #if DEBUG
            if let bytes = debugBPMBytes { (reports[0][13], reports[0][14]) = bytes }
        #endif
        #if DEBUG
            if decks[deck].playing {
                debugTiming?.recordSend(
                    deck: deck,
                    played: state.played,
                    extrapolated: extrapolatedPlayed(deck: deck, decks[deck], now: now),
                    now: now,
                    afterKeepalive: afterKeepalive,
                )
            } else {
                debugTiming?.recordPause(deck: deck)
            }
        #endif
        if !pendingLoadReports[deck].isEmpty {
            // The track's reports, a few at a time alongside the states.
            reports.append(contentsOf: pendingLoadReports[deck].prefix(8))
            pendingLoadReports[deck].removeFirst(min(8, pendingLoadReports[deck].count))
            // Loading leaves the screen at the track's end: back to the playhead.
            if pendingLoadReports[deck].isEmpty {
                lastPlayheadTime[deck] = 0
                lastPlayheadEntry[deck] = -1
            }
        } else if !entries[deck].isEmpty, now - lastPlayheadTime[deck] >= 0.125 {
            // Entries at the playhead, so the screen keeps the waveform.
            let lastStart = max(0, entries[deck].count - Self.entriesPerReport)
            let first = max(0, min(lastStart, Int(state.played * state.entriesPerWallSecond)))
            if first != lastPlayheadEntry[deck] {
                reports.append(Self.entriesReport(deck: deck, entries[deck], at: first))
                lastPlayheadEntry[deck] = first
                lastPlayheadTime[deck] = now
            }
        }
        return reports
    }

    /// Writes `batch` to the screens in order. After 50 failed writes in a row
    /// the device is taken as gone (unplugged, asleep) until it comes back.
    private func send(_ batch: [[UInt8]], to device: IOHIDDevice) {
        for report in batch {
            #if DEBUG
                let writeStart = ProcessInfo.processInfo.systemUptime
            #endif
            let status = IOHIDDeviceSetReport(device, kIOHIDReportTypeOutput, 0, report, report.count)
            #if DEBUG
                let writeTime = ProcessInfo.processInfo.systemUptime - writeStart
                lock.withLock { debugTiming?.recordWrite(seconds: writeTime) }
            #endif
            if status == kIOReturnSuccess {
                lock.withLock { failures = 0 }
            } else {
                let giveUp = lock.withLock { () -> Bool in
                    failures += 1
                    return failures > 50
                }
                if giveUp { lock.withLock { if self.device === device { self.device = nil } } }
                return
            }
        }
    }

    /// The time played to send. The screens redraw the waveform whenever this
    /// goes back, even by a millisecond, so while a deck plays it runs on its
    /// own clock and only moves forward, catching up with the deck when it
    /// falls behind. Seeks, loops and scratching back (more than 150 ms) jump
    /// straight there; when paused it's the deck's exact time.
    private func smoothPlayed(deck: Int, _ state: DeckState, now: Double) -> Double {
        let target = extrapolatedPlayed(deck: deck, state, now: now)
        var next: Double
        if !state.playing {
            next = state.played
        } else {
            let running = sentPlayed[deck] + (now - sentAt[deck])
            if target < running - 0.15 || target > running + 0.15 {
                next = target  // a jump: seek, loop, load
            } else {
                // Follow the deck smoothly, never backwards.
                next = max(sentPlayed[deck], running + (target - running) * 0.2)
            }
        }
        next = max(0, min(state.length, next))
        sentPlayed[deck] = next
        sentAt[deck] = now
        return next
    }

    /// Where deck `deck` is now: its last reported time plus the wall time since,
    /// at most 0.1 s ahead (the app reports 25 times a second, every 40 ms).
    private func extrapolatedPlayed(deck: Int, _ state: DeckState, now: Double) -> Double {
        state.playing ? state.played + min(0.1, now - stateTimes[deck]) : state.played
    }
}
