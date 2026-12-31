import Foundation
import Unrar

/// RAR4 / RAR5 extraction engine backed by `Unrar.swift` (RARLAB UnRAR library).
/// RAR creation is intentionally not supported (RAR is extract-only by license).
enum UnrarEngine {

    private static func passwordProvided(_ password: String?) -> Bool {
        !(password ?? "").isEmpty
    }

    static func mapError(_ error: Error, password: String?) -> ArchiveOperationError {
        let pw = passwordProvided(password)
        if let unrarError = error as? UnrarError {
            switch unrarError {
            case .missingPassword:
                return .passwordRequired
            case .badPassword:
                return .wrongPassword
            case .badData:
                return pw ? .wrongPassword : .corruptArchive("دادهٔ آرشیو ناقص یا رمزگذاری‌شده است")
            case .badArchive, .unknownFormat:
                return .corruptArchive("ساختار آرشیو RAR خوانده نشد")
            case .eopen:
                return .notFound
            case .noMemory:
                return .ioError("حافظه کافی نیست.")
            case .largeDictionary:
                return .unsupportedOperation("حجم دیکشنری این آرشیو RAR بیش از حد مجاز است.")
            case .unknown:
                return .corruptArchive("")
            }
        }
        return .corruptArchive("")
    }

    // MARK: - Listing

    static func list(url: URL, password: String?) throws -> ArchiveListing {
        let archive: Unrar.Archive
        do {
            archive = try Unrar.Archive(fileURL: url, password: password)
        } catch {
            throw mapError(error, password: password)
        }

        let rawEntries: [Unrar.Entry]
        do {
            rawEntries = try archive.entries()
        } catch {
            throw mapError(error, password: password)
        }

        var entries: [ArchiveEntryInfo] = []
        var anyEncrypted = archive.isHeaderEncrypted
        var index = 0
        for raw in rawEntries {
            let displayPath: String
            let hasUnsafe: Bool
            switch ArchiveSafety.validate(entryPath: raw.fileName) {
            case .success(let safe):
                displayPath = safe.relativePath
                hasUnsafe = false
            case .failure:
                displayPath = raw.fileName
                hasUnsafe = true
            }
            if raw.encrypted { anyEncrypted = true }
            entries.append(ArchiveEntryInfo(
                id: "\(index):\(displayPath)",
                path: displayPath,
                isDirectory: raw.directory,
                uncompressedSize: raw.uncompressedSize,
                compressedSize: raw.compressedSize,
                modificationDate: raw.modified,
                isEncrypted: raw.encrypted,
                isSymlink: false,
                crc32: raw.crc32,
                hasUnsafePath: hasUnsafe
            ))
            index += 1
        }

        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        let archiveSize = ((attrs?[.size] as? NSNumber)?.uint64Value) ?? 0

        return ArchiveListing(
            url: url,
            format: .rar,
            entries: entries,
            archiveSize: archiveSize,
            headerEncrypted: archive.isHeaderEncrypted,
            isEncrypted: anyEncrypted,
            volumeInfo: FormatDetector.multiVolumeInfo(forFileName: url.lastPathComponent)
        )
    }

    // MARK: - Extraction

