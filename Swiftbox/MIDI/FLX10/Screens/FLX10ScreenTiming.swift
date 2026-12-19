#if DEBUG
    import Foundation

    /// DEBUG measurements of the jog screens' writer (`SWIFTBOX_DEBUG_JOGTIMING`):
    /// for each playing deck, how evenly its state reports (xx27) go out, how the
    /// time played in them moves against the wall clock, how often the app hands
    /// the writer a new time, and how long each HID write takes. Summed over
    /// five-second windows and logged to stderr. Used only under the screens' lock.
    struct FLX10ScreenTiming {
        /// The writer aims to send every 5 ms (its loop's sleep); a send more
        /// than half an interval late, 7.5 ms after the last, counts as late.
        static let lateInterval = 0.0075
        /// A time played that moves more than 50 ms past the wall time since the
        /// last report counts as a jump ahead (a choice: well above one report's 5 ms).
        static let jumpAheadMargin = 0.05
        /// Seconds summed in one logged window (a choice).
        static let windowSeconds = 5.0

        /// One deck's numbers for the current window.
        struct DeckWindow {
            var sends = 0
            var intervalTotal = 0.0
            var intervalMax = 0.0
            var late = 0
            /// Reports whose time played is less than the report before.
            var backwards = 0
            /// The most reports in a row with the same time played while playing.
            var longestRepeat = 0
            var repeatRun = 0
            var jumpsAhead = 0
            /// The largest gap between the time sent and the deck's own time
            /// extrapolated from its last update, in seconds.
            var largestError = 0.0
            var lastSend: Double?
            var lastPlayed: Double?
            /// New times handed over by the app, and the longest gap between them.
            var stateUpdates = 0
            var stateIntervalMax = 0.0
            var lastStateUpdate: Double?
        }

        /// Each deck's window.
        private var decks = [DeckWindow](repeating: DeckWindow(), count: 4)
        /// HID writes this window: how many, their total and longest time.
        private var writes = 0
        private var writeTotal = 0.0
        private var writeMax = 0.0
        /// Late sends that followed a keepalive in the same loop.
        private var lateAfterKeepalive = 0
        /// When this window started (system uptime, seconds).
        private var windowStart: Double = 0

        // MARK: - Recording

        /// The app handed the writer deck `deck`'s state at `now`.
        mutating func recordStateUpdate(deck: Int, now: Double) {
            if let last = decks[deck].lastStateUpdate {
                decks[deck].stateIntervalMax = max(decks[deck].stateIntervalMax, now - last)
            }
            decks[deck].lastStateUpdate = now
            decks[deck].stateUpdates += 1
        }

        /// A state report for a playing deck went out at `now` with `played`;
        /// `extrapolated` is where the deck's own time says it is.
        mutating func recordSend(
            deck: Int,
            played: Double,
            extrapolated: Double,
            now: Double,
            afterKeepalive: Bool,
        ) {
            var window = decks[deck]
            if let lastSend = window.lastSend, let lastPlayed = window.lastPlayed {
                let interval = now - lastSend
                window.intervalTotal += interval
                window.intervalMax = max(window.intervalMax, interval)
                if interval > Self.lateInterval {
                    window.late += 1
                    if afterKeepalive { lateAfterKeepalive += 1 }
                }
                if played < lastPlayed { window.backwards += 1 }
                if played > lastPlayed + interval + Self.jumpAheadMargin { window.jumpsAhead += 1 }
                window.repeatRun = played == lastPlayed ? window.repeatRun + 1 : 0
                window.longestRepeat = max(window.longestRepeat, window.repeatRun)
            }
            window.sends += 1
            window.largestError = max(window.largestError, abs(played - extrapolated))
            window.lastSend = now
            window.lastPlayed = played
            decks[deck] = window
        }

        /// One HID write took `seconds`.
        mutating func recordWrite(seconds: Double) {
            writes += 1
            writeTotal += seconds
            writeMax = max(writeMax, seconds)
        }

        /// Forgets a deck's last send, so a pause doesn't count as one long interval.
        mutating func recordPause(deck: Int) {
            decks[deck].lastSend = nil
            decks[deck].lastPlayed = nil
        }

        // MARK: - Logging

        /// Logs the window and starts the next once `windowSeconds` have passed.
        mutating func logIfDue(now: Double) {
            guard now - windowStart >= Self.windowSeconds else { return }
            if windowStart > 0 {
                for (deck, window) in decks.enumerated() where window.sends > 1 {
                    log(deckLine(deck, window))
                }
                if writes > 0 {
                    log(
                        String(
                            format:
                                "writes %d: mean %.2f ms, longest %.2f ms; late sends after a keepalive %d",
                            writes,
                            writeTotal / Double(writes) * 1000,
                            writeMax * 1000,
                            lateAfterKeepalive,
                        )
                    )
                }
            }
            for deck in decks.indices {
                let kept = (decks[deck].lastSend, decks[deck].lastPlayed, decks[deck].lastStateUpdate)
                decks[deck] = DeckWindow()
                (decks[deck].lastSend, decks[deck].lastPlayed, decks[deck].lastStateUpdate) = kept
            }
            writes = 0
            writeTotal = 0
            writeMax = 0
            lateAfterKeepalive = 0
            windowStart = now
        }

        /// One deck's numbers as a log line.
        private func deckLine(_ deck: Int, _ window: DeckWindow) -> String {
            let intervals = max(1, window.sends - 1)
            return String(
                format: "deck %d: %d sends, every %.2f ms (longest %.2f, %d late); time back %d, "
                    + "same %d in a row, jumps ahead %d, off the deck by up to %.0f ms; "
                    + "%d time updates from the app (longest gap %.0f ms)",
                deck + 1,
                window.sends,
                window.intervalTotal / Double(intervals) * 1000,
                window.intervalMax * 1000,
                window.late,
                window.backwards,
                window.longestRepeat,
                window.jumpsAhead,
                window.largestError * 1000,
                window.stateUpdates,
                window.stateIntervalMax * 1000,
            )
        }

        /// Writes a line to stderr.
        private func log(_ text: String) {
            FileHandle.standardError.write(Data("[jog] \(text)\n".utf8))
        }
    }
#endif
