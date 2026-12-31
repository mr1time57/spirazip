import Foundation
import ZipArchive

/// ZIP engine backed by `ZipArchive` (SSZipArchive).
///
/// - Listing reads the central directory in pure Swift (`ZipCentralDirectory`).
/// - Full extraction and creation use SSZipArchive (AES-256 + PKWARE encryption, progress callbacks).
/// - Selective extraction / password probing use libarchive (verified WinZip AES decryption).
enum ZipEngine {

    // MARK: - Listing

    static func list(url: URL) throws -> ArchiveListing {
        if let records = ZipCentralDirectory.parse(fileURL: url), !records.isEmpty || isTrulyEmptyZip(url) {
            var entries: [ArchiveEntryInfo] = []
            var anyEncrypted = false
            for (index, record) in records.enumerated() {
                let displayPath: String
                let hasUnsafe: Bool
                switch ArchiveSafety.validate(entryPath: record.path) {
                case .success(let safe):
                    displayPath = safe.relativePath
                    hasUnsafe = false
                case .failure:
                    displayPath = record.path
                    hasUnsafe = true
                }
                if record.isEncrypted { anyEncrypted = true }
                entries.append(ArchiveEntryInfo(
                    id: "\(index):\(displayPath)",
                    path: displayPath,
                    isDirectory: record.isDirectory,
                    uncompressedSize: record.uncompressedSize,
                    compressedSize: record.compressedSize,
                    modificationDate: record.modificationDate,
                    isEncrypted: record.isEncrypted,
                    isSymlink: false,
                    crc32: record.crc32,
                    hasUnsafePath: hasUnsafe
                ))
            }
            let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
            let archiveSize = ((attrs?[.size] as? NSNumber)?.uint64Value) ?? 0
            return ArchiveListing(
                url: url,
                format: .zip,
                entries: entries,
                archiveSize: archiveSize,
                headerEncrypted: false,
                isEncrypted: anyEncrypted,
                volumeInfo: FormatDetector.multiVolumeInfo(forFileName: url.lastPathComponent)
            )
        }
        // Unusual ZIP (damaged central directory, streamed): let libarchive try.
        return try LibArchiveEngine.list(url: url, format: .zip, password: nil)
    }

