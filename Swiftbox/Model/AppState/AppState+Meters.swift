import Foundation

/// The level meters, on screen and on the FLX10.
extension AppState {
    /// Runs every tick: the audio's peaks into the decks' and master meters, and
    /// the FLX10's channel level indicators (rekordbox's ChannelLevel, CC 2 on
    /// each deck's channel; shown while the channel's INPUT is set to PC).
    func updateMeters() {
        let now = ProcessInfo.processInfo.systemUptime
        // Time since the last update; at most 0.2 s, so a stalled tick can't
        // drop the meters all at once.
        let seconds = Float(min(0.2, max(0.001, now - lastMeterUpdate)))
        lastMeterUpdate = now
        let peaks = audio.takePeaks()
        for deck in decks where deck.id < 4 {
            deck.meterDB = MeterBallistics.next(
                current: deck.meterDB,
                peak: peaks[deck.id],
                seconds: seconds,
            )
            if controllerConnected {
                controller.send(status: 0xB0 | UInt8(deck.id), 0x02, FLX10Meter.value(dB: deck.meterDB))
            }
        }
        masterMeterDB = MeterBallistics.next(current: masterMeterDB, peak: peaks[4], seconds: seconds)
    }
}
