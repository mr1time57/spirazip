import Foundation

/// Facade that routes every archive operation to the right engine.
public enum ArchiveService {

    // MARK: - Multi-volume resolution

    /// When a continuation volume (e.g. `archive.part2.rar`) is opened, switch to the first
    /// volume beside it so UnRAR can follow the chain from the start.
    public static func resolvedArchiveURL(for url: URL) -> URL {
        let name = url.lastPathComponent
        guard FormatDetector.isContinuationVolume(name) else { return url }
        let directory = url.deletingLastPathComponent()
        let siblings = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        if let first = FormatDetector.firstVolumeName(forFileName: name, among: siblings) {
            return directory.appendingPathComponent(first)
        }
        return url
    }

    private static func formatOf(_ url: URL) throws -> ArchiveFormatKind {
        guard let format = FormatDetector.format(forFileName: url.lastPathComponent) else {
            throw ArchiveOperationError.unsupportedFormat
        }
        return format
    }

    // MARK: - Listing

    public static func list(url rawURL: URL, password: String? = nil) throws -> ArchiveListing {
        let url = resolvedArchiveURL(for: rawURL)
        let format = try formatOf(url)
        switch format {
        case .zip:
            return try ZipEngine.list(url: url)
        case .rar:
            return try UnrarEngine.list(url: url, password: password)
        default:
            return try LibArchiveEngine.list(url: url, format: format, password: password)
        }
    }

    // MARK: - Extraction

    public static func extract(
        url rawURL: URL,
        password: String? = nil,
        destination: URL,
        selection: Set<String>? = nil,
        listing: ArchiveListing? = nil,
        progress: ArchiveProgressHandler? = nil,
        cancellation: CancellationFlag? = nil
    ) throws -> ExtractionSummary {
        let url = resolvedArchiveURL(for: rawURL)
        let format = try formatOf(url)
        let info = try listing ?? list(url: url, password: password)
        let hasUnsafeEntries = info.entries.contains(where: { $0.hasUnsafePath })

        let totalBytes: UInt64
        if let selection {
            totalBytes = info.entries.reduce(UInt64(0)) { partial, entry in
                if entry.isDirectory { return partial }
                let wanted = selection.contains(entry.path)
                return wanted ? partial &+ entry.uncompressedSize : partial
            }
        } else {
            totalBytes = info.totalUncompressed
        }

        switch format {
        case .zip:
            if selection == nil && !hasUnsafeEntries {
                return try ZipEngine.extractAll(
                    url: url,
                    password: password,
                    destination: destination,
                    totalBytesHint: totalBytes,
                    progress: progress,
                    cancellation: cancellation
                )
            }
            let selected: Set<String>
            if let selection {
                selected = selection
            } else {
                selected = Set(info.entries.filter { !$0.hasUnsafePath }.map { $0.path })
            }
            return try ZipEngine.extractSelected(
                url: url,
                password: password,
                destination: destination,
                selection: selected,
                totalBytesHint: totalBytes,
                progress: progress,
                cancellation: cancellation
            )
        case .rar:
            return try UnrarEngine.extract(
                url: url,
                password: password,
                destination: destination,
                selection: selection,
                totalBytesHint: totalBytes,
                progress: progress,
                cancellation: cancellation
            )
        default:
            return try LibArchiveEngine.extract(
                url: url,
                format: format,
                password: password,
                destination: destination,
                selection: selection,
                totalBytesHint: totalBytes,
                progress: progress,
                cancellation: cancellation
            )
        }
    }

    // MARK: - Integrity test

    public static func test(
        url rawURL: URL,
        password: String? = nil,
        listing: ArchiveListing? = nil,
        progress: ArchiveProgressHandler? = nil,
        cancellation: CancellationFlag? = nil
    ) throws -> IntegrityTestResult {
        let url = resolvedArchiveURL(for: rawURL)
        let format = try formatOf(url)
        _ = listing
        switch format {
        case .rar:
            return try UnrarEngine.test(url: url, password: password, progress: progress, cancellation: cancellation)
        default:
            return try LibArchiveEngine.test(url: url, format: format, password: password, progress: progress, cancellation: cancellation)
        }
    }

    // MARK: - Password check

    public static func verifyPassword(url rawURL: URL, password: String, listing: ArchiveListing) throws -> Bool {
        let url = resolvedArchiveURL(for: rawURL)
        switch listing.format {
        case .rar:
            return try UnrarEngine.verifyPassword(url: url, password: password)
        case .zip:
            let encrypted = ZipEngine.encryptedEntryPaths(in: url)
            return try LibArchiveEngine.verifyPassword(url: url, format: .zip, password: password, encryptedPaths: encrypted)
        default:
            let encrypted = Set(listing.entries.filter { $0.isEncrypted }.map { $0.path })
            return try LibArchiveEngine.verifyPassword(url: url, format: listing.format, password: password, encryptedPaths: encrypted)
        }
    }

    // MARK: - Creation

    /// Builds the final output file name, adding the format extension when missing.
    public static func outputFileName(baseName: String, format: CreateFormatKind) -> String {
        let trimmed = baseName.trimmingCharacters(in: .whitespacesAndNewlines)
        let fallback = trimmed.isEmpty ? "آرشیو" : trimmed
        let ext = "." + format.fileExtension
        if fallback.lowercased().hasSuffix(ext) {
            return fallback
        }
        return fallback + ext
    }

    @discardableResult
    public static func create(
        items urls: [URL],
        destinationDirectory: URL,
        fileName: String,
        format: CreateFormatKind,
        option: CompressionOption,
        password: String? = nil,
        progress: ArchiveProgressHandler? = nil,
        cancellation: CancellationFlag? = nil
    ) throws -> URL {
        let finalName = outputFileName(baseName: fileName, format: format)
        let destinationURL = FileSystemService.uniqueURL(forName: finalName, in: destinationDirectory)
        let sourceItems = FileSystemService.collectSourceItems(urls: urls, excluding: destinationURL.standardizedFileURL.path)
        guard sourceItems.contains(where: { !$0.isDirectory }) else {
            throw ArchiveOperationError.ioError("فایلی برای فشرده‌سازی انتخاب نشده است.")
        }
        switch format {
        case .zip:
            try ZipEngine.create(
                items: sourceItems,
                destination: destinationURL,
                option: option,
                password: password,
                progress: progress,
                cancellation: cancellation
            )
        default:
            try LibArchiveEngine.create(
                items: sourceItems,
                destination: destinationURL,
                format: format,
                option: option,
                progress: progress,
                cancellation: cancellation
            )
        }
        return destinationURL
    }
}
