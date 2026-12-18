import Foundation

struct Beat: Sendable {
    var time: Double
    var number: Int   // 1…4 within the bar
    var bpm: Double
}

struct TrackAnalysis: Sendable {
    var beats: [Beat] = []
    var waveform: WaveformData?
}

/// Parses rekordbox analysis files (ANLZ0000.DAT / .EXT / .2EX).
///
/// - PQTZ (DAT): beat grid
/// - PWV5 (EXT): RGB colour waveform detail, 150 columns per second
/// - PWV7 (2EX): 3-band waveform detail, 150 columns per second (low, mid, high bytes)
enum ANLZParser {
    static func analysis(forDAT path: String) -> TrackAnalysis {
        var result = TrackAnalysis()
        let base = (path as NSString).deletingPathExtension

        if let dat = read(path) {
            for s in sections(dat) where s.tag == "PQTZ" {
                result.beats = parseBeats(dat, s)
            }
        }

        var rgb: [UInt16]?
        if let ext = read(base + ".EXT") {
            for s in sections(ext) where s.tag == "PWV5" {
                rgb = parseRGB(ext, s)
            }
        }

        var bands: [UInt8]?
        if let ex2 = read(base + ".2EX") {
            for s in sections(ex2) where s.tag == "PWV7" {
                bands = parseBands(ex2, s)
            }
        }

        result.waveform = WaveformData.fromRekordbox(rgb: rgb, bands: bands)
        return result
    }

    // MARK: - Sections

    struct Section {
        var tag: String
        var start: Int
        var headerLength: Int
        var length: Int
    }

    private static func read(_ path: String) -> [UInt8]? {
        guard let data = FileManager.default.contents(atPath: path) else { return nil }
        return [UInt8](data)
    }

    static func sections(_ b: [UInt8]) -> [Section] {
        guard b.count >= 12, b[0] == 0x50, b[1] == 0x4D, b[2] == 0x41, b[3] == 0x49 else { return [] } // "PMAI"
        var result: [Section] = []
        var p = Int(be32(b, 4))
        while p + 12 <= b.count {
            let tag = String(decoding: b[p..<p + 4], as: UTF8.self)
            let headerLength = Int(be32(b, p + 4))
            let length = Int(be32(b, p + 8))
            guard length >= 12, p + length <= b.count else { break }
            result.append(Section(tag: tag, start: p, headerLength: headerLength, length: length))
            p += length
        }
        return result
    }

    private static func parseBeats(_ b: [UInt8], _ s: Section) -> [Beat] {
        guard s.headerLength >= 24 else { return [] }
        let count = Int(be32(b, s.start + 20))
        var beats: [Beat] = []
        beats.reserveCapacity(count)
        var p = s.start + s.headerLength
        for _ in 0..<count {
            guard p + 8 <= s.start + s.length else { break }
            beats.append(Beat(time: Double(be32(b, p + 4)) / 1000,
                              number: Int(be16(b, p)),
                              bpm: Double(be16(b, p + 2)) / 100))
            p += 8
        }
        return beats
    }

    private static func parseRGB(_ b: [UInt8], _ s: Section) -> [UInt16]? {
        guard s.headerLength >= 20, be32(b, s.start + 12) == 2 else { return nil }
        let count = Int(be32(b, s.start + 16))
        let start = s.start + s.headerLength
        guard start + count * 2 <= s.start + s.length else { return nil }
        return (0..<count).map { be16(b, start + $0 * 2) }
    }

    private static func parseBands(_ b: [UInt8], _ s: Section) -> [UInt8]? {
        guard s.headerLength >= 20, be32(b, s.start + 12) == 3 else { return nil }
        let count = Int(be32(b, s.start + 16))
        let start = s.start + s.headerLength
        guard start + count * 3 <= s.start + s.length else { return nil }
        return Array(b[start..<start + count * 3])
    }

    @inline(__always) static func be32(_ b: [UInt8], _ o: Int) -> UInt32 {
        UInt32(b[o]) << 24 | UInt32(b[o + 1]) << 16 | UInt32(b[o + 2]) << 8 | UInt32(b[o + 3])
    }

    @inline(__always) static func be16(_ b: [UInt8], _ o: Int) -> UInt16 {
        UInt16(b[o]) << 8 | UInt16(b[o + 1])
    }
}
