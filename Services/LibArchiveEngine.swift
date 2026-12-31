import Foundation
import Darwin
import libarchive

/// libarchive-backed engine for 7Z, TAR family and every other non-ZIP/non-RAR format.
///
/// All functions are synchronous and meant to be called from a background thread.
/// Every entry path is validated by `ArchiveSafety` before anything is written to disk.
enum LibArchiveEngine {

    // MARK: - Locale helpers (libarchive name conversion follows the thread locale)

    private static let lcAllMask: Int32 = LC_COLLATE_MASK | LC_CTYPE_MASK | LC_MESSAGES_MASK
        | LC_MONETARY_MASK | LC_NUMERIC_MASK | LC_TIME_MASK

    private static let utf8Locale: locale_t? = {
        for name in ["en_US.UTF-8", "UTF-8", "C.UTF-8"] {
            if let loc = name.withCString({ newlocale(lcAllMask, $0, nil) }) {
                return loc
            }
        }
        return nil
    }()

    private static func withUTF8Locale<T>(_ body: () throws -> T) rethrows -> T {
        guard let loc = utf8Locale else { return try body() }
        let previous = uselocale(loc)
        defer { if previous != nil { _ = uselocale(previous) } }
        return try body()
    }

    // MARK: - Small C helpers

    private static func errorString(_ handle: OpaquePointer?) -> String {
        guard let cstr = archive_error_string(handle) else { return "" }
        return String(cString: cstr)
    }

    private static func decodeName(_ utf8: UnsafePointer<CChar>?, _ fallback: UnsafePointer<CChar>?) -> String {
        if let utf8 { return String(cString: utf8) }
        if let fallback { return String(cString: fallback) }
        return ""
    }

    private static func entryPathname(_ entry: OpaquePointer?) -> String {
        decodeName(archive_entry_pathname_utf8(entry), archive_entry_pathname(entry))
    }

    private static func isSuccess(_ rc: Int32) -> Bool {
        rc == ARCHIVE_OK || rc == ARCHIVE_WARN
    }

    static func mapReadError(_ handle: OpaquePointer?, _ rc: Int32, passwordProvided: Bool) -> ArchiveOperationError {
        let message = errorString(handle)
        let lower = message.lowercased()
        if lower.contains("passphrase") || lower.contains("password") || lower.contains("encrypt") || lower.contains("decrypt") {
            return passwordProvided ? .wrongPassword : .passwordRequired
        }
        if lower.contains("truncated") || lower.contains("corrupt") || lower.contains("damaged") || lower.contains("malformed")
            || lower.contains("unrecognized") || lower.contains("not a valid") || lower.contains("bad ") {
            return .corruptArchive(detail: message)
        }
        if lower.contains("no such file") || lower.contains("cannot open") || lower.contains("failed to open") {
            return .notFound
        }
        return .corruptArchive(detail: message.isEmpty ? "کد \(rc)" : message)
    }

    // MARK: - Opening archives

    private static func openReadHandle(url: URL, password: String?, includeRaw: Bool) throws -> OpaquePointer {
        guard let handle = archive_read_new() else {
            throw ArchiveOperationError.ioError("حافظه کافی نیست.")
        }
        _ = archive_read_support_format_all(handle)
        _ = archive_read_support_filter_all(handle)
        if includeRaw {
            _ = archive_read_support_format_raw(handle)
        }
        if let password, !password.isEmpty {
            let rc = password.withCString { archive_read_add_passphrase(handle, $0) }
            guard isSuccess(rc) else {
                let error = mapReadError(handle, rc, passwordProvided: true)
                archive_read_free(handle)
                throw error
            }
        }
        let openRC = url.path.withCString { archive_read_open_filename(handle, $0, 64 * 1024) }
        guard isSuccess(openRC) else {
            let error = mapReadError(handle, openRC, passwordProvided: !(password ?? "").isEmpty)
            archive_read_free(handle)
            throw error
        }
        return handle
    }

    private static func closeReadHandle(_ handle: OpaquePointer) {
        _ = archive_read_close(handle)
        archive_read_free(handle)
    }

