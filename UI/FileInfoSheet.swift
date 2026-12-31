import SwiftUI
import UIKit

/// Attributes, Persian dates, permissions and SHA-256 / MD5 checksums of a file.
struct FileInfoSheet: View {
    let url: URL

    @Environment(\.dismiss) private var dismiss
    @State private var data: FileInfoData?
    @State private var copiedField: String?

    var body: some View {
        NavigationStack {
            Group {
                if let data {
                    List {
                        Section("مشخصات") {
                            LabeledContent("نام", value: data.name)
                            LabeledContent("نوع", value: data.kindText)
                            LabeledContent("حجم", value: data.sizeText)
                            LabeledContent("حجم دقیق", value: data.exactSizeText)
                        }
                        Section("تاریخ‌ها") {
                            LabeledContent("ایجاد", value: data.creationText)
                            LabeledContent("تغییر", value: data.modifiedText)
                        }
                        Section("دسترسی‌ها") {
                            LabeledContent("مجوز (POSIX)", value: data.permissionsText)
                            LabeledContent("مسیر", value: data.locationText)
                        }
                        if let sha = data.sha256 {
                            Section("چک‌سام") {
                                hashRow(title: "SHA-256", value: sha, field: "sha")
                                if let md5 = data.md5 {
                                    hashRow(title: "MD5", value: md5, field: "md5")
                                }
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                } else {
                    VStack(spacing: 14) {
                        ProgressView()
                        Text("در حال خواندن اطلاعات…")
                            .font(.footnote)
                            .foregroundStyle(Color.secondaryText)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .navigationTitle("اطلاعات فایل")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("بستن") { dismiss() }
                }
            }
        }
        .task {
            let target = url
            let loaded = await Task.detached(priority: .userInitiated) {
                FileInfoData.load(url: target)
            }.value
            data = loaded
        }
    }

    private func hashRow(title: String, value: String, field: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.secondaryText)
                Spacer()
                Button(copiedField == field ? "کپی شد" : "کپی") {
                    UIPasteboard.general.string = value
                    copiedField = field
                }
                .font(.footnote)
                .buttonStyle(.borderless)
            }
            Text(value)
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(Color.primaryText)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 2)
    }
}

struct FileInfoData {
    let name: String
    let kindText: String
    let sizeText: String
    let exactSizeText: String
    let creationText: String
    let modifiedText: String
    let permissionsText: String
    let locationText: String
    let sha256: String?
    let md5: String?

    static func load(url: URL) -> FileInfoData {
        let manager = FileManager.default
        let attrs = (try? manager.attributesOfItem(atPath: url.path)) ?? [:]
        let isDirectory = (attrs[.type] as? FileAttributeType) == .typeDirectory
        let size = isDirectory ? FileSystemService.totalSize(of: url) : ((attrs[.size] as? NSNumber)?.uint64Value ?? 0)
        let created = attrs[.creationDate] as? Date
        let modified = attrs[.modificationDate] as? Date
        let posix = (attrs[.posixPermissions] as? NSNumber)?.intValue

        let format = isDirectory ? nil : FormatDetector.format(forFileName: url.lastPathComponent)
        var kindParts: [String] = []
        if isDirectory {
            kindParts.append("پوشه")
        } else if let format {
            kindParts.append("آرشیو \(format.displayName)")
        } else {
            let ext = url.pathExtension
            kindParts.append(ext.isEmpty ? "فایل" : "فایل \(ext.uppercased())")
        }

        var sha: String?
        var md5: String?
        if !isDirectory, let checksums = try? ChecksumService.checksums(of: url) {
            sha = checksums.sha256
            md5 = checksums.md5
        }

        let parentName = url.deletingLastPathComponent().lastPathComponent
        return FileInfoData(
            name: url.lastPathComponent,
            kindText: kindParts.joined(separator: " · "),
            sizeText: FileSizeFormatter.formatBytes(size),
            exactSizeText: FileSizeFormatter.formatExactBytes(size),
            creationText: created.map { PersianDate.dateTime($0) } ?? "نامشخص",
            modifiedText: modified.map { PersianDate.dateTime($0) } ?? "نامشخص",
            permissionsText: posix.map { String(format: "%@ (%04o)", permissionString($0), $0) } ?? "نامشخص",
            locationText: parentName,
            sha256: sha,
            md5: md5
        )
    }

    private static func permissionString(_ mode: Int) -> String {
        let chars: [(Int, Character)] = [(0o400, "r"), (0o200, "w"), (0o100, "x"), (0o040, "r"), (0o020, "w"), (0o010, "x"), (0o004, "r"), (0o002, "w"), (0o001, "x")]
        return "-" + String(chars.map { (mode & $0.0) != 0 ? $0.1 : "-" })
    }
}
