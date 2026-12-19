import AppKit
import ImageIO
import UniformTypeIdentifiers

/// The jog screens' reports, built as DJ apps send them (see `FLX10Screens`
/// for what each one is), and the artwork as the screens take it.
///
/// Bytes without a comment are fixed values copied from what rekordbox sends
/// (from the community's captures); their meaning isn't known.
extension FLX10Screens {
    // MARK: - Building blocks

    /// Every report is 128 bytes.
    static let reportLength = 128

    /// An empty report of type `kind` for a deck: byte 0 is the deck (0x10…0x40),
    /// byte 1 the report type.
    static func report(deck: Int, _ kind: UInt8) -> [UInt8] {
        var report = [UInt8](repeating: 0, count: reportLength)
        report[0] = UInt8(0x10 * (deck + 1))
        report[1] = kind
        return report
    }

    /// Writes a time as the screens count it, at byte `offset`: minutes, seconds,
    /// then milliseconds (0–999, little-endian 16-bit).
    static func putTime(_ report: inout [UInt8], at offset: Int, _ seconds: Double) {
        let milliseconds = max(0, Int(seconds * 1000))
        let millisecondsPart = min(999, milliseconds % 1000)
        report[offset] = UInt8(min(255, milliseconds / 60_000))
        report[offset + 1] = UInt8((milliseconds / 1000) % 60)
        report[offset + 2] = UInt8(millisecondsPart & 0xFF)
        report[offset + 3] = UInt8(millisecondsPart >> 8)
    }

    /// The screens' key byte from a Camelot position: majors 0x81, 0x83… from C
    /// (8B) a semitone at a time, minors 0x82, 0x84… from A minor (8A); 0x80 none.
    static func keyByte(_ key: String) -> UInt8 {
        guard let position = CamelotKey.position(key) else { return 0x80 }
        // Each Camelot step is a fifth (7 semitones).
        let semitones = ((position.number - 8) * 7 % 12 + 12) % 12
        return (position.minor ? 0x82 : 0x81) + UInt8(semitones * 2)
    }

    // MARK: - Reports

    /// The xx27 report: the deck's time, length, BPM, tempo and key.
    static func stateReport(deck: Int, _ state: DeckState) -> [UInt8] {
        var report = report(deck: deck, 0x27)
        // Bytes 2–4, 15, 19–20, 25 and 30–33 are fixed values from the captures (see
        // FLX10Screens), byte 31 one per deck; what they mean isn't known.
        report[2] = 0xB4
        report[3] = 0x88
        report[4] = 0x01
        putTime(&report, at: 5, state.played)
        // Only two bits of the milliseconds' high byte are kept here (0–999 needs ten).
        report[8] &= 0x03
        putTime(&report, at: 9, state.length)
        (report[13], report[14]) = bpmBytes(state.bpm)
        // Tempo in hundredths of a percent, signed little-endian 16-bit.
        let tempo = UInt16(bitPattern: Int16(max(-32768, min(32767, (state.tempoPercent * 100).rounded()))))
        report[15] = 0x01
        report[16] = UInt8(tempo & 0xFF)
        report[17] = UInt8(tempo >> 8)
        report[19] = 0x07
        report[20] = 0x0E
        // The platter's angle in tenths of a degree (0–3599), low byte then high
        // byte: the screen scrolls the waveform by it, not by the time played.
        // Measured on this FLX10: with both bytes 0 the waveform stood still, and
        // it scrolled smoothly once both came from one angle. A turn of 3840 (15 ×
        // 256) skipped at the top of each turn; 3600 is a turn in tenths of a degree.
        let angle = Int(FLX10JogDisplay.platterFraction(state.played) * 3600) % 3600
        report[21] = UInt8(angle & 0xFF)
        report[22] = UInt8(angle >> 8)
        report[25] = 0x80
        report[29] = state.keyByte
        report[30] = 0x0D
        report[31] = [0x02, 0x01, 0x04, 0x03][deck]
        report[32] = 0xAD
        report[33] = 0x05
        return report
    }

    /// The state report's BPM bytes (13 and 14): the whole BPM, then the
    /// fraction in sixteenths in the high nibble of the next byte, rounded to the
    /// nearest sixteenth (a fraction that rounds to 16/16 carries into the whole
    /// BPM). The screen reads sixteenths and rounds them to a tenth (measured on
    /// the FLX10), so every tenth comes back as itself. The BPM is limited to
    /// 0–255 by its one byte. A BPM of 0 sends 0 0, which leaves the field blank.
    static func bpmBytes(_ bpm: Double) -> (whole: UInt8, fraction: UInt8) {
        let sixteenths = Int((max(0, min(255, bpm)) * 16).rounded())
        return (UInt8(sixteenths / 16), UInt8((sixteenths % 16) << 4))
    }

    /// How many waveform entries fit in one xx36 report.
    static let entriesPerReport = 19

    /// An xx36 report: 19 waveform entries from entry `first` (its index in
    /// bytes 10–13, the entries little-endian from byte 14).
    static func entriesReport(deck: Int, _ entries: [UInt16], at first: Int) -> [UInt8] {
        var report = report(deck: deck, 0x36)
        report[6] = UInt8(entriesPerReport)
        report[10] = UInt8(first & 0xFF)
        report[11] = UInt8((first >> 8) & 0xFF)
        report[12] = UInt8((first >> 16) & 0xFF)
        report[13] = UInt8((first >> 24) & 0xFF)
        for (slot, entryIndex) in (first..<min(entries.count, first + entriesPerReport)).enumerated() {
            report[14 + 2 * slot] = UInt8(entries[entryIndex] & 0xFF)
            report[15 + 2 * slot] = UInt8(entries[entryIndex] >> 8)
        }
        return report
    }

