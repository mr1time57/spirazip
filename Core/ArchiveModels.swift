import Foundation

// MARK: - Archive formats

/// Every archive / compressed container format SpiraZip knows how to recognise.
public enum ArchiveFormatKind: String, CaseIterable, Sendable, Codable {
    case zip
    case sevenZip
    case rar
    case tar
    case tarGz
    case tarBz2
    case tarXz
    case tarZst
    case tarLz4
    case gzip
    case bzip2
    case xz
    case zstd
    case lz4
    case iso
    case cab
    case cpio
    case ar

    /// Short label used in badges and rows.
    public var displayName: String {
        switch self {
        case .zip: return "ZIP"
        case .sevenZip: return "7Z"
        case .rar: return "RAR"
        case .tar: return "TAR"
        case .tarGz: return "TAR.GZ"
        case .tarBz2: return "TAR.BZ2"
        case .tarXz: return "TAR.XZ"
        case .tarZst: return "TAR.ZST"
        case .tarLz4: return "TAR.LZ4"
        case .gzip: return "GZ"
        case .bzip2: return "BZ2"
        case .xz: return "XZ"
        case .zstd: return "ZST"
        case .lz4: return "LZ4"
        case .iso: return "ISO"
        case .cab: return "CAB"
        case .cpio: return "CPIO"
        case .ar: return "AR"
        }
    }

    public var isZipContainer: Bool { self == .zip }

    public var isRar: Bool { self == .rar }

    /// True when the format is a single compressed file (not a container with entries).
    public var isSingleFileCompressed: Bool {
        switch self {
        case .gzip, .bzip2, .xz, .zstd, .lz4: return true
        default: return false
        }
    }

    /// True for formats that can only be read, never created by SpiraZip.
    public var isExtractOnly: Bool {
        switch self {
        case .rar, .iso, .cab, .cpio, .ar, .tarLz4, .gzip, .bzip2, .xz, .zstd, .lz4:
            return true
        default:
            return false
        }
    }
}

// MARK: - Create formats

/// Formats the user can pick when creating an archive.
public enum CreateFormatKind: String, CaseIterable, Identifiable, Sendable {
    case zip
    case sevenZip
    case tar
    case tarGz
    case tarBz2
    case tarXz
    case tarZst

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .zip: return "ZIP"
        case .sevenZip: return "7Z"
        case .tar: return "TAR"
        case .tarGz: return "TAR.GZ"
        case .tarBz2: return "TAR.BZ2"
        case .tarXz: return "TAR.XZ"
        case .tarZst: return "TAR.ZST"
        }
    }

    public var fileExtension: String {
        switch self {
        case .zip: return "zip"
        case .sevenZip: return "7z"
        case .tar: return "tar"
        case .tarGz: return "tar.gz"
        case .tarBz2: return "tar.bz2"
        case .tarXz: return "tar.xz"
        case .tarZst: return "tar.zst"
        }
    }

    public var note: String {
        switch self {
        case .zip:
            return "رمزگذاری AES-256 اختیاری پشتیبانی می‌شود."
        case .sevenZip:
            return "فشرده‌سازی LZMA2 با نسبت بالا. رمزگذاری در ساخت ۷Z پشتیبانی نمی‌شود."
        case .tar:
            return "بدون فشرده‌سازی و بدون رمزگذاری."
        default:
            return "بدون رمزگذاری. فقط فشرده‌سازی آرشیو TAR."
        }
    }

    public var supportsPassword: Bool { self == .zip }

    public var formatKind: ArchiveFormatKind {
        switch self {
        case .zip: return .zip
        case .sevenZip: return .sevenZip
        case .tar: return .tar
        case .tarGz: return .tarGz
        case .tarBz2: return .tarBz2
        case .tarXz: return .tarXz
        case .tarZst: return .tarZst
        }
    }
}

// MARK: - Compression level

/// Compression effort offered in the compress sheet.
public enum CompressionOption: Int, CaseIterable, Identifiable, Sendable {
    case store = 0
    case fast = 1
    case normal = 6
    case ultra = 9

    public var id: Int { rawValue }

    public var title: String {
        switch self {
        case .store: return "بدون فشرده‌سازی"
        case .fast: return "سریع"
        case .normal: return "معمولی"
        case .ultra: return "حداکثر"
        }
    }