    private static func canonicalDirectoryPath(_ directory: URL) throws -> String {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        } catch {
            throw ArchiveOperationError.ioError("ساخت پوشهٔ مقصد ممکن نشد.")
        }
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        let resolved: String? = directory.path.withCString { input in
            buffer.withUnsafeMutableBufferPointer { out in
                realpath(input, out.baseAddress).map { String(cString: $0) }
            }
        }
        guard var resolvedPath = resolved else {
            throw ArchiveOperationError.ioError("دسترسی به پوشهٔ مقصد ممکن نشد.")
        }
        if !resolvedPath.hasSuffix("/") { resolvedPath += "/" }
        return resolvedPath
    }

    // MARK: - Listing

    static func list(url: URL, format: ArchiveFormatKind, password: String?) throws -> ArchiveListing {
        let handle = try openReadHandle(url: url, password: password, includeRaw: format.isSingleFileCompressed)
        defer { closeReadHandle(handle) }

        let passwordProvided = !(password ?? "").isEmpty
        var entries: [ArchiveEntryInfo] = []
        var anyEncrypted = false

        try withUTF8Locale {
            var index = 0
            while true {
                var entryPtr: OpaquePointer?
                let rc = archive_read_next_header(handle, &entryPtr)
                if rc == ARCHIVE_EOF { break }
                guard isSuccess(rc) else {
                    throw mapReadError(handle, rc, passwordProvided: passwordProvided)
                }
                guard let entry = entryPtr else { continue }

                let rawPath = entryPathname(entry)
                let displayPath: String
                let displayName: String?
                let hasUnsafe: Bool

                if format.isSingleFileCompressed {
                    let derived = FormatDetector.decompressedOutputName(forArchiveFileName: url.lastPathComponent)
                    displayPath = derived
                    displayName = derived
                    hasUnsafe = false
                } else {
                    switch ArchiveSafety.validate(entryPath: rawPath) {
                    case .success(let safe):
                        displayPath = safe.relativePath
                        displayName = nil
                        hasUnsafe = false
                    case .failure:
                        displayPath = rawPath
                        displayName = nil
                        hasUnsafe = true
                    }
                }

                let fileType = UInt32(archive_entry_filetype(entry))
                let isDirectory = fileType == 0o040000 || rawPath.hasSuffix("/")
                let isSymlink = fileType == 0o120000
                let rawSize = archive_entry_size(entry)
                let size = rawSize > 0 ? UInt64(rawSize) : 0
                let encrypted = archive_entry_is_encrypted(entry) != 0
                if encrypted { anyEncrypted = true }

                var modificationDate: Date?
                if archive_entry_mtime_is_set(entry) != 0 {
                    let seconds = Double(archive_entry_mtime(entry))
                    let nanos = Double(archive_entry_mtime_nsec(entry)) / 1_000_000_000
                    modificationDate = Date(timeIntervalSince1970: seconds + nanos)
                }

                entries.append(ArchiveEntryInfo(
                    id: "\(index):\(displayPath)",
                    path: displayPath,
                    name: displayName,
                    isDirectory: isDirectory,
                    uncompressedSize: size,
                    compressedSize: nil,
                    modificationDate: modificationDate,
                    isEncrypted: encrypted,
                    isSymlink: isSymlink,
                    crc32: nil,
                    hasUnsafePath: hasUnsafe
                ))
                index += 1
                _ = archive_read_data_skip(handle)
            }
        }

        if archive_read_has_encrypted_entries(handle) > 0 {
            anyEncrypted = true
        }

        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        let archiveSize = ((attrs?[.size] as? NSNumber)?.uint64Value) ?? 0

        return ArchiveListing(
            url: url,
            format: format,
            entries: entries,
            archiveSize: archiveSize,
            headerEncrypted: false,
            isEncrypted: anyEncrypted,
            volumeInfo: FormatDetector.multiVolumeInfo(forFileName: url.lastPathComponent)
        )
    }

    // MARK: - Extraction

    static func extract(
        url: URL,
        format: ArchiveFormatKind,
        password: String?,
        destination: URL,
        selection: Set<String>?,
        totalBytesHint: UInt64,
        progress: ArchiveProgressHandler?,
        cancellation: CancellationFlag?
    ) throws -> ExtractionSummary {
        let destinationPrefix = try canonicalDirectoryPath(destination)
        let readHandle = try openReadHandle(url: url, password: password, includeRaw: format.isSingleFileCompressed)
        defer { closeReadHandle(readHandle) }

        guard let writeHandle = archive_write_disk_new() else {
            throw ArchiveOperationError.ioError("حافظه کافی نیست.")
        }
        defer {
            _ = archive_write_close(writeHandle)
            archive_write_free(writeHandle)
        }

        let diskFlags = Int32(ARCHIVE_EXTRACT_TIME)
            | Int32(ARCHIVE_EXTRACT_PERM)
            | Int32(ARCHIVE_EXTRACT_SECURE_SYMLINKS)
            | Int32(ARCHIVE_EXTRACT_SECURE_NODOTDOT)
            | Int32(ARCHIVE_EXTRACT_SAFE_WRITES)
            | Int32(ARCHIVE_EXTRACT_UNLINK)
        let optionsRC = archive_write_disk_set_options(writeHandle, diskFlags)
        guard isSuccess(optionsRC) else {
            throw ArchiveOperationError.ioError(errorString(writeHandle))
        }
        _ = archive_write_disk_set_standard_lookup(writeHandle)

        let passwordProvided = !(password ?? "").isEmpty
        let total = max(totalBytesHint, 1)
        var processed: UInt64 = 0
        var filesExtracted = 0
        var directoriesExtracted = 0
        var skippedUnsafe = 0
        var skippedSymlinks = 0
        var entryIndex = 0
        var entryCount = 0

        try withUTF8Locale {
            while true {
                if cancellation?.isCancelled == true { throw ArchiveOperationError.cancelled }

                var entryPtr: OpaquePointer?
                let rc = archive_read_next_header(readHandle, &entryPtr)
                if rc == ARCHIVE_EOF { break }
                guard isSuccess(rc) else {
                    throw mapReadError(readHandle, rc, passwordProvided: passwordProvided)
                }
                guard let entry = entryPtr else { continue }

                let rawPath = entryPathname(entry)
                let fileType = UInt32(archive_entry_filetype(entry))
                let isDirectory = fileType == 0o040000 || rawPath.hasSuffix("/")
                let isSymlink = fileType == 0o120000

                let relative: String?
                let hasUnsafe: Bool
                if format.isSingleFileCompressed {
                    relative = FormatDetector.decompressedOutputName(forArchiveFileName: url.lastPathComponent)
                    hasUnsafe = relative == nil
                } else {
                    switch ArchiveSafety.validate(entryPath: rawPath) {
                    case .success(let safe):
                        relative = safe.relativePath
                        hasUnsafe = false
                    case .failure:
                        relative = nil
                        hasUnsafe = true
                    }
                }

                let selectionKey = relative ?? rawPath
                let isSelected = selection == nil || selection!.contains(selectionKey) || selection!.contains(rawPath)
                guard isSelected else {
                    _ = archive_read_data_skip(readHandle)
                    entryIndex += 1
                    continue
                }

                guard !hasUnsafe, let relPath = relative, !relPath.isEmpty else {
                    skippedUnsafe += 1
                    _ = archive_read_data_skip(readHandle)
                    entryIndex += 1
                    continue
                }
                if isSymlink {
                    skippedSymlinks += 1
                    _ = archive_read_data_skip(readHandle)
                    entryIndex += 1
                    continue
                }

                let rootedPath = destinationPrefix + relPath
                guard ArchiveSafety.isContained(rootPath: destinationPrefix, candidatePath: rootedPath) else {
                    skippedUnsafe += 1
                    _ = archive_read_data_skip(readHandle)
                    entryIndex += 1
                    continue
                }

                entryCount += 1
                archive_entry_set_pathname(entry, rootedPath)
                // Never recreate hard links: they could point outside the destination.
                archive_entry_set_hardlink(entry, nil)

                let headerRC = archive_write_header(writeHandle, entry)
                guard isSuccess(headerRC) else {
                    throw ArchiveOperationError.ioError(errorString(writeHandle))
                }

                if isDirectory {
                    directoriesExtracted += 1
                    progress?(ArchiveProgress(
                        fraction: min(1.0, Double(processed) / Double(total)),
                        currentEntry: relPath,
                        processedBytes: processed,
                        totalBytes: totalBytesHint,
                        entryIndex: entryIndex,
                        entryCount: entryCount
                    ))
                } else {
                    try copyEntryData(
                        readHandle: readHandle,
                        writeHandle: writeHandle,
                        passwordProvided: passwordProvided,
                        cancellation: cancellation
                    ) { added in
                        processed &+= added
                        progress?(ArchiveProgress(
                            fraction: min(1.0, Double(processed) / Double(total)),
                            currentEntry: relPath,
                            processedBytes: processed,
                            totalBytes: totalBytesHint,
                            entryIndex: entryIndex,
                            entryCount: entryCount
                        ))
                    }
                    filesExtracted += 1
                }

                let finishRC = archive_write_finish_entry(writeHandle)
                guard isSuccess(finishRC) else {
                    throw ArchiveOperationError.ioError(errorString(writeHandle))
                }
                entryIndex += 1
            }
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

    private static func copyEntryData(
        readHandle: OpaquePointer,
        writeHandle: OpaquePointer,
        passwordProvided: Bool,
        cancellation: CancellationFlag?,
        onBytes: (UInt64) -> Void
    ) throws {
        while true {
            if cancellation?.isCancelled == true { throw ArchiveOperationError.cancelled }
            var buffer: UnsafeRawPointer?
            var size = 0
            var offset: la_int64_t = 0
            let rc = archive_read_data_block(readHandle, &buffer, &size, &offset)
            if rc == ARCHIVE_EOF { return }
            guard isSuccess(rc) else {
                throw mapReadError(readHandle, rc, passwordProvided: passwordProvided)
            }
            guard let buffer, size > 0 else { continue }
            let written = archive_write_data_block(writeHandle, buffer, size, offset)
            if written < 0 {
                throw ArchiveOperationError.ioError(errorString(writeHandle))
            }
            onBytes(UInt64(size))
        }
    }

    // MARK: - Integrity test

    static func test(
        url: URL,
        format: ArchiveFormatKind,
        password: String?,
        progress: ArchiveProgressHandler?,
        cancellation: CancellationFlag?
    ) throws -> IntegrityTestResult {
        let readHandle = try openReadHandle(url: url, password: password, includeRaw: format.isSingleFileCompressed)
        defer { closeReadHandle(readHandle) }

        let passwordProvided = !(password ?? "").isEmpty
        var filesChecked = 0
        var totalBytes: UInt64 = 0
        let bufferSize = 128 * 1024

        try withUTF8Locale {
            while true {
                if cancellation?.isCancelled == true { throw ArchiveOperationError.cancelled }
                var entryPtr: OpaquePointer?
                let rc = archive_read_next_header(readHandle, &entryPtr)
                if rc == ARCHIVE_EOF { break }
                guard isSuccess(rc) else {
                    throw mapReadError(readHandle, rc, passwordProvided: passwordProvided)
                }
                guard let entry = entryPtr else { continue }

                let rawPath = entryPathname(entry)
                let fileType = UInt32(archive_entry_filetype(entry))
                let isDirectory = fileType == 0o040000 || rawPath.hasSuffix("/")

                if isDirectory {
                    _ = archive_read_data_skip(readHandle)
                    continue
                }

                var buffer = [UInt8](repeating: 0, count: bufferSize)
                while true {
                    if cancellation?.isCancelled == true { throw ArchiveOperationError.cancelled }
                    let readCount: la_ssize_t = buffer.withUnsafeMutableBytes { raw in
                        archive_read_data(readHandle, raw.baseAddress, raw.count)
                    }
                    if readCount == 0 { break }
                    if readCount < 0 {
                        throw mapReadError(readHandle, Int32(readCount), passwordProvided: passwordProvided)
                    }
                    totalBytes &+= UInt64(readCount)
                    progress?(ArchiveProgress(
                        fraction: nil,
                        currentEntry: rawPath,
                        processedBytes: totalBytes,
                        totalBytes: 0,
                        entryIndex: filesChecked,
                        entryCount: 0
                    ))
                }
                filesChecked += 1
            }
        }

        return IntegrityTestResult(filesChecked: filesChecked, totalBytes: totalBytes)
    }

    // MARK: - Password check

    /// Drains encrypted entries to confirm the passphrase is correct.
    /// When `encryptedPaths` is nil, the first encrypted entry found is enough.
    static func verifyPassword(
        url: URL,
        format: ArchiveFormatKind,
        password: String,
        encryptedPaths: Set<String>?
    ) throws -> Bool {
        let handle = try openReadHandle(url: url, password: password, includeRaw: format.isSingleFileCompressed)
        defer { closeReadHandle(handle) }

        do {
            var verified = false
            try withUTF8Locale {
                while true {
                    var entryPtr: OpaquePointer?
                    let rc = archive_read_next_header(handle, &entryPtr)
                    if rc == ARCHIVE_EOF { break }
                    guard isSuccess(rc) else {
                        throw mapReadError(handle, rc, passwordProvided: true)
                    }
                    guard let entry = entryPtr else { continue }
                    let encrypted = archive_entry_is_encrypted(entry) != 0
                    let rawPath = entryPathname(entry)
                    let sanitized = ArchiveSafety.sanitizedRelativePath(rawPath) ?? rawPath
                    let shouldCheck = encrypted && (encryptedPaths == nil || encryptedPaths!.isEmpty || encryptedPaths!.contains(sanitized) || encryptedPaths!.contains(rawPath))
                    if shouldCheck {
                        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
                        while true {
                            let readCount: la_ssize_t = buffer.withUnsafeMutableBytes { raw in
                                archive_read_data(handle, raw.baseAddress, raw.count)
                            }
                            if readCount == 0 { break }
                            if readCount < 0 {
                                throw mapReadError(handle, Int32(readCount), passwordProvided: true)
                            }
                        }
                        verified = true
                        if encryptedPaths == nil || encryptedPaths!.isEmpty {
                            break
                        }
                    } else {
                        _ = archive_read_data_skip(handle)
                    }
                }
            }
            _ = verified
            return true
        } catch let error as ArchiveOperationError {
            if error == .wrongPassword || error == .passwordRequired { return false }
            throw error
        }
    }

    // MARK: - Creation

    static func create(
        items: [ArchiveSourceItem],
        destination: URL,
        format: CreateFormatKind,
        option: CompressionOption,
        progress: ArchiveProgressHandler?,
        cancellation: CancellationFlag?
    ) throws {
        guard let writeHandle = archive_write_new() else {
            throw ArchiveOperationError.ioError("حافظه کافی نیست.")
        }
        defer { archive_write_free(writeHandle) }

        // 1. Format
        let formatRC: Int32
        switch format {
        case .zip:
            formatRC = archive_write_set_format_pax_restricted(writeHandle)
        case .sevenZip:
            formatRC = archive_write_set_format_7zip(writeHandle)
        case .tar, .tarGz, .tarBz2, .tarXz, .tarZst:
            formatRC = archive_write_set_format_pax_restricted(writeHandle)
        }
        guard isSuccess(formatRC) else {
            throw ArchiveOperationError.ioError(errorString(writeHandle))
        }

        // 2. Filter
        let filterRC: Int32
        switch format {
        case .tarGz:
            filterRC = archive_write_add_filter_gzip(writeHandle)
        case .tarBz2:
            filterRC = archive_write_add_filter_bzip2(writeHandle)
        case .tarXz:
            filterRC = archive_write_add_filter_xz(writeHandle)
        case .tarZst:
            filterRC = archive_write_add_filter_zstd(writeHandle)
        default:
            filterRC = archive_write_add_filter_none(writeHandle)
        }
        guard isSuccess(filterRC) else {
            throw ArchiveOperationError.ioError(errorString(writeHandle))
        }

        // 3. Compression options (best effort: unsupported options keep defaults)
        switch format {
        case .sevenZip:
            let compressionRC = archive_write_set_format_option(writeHandle, "7zip", "compression", option.sevenZipMethod)
            if isSuccess(compressionRC) {
                _ = archive_write_set_format_option(writeHandle, "7zip", "compression-level", String(option.levelNumber))
            }
        case .tarGz:
            let rc = archive_write_set_filter_option(writeHandle, "gzip", "compression-level", String(option.levelNumber))
            _ = rc
        case .tarBz2:
            if option != .store {
                _ = archive_write_set_filter_option(writeHandle, "bzip2", "compression-level", String(option.levelNumber))
            }
        case .tarXz:
            if option != .store {
                _ = archive_write_set_filter_option(writeHandle, "xz", "compression-level", String(option.levelNumber))
            }
        case .tarZst:
            if option != .store {
                _ = archive_write_set_filter_option(writeHandle, "zstd", "compression-level", String(max(1, option.levelNumber)))
            }
        case .tar, .zip:
            break
        }

        if cancellation?.isCancelled == true { throw ArchiveOperationError.cancelled }

        // 4. Open output file
        let openRC = destination.path.withCString { archive_write_open_filename(writeHandle, $0) }
        guard isSuccess(openRC) else {
            let message = errorString(writeHandle)
            try? FileManager.default.removeItem(at: destination)
            throw ArchiveOperationError.ioError(message.isEmpty ? "ساخت فایل آرشیو ممکن نشد." : message)
        }

        let totalBytes: UInt64 = items.reduce(UInt64(0)) { partial, item in
            item.isDirectory ? partial : partial &+ item.size
        }
        var processed: UInt64 = 0

        do {
            for (index, item) in items.enumerated() {
                if cancellation?.isCancelled == true { throw ArchiveOperationError.cancelled }
                guard let entry = archive_entry_new() else {
                    throw ArchiveOperationError.ioError("حافظه کافی نیست.")
                }
                defer { archive_entry_free(entry) }

                archive_entry_set_pathname(entry, item.entryName)
                if item.isDirectory {
                    archive_entry_set_filetype(entry, UInt32(0o040000))
                    archive_entry_set_perm(entry, 0o755)
                    archive_entry_set_size(entry, 0)
                } else {
                    archive_entry_set_filetype(entry, UInt32(0o100000))
                    archive_entry_set_perm(entry, 0o644)
                    archive_entry_set_size(entry, Int64(item.size))
                }
                if let date = item.modificationDate {
                    archive_entry_set_mtime(entry, time_t(date.timeIntervalSince1970), 0)
                }

                let headerRC = archive_write_header(writeHandle, entry)
                guard isSuccess(headerRC) else {
                    throw ArchiveOperationError.ioError(errorString(writeHandle))
                }

                if !item.isDirectory {
                    try writeFileContents(item.url, to: writeHandle, cancellation: cancellation) { added in
                        processed &+= added
                        let fraction = totalBytes > 0 ? min(1.0, Double(processed) / Double(totalBytes)) : 1.0
                        progress?(ArchiveProgress(
                            fraction: fraction,
                            currentEntry: item.entryName,
                            processedBytes: processed,
                            totalBytes: totalBytes,
                            entryIndex: index,
                            entryCount: items.count
                        ))
                    }
                } else {
                    let fraction = totalBytes > 0 ? min(1.0, Double(processed) / Double(totalBytes)) : 0
                    progress?(ArchiveProgress(
                        fraction: fraction,
                        currentEntry: item.entryName + "/",
                        processedBytes: processed,
                        totalBytes: totalBytes,
                        entryIndex: index,
                        entryCount: items.count
                    ))
                }

                let finishRC = archive_write_finish_entry(writeHandle)
                guard isSuccess(finishRC) else {
                    throw ArchiveOperationError.ioError(errorString(writeHandle))
                }
            }

            let closeRC = archive_write_close(writeHandle)
            guard isSuccess(closeRC) else {
                throw ArchiveOperationError.ioError(errorString(writeHandle))
            }
        } catch {
            _ = archive_write_close(writeHandle)
            try? FileManager.default.removeItem(at: destination)
            throw error
        }

        progress?(ArchiveProgress(
            fraction: 1.0,
            currentEntry: destination.lastPathComponent,
            processedBytes: processed,
            totalBytes: totalBytes,
            entryIndex: items.count,
            entryCount: items.count
        ))
    }

    private static func writeFileContents(
        _ url: URL,
        to handle: OpaquePointer,
        cancellation: CancellationFlag?,
        onBytes: (UInt64) -> Void
    ) throws {
        guard let fileHandle = try? FileHandle(forReadingFrom: url) else {
            throw ArchiveOperationError.ioError("خواندن فایل ممکن نشد: \(url.lastPathComponent)")
        }
        defer { try? fileHandle.close() }

        while true {
            if cancellation?.isCancelled == true { throw ArchiveOperationError.cancelled }
            let data: Data?
            do {
                data = try fileHandle.read(upToCount: 256 * 1024)
            } catch {
                throw ArchiveOperationError.ioError("خواندن فایل ممکن نشد: \(url.lastPathComponent)")
            }
            guard let chunk = data, !chunk.isEmpty else { break }

            try chunk.withUnsafeBytes { raw -> Void in
                guard let base = raw.baseAddress else { return }
                var offset = 0
                while offset < chunk.count {
                    let written = archive_write_data(handle, base + offset, chunk.count - offset)
                    if written < 0 {
                        throw ArchiveOperationError.ioError(errorString(handle))
                    }
                    if written == 0 { break }
                    offset += Int(written)
                }
            }
            onBytes(UInt64(chunk.count))
        }
    }
}
