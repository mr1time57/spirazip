import Foundation
import SwiftUI

enum SortOption: String, CaseIterable, Identifiable {
    case name
    case date
    case size
    case type

    var id: String { rawValue }

    var title: String {
        switch self {
        case .name: return "نام"
        case .date: return "تاریخ"
        case .size: return "حجم"
        case .type: return "نوع"
        }
    }

    var symbol: String {
        switch self {
        case .name: return "textformat.abc"
        case .date: return "clock"
        case .size: return "arrow.up.left.and.arrow.down.right"
        case .type: return "square.grid.2x2"
        }
    }
}

enum FileLayoutMode: String {
    case list
    case grid
}

/// Persisted browser preferences (UserDefaults only; nothing leaves the device).
final class AppSettings: ObservableObject {
    @Published var sortOption: SortOption {
        didSet { defaults.set(sortOption.rawValue, forKey: Keys.sort) }
    }
    @Published var sortAscending: Bool {
        didSet { defaults.set(sortAscending, forKey: Keys.ascending) }
    }
    @Published var layout: FileLayoutMode {
        didSet { defaults.set(layout.rawValue, forKey: Keys.layout) }
    }
    @Published var showHidden: Bool {
        didSet { defaults.set(showHidden, forKey: Keys.hidden) }
    }

    private let defaults: UserDefaults

    private enum Keys {
        static let sort = "spirazip.sortOption"
        static let ascending = "spirazip.sortAscending"
        static let layout = "spirazip.layout"
        static let hidden = "spirazip.showHidden"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let storedSort = defaults.string(forKey: Keys.sort).flatMap(SortOption.init(rawValue:)) ?? .name
        self.sortOption = storedSort
        if defaults.object(forKey: Keys.ascending) == nil {
            self.sortAscending = true
        } else {
            self.sortAscending = defaults.bool(forKey: Keys.ascending)
        }
        let storedLayout = defaults.string(forKey: Keys.layout).flatMap(FileLayoutMode.init(rawValue:)) ?? .list
        self.layout = storedLayout
        self.showHidden = defaults.bool(forKey: Keys.hidden)
    }

    /// Applies hidden-file filtering, live search, folder-first sorting and direction.
    func prepare(_ items: [FileItem], search: String) -> [FileItem] {
        var list = items
        if !showHidden {
            list = list.filter { !$0.name.hasPrefix(".") }
        }
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        if !query.isEmpty {
            list = list.filter { PersianText.matches(name: $0.name, query: query) }
        }
        let ascending = sortAscending
        let option = sortOption
        list.sort { lhs, rhs in
            if lhs.isDirectory != rhs.isDirectory {
                return lhs.isDirectory
            }
            let result: ComparisonResult
            switch option {
            case .name:
                result = lhs.name.localizedStandardCompare(rhs.name)
            case .date:
                result = (lhs.modificationDate ?? Date.distantPast).compare(rhs.modificationDate ?? Date.distantPast)
            case .size:
                if lhs.size == rhs.size {
                    result = .orderedSame
                } else {
                    result = lhs.size < rhs.size ? .orderedAscending : .orderedDescending
                }
            case .type:
                let leftType = lhs.isDirectory ? "" : (lhs.archiveFormat?.displayName ?? lhs.url.pathExtension.lowercased())
                let rightType = rhs.isDirectory ? "" : (rhs.archiveFormat?.displayName ?? rhs.url.pathExtension.lowercased())
                result = leftType.compare(rightType)
            }
            if result == .orderedSame {
                return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            }
            return ascending ? result == .orderedAscending : result == .orderedDescending
        }
        return list
    }
}
