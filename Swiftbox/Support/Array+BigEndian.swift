import Foundation

/// Reading big-endian numbers from raw file bytes (rekordbox's ANLZ files and
/// SQLite's write-ahead log both store them that way).
extension Array where Element == UInt8 {
    /// The big-endian 32-bit number at byte `offset`.
    @inline(__always)
    func bigEndianUInt32(at offset: Int) -> UInt32 {
        UInt32(self[offset]) << 24 | UInt32(self[offset + 1]) << 16 | UInt32(self[offset + 2]) << 8
            | UInt32(self[offset + 3])
    }

    /// The big-endian 16-bit number at byte `offset`.
    @inline(__always)
    func bigEndianUInt16(at offset: Int) -> UInt16 {
        UInt16(self[offset]) << 8 | UInt16(self[offset + 1])
    }
}
