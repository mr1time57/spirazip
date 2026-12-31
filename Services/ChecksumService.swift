import Foundation
import CryptoKit

/// Streaming SHA-256 and MD5 checksums for files.
public enum ChecksumService {

    public struct Checksums: Sendable {
        public let sha256: String
        public let md5: String
    }

    public static func checksums(of url: URL) throws -> Checksums {
        guard let handle = try? FileHandle(forReadingFrom: url) else {
            throw ArchiveOperationError.ioError("خواندن فایل برای محاسبهٔ چک‌سام ممکن نشد.")
        }
        defer { try? handle.close() }

        var sha = SHA256()
        var md5 = Insecure.MD5()

        while true {
            let data: Data?
            do {
                data = try handle.read(upToCount: 512 * 1024)
            } catch {
                throw ArchiveOperationError.ioError("خواندن فایل برای محاسبهٔ چک‌سام ممکن نشد.")
            }
            guard let chunk = data, !chunk.isEmpty else { break }
            sha.update(data: chunk)
            md5.update(data: chunk)
        }

        return Checksums(
            sha256: hexString(sha.finalize()),
            md5: hexString(md5.finalize())
        )
    }

    private static func hexString<D: Sequence>(_ digest: D) -> String where D.Element == UInt8 {
        digest.map { String(format: "%02x", $0) }.joined()
    }
}