    /// Hot cue labels as DJ apps send them ("HOT CUE" and eight empty slots),
    /// for deck 1 (byte 0 is changed for the others).
    static let hotCueLabels: [[UInt8]] = [
        "10390100030000484f54204355450000000000000000000000000000000000000000000000003f000000000000000000000000000000000000000000000000000000000000023f000000000000000000000000000000000000000000000000000000000000023f00000000000000000000000000000000000000000000000000",
        "1039020003000000000000023f000000000000000000000000000000000000000000000000000000000000023f000000000000000000000000000000000000000000000000000000000000023f000000000000000000000000000000000000000000000000000000000000023f00000000000000000000000000000000000000",
        "1039030003000000000000000000000000023f00000000000000000000000000000000000000000000000000000000000002000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000",
    ].map { hex in
        stride(from: 0, to: hex.count, by: 2).map { offset in
            // The strings above are fixed hex, so every pair is a valid byte.
            UInt8(hex.dropFirst(offset).prefix(2), radix: 16)!
        }
    }

    /// Everything a newly loaded track needs, in the order DJ apps send it.
    static func loadReports(deck: Int, entries: [UInt16], state: DeckState, jpeg: [UInt8]?) -> [[UInt8]] {
        var reports: [[UInt8]] = [stateReport(deck: deck, state)]

        var length = report(deck: deck, 0x30)
        // Report 1 of 1 (bytes 2 and 4, as in the artwork reports).
        length[2] = 1
        length[4] = 1
        putTime(&length, at: 6, Double(entries.count) / 150)  // the track's own length
        reports.append(length)

        for label in hotCueLabels {
            var labelReport = label
            labelReport[0] = UInt8(0x10 * (deck + 1))
            reports.append(labelReport)
        }

        if let jpeg {
            reports += artworkReports(deck: deck, jpeg: jpeg)
        }

        let entryCount = min(0xFFFF, entries.count)
        for _ in 0..<3 {
            var countReport = report(deck: deck, 0x35)
            countReport[2] = UInt8(entryCount & 0xFF)
            countReport[3] = UInt8(entryCount >> 8)
            reports.append(countReport)
        }
        for first in stride(from: 0, to: entries.count, by: entriesPerReport) {
            reports.append(entriesReport(deck: deck, entries, at: first))
        }

        var cues = report(deck: deck, 0x2F)
        // Report 1 of 1, as above.
        cues[2] = 1
        cues[4] = 1
        reports.append(cues)
        return reports
    }

    // MARK: - Artwork

    /// JPEG bytes in the first xx33 report (after its 2-byte length) and in each one after.
    private static let jpegBytesInFirstReport = 119
    private static let jpegBytesPerReport = 122

    /// The xx33 reports carrying the artwork: report number and count in bytes
    /// 2 and 4, the JPEG's length in the first report's bytes 6–7. Empty if the
    /// JPEG doesn't fit in 255 reports.
    static func artworkReports(deck: Int, jpeg: [UInt8]) -> [[UInt8]] {
        guard !jpeg.isEmpty, jpeg.count <= 0xFFFF else { return [] }
        let afterFirst = max(0, jpeg.count - jpegBytesInFirstReport)
        let reportCount = 1 + (afterFirst + jpegBytesPerReport - 1) / jpegBytesPerReport
        guard reportCount <= 255 else { return [] }

        var reports: [[UInt8]] = []
        var sent = 0
        for number in 1...reportCount {
            var report = report(deck: deck, 0x33)
            report[2] = UInt8(number)
            report[4] = UInt8(reportCount)
            let isFirst = number == 1
            if isFirst {
                report[6] = UInt8(jpeg.count & 0xFF)
                report[7] = UInt8(jpeg.count >> 8)
            }
            let byteCount = min(isFirst ? jpegBytesInFirstReport : jpegBytesPerReport, jpeg.count - sent)
            let dataStart = isFirst ? 9 : 6
            for byte in 0..<byteCount { report[dataStart + byte] = jpeg[sent + byte] }
            sent += byteCount
            reports.append(report)
        }
        return reports
    }

    /// Artwork as a 240×240 JPEG (the screen's size), small enough for 255 reports.
    static func jpeg(_ image: NSImage) -> [UInt8]? {
        let side = 240  // the jog screen's artwork area, in pixels
        guard let source = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
            let context = CGContext(
                data: nil,
                width: side,
                height: side,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue,
            )
        else { return nil }
        // Fill the square, cropping the longer side.
        let scale = max(CGFloat(side) / CGFloat(source.width), CGFloat(side) / CGFloat(source.height))
        let drawnWidth = CGFloat(source.width) * scale
        let drawnHeight = CGFloat(source.height) * scale
        context.interpolationQuality = .high
        context.draw(
            source,
            in: CGRect(
                x: (CGFloat(side) - drawnWidth) / 2,
                y: (CGFloat(side) - drawnHeight) / 2,
                width: drawnWidth,
                height: drawnHeight,
            ),
        )
        guard let square = context.makeImage() else { return nil }

        // Lower the quality until it fits.
        let largestJPEG = jpegBytesInFirstReport + 254 * jpegBytesPerReport
        for quality in [0.8, 0.65, 0.5, 0.35] {
            let data = NSMutableData()
            guard
                let destination = CGImageDestinationCreateWithData(
                    data,
                    UTType.jpeg.identifier as CFString,
                    1,
                    nil,
                )
            else { return nil }
            CGImageDestinationAddImage(
                destination,
                square,
                [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary,
            )
            guard CGImageDestinationFinalize(destination) else { return nil }
            if data.length <= largestJPEG { return [UInt8](data as Data) }
        }
        return nil
    }
}