    public var detail: String {
        switch self {
        case .store: return "فقط بسته‌بندی می‌شود؛ سریع‌ترین حالت."
        case .fast: return "تعادل سرعت و حجم."
        case .normal: return "انتخاب پیشنهادی برای بیشتر فایل‌ها."
        case .ultra: return "کوچک‌ترین حجم؛ کندتر."
        }
    }

    /// zlib level used by the ZIP writer (0 = store, 1..9 = deflate).
    public var zipLevel: Int32 { Int32(rawValue) }

    /// libarchive 7zip compression method name.
    public var sevenZipMethod: String {
        switch self {
        case .store: return "store"
        case .fast: return "deflate"
        case .normal, .ultra: return "lzma2"
        }
    }

    /// Numeric level passed to libarchive format / filter options.
    public var levelNumber: Int { rawValue }
}

// MARK: - Multi-volume info

/// Describes a split / multi-volume archive name.
public struct MultiVolumeInfo: Equatable, Hashable, Sendable {
    public enum Kind: String, Sendable {
        case rarNew
        case rarOld
        case sevenZipSplit
        case zipSplit
    }

    public let kind: Kind
    public let baseName: String
    public let partNumber: Int
    public let isFirstPart: Bool

    public init(kind: Kind, baseName: String, partNumber: Int) {
        self.kind = kind
        self.baseName = baseName
        self.partNumber = partNumber
        self.isFirstPart = partNumber == 1
    }
}

// MARK: - Archive entries & listing

/// One entry inside an archive, normalised for display.
public struct ArchiveEntryInfo: Identifiable, Hashable, Sendable {
    public let id: String
    /// Path inside the archive, using "/" separators (relative).
    public let path: String
    /// Last path component.
    public let name: String
    public let isDirectory: Bool
    public let uncompressedSize: UInt64
    /// Known for ZIP archives (central directory); otherwise nil.
    public let compressedSize: UInt64?
    public let modificationDate: Date?
    public let isEncrypted: Bool
    public let isSymlink: Bool
    public let crc32: UInt32?
    /// True when the original entry path failed the Zip-Slip safety check.
    public let hasUnsafePath: Bool

    public init(
        id: String? = nil,
        path: String,
        name: String? = nil,
        isDirectory: Bool,
        uncompressedSize: UInt64,
        compressedSize: UInt64? = nil,
        modificationDate: Date? = nil,
        isEncrypted: Bool = false,
        isSymlink: Bool = false,
        crc32: UInt32? = nil,
        hasUnsafePath: Bool = false
    ) {
        self.id = id ?? path
        self.path = path
        let resolvedName: String
        if let name {
            resolvedName = name
        } else {
            let trimmed = path.hasSuffix("/") ? String(path.dropLast()) : path
            resolvedName = trimmed.split(separator: "/").last.map(String.init) ?? trimmed
        }
        self.name = resolvedName
        self.isDirectory = isDirectory
        self.uncompressedSize = uncompressedSize
        self.compressedSize = compressedSize
        self.modificationDate = modificationDate
        self.isEncrypted = isEncrypted
        self.isSymlink = isSymlink
        self.crc32 = crc32
        self.hasUnsafePath = hasUnsafePath
    }
}

/// Result of opening an archive for browsing.
public struct ArchiveListing: Sendable {
    public let url: URL
    public let format: ArchiveFormatKind
    public let entries: [ArchiveEntryInfo]
    public let archiveSize: UInt64
    public let headerEncrypted: Bool
    public let isEncrypted: Bool
    public let volumeInfo: MultiVolumeInfo?
    /// Name used for the extracted root folder ("به پوشهٔ همنام").
    public let suggestedFolderName: String

    public init(
        url: URL,
        format: ArchiveFormatKind,
        entries: [ArchiveEntryInfo],
        archiveSize: UInt64,
        headerEncrypted: Bool = false,
        isEncrypted: Bool = false,
        volumeInfo: MultiVolumeInfo? = nil,
        suggestedFolderName: String? = nil
    ) {
        self.url = url
        self.format = format
        self.entries = entries
        self.archiveSize = archiveSize
        self.headerEncrypted = headerEncrypted
        self.isEncrypted = isEncrypted
        self.volumeInfo = volumeInfo
        self.suggestedFolderName = suggestedFolderName ?? FormatDetector.baseNameStrippingArchiveExtension(url.lastPathComponent)
    }

