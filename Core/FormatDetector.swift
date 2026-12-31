import Foundation

/// Detects archive formats, multi-volume parts and derived names from file names.
public enum FormatDetector {

    // Longest suffixes first so compound names win over their tail.
    private static let compoundSuffixes: [(suffix: String, format: ArchiveFormatKind)] = [
        (".tar.gz", .tarGz),
        (".tgz", .tarGz),
        (".tar.bz2", .tarBz2),
        (".tbz2", .tarBz2),
        (".tbz", .tarBz2),
        (".tar.xz", .tarXz),
        (".txz", .tarXz),
        (".tar.zst", .tarZst),
        (".tzst", .tarZst),
        (".tar.lz4", .tarLz4),
    ]

    private static let simpleSuffixes: [(suffix: String, format: ArchiveFormatKind)] = [
        (".zip", .zip),
        (".ipa", .zip),
        (".xpi", .zip),
        (".apk", .zip),
        (".jar", .zip),
        (".7z", .sevenZip),
        (".rar", .rar),
        (".r00", .rar),
        (".r01", .rar),
        (".tar", .tar),
        (".gz", .gzip),
        (".bz2", .bzip2),
        (".xz", .xz),
        (".zst", .zstd),
        (".lz4", .lz4),
        (".iso", .iso),
        (".cab", .cab),
        (".cpio", .cpio),
        (".ar", .ar),
    ]

    /// Detects the archive format from a file name (case-insensitive). Returns nil for non-archives.
    public static func format(forFileName name: String) -> ArchiveFormatKind? {
        let lowered = name.lowercased()
        guard !lowered.isEmpty, !lowered.hasPrefix(".") else { return nil }

        // Split-volume suffixes (.zip.001, .7z.002) count as their container format.
        if let split = splitPartInfo(forFileName: name) {
            return split.kind == .sevenZipSplit ? .sevenZip : .zip
        }

        for entry in compoundSuffixes where lowered.hasSuffix(entry.suffix) {
            // Make sure there is a base name before the suffix ("tar.gz" alone is still a file name).
            if lowered.count > entry.suffix.count {
                return entry.format
            }
        }
        for entry in simpleSuffixes where lowered.hasSuffix(entry.suffix) {
            if lowered.count > entry.suffix.count {
                return entry.format
            }
        }

        if let volume = multiVolumeInfo(forFileName: name) {
            switch volume.kind {
            case .rarNew, .rarOld: return .rar
            case .sevenZipSplit: return .sevenZip
            case .zipSplit: return .zip
            }
        }
        return nil
    }

    public static func isArchive(_ name: String) -> Bool {
        format(forFileName: name) != nil
    }

    /// True when the file name looks like a volume after the first one (e.g. .part2.rar, .r01, .7z.002).
    public static func isContinuationVolume(_ name: String) -> Bool {
        guard let info = multiVolumeInfo(forFileName: name) else { return false }
        return !info.isFirstPart
    }

    /// Parses multi-volume naming patterns:
    ///  - archive.part1.rar / archive.part02.rar
    ///  - archive.rar + archive.r00, archive.r01 ...
    ///  - archive.7z.001 / archive.7z.002
    ///  - archive.zip.001 / archive.zip.002
    public static func multiVolumeInfo(forFileName name: String) -> MultiVolumeInfo? {
        if let split = splitPartInfo(forFileName: name) {
            return MultiVolumeInfo(kind: split.kind, baseName: split.baseName, partNumber: split.partNumber)
        }

        // archive.partN.rar
        if let info = partRarInfo(forFileName: name) {
            return info
        }

        // Old RAR: archive.rNN (NN = 00...99, two or more digits)
        let lowered = name.lowercased()
        if let dotIndex = lowered.lastIndex(of: ".") {
            let ext = String(lowered[lowered.index(after: dotIndex)...])
            let base = String(name[..<dotIndex])
            if ext.count >= 2, ext.count <= 3, ext.hasPrefix("r"), ext.dropFirst().allSatisfy({ $0.isNumber }), !base.isEmpty {
                if let number = Int(ext.dropFirst()) {
                    // .rar is the first volume; .r00 is part 2.
                    return MultiVolumeInfo(kind: .rarOld, baseName: base, partNumber: number + 2)
                }
            }
        }
        return nil
    }

    private static func partRarInfo(forFileName name: String) -> MultiVolumeInfo? {
        let lowered = name.lowercased()
        guard lowered.hasSuffix(".rar") else { return nil }
        let stem = String(name.dropLast(4))
        guard let range = stem.range(of: ".part", options: [.backwards, .caseInsensitive]) else { return nil }
        let digits = stem[range.upperBound...]
        guard !digits.isEmpty, digits.allSatisfy({ $0.isNumber }), let number = Int(digits), number >= 1 else { return nil }
        let base = String(stem[..<range.lowerBound])
        guard !base.isEmpty else { return nil }
        return MultiVolumeInfo(kind: .rarNew, baseName: base, partNumber: number)
    }

