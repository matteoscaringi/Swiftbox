import AppKit

/// Parses rekordbox analysis files (ANLZ0000.DAT / .EXT / .2EX).
///
/// - PQTZ (DAT): beat grid
/// - PWV5 (EXT): RGB colour waveform detail, 150 columns per second
/// - PWV7 (2EX): 3-band waveform detail, 150 columns per second (low, mid, high bytes)
enum ANLZParser {
    /// Reads the analysis of the track whose `.DAT` file is at `path`, with its
    /// `.EXT` and `.2EX` files beside it. Missing parts stay empty.
    static func analysis(forDAT path: String) -> TrackAnalysis {
        var result = TrackAnalysis()
        let base = (path as NSString).deletingPathExtension

        if let dat = read(path) {
            for section in sections(dat) where section.tag == "PQTZ" {
                result.beats = parseBeats(dat, section)
            }
        }

        var rgb: [UInt16]?
        if let ext = read(base + ".EXT") {
            for section in sections(ext) where section.tag == "PWV5" {
                rgb = parseRGB(ext, section)
            }
        }

        var bands: [UInt8]?
        if let secondExtension = read(base + ".2EX") {
            for section in sections(secondExtension) where section.tag == "PWV7" {
                bands = parseBands(secondExtension, section)
            }
        }

        result.waveform = WaveformData.fromRekordbox(rgb: rgb, bands: bands)
        return result
    }

    // MARK: - Sections

    /// One tagged section of an ANLZ file (PQTZ, PWV5…), with where it starts.
    struct Section {
        /// The four-letter tag ("PQTZ", "PWV5"…).
        var tag: String
        /// Where the section starts in the file, in bytes.
        var start: Int
        /// The section's header length, and its whole length, in bytes.
        var headerLength: Int
        var length: Int
    }

    /// The bytes of the file at `path`, or `nil` if there isn't one.
    private static func read(_ path: String) -> [UInt8]? {
        guard let data = FileManager.default.contents(atPath: path) else { return nil }
        return [UInt8](data)
    }

    /// The sections of an ANLZ file (it starts with "PMAI"); none if it isn't one.
    /// The file header's length is at byte 4; each section starts with its tag,
    /// header length and whole length (big-endian 32-bit).
    static func sections(_ bytes: [UInt8]) -> [Section] {
        guard bytes.count >= 12, bytes[0..<4].elementsEqual("PMAI".utf8) else { return [] }
        var result: [Section] = []
        var offset = Int(bytes.bigEndianUInt32(at: 4))
        while offset + 12 <= bytes.count {
            let tag = String(decoding: bytes[offset..<offset + 4], as: UTF8.self)
            let headerLength = Int(bytes.bigEndianUInt32(at: offset + 4))
            let length = Int(bytes.bigEndianUInt32(at: offset + 8))
            guard length >= 12, offset + length <= bytes.count else { break }
            result.append(Section(tag: tag, start: offset, headerLength: headerLength, length: length))
            offset += length
        }
        return result
    }

    // MARK: - Section contents

    /// The beat grid (PQTZ): the beat count at header byte 20, then 8 bytes a
    /// beat: its number in the bar (16-bit), BPM × 100 (16-bit), time in ms (32-bit).
    private static func parseBeats(_ bytes: [UInt8], _ section: Section) -> [Beat] {
        guard section.headerLength >= 24 else { return [] }
        let count = Int(bytes.bigEndianUInt32(at: section.start + 20))
        var beats: [Beat] = []
        beats.reserveCapacity(count)
        var offset = section.start + section.headerLength
        for _ in 0..<count {
            guard offset + 8 <= section.start + section.length else { break }
            beats.append(
                Beat(
                    time: Double(bytes.bigEndianUInt32(at: offset + 4)) / 1000,
                    number: Int(bytes.bigEndianUInt16(at: offset)),
                    bpm: Double(bytes.bigEndianUInt16(at: offset + 2)) / 100,
                )
            )
            offset += 8
        }
        return beats
    }

    /// The RGB waveform (PWV5): 2 bytes a column (entry size 2 at header byte
    /// 12, the column count at byte 16).
    private static func parseRGB(_ bytes: [UInt8], _ section: Section) -> [UInt16]? {
        guard section.headerLength >= 20, bytes.bigEndianUInt32(at: section.start + 12) == 2 else {
            return nil
        }
        let count = Int(bytes.bigEndianUInt32(at: section.start + 16))
        let start = section.start + section.headerLength
        guard start + count * 2 <= section.start + section.length else { return nil }
        return (0..<count).map { column in bytes.bigEndianUInt16(at: start + column * 2) }
    }

    /// The 3-band waveform (PWV7): 3 bytes a column, low, mid and high (entry
    /// size 3 at header byte 12, the column count at byte 16).
    private static func parseBands(_ bytes: [UInt8], _ section: Section) -> [UInt8]? {
        guard section.headerLength >= 20, bytes.bigEndianUInt32(at: section.start + 12) == 3 else {
            return nil
        }
        let count = Int(bytes.bigEndianUInt32(at: section.start + 16))
        let start = section.start + section.headerLength
        guard start + count * 3 <= section.start + section.length else { return nil }
        return Array(bytes[start..<start + count * 3])
    }
}
