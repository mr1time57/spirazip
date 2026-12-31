import Foundation

/// A folder or file node in the archive's virtual file tree.
public struct ArchiveTreeNode: Identifiable, Hashable, Sendable {
    public let id: String
    /// Full path inside the archive ("photos/2024").
    public let path: String
    public let name: String
    public let isDirectory: Bool
    /// The underlying archive entry for files (nil for synthetic folders).
    public let entry: ArchiveEntryInfo?
    public let children: [ArchiveTreeNode]
    /// Sum of uncompressed file sizes below this node.
    public let totalSize: UInt64
    /// Number of files below this node.
    public let fileCount: Int
    public let isEncrypted: Bool
    public let hasUnsafePath: Bool

    public init(
        id: String,
        path: String,
        name: String,
        isDirectory: Bool,
        entry: ArchiveEntryInfo?,
        children: [ArchiveTreeNode],
        totalSize: UInt64,
        fileCount: Int,
        isEncrypted: Bool,
        hasUnsafePath: Bool
    ) {
        self.id = id
        self.path = path
        self.name = name
        self.isDirectory = isDirectory
        self.entry = entry
        self.children = children
        self.totalSize = totalSize
        self.fileCount = fileCount
        self.isEncrypted = isEncrypted
        self.hasUnsafePath = hasUnsafePath
    }
}

/// Builds a browsable folder tree from a flat list of archive entries.
public enum ArchiveTreeBuilder {

    private final class Builder {
        let path: String
        let name: String
        let isDirectory: Bool
        var entry: ArchiveEntryInfo?
        var children: [String: Builder] = [:]
        var childOrder: [String] = []

        init(path: String, name: String, isDirectory: Bool) {
            self.path = path
            self.name = name
            self.isDirectory = isDirectory
        }
    }

    /// Builds the tree, skipping entries whose path fails the safety check.
    public static func build(from entries: [ArchiveEntryInfo]) -> [ArchiveTreeNode] {
        let root = Builder(path: "", name: "", isDirectory: true)

        for entry in entries {
            guard let relative = ArchiveSafety.sanitizedRelativePath(entry.path) else { continue }
            let components = relative.split(separator: "/").map(String.init)
            guard !components.isEmpty else { continue }

            var current = root
            var builtPath = ""
            for (index, component) in components.enumerated() {
                builtPath = builtPath.isEmpty ? component : builtPath + "/" + component
                let isLast = index == components.count - 1
                let child: Builder
                if let existing = current.children[component] {
                    child = existing
                } else {
                    let lookLikeDirectory = !isLast || entry.isDirectory
                    child = Builder(path: builtPath, name: component, isDirectory: lookLikeDirectory)
                    current.children[component] = child
                    current.childOrder.append(component)
                }
                if isLast {
                    if !entry.isDirectory {
                        child.entry = entry
                    } else if child.entry == nil {
                        child.entry = entry
                    }
                }
                current = child
            }
        }

        let topNodes = root.childOrder.compactMap { root.children[$0].map(makeNode) }
        return sortNodes(topNodes)
    }

    private static func makeNode(_ builder: Builder) -> ArchiveTreeNode {
        let childNodes = builder.childOrder.compactMap { builder.children[$0].map(makeNode) }
        let sortedChildren = sortNodes(childNodes)

        if builder.isDirectory || builder.entry == nil {
            let files = collectFiles(builder)
            let total = files.reduce(UInt64(0)) { $0 &+ $1.uncompressedSize }
            let encrypted = files.contains(where: { $0.isEncrypted })
            let unsafe = files.contains(where: { $0.hasUnsafePath })
            return ArchiveTreeNode(
                id: builder.path,
                path: builder.path,
                name: builder.name,
                isDirectory: true,
                entry: builder.entry,
                children: sortedChildren,
                totalSize: total,
                fileCount: files.count,
                isEncrypted: encrypted,
                hasUnsafePath: unsafe
            )
        }

        let entry = builder.entry
        return ArchiveTreeNode(
            id: builder.path,
            path: builder.path,
            name: builder.name,
            isDirectory: false,
            entry: entry,
            children: [],
            totalSize: entry?.uncompressedSize ?? 0,
            fileCount: 1,
            isEncrypted: entry?.isEncrypted ?? false,
            hasUnsafePath: entry?.hasUnsafePath ?? false
        )
    }

    private static func collectFiles(_ builder: Builder) -> [ArchiveEntryInfo] {
        var result: [ArchiveEntryInfo] = []
        if let entry = builder.entry, !builder.isDirectory {
            result.append(entry)
        }
        for key in builder.childOrder {
            if let child = builder.children[key] {
                result.append(contentsOf: collectFiles(child))
            }
        }
        return result
    }

    /// Directories first, then case-insensitive display-name order.
    public static func sortNodes(_ nodes: [ArchiveTreeNode]) -> [ArchiveTreeNode] {
        nodes.sorted { lhs, rhs in
            if lhs.isDirectory != rhs.isDirectory {
                return lhs.isDirectory
            }
            let comparison = lhs.name.localizedStandardCompare(rhs.name)
            if comparison == .orderedSame {
                return lhs.name < rhs.name
            }
            return comparison == .orderedAscending
        }
    }

    /// Finds a node by its archive path.
    public static func findNode(path: String, in nodes: [ArchiveTreeNode]) -> ArchiveTreeNode? {
        for node in nodes {
            if node.path == path { return node }
            if node.isDirectory, node.path.hasPrefix(path + "/") || path.hasPrefix(node.path + "/") || path.isEmpty {
                if let found = findNode(path: path, in: node.children) {
                    return found
                }
            }
        }
        return nil
    }

    /// Returns all file entries below a directory path.
    public static func files(below path: String, in nodes: [ArchiveTreeNode]) -> [ArchiveEntryInfo] {
        let target: [ArchiveTreeNode]
        if path.isEmpty {
            target = nodes
        } else if let node = findNode(path: path, in: nodes) {
            target = node.children
        } else {
            target = []
        }
        var result: [ArchiveEntryInfo] = []
        func walk(_ list: [ArchiveTreeNode]) {
            for node in list {
                if node.isDirectory {
                    walk(node.children)
                } else if let entry = node.entry {
                    result.append(entry)
                }
            }
        }
        walk(target)
        return result
    }

    /// Returns every entry below the node (including the node itself when it is a file).
    public static func entries(under node: ArchiveTreeNode) -> [ArchiveEntryInfo] {
        var result: [ArchiveEntryInfo] = []
        if !node.isDirectory, let entry = node.entry {
            result.append(entry)
        }
        for child in node.children {
            result.append(contentsOf: entries(under: child))
        }
        return result
    }
}
