import CommonCrypto
import Foundation

/// Decrypts rekordbox 6/7's `master.db` (SQLCipher 4) into a plain SQLite file.
///
/// The original database is opened read-only and never modified: Swiftbox works on a
/// decrypted snapshot in a temporary folder, so rekordbox and Swiftbox can share the
/// same library without syncing.
enum SQLCipherDecryptor {
    /// The publicly known passphrase rekordbox uses for master.db.
    static let rekordboxKey = "402fd482c38817c35ffa8ffb8c7d93143b749e7d315df7a81732a1ff43608497"

    /// SQLCipher 4's page size, in bytes.
    static let pageSize = 4096
    /// IV (16 bytes) + HMAC-SHA512 (64 bytes) stored at the end of every page.
    static let reserve = 80
    /// SQLCipher 4's PBKDF2-HMAC-SHA512 iterations for the key.
    static let kdfIterations: UInt32 = 256_000

    /// Why the database couldn't be decrypted.
    enum Failure: LocalizedError {
        case unreadable(String)
        case wrongKey
        case crypto(Int32)

        var errorDescription: String? {
            switch self {
            case .unreadable(let why): return "Could not read the rekordbox database: \(why)"
            case .wrongKey:
                return "The rekordbox database key did not work. Check the key in Settings › Library."
            case .crypto(let code): return "Decryption failed (CommonCrypto error \(code))."
            }
        }
    }

    /// Decrypts the SQLCipher 4 database at `url` into a plain SQLite file at
    /// `output`, with any committed pages from its write-ahead log applied.
    static func decrypt(database url: URL, passphrase: String, to output: URL) throws {
        let data: Data
        do { data = try Data(contentsOf: url) } catch { throw Failure.unreadable(error.localizedDescription) }
        guard data.count >= pageSize else { throw Failure.unreadable("file is too small") }

        let key = try deriveKey(passphrase: passphrase, salt: Data(data.prefix(16)))
        var pageCount = data.count / pageSize
        var plain = [UInt8](repeating: 0, count: pageCount * pageSize)

        try data.withUnsafeBytes { (fileBytes: UnsafeRawBufferPointer) in
            try plain.withUnsafeMutableBytes { (pageBytes: UnsafeMutableRawBufferPointer) in
                // Neither is empty: the file holds at least one page (checked above).
                guard let file = fileBytes.baseAddress, let pages = pageBytes.baseAddress else { return }
                for index in 0..<pageCount {
                    try decryptPage(
                        file + index * pageSize,
                        pageNumber: index + 1,
                        key: key,
                        into: pages + index * pageSize,
                    )
                }
            }
        }

        // Validate page 1: page size, payload fractions.
        guard plain[16] == UInt8(pageSize >> 8), plain[17] == UInt8(pageSize & 0xFF),
            plain[21] == 64, plain[22] == 32, plain[23] == 32
        else {
            throw Failure.wrongKey
        }

        // Apply committed frames from the write-ahead log, if rekordbox has one open.
        let walURL = URL(fileURLWithPath: url.path + "-wal")
        if FileManager.default.fileExists(atPath: walURL.path) {
            let wal = try Data(contentsOf: walURL)
            // A log shorter than its 32-byte header holds no frames.
            if wal.count > 32 { try applyWAL(wal, key: key, plain: &plain, pageCount: &pageCount) }
        }

        // Switch the journal mode from WAL to legacy so the snapshot opens read-only
        // without needing a -shm file.
        plain[18] = 1
        plain[19] = 1

        do {
            try Data(plain).write(to: output, options: .atomic)
        } catch {
            throw Failure.unreadable(error.localizedDescription)
        }
    }

    // MARK: - Internals

