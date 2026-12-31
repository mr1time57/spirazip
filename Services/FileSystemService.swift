import Foundation

/// A file or folder shown in the file manager.
public struct FileItem: Identifiable, Hashable, Sendable {
    public let id: String
    public let url: URL
    public let name: String
    public let isDirectory: Bool
    public let isSymlink: Bool
    public let size: UInt64
    public let modificationDate: Date?
    public let archiveFormat: ArchiveFormatKind?

    public init(id: String, url: URL, name: String, isDirectory: Bool, isSymlink: Bool, size: UInt64, modificationDate: Date?, archiveFormat: ArchiveFormatKind?) {
        self.id = id
        self.url = url
        self.name = name
        self.isDirectory = isDirectory
        self.isSymlink = isSymlink
        self.size = size
        self.modificationDate = modificationDate
        self.archiveFormat = archiveFormat
    }

    public var isArchive: Bool { archiveFormat != nil }

    public var isIPA: Bool { url.pathExtension.lowercased() == "ipa" }
}

/// One entry queued for archiving.
public struct ArchiveSourceItem: Sendable {
    public let url: URL
    public let entryName: String
    public let isDirectory: Bool
    public let size: UInt64
    public let modificationDate: Date?

    public init(url: URL, entryName: String, isDirectory: Bool, size: UInt64, modificationDate: Date?) {
        self.url = url
        self.entryName = entryName
        self.isDirectory = isDirectory
        self.size = size
        self.modificationDate = modificationDate
    }
}

/// Local file operations on the app's Documents sandbox.
public enum FileSystemService {