    private static func splitPartInfo(forFileName name: String) -> (kind: MultiVolumeInfo.Kind, baseName: String, partNumber: Int)? {
        let lowered = name.lowercased()
        guard let dotIndex = lowered.lastIndex(of: ".") else { return nil }
        let digits = lowered[lowered.index(after: dotIndex)...]
        guard digits.count >= 3, digits.allSatisfy({ $0.isNumber }), let number = Int(digits), number >= 1 else { return nil }
        let stem = String(name[..<dotIndex])
        let stemLower = stem.lowercased()
        if stemLower.hasSuffix(".7z") {
            let base = String(stem.dropLast(3))
            return base.isEmpty ? nil : (.sevenZipSplit, base, number)
        }
        if stemLower.hasSuffix(".zip") {
            let base = String(stem.dropLast(4))
            return base.isEmpty ? nil : (.zipSplit, base, number)
        }
        return nil
    }

    /// Given a file name that is a continuation volume, returns the expected first-volume file name.
    public static func expectedFirstVolumeName(forFileName name: String) -> String? {
        guard let info = multiVolumeInfo(forFileName: name), !info.isFirstPart else { return nil }
        switch info.kind {
        case .rarNew:
            // Preserve zero padding found in the original name.
            let padding = partNumberPadding(in: name, marker: ".part")
            let digits = padding > 0 ? String(format: "%0\(padding)d", 1) : "1"
            return "\(info.baseName).part\(digits).rar"
        case .rarOld:
            return "\(info.baseName).rar"
        case .sevenZipSplit:
            let padding = partNumberPadding(in: name, marker: ".7z.")
            let digits = String(format: "%0\(max(padding, 3))d", 1)
            return "\(info.baseName).7z.\(digits)"
        case .zipSplit:
            let padding = partNumberPadding(in: name, marker: ".zip.")
            let digits = String(format: "%0\(max(padding, 3))d", 1)
            return "\(info.baseName).zip.\(digits)"
        }
    }

    private static func partNumberPadding(in name: String, marker: String) -> Int {
        let lowered = name.lowercased()
        guard let range = lowered.range(of: marker, options: .backwards) else { return 0 }
        var rest = String(lowered[range.upperBound...])
        if let dot = rest.lastIndex(of: ".") { rest = String(rest[..<dot]) }
        let digitCount = rest.prefix(while: { $0.isNumber }).count
        return digitCount
    }

    /// Finds the first volume for a continuation part among sibling names (case-insensitive).
    public static func firstVolumeName(forFileName name: String, among names: [String]) -> String? {
        guard let expected = expectedFirstVolumeName(forFileName: name) else { return nil }
        let target = expected.lowercased()
        if let match = names.first(where: { $0.lowercased() == target }) {
            return match
        }
        // Old-style RAR: archive.rar might be absent while archive.r00 exists (rare).
        if target.hasSuffix(".rar") {
            let base = String(expected.dropLast(4)).lowercased()
            for candidate in names {
                let lowered = candidate.lowercased()
                if lowered == base + ".r00" { return candidate }
            }
        }
        return nil
    }

    /// File name of the decompressed payload for single-file formats (notes.txt.gz → notes.txt).
    public static func decompressedOutputName(forArchiveFileName name: String) -> String {
        let lowered = name.lowercased()
        // Compound tar names: the gzip/bzip2/xz/zstd layer only removes the compression part.
        let tarShorthands: [(suffix: String, outputSuffix: String)] = [
            (".tgz", ".tar"), (".tbz2", ".tar"), (".tbz", ".tar"), (".txz", ".tar"), (".tzst", ".tar")
        ]
        for entry in tarShorthands where lowered.hasSuffix(entry.suffix) && lowered.count > entry.suffix.count {
            return String(name.dropLast(entry.suffix.count)) + entry.outputSuffix
        }
        let compressionSuffixes = [".gz", ".bz2", ".xz", ".zst", ".lz4"]
        for suffix in compressionSuffixes where lowered.hasSuffix(suffix) && lowered.count > suffix.count {
            return String(name.dropLast(suffix.count))
        }
        return name
    }

    /// Strips any known archive extension (including compound and multi-volume) to get a clean base name.
    public static func baseNameStrippingArchiveExtension(_ name: String) -> String {
        let lowered = name.lowercased()
        if let split = splitPartInfo(forFileName: name) {
            return split.baseName
        }
        if let volume = partRarInfo(forFileName: name) {
            return volume.baseName
        }
        let compound = [".tar.gz", ".tar.bz2", ".tar.xz", ".tar.zst", ".tar.lz4", ".tgz", ".tbz2", ".tbz", ".txz", ".tzst"]
        for suffix in compound where lowered.hasSuffix(suffix) && lowered.count > suffix.count {
            return String(name.dropLast(suffix.count))
        }
        let simple = [".zip", ".ipa", ".xpi", ".apk", ".jar", ".7z", ".rar", ".tar", ".gz", ".bz2", ".xz", ".zst", ".lz4", ".iso", ".cab", ".cpio", ".ar", ".r00", ".r01"]
        for suffix in simple where lowered.hasSuffix(suffix) && lowered.count > suffix.count {
            return String(name.dropLast(suffix.count))
        }
        return name
    }

    /// Suggested base name when compressing a list of items.
    public static func suggestedArchiveBaseName(for sources: [URL]) -> String {
        guard let first = sources.first else { return "آرشیو" }
        if sources.count == 1 {
            let name = first.lastPathComponent
            let archiveBase = baseNameStrippingArchiveExtension(name)
            if archiveBase != name, !archiveBase.isEmpty { return archiveBase }
            if let dot = name.lastIndex(of: "."), dot != name.startIndex {
                return String(name[..<dot])
            }
            return name
        }
        return "آرشیو"
    }
}
