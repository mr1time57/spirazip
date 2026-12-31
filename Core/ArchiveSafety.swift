import Foundation

/// Why an archive entry path was rejected.
public enum ArchivePathIssue: Error, Equatable, Sendable, CustomStringConvertible {
    case empty
    case nullByte
    case absolutePath
    case windowsDrive
    case parentTraversal

    public var description: String {
        switch self {
        case .empty: return "empty"
        case .nullByte: return "nullByte"
        case .absolutePath: return "absolutePath"
        case .windowsDrive: return "windowsDrive"
        case .parentTraversal: return "parentTraversal"
        }
    }
}

/// A validated path that is guaranteed to stay inside its destination root.
public struct SafeArchivePath: Equatable, Sendable {
    public let original: String
    public let components: [String]

    /// Relative path with "/" separators.
    public var relativePath: String { components.joined(separator: "/") }

    public var isDirectory: Bool { original.hasSuffix("/") || original.hasSuffix("\\") }
}

/// Zip-Slip / path traversal protection shared by every extraction engine.
public enum ArchiveSafety {

    /// Cleans and validates an entry path from an archive.
    ///
    /// Rules:
    ///  - NUL bytes are rejected.
    ///  - Windows backslashes are converted to "/".
    ///  - Leading "/" (absolute POSIX path) and drive letters ("C:") are rejected.
    ///  - Any ".." component is rejected (Zip Slip).
    ///  - "." and empty components are dropped.
    public static func validate(entryPath raw: String) -> Result<SafeArchivePath, ArchivePathIssue> {
        if raw.utf8.contains(0) {
            return .failure(.nullByte)
        }
        let unified = raw.replacingOccurrences(of: "\\", with: "/")
        if unified.hasPrefix("/") {
            return .failure(.absolutePath)
        }
        // Windows drive letter, e.g. "C:/Windows" or "C:file".
        if unified.count >= 2 {
            let chars = Array(unified.prefix(2))
            if chars[1] == ":", chars[0].isLetter {
                return .failure(.windowsDrive)
            }
        }
        var components: [String] = []
        for part in unified.split(separator: "/", omittingEmptySubsequences: true) {
            if part == "." { continue }
            if part == ".." { return .failure(.parentTraversal) }
            components.append(String(part))
        }
        if components.isEmpty {
            return .failure(.empty)
        }
        return .success(SafeArchivePath(original: unified, components: components))
    }

    /// Returns the cleaned relative path, or nil when the entry is unsafe.
    public static func sanitizedRelativePath(_ raw: String) -> String? {
        switch validate(entryPath: raw) {
        case .success(let safe): return safe.relativePath
        case .failure: return nil
        }
    }

    public static func isSafe(entryPath raw: String) -> Bool {
        sanitizedRelativePath(raw) != nil
    }

    /// True when `candidate` is the same path as `root` or lives inside it.
    /// Both paths are compared after standardising ("/" separators, no trailing slash).
    public static func isContained(rootPath root: String, candidatePath candidate: String) -> Bool {
        func normalized(_ path: String) -> String {
            let unified = path.replacingOccurrences(of: "\\", with: "/")
            let isAbsolute = unified.hasPrefix("/")
            var stack: [String] = []
            for part in unified.split(separator: "/", omittingEmptySubsequences: true) {
                if part == "." { continue }
                if part == ".." {
                    if !stack.isEmpty { stack.removeLast() }
                    continue
                }
                stack.append(String(part))
            }
            let joined = stack.joined(separator: "/")
            return isAbsolute ? "/" + joined : joined
        }
        let r = normalized(root)
        let c = normalized(candidate)
        if c == r { return true }
        if r == "/" { return c.hasPrefix("/") }
        return c.hasPrefix(r + "/")
    }

    /// Joins a root directory path and a validated relative path.
    public static func join(rootPath: String, relativePath: String) -> String {
        var root = rootPath
        while root.hasSuffix("/") && root.count > 1 { root.removeLast() }
        return root + "/" + relativePath
    }

    /// Checks whether a symlink placed at `symlinkRelativePath` and pointing to `target`
    /// would resolve outside the extraction root.
    public static func symlinkEscapesRoot(symlinkRelativePath: String, target: String) -> Bool {
        // Absolute targets always escape.
        if target.hasPrefix("/") || target.hasPrefix("\\") { return true }
        // Windows drive-letter targets also escape.
        if target.count >= 2 {
            let chars = Array(target.prefix(2))
            if chars[1] == ":", chars[0].isLetter { return true }
        }
        let parentComponents: [String]
        if let slash = symlinkRelativePath.lastIndex(of: "/") {
            parentComponents = symlinkRelativePath[..<slash].split(separator: "/").map(String.init)
        } else {
            parentComponents = []
        }
        var stack = parentComponents
        for part in target.replacingOccurrences(of: "\\", with: "/").split(separator: "/", omittingEmptySubsequences: true) {
            if part == "." { continue }
            if part == ".." {
                if stack.isEmpty { return true }
                stack.removeLast()
            } else {
                stack.append(String(part))
            }
        }
        return false
    }
}
