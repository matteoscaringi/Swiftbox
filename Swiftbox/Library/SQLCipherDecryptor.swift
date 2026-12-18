import Foundation
import CommonCrypto

/// Decrypts rekordbox 6/7's `master.db` (SQLCipher 4) into a plain SQLite file.
///
/// The original database is opened read-only and never modified: Swiftbox works on a
/// decrypted snapshot in a temporary folder, so rekordbox and Swiftbox can share the
/// same library without syncing.
enum SQLCipherDecryptor {
    /// The publicly known passphrase rekordbox uses for master.db.
    static let rekordboxKey = "402fd482c38817c35ffa8ffb8c7d93143b749e7d315df7a81732a1ff43608497"

    static let pageSize = 4096
    /// IV (16 bytes) + HMAC-SHA512 (64 bytes) stored at the end of every page.
    static let reserve = 80
    static let kdfIterations: UInt32 = 256_000

    enum Failure: LocalizedError {
        case unreadable(String)
        case wrongKey
        case crypto(Int32)

        var errorDescription: String? {
            switch self {
            case .unreadable(let why): return "Could not read the rekordbox database: \(why)"
            case .wrongKey: return "The rekordbox database key did not work. Check the key in Settings › Library."
            case .crypto(let code): return "Decryption failed (CommonCrypto error \(code))."
            }
        }
    }

    static func decrypt(database url: URL, passphrase: String, to output: URL) throws {
        let data: Data
        do { data = try Data(contentsOf: url) } catch { throw Failure.unreadable(error.localizedDescription) }
        guard data.count >= pageSize else { throw Failure.unreadable("file is too small") }

        let key = deriveKey(passphrase: passphrase, salt: Data(data.prefix(16)))
        var pageCount = data.count / pageSize
        var plain = [UInt8](repeating: 0, count: pageCount * pageSize)

        try data.withUnsafeBytes { (src: UnsafeRawBufferPointer) in
            try plain.withUnsafeMutableBytes { (dst: UnsafeMutableRawBufferPointer) in
                for index in 0..<pageCount {
                    try decryptPage(src.baseAddress! + index * pageSize,
                                    pageNumber: index + 1,
                                    key: key,
                                    into: dst.baseAddress! + index * pageSize)
                }
            }
        }

        // Validate page 1: page size, payload fractions.
        guard plain[16] == UInt8(pageSize >> 8), plain[17] == UInt8(pageSize & 0xFF),
              plain[21] == 64, plain[22] == 32, plain[23] == 32 else {
            throw Failure.wrongKey
        }

        // Apply committed frames from the write-ahead log, if rekordbox has one open.
        let walURL = URL(fileURLWithPath: url.path + "-wal")
        if let wal = try? Data(contentsOf: walURL), wal.count > 32 {
            try applyWAL(wal, key: key, plain: &plain, pageCount: &pageCount)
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

    private static func deriveKey(passphrase: String, salt: Data) -> [UInt8] {
        var key = [UInt8](repeating: 0, count: 32)
        let pass = Array(passphrase.utf8)
        pass.withUnsafeBufferPointer { passPtr in
            salt.withUnsafeBytes { saltPtr in
                _ = CCKeyDerivationPBKDF(
                    CCPBKDFAlgorithm(kCCPBKDF2),
                    passPtr.baseAddress.map { UnsafeRawPointer($0).assumingMemoryBound(to: CChar.self) },
                    pass.count,
                    saltPtr.bindMemory(to: UInt8.self).baseAddress, salt.count,
                    CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA512),
                    kdfIterations,
                    &key, key.count)
            }
        }
        return key
    }

    private static func decryptPage(_ src: UnsafeRawPointer, pageNumber: Int, key: [UInt8], into dst: UnsafeMutableRawPointer) throws {
        let offset = pageNumber == 1 ? 16 : 0
        let length = pageSize - reserve - offset
        let iv = src + (pageSize - reserve)
        var moved = 0
        let status = key.withUnsafeBytes { keyPtr in
            CCCrypt(CCOperation(kCCDecrypt), CCAlgorithm(kCCAlgorithmAES), 0,
                    keyPtr.baseAddress, key.count, iv,
                    src + offset, length,
                    dst + offset, length, &moved)
        }
        guard status == kCCSuccess else { throw Failure.crypto(status) }
        if pageNumber == 1 {
            let header = Array("SQLite format 3\0".utf8)
            header.withUnsafeBytes { dst.copyMemory(from: $0.baseAddress!, byteCount: 16) }
        }
        memset(dst + (pageSize - reserve), 0, reserve)
    }

    private static func applyWAL(_ wal: Data, key: [UInt8], plain: inout [UInt8], pageCount: inout Int) throws {
        let bytes = [UInt8](wal)
        func be32(_ o: Int) -> UInt32 {
            UInt32(bytes[o]) << 24 | UInt32(bytes[o + 1]) << 16 | UInt32(bytes[o + 2]) << 8 | UInt32(bytes[o + 3])
        }
        guard Int(be32(8)) == pageSize else { return }
        let salt1 = be32(16), salt2 = be32(20)

        var committed: [Int: Int] = [:]
        var pending: [Int: Int] = [:]
        var databasePages = pageCount
        var offset = 32
        let frameSize = 24 + pageSize
        while offset + frameSize <= bytes.count {
            guard be32(offset + 8) == salt1, be32(offset + 12) == salt2 else { break }
            let pageNumber = Int(be32(offset))
            let commitSize = Int(be32(offset + 4))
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

        try bytes.withUnsafeBytes { src in
            try plain.withUnsafeMutableBytes { dst in
                for (pageNumber, frameOffset) in committed where pageNumber >= 1 && pageNumber <= pageCount {
                    try decryptPage(src.baseAddress! + frameOffset, pageNumber: pageNumber, key: key,
                                    into: dst.baseAddress! + (pageNumber - 1) * pageSize)
                }
            }
        }
    }
}