    /// The page key: PBKDF2-HMAC-SHA512 of the passphrase with the file's salt,
    /// 256 000 rounds (SQLCipher 4's defaults).
    private static func deriveKey(passphrase: String, salt: Data) throws -> [UInt8] {
        var key = [UInt8](repeating: 0, count: 32)  // AES-256: 32 bytes
        let passphraseBytes = Array(passphrase.utf8)
        let status = passphraseBytes.withUnsafeBufferPointer { passphraseBuffer in
            salt.withUnsafeBytes { saltBuffer in
                CCKeyDerivationPBKDF(
                    CCPBKDFAlgorithm(kCCPBKDF2),
                    passphraseBuffer.baseAddress.map {
                        UnsafeRawPointer($0).assumingMemoryBound(to: CChar.self)
                    },
                    passphraseBytes.count,
                    saltBuffer.bindMemory(to: UInt8.self).baseAddress,
                    salt.count,
                    CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA512),
                    kdfIterations,
                    &key,
                    key.count,
                )
            }
        }
        guard status == kCCSuccess else { throw Failure.crypto(status) }
        return key
    }

    /// Decrypts one page (AES-256-CBC) into `destination`. Page 1 starts with the
    /// salt, which SQLite expects to read as the "SQLite format 3" header instead.
    private static func decryptPage(
        _ source: UnsafeRawPointer,
        pageNumber: Int,
        key: [UInt8],
        into destination: UnsafeMutableRawPointer,
    ) throws {
        let offset = pageNumber == 1 ? 16 : 0
        let length = pageSize - reserve - offset
        // Each page's initialisation vector sits in its reserved bytes at the end.
        let initializationVector = source + (pageSize - reserve)
        var moved = 0
        let status = key.withUnsafeBytes { keyBytes in
            CCCrypt(
                CCOperation(kCCDecrypt),
                CCAlgorithm(kCCAlgorithmAES),
                0,
                keyBytes.baseAddress,
                key.count,
                initializationVector,
                source + offset,
                length,
                destination + offset,
                length,
                &moved,
            )
        }
        guard status == kCCSuccess else { throw Failure.crypto(status) }
        if pageNumber == 1 {
            let header = Array("SQLite format 3\0".utf8)
            destination.copyMemory(from: header, byteCount: header.count)
        }
        memset(destination + (pageSize - reserve), 0, reserve)
    }

    /// Applies the committed frames of rekordbox's write-ahead log on top of the
    /// decrypted pages, so the snapshot holds changes rekordbox hasn't checkpointed.
    private static func applyWAL(
        _ wal: Data,
        key: [UInt8],
        plain: inout [UInt8],
        pageCount: inout Int,
    ) throws {
        let bytes = [UInt8](wal)
        guard Int(bytes.bigEndianUInt32(at: 8)) == pageSize else { return }
        let salt1 = bytes.bigEndianUInt32(at: 16)
        let salt2 = bytes.bigEndianUInt32(at: 20)

        var committed: [Int: Int] = [:]
        var pending: [Int: Int] = [:]
        var databasePages = pageCount
        // The log's header is 32 bytes; each frame is a 24-byte header and a page.
        var offset = 32
        let frameSize = 24 + pageSize
        while offset + frameSize <= bytes.count {
            guard bytes.bigEndianUInt32(at: offset + 8) == salt1,
                bytes.bigEndianUInt32(at: offset + 12) == salt2
            else { break }
            let pageNumber = Int(bytes.bigEndianUInt32(at: offset))
            let commitSize = Int(bytes.bigEndianUInt32(at: offset + 4))
            pending[pageNumber] = offset + 24
            if commitSize > 0 {
                committed.merge(pending) { $1 }
                pending.removeAll()
                databasePages = commitSize
            }
            offset += frameSize
        }
        guard !committed.isEmpty else { return }

        if databasePages != pageCount {
            let newSize = databasePages * pageSize
            if newSize > plain.count {
                plain.append(contentsOf: [UInt8](repeating: 0, count: newSize - plain.count))
            } else {
                plain.removeLast(plain.count - newSize)
            }
            pageCount = databasePages
        }

        try bytes.withUnsafeBytes { logBytes in
            try plain.withUnsafeMutableBytes { pageBytes in
                // Empty only when there is no log or no page, and so nothing to apply.
                guard let log = logBytes.baseAddress, let pages = pageBytes.baseAddress else { return }
                for (pageNumber, frameOffset) in committed where pageNumber >= 1 && pageNumber <= pageCount {
                    try decryptPage(
                        log + frameOffset,
                        pageNumber: pageNumber,
                        key: key,
                        into: pages + (pageNumber - 1) * pageSize,
                    )
                }
            }
        }
    }
}
