import Foundation

/// The FLX10's channel level indicators take 0–127 (CC 2 on the deck's
/// channel). Measured on the hardware: the first orange LED lights from 73–76,
/// the first red from 116–118. The scale matches Swiftbox's own meters: green
/// below −6 dBFS, orange from −6 dBFS to 0 dBFS (where a mastered track's peaks
/// belong), red only over 0 dBFS.
enum FLX10Meter {
    /// Quieter than this shows nothing.
    static let floor: Float = -48

    /// The channel level indicator's value (0–127) for a level in dBFS.
    static func value(dB: Float) -> UInt8 {
        let meterValue: Float
        if dB > 0.1 {
            meterValue = 118 + min(1, (dB - 0.1) / 3) * 9  // over: red, full at +3 dBFS
        } else if dB >= -9 {
            meterValue = 76 + (min(dB, 0) + 9) / 9 * 39  // −9 … 0 dBFS: orange, 76 … 115
        } else {
            meterValue = max(0, (dB - floor) / (-9 - floor) * 75)  // floor … −9 dBFS: green, 0 … 75
        }
        return UInt8(meterValue.rounded())
    }
}