    public static var documentsDirectory: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    public static func listDirectory(_ directory: URL, includeHidden: Bool = false) throws -> [FileItem] {
        let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey, .contentModificationDateKey]
        let urls: [URL]
        do {
            urls = try FileManager.default.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: keys,
                options: includeHidden ? [] : [.skipsHiddenFiles]
            )
        } catch {
            throw ArchiveOperationError.ioError("خواندن پوشه ممکن نشد.")
        }
        return urls.compactMap { url in
            guard let values = try? url.resourceValues(forKeys: Set(keys)) else { return nil }
            let isDirectory = values.isDirectory ?? false
            let isSymlink = values.isSymbolicLink ?? false
            let size = UInt64(max(values.fileSize ?? 0, 0))
            return FileItem(
                id: url.path,
                url: url,
                name: url.lastPathComponent,
                isDirectory: isDirectory,
                isSymlink: isSymlink,
                size: isDirectory ? 0 : size,
                modificationDate: values.contentModificationDate,
                archiveFormat: isDirectory ? nil : FormatDetector.format(forFileName: url.lastPathComponent)
            )
        }
    }

    /// Returns a non-existing URL in `directory`, appending " (2)", " (3)" when needed.
    public static func uniqueURL(forName name: String, in directory: URL) -> URL {
        var candidate = directory.appendingPathComponent(name)
        if !FileManager.default.fileExists(atPath: candidate.path) { return candidate }
        let nsName = name as NSString
        let ext = nsName.pathExtension
        let base = nsName.deletingPathExtension
        var counter = 2
        while counter < 10_000 {
            let newName = ext.isEmpty ? "\(base) (\(counter))" : "\(base) (\(counter)).\(ext)"
            candidate = directory.appendingPathComponent(newName)
            if !FileManager.default.fileExists(atPath: candidate.path) { return candidate }
            counter += 1
        }
        return directory.appendingPathComponent("\(base)-\(UUID().uuidString.prefix(6))\(ext.isEmpty ? "" : "." + ext)")
    }

    @discardableResult
    public static func createFolder(named name: String, in directory: URL) throws -> URL {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard PersianText.isValidFileName(trimmed) else {
            throw ArchiveOperationError.ioError("نام پوشه نامعتبر است.")
        }
        let target = uniqueURL(forName: trimmed, in: directory)
        do {
            try FileManager.default.createDirectory(at: target, withIntermediateDirectories: false)
        } catch {
            throw ArchiveOperationError.ioError("ساخت پوشه ممکن نشد.")
        }
        return target
    }

    @discardableResult
    public static func createTextFile(named name: String, in directory: URL, contents: String = "") throws -> URL {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard PersianText.isValidFileName(trimmed) else {
            throw ArchiveOperationError.ioError("نام فایل نامعتبر است.")
        }
        let target = uniqueURL(forName: trimmed, in: directory)
        guard FileManager.default.createFile(atPath: target.path, contents: Data(contents.utf8)) else {
            throw ArchiveOperationError.ioError("ساخت فایل ممکن نشد.")
        }
        return target
    }

    @discardableResult
    public static func rename(_ url: URL, to newName: String) throws -> URL {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard PersianText.isValidFileName(trimmed) else {
            throw ArchiveOperationError.ioError("نام جدید نامعتبر است.")
        }
        let parent = url.deletingLastPathComponent()
        let target = parent.appendingPathComponent(trimmed)
        if target.path == url.path { return url }
        guard !FileManager.default.fileExists(atPath: target.path) else {
            throw ArchiveOperationError.ioError("فایل یا پوشه‌ای با این نام از قبل وجود دارد.")
        }
        do {
            try FileManager.default.moveItem(at: url, to: target)
        } catch {
            throw ArchiveOperationError.ioError("تغییر نام ممکن نشد.")
        }
        return target
    }

    public static func delete(_ urls: [URL]) throws {
        for url in urls where FileManager.default.fileExists(atPath: url.path) {
            do {
                try FileManager.default.removeItem(at: url)
            } catch {
                throw ArchiveOperationError.ioError("حذف «\(url.lastPathComponent)» ممکن نشد.")
            }
        }
    }

    public static func copy(_ urls: [URL], to destination: URL) throws {
        let destinationPath = destination.standardizedFileURL.path
        for url in urls {
            let sourcePath = url.standardizedFileURL.path
            if ArchiveSafety.isContained(rootPath: sourcePath, candidatePath: destinationPath) {
                throw ArchiveOperationError.ioError("نمی‌توان یک پوشه را داخل خودش کپی کرد.")
            }
        }
        for url in urls {
            let target = uniqueURL(forName: url.lastPathComponent, in: destination)
            do {
                try FileManager.default.copyItem(at: url, to: target)
            } catch {
                throw ArchiveOperationError.ioError("کپی «\(url.lastPathComponent)» ممکن نشد.")
            }
        }
    }

    public static func move(_ urls: [URL], to destination: URL) throws {
        let destinationPath = destination.standardizedFileURL.path
        for url in urls {
            let sourcePath = url.standardizedFileURL.path
            if ArchiveSafety.isContained(rootPath: sourcePath, candidatePath: destinationPath) {
                throw ArchiveOperationError.ioError("نمی‌توان یک پوشه را داخل خودش جابه‌جا کرد.")
            }
        }
        for url in urls {
            if url.deletingLastPathComponent().standardizedFileURL.path == destinationPath { continue }
            let target = uniqueURL(forName: url.lastPathComponent, in: destination)
            do {
                try FileManager.default.moveItem(at: url, to: target)
            } catch {
                throw ArchiveOperationError.ioError("جابه‌جایی «\(url.lastPathComponent)» ممکن نشد.")
            }
        }
    }

    /// Copies security-scoped files picked from Files / iCloud into `destination`.
    @discardableResult
    public static func importFiles(from urls: [URL], to destination: URL) -> (imported: [URL], failures: [String]) {
        var imported: [URL] = []
        var failures: [String] = []
        for source in urls {
            let accessing = source.startAccessingSecurityScopedResource()
            defer { if accessing { source.stopAccessingSecurityScopedResource() } }
            let target = uniqueURL(forName: source.lastPathComponent, in: destination)
            do {
                try FileManager.default.copyItem(at: source, to: target)
                imported.append(target)
            } catch {
                failures.append(source.lastPathComponent)
            }
        }
        return (imported, failures)
    }

    /// Recursive size of a file or folder (used by the info sheet).
    public static func totalSize(of url: URL) -> UInt64 {
        let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey])
        if !(values?.isDirectory ?? false) {
            return UInt64(max(values?.fileSize ?? 0, 0))
        }
        var total: UInt64 = 0
        if let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey], options: [], errorHandler: nil) {
            for case let fileURL as URL in enumerator {
                let fileValues = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
                if fileValues?.isRegularFile ?? false {
                    total &+= UInt64(max(fileValues?.fileSize ?? 0, 0))
                }
            }
        }
        return total
    }

    /// Flattens the selected URLs into a deterministic list of archive entries.
    /// Directories are walked recursively; symbolic links are skipped.
    public static func collectSourceItems(urls: [URL], excluding excludedPath: String? = nil) -> [ArchiveSourceItem] {
        var result: [ArchiveSourceItem] = []
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey, .contentModificationDateKey]

        for source in urls {
            let topValues = try? source.resourceValues(forKeys: keys)
            let isSymlink = topValues?.isSymbolicLink ?? false
            if isSymlink { continue }
            let name = source.lastPathComponent
            if topValues?.isDirectory ?? false {
                collectDirectory(source, rootName: name, excluding: excludedPath, into: &result)
            } else {
                if let excludedPath, source.standardizedFileURL.path == excludedPath { continue }
                result.append(ArchiveSourceItem(
                    url: source,
                    entryName: name,
                    isDirectory: false,
                    size: UInt64(max(topValues?.fileSize ?? 0, 0)),
                    modificationDate: topValues?.contentModificationDate
                ))
            }
        }
        return result
    }

    private static func collectDirectory(_ directory: URL, rootName: String, excluding excludedPath: String?, into result: inout [ArchiveSourceItem]) {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey, .contentModificationDateKey]
        let rootValues = try? directory.resourceValues(forKeys: keys)
        result.append(ArchiveSourceItem(
            url: directory,
            entryName: rootName,
            isDirectory: true,
            size: 0,
            modificationDate: rootValues?.contentModificationDate
        ))

        let prefix = directory.path.hasSuffix("/") ? directory.path : directory.path + "/"
        guard let enumerator = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: Array(keys), options: [], errorHandler: nil) else { return }
        for case let fileURL as URL in enumerator {
            if let excludedPath, fileURL.standardizedFileURL.path == excludedPath { continue }
            guard let values = try? fileURL.resourceValues(forKeys: keys) else { continue }
            if values.isSymbolicLink ?? false { continue }
            guard fileURL.path.hasPrefix(prefix) else { continue }
            let relative = String(fileURL.path.dropFirst(prefix.count))
            let entryName = rootName + "/" + relative
            if values.isDirectory ?? false {
                result.append(ArchiveSourceItem(
                    url: fileURL,
                    entryName: entryName,
                    isDirectory: true,
                    size: 0,
                    modificationDate: values.contentModificationDate
                ))
            } else {
                result.append(ArchiveSourceItem(
                    url: fileURL,
                    entryName: entryName,
                    isDirectory: false,
                    size: UInt64(max(values.fileSize ?? 0, 0)),
                    modificationDate: values.contentModificationDate
                ))
            }
        }
    }
}