    static func extract(
        url: URL,
        password: String?,
        destination: URL,
        selection: Set<String>?,
        totalBytesHint: UInt64,
        progress: ArchiveProgressHandler?,
        cancellation: CancellationFlag?
    ) throws -> ExtractionSummary {
        do {
            try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        } catch {
            throw ArchiveOperationError.ioError("ساخت پوشهٔ مقصد ممکن نشد.")
        }

        let archive: Unrar.Archive
        do {
            archive = try Unrar.Archive(fileURL: url, password: password)
        } catch {
            throw mapError(error, password: password)
        }

        let rawEntries: [Unrar.Entry]
        do {
            rawEntries = try archive.entries()
        } catch {
            throw mapError(error, password: password)
        }

        let rootPath = destination.standardizedFileURL.path
        let total = max(totalBytesHint, 1)
        var processed: UInt64 = 0
        var filesExtracted = 0
        var directoriesExtracted = 0
        var skippedUnsafe = 0
        let skippedSymlinks = 0

        for (index, raw) in rawEntries.enumerated() {
            if cancellation?.isCancelled == true { throw ArchiveOperationError.cancelled }

            let safePath: String
            switch ArchiveSafety.validate(entryPath: raw.fileName) {
            case .success(let safe):
                safePath = safe.relativePath
            case .failure:
                skippedUnsafe += 1
                continue
            }

            let targetPath = ArchiveSafety.join(rootPath: rootPath, relativePath: safePath)
            guard ArchiveSafety.isContained(rootPath: rootPath, candidatePath: targetPath) else {
                skippedUnsafe += 1
                continue
            }

            let isSelected = selection == nil || selection!.contains(safePath) || selection!.contains(raw.fileName)
            guard isSelected else { continue }

            if raw.directory {
                do {
                    try FileManager.default.createDirectory(atPath: targetPath, withIntermediateDirectories: true)
                } catch {
                    throw ArchiveOperationError.ioError("ساخت پوشه ممکن نشد: \(safePath)")
                }
                directoriesExtracted += 1
                continue
            }

            let parentPath = (targetPath as NSString).deletingLastPathComponent
            do {
                try FileManager.default.createDirectory(atPath: parentPath, withIntermediateDirectories: true)
            } catch {
                throw ArchiveOperationError.ioError("ساخت پوشه ممکن نشد: \(safePath)")
            }
            FileManager.default.createFile(atPath: targetPath, contents: nil)
            guard let output = try? FileHandle(forWritingTo: URL(fileURLWithPath: targetPath)) else {
                throw ArchiveOperationError.ioError("نوشتن فایل ممکن نشد: \(safePath)")
            }

            do {
                try archive.extract(raw) { data, _ in
                    if !data.isEmpty { output.write(data) }
                    processed &+= UInt64(data.count)
                    let fraction = min(1.0, Double(processed) / Double(total))
                    progress?(ArchiveProgress(
                        fraction: fraction,
                        currentEntry: safePath,
                        processedBytes: processed,
                        totalBytes: totalBytesHint,
                        entryIndex: index,
                        entryCount: rawEntries.count
                    ))
                }
                try? output.close()
            } catch {
                try? output.close()
                try? FileManager.default.removeItem(atPath: targetPath)
                throw mapError(error, password: password)
            }

            filesExtracted += 1
        }

        return ExtractionSummary(
            destination: destination,
            filesExtracted: filesExtracted,
            directoriesExtracted: directoriesExtracted,
            skippedUnsafe: skippedUnsafe,
            skippedSymlinks: skippedSymlinks,
            totalBytes: processed
        )
    }

    // MARK: - Integrity test

    static func test(
        url: URL,
        password: String?,
        progress: ArchiveProgressHandler?,
        cancellation: CancellationFlag?
    ) throws -> IntegrityTestResult {
        let archive: Unrar.Archive
        do {
            archive = try Unrar.Archive(fileURL: url, password: password)
        } catch {
            throw mapError(error, password: password)
        }

        let rawEntries: [Unrar.Entry]
        do {
            rawEntries = try archive.entries()
        } catch {
            throw mapError(error, password: password)
        }

        var filesChecked = 0
        var totalBytes: UInt64 = 0

        for (index, raw) in rawEntries.enumerated() {
            if cancellation?.isCancelled == true { throw ArchiveOperationError.cancelled }
            if raw.directory { continue }
            do {
                try archive.extract(raw) { data, _ in
                    totalBytes &+= UInt64(data.count)
                    progress?(ArchiveProgress(
                        fraction: Double(index + 1) / Double(max(rawEntries.count, 1)),
                        currentEntry: raw.fileName,
                        processedBytes: totalBytes,
                        totalBytes: 0,
                        entryIndex: index,
                        entryCount: rawEntries.count
                    ))
                }
            } catch {
                throw mapError(error, password: password)
            }
            filesChecked += 1
        }

        return IntegrityTestResult(filesChecked: filesChecked, totalBytes: totalBytes)
    }

    // MARK: - Password check

    static func verifyPassword(url: URL, password: String) throws -> Bool {
        do {
            let archive = try Unrar.Archive(fileURL: url, password: password)
            let entries = try archive.entries()
            let encryptedEntries = entries.filter { $0.encrypted && !$0.directory }
            if let probe = encryptedEntries.first {
                var received = 0
                try archive.extract(probe) { data, _ in
                    received += data.count
                }
                _ = received
            }
            return true
        } catch let error as UnrarError {
            switch error {
            case .badPassword, .missingPassword:
                return false
            case .badData:
                return false
            default:
                throw mapError(error, password: password)
            }
        } catch {
            throw mapError(error, password: password)
        }
    }
}
