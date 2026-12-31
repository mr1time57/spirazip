import SwiftUI

/// Compact icon + caption button used in the bottom action bars.
struct ActionBarButton: View {
    let title: String
    let systemImage: String
    var tint: Color = Theme.accent
    var isEnabled: Bool = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: systemImage)
                    .font(.system(size: 19, weight: .medium))
                    .frame(height: 22)
                Text(title)
                    .font(.caption2)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .foregroundStyle(isEnabled ? tint : Color.secondary.opacity(0.5))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .accessibilityLabel(Text(title))
    }
}

/// Row used in the file manager's list layout.
struct FileRowView: View {
    let item: FileItem
    let isSelecting: Bool
    let isSelected: Bool

    var body: some View {
        HStack(spacing: 12) {
            if isSelecting {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 22))
                    .foregroundStyle(isSelected ? Theme.accent : Color.secondary.opacity(0.6))
            }
            Image(systemName: FileIcon.symbol(for: item))
                .font(.system(size: 24))
                .foregroundStyle(isSelected ? Theme.accent : FileIcon.tint(for: item))
                .frame(width: 32)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(item.name)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(Color.primaryText)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    if let format = item.archiveFormat {
                        FormatBadge(text: format.displayName)
                    }
                }
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(Color.secondaryText)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
        }
        .padding(.vertical, 5)
        .contentShape(Rectangle())
    }

    private var subtitle: String {
        if item.isDirectory { return "پوشه" }
        var parts: [String] = [FileSizeFormatter.formatBytes(item.size)]
        if let date = item.modificationDate {
            parts.append(PersianDate.date(date))
        }
        return parts.joined(separator: " · ")
    }
}

/// Cell used in the file manager's grid layout.
struct FileGridCell: View {
    let item: FileItem
    let isSelecting: Bool
    let isSelected: Bool

    var body: some View {
        VStack(spacing: 8) {
            ZStack(alignment: .topTrailing) {
                Image(systemName: FileIcon.symbol(for: item))
                    .font(.system(size: 44))
                    .foregroundStyle(isSelected ? Theme.accent : FileIcon.tint(for: item))
                    .frame(height: 56)
                    .frame(maxWidth: .infinity)
                if isSelecting {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 20))
                        .foregroundStyle(isSelected ? Theme.accent : Color.secondary.opacity(0.7))
                        .background(Circle().fill(Color.appBackground).frame(width: 16, height: 16))
                }
            }
            Text(item.name)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Color.primaryText)
                .multilineTextAlignment(.center)
                .lineLimit(2)
            Text(item.isDirectory ? "پوشه" : FileSizeFormatter.formatBytes(item.size))
                .font(.caption2)
                .foregroundStyle(Color.secondaryText)
                .lineLimit(1)
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity, minHeight: 124, alignment: .top)
        .background(isSelected ? Theme.accent.opacity(0.12) : Color.rowSurface, in: RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
    }
}

/// Horizontal breadcrumb trail with tappable segments.
struct BreadcrumbBar: View {
    struct Segment: Identifiable {
        let id: Int
        let title: String
        let depth: Int
    }

    let segments: [Segment]
    let onSelect: (Int) -> Void

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(segments) { segment in
                        if segment.id > 0 {
                            Image(systemName: "chevron.left")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(Color.secondaryText.opacity(0.6))
                        }
                        Button {
                            onSelect(segment.depth)
                        } label: {
                            Text(segment.title)
                                .font(.footnote.weight(segment.id == segments.count - 1 ? .semibold : .regular))
                                .foregroundStyle(segment.id == segments.count - 1 ? Color.primaryText : Color.secondaryText)
                                .lineLimit(1)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .background(segment.id == segments.count - 1 ? Theme.accent.opacity(0.14) : Color.clear, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .id(segment.id)
                    }
                }
                .padding(.horizontal, Theme.pagePadding)
                .padding(.vertical, 6)
            }
            .onAppear {
                if let last = segments.last {
                    proxy.scrollTo(last.id, anchor: .trailing)
                }
            }
        }
        .background(.bar)
    }
}

/// A compact summary strip (non-card, hairline separated) for archive headers.
struct SummaryStrip: View {
    let items: [SummaryItem]

    struct SummaryItem: Identifiable {
        let id: String
        let title: String
        let value: String
    }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                if index > 0 {
                    Divider().frame(height: 30)
                }
                VStack(spacing: 2) {
                    Text(item.value)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.primaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Text(item.title)
                        .font(.caption2)
                        .foregroundStyle(Color.secondaryText)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 8)
        .background(Color.rowSurface, in: RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
        .padding(.horizontal, Theme.pagePadding)
    }
}