    private static func isTrulyEmptyZip(_ url: URL) -> Bool {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe), data.count >= 22 else { return false }
        return ZipCentralDirectory.parse(data: data) != nil
    }

    /// Archive-relative paths of encrypted entries (used by the password probe).
    static func encryptedEntryPaths(in url: URL) -> Set<String> {
        guard let records = ZipCentralDirectory.parse(fileURL: url) else { return [] }
        var result = Set<String>()
        for record in records where record.isEncrypted {
            let path = ArchiveSafety.sanitizedRelativePath(record.path) ?? record.path
            result.insert(path)
            result.insert(record.path)
        }
        return result
    }

    // MARK: - Full extraction via SSZipArchive

    static func extractAll(
        url: URL,
        password: String?,
        destination: URL,
        totalBytesHint: UInt64,
        progress: ArchiveProgressHandler?,
        cancellation: CancellationFlag?
    ) throws -> ExtractionSummary {
        if cancellation?.isCancelled == true { throw ArchiveOperationError.cancelled }
        do {
            try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        } catch {
            throw ArchiveOperationError.ioError("ساخت پوشهٔ مقصد ممکن نشد.")
        }

        let records = ZipCentralDirectory.parse(fileURL: url) ?? []
        let entryCount = records.count
        let anyEncrypted = records.contains(where: { $0.isEncrypted })
        let fileCount = records.filter { !$0.isDirectory }.count
        let directoryCount = entryCount - fileCount
        let passwordString = (password?.isEmpty ?? true) ? nil : password
        let total = max(totalBytesHint, 1)
        var processed: UInt64 = 0
        var zipError: NSError?

        let succeeded = SSZipArchive.unzipFile(
            atPath: url.path,
            toDestination: destination.path,
            preserveAttributes: true,
            overwrite: true,
            nestedZipLevel: 0,
            password: passwordString,
            error: &zipError,
            delegate: nil,
            progressHandler: { entry, info, entryNumber, _ in
                processed &+= UInt64(info.uncompressed_size)
                let fraction = entryCount > 0 ? min(1.0, Double(entryNumber) / Double(max(entryCount, 1))) : nil
                progress?(ArchiveProgress(
                    fraction: fraction,
                    currentEntry: entry,
                    processedBytes: min(processed, max(totalBytesHint, processed)),
                    totalBytes: totalBytesHint,
                    entryIndex: Int(entryNumber),
                    entryCount: entryCount
                ))
            },
            completionHandler: nil
        )

        _ = total
        guard succeeded else {
            let message = (zipError?.localizedDescription ?? "").lowercased()
            if message.contains("password") || message.contains("encrypted") {
                throw passwordString == nil ? ArchiveOperationError.passwordRequired : ArchiveOperationError.wrongPassword
            }
            if anyEncrypted {
                throw passwordString == nil ? ArchiveOperationError.passwordRequired : ArchiveOperationError.wrongPassword
            }
            throw ArchiveOperationError.corruptArchive(zipError?.localizedDescription ?? "")
        }
        if cancellation?.isCancelled == true { throw ArchiveOperationError.cancelled }

        return ExtractionSummary(
            destination: destination,
            filesExtracted: fileCount,
            directoriesExtracted: directoryCount,
            skippedUnsafe: 0,
            skippedSymlinks: 0,
            totalBytes: totalBytesHint
        )
    }

    // MARK: - Selective extraction via libarchive

    static func extractSelected(
        url: URL,
        password: String?,
        destination: URL,
        selection: Set<String>,
        totalBytesHint: UInt64,
        progress: ArchiveProgressHandler?,
        cancellation: CancellationFlag?
    ) throws -> ExtractionSummary {
        try LibArchiveEngine.extract(
            url: url,
            format: .zip,
            password: password,
            destination: destination,
            selection: selection,
            totalBytesHint: totalBytesHint,
            progress: progress,
            cancellation: cancellation
        )
    }

    // MARK: - Creation via SSZipArchive

    static func create(
        items: [ArchiveSourceItem],
        destination: URL,
        option: CompressionOption,
        password: String?,
        progress: ArchiveProgressHandler?,
        cancellation: CancellationFlag?
    ) throws {
        if cancellation?.isCancelled == true { throw ArchiveOperationError.cancelled }

        let passwordString = (password?.isEmpty ?? true) ? nil : password
        let useAES = passwordString != nil
        let archive = SSZipArchive(path: destination.path)
        guard archive.open() else {
            try? FileManager.default.removeItem(at: destination)
            throw ArchiveOperationError.ioError("ساخت فایل ZIP ممکن نشد.")
        }

        let fileEntryNames = items.filter { !$0.isDirectory }.map { $0.entryName }
        func directoryHasFiles(_ entryName: String) -> Bool {
            let prefix = entryName + "/"
            return fileEntryNames.contains { $0.hasPrefix(prefix) }
        }

        var success = true
        var completed = 0
        let total = max(items.count, 1)

        for item in items {
            if cancellation?.isCancelled == true { success = false; break }

            let fraction = Double(completed) / Double(total)
            progress?(ArchiveProgress(
                fraction: fraction,
                currentEntry: item.entryName,
                processedBytes: 0,
                totalBytes: 0,
                entryIndex: completed,
                entryCount: items.count
            ))

            if item.isDirectory {
                if !directoryHasFiles(item.entryName) {
                    let ok = archive.writeFolder(atPath: item.url.path, withFolderName: item.entryName, withPassword: passwordString)
                    if !ok { success = false; break }
                }
            } else {
                let ok = archive.writeFile(
                    atPath: item.url.path,
                    withFileName: item.entryName,
                    compressionLevel: option.zipLevel,
                    password: passwordString,
                    aes: useAES
                )
                if !ok { success = false; break }
            }
            completed += 1
        }

        let closed = archive.close()

        if cancellation?.isCancelled == true {
            try? FileManager.default.removeItem(at: destination)
            throw ArchiveOperationError.cancelled
        }
        guard success, closed else {
            try? FileManager.default.removeItem(at: destination)
            throw ArchiveOperationError.ioError("ساخت فایل ZIP کامل نشد.")
        }

        progress?(ArchiveProgress(
            fraction: 1.0,
            currentEntry: destination.lastPathComponent,
            processedBytes: 0,
            totalBytes: 0,
            entryIndex: items.count,
            entryCount: items.count
        ))
    }
}