    public var totalUncompressed: UInt64 {
        entries.reduce(UInt64(0)) { partial, entry in
            entry.isDirectory ? partial : partial &+ entry.uncompressedSize
        }
    }

    public var fileCount: Int {
        entries.filter { !$0.isDirectory }.count
    }

    public var directoryCount: Int {
        entries.filter { $0.isDirectory }.count
    }

    public var unsafeEntryCount: Int {
        entries.filter { $0.hasUnsafePath }.count
    }

    /// Percentage of size saved (0...100), or nil when not computable.
    public var savedPercent: Int? {
        FileSizeFormatter.savedPercent(compressed: archiveSize, original: totalUncompressed)
    }
}

// MARK: - Extraction summary

public struct ExtractionSummary: Sendable {
    public let destination: URL
    public let filesExtracted: Int
    public let directoriesExtracted: Int
    public let skippedUnsafe: Int
    public let skippedSymlinks: Int
    public let totalBytes: UInt64

    public init(destination: URL, filesExtracted: Int, directoriesExtracted: Int, skippedUnsafe: Int, skippedSymlinks: Int, totalBytes: UInt64) {
        self.destination = destination
        self.filesExtracted = filesExtracted
        self.directoriesExtracted = directoriesExtracted
        self.skippedUnsafe = skippedUnsafe
        self.skippedSymlinks = skippedSymlinks
        self.totalBytes = totalBytes
    }
}

public struct IntegrityTestResult: Sendable {
    public let filesChecked: Int
    public let totalBytes: UInt64

    public init(filesChecked: Int, totalBytes: UInt64) {
        self.filesChecked = filesChecked
        self.totalBytes = totalBytes
    }
}

// MARK: - Progress & cancellation

/// Progress snapshot reported by archive engines (always on a background thread).
public struct ArchiveProgress: Sendable {
    public let fraction: Double?
    public let currentEntry: String
    public let processedBytes: UInt64
    public let totalBytes: UInt64
    public let entryIndex: Int
    public let entryCount: Int

    public init(fraction: Double? = nil, currentEntry: String = "", processedBytes: UInt64 = 0, totalBytes: UInt64 = 0, entryIndex: Int = 0, entryCount: Int = 0) {
        self.fraction = fraction
        self.currentEntry = currentEntry
        self.processedBytes = processedBytes
        self.totalBytes = totalBytes
        self.entryIndex = entryIndex
        self.entryCount = entryCount
    }
}

public typealias ArchiveProgressHandler = @Sendable (ArchiveProgress) -> Void

/// Thread-safe cancellation flag shared between the UI and a running operation.
public final class CancellationFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false

    public init() {}

    public func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
    }

    public var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }
}

// MARK: - Errors

/// User-facing errors, with Persian messages.
public enum ArchiveOperationError: Error, LocalizedError, Equatable {
    case unsupportedFormat
    case passwordRequired
    case wrongPassword
    case corruptArchive(String)
    case unsafePath(String)
    case cancelled
    case notFound
    case ioError(String)
    case unsupportedOperation(String)

    public var errorDescription: String? {
        switch self {
        case .unsupportedFormat:
            return "این نوع فایل پشتیبانی نمی‌شود."
        case .passwordRequired:
            return "این آرشیو رمز دارد. لطفاً رمز را وارد کنید."
        case .wrongPassword:
            return "رمز نادرست است. دوباره تلاش کنید."
        case .corruptArchive(let detail):
            if detail.isEmpty {
                return "آرشیو خراب یا ناقص است."
            }
            return "آرشیو خراب یا ناقص است. (\(detail))"
        case .unsafePath(let path):
            return "این آرشیو مسیر ناامن دارد و استخراج متوقف شد: \(path)"
        case .cancelled:
            return "عملیات لغو شد."
        case .notFound:
            return "فایل یا پوشه پیدا نشد."
        case .ioError(let detail):
            return detail.isEmpty ? "خطا در خواندن یا نوشتن فایل." : "خطا در عملیات فایل: \(detail)"
        case .unsupportedOperation(let detail):
            return detail.isEmpty ? "این عملیات برای این قالب پشتیبانی نمی‌شود." : detail
        }
    }
}
