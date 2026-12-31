import SwiftUI
import UIKit

/// Single source of truth for colors, spacing and iconography.
enum Theme {
    /// Titanium-cyan accent, matching the SpiraZip icon.
    static let accent = Color(red: 0.17, green: 0.71, blue: 0.79)
    static let accentDeep = Color(red: 0.06, green: 0.42, blue: 0.50)
    static let folder = Color(red: 0.95, green: 0.68, blue: 0.22)
    static let danger = Color(red: 0.90, green: 0.29, blue: 0.28)

    static let cornerRadius: CGFloat = 14
    static let smallRadius: CGFloat = 10
    static let pagePadding: CGFloat = 16
    static let rowSpacing: CGFloat = 10
}

extension Color {
    static let appBackground = Color(uiColor: .systemGroupedBackground)
    static let rowSurface = Color(uiColor: .secondarySystemGroupedBackground)
    static let barSurface = Color(uiColor: .tertiarySystemGroupedBackground)
    static let primaryText = Color(uiColor: .label)
    static let secondaryText = Color(uiColor: .secondaryLabel)
    static let hairline = Color(uiColor: .separator)
}

/// Persian (Jalali) date helpers for the UI.
enum PersianDate {
    private static let dateTimeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "fa_IR")
        formatter.calendar = Calendar(identifier: .persian)
        formatter.dateFormat = "d MMMM yyyy، HH:mm"
        return formatter
    }()

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "fa_IR")
        formatter.calendar = Calendar(identifier: .persian)
        formatter.dateFormat = "d MMMM yyyy"
        return formatter
    }()

    static func dateTime(_ date: Date) -> String {
        dateTimeFormatter.string(from: date)
    }

    static func date(_ date: Date) -> String {
        dateFormatter.string(from: date)
    }
}

/// Maps file kinds to SF Symbols and tints (SF Symbols only, never emoji).
enum FileIcon {
    static func symbol(for item: FileItem) -> String {
        if item.isDirectory { return "folder.fill" }
        if item.isArchive { return "archivebox.fill" }
        return symbol(forExtension: item.url.pathExtension.lowercased())
    }

    static func symbol(forExtension ext: String) -> String {
        switch ext {
        case "pdf", "doc", "docx", "rtf", "pages", "md", "txt", "log":
            return "doc.text.fill"
        case "jpg", "jpeg", "png", "gif", "heic", "heif", "webp", "tiff", "bmp":
            return "photo.fill"
        case "mp4", "mov", "m4v", "avi", "mkv", "webm":
            return "film.fill"
        case "mp3", "m4a", "wav", "aac", "flac", "ogg":
            return "music.note"
        case "swift", "py", "js", "ts", "html", "css", "json", "xml", "yml", "yaml", "sh", "c", "h", "cpp", "kt", "java":
            return "curlybraces"
        case "plist", "xcconfig", "entitlements", "pbxproj":
            return "gearshape.fill"
        default:
            return "doc.fill"
        }
    }

    static func tint(for item: FileItem) -> Color {
        if item.isDirectory { return Theme.folder }
        if item.isArchive { return Theme.accent }
        switch item.url.pathExtension.lowercased() {
        case "jpg", "jpeg", "png", "gif", "heic", "heif", "webp", "tiff", "bmp":
            return Color(red: 0.86, green: 0.42, blue: 0.62)
        case "mp4", "mov", "m4v", "avi", "mkv", "webm":
            return Color(red: 0.56, green: 0.45, blue: 0.88)
        case "mp3", "m4a", "wav", "aac", "flac", "ogg":
            return Color(red: 0.88, green: 0.52, blue: 0.32)
        default:
            return Color(uiColor: .secondaryLabel)
        }
    }

    static func archiveSymbol(for format: ArchiveFormatKind) -> String {
        switch format {
        case .zip, .sevenZip: return "archivebox.fill"
        case .rar: return "archivebox.fill"
        case .tar, .tarGz, .tarBz2, .tarXz, .tarZst, .tarLz4: return "shippingbox.fill"
        default: return "doc.zipper"
        }
    }
}

/// Small capsule badge used for archive format labels.
struct FormatBadge: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Theme.accent.opacity(0.16), in: Capsule())
            .foregroundStyle(Theme.accentDeep)
    }
}
