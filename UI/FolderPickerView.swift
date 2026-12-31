import SwiftUI

/// Folder chooser used for copy / move / "extract to chosen folder".
struct FolderPickerView: View {
    let title: String
    let onPick: (URL) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var directory: URL = FileSystemService.documentsDirectory
    @State private var folders: [FileItem] = []

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        pick()
                    } label: {
                        Label("انتخاب همین پوشه", systemImage: "checkmark.circle.fill")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(Theme.accent)
                    }
                } footer: {
                    Text("پوشهٔ فعلی: \(directory.lastPathComponent)")
                }
                Section("زیرپوشه‌ها") {
                    if folders.isEmpty {
                        Text("زیرپوشه‌ای وجود ندارد.")
                            .font(.footnote)
                            .foregroundStyle(Color.secondaryText)
                    } else {
                        ForEach(folders) { folder in
                            Button {
                                directory = folder.url
                                reload()
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "folder.fill")
                                        .foregroundStyle(Theme.folder)
                                    Text(folder.name)
                                        .foregroundStyle(Color.primaryText)
                                    Spacer()
                                    Image(systemName: "chevron.left")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(Color.secondaryText.opacity(0.5))
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                if directory.standardizedFileURL.path != FileSystemService.documentsDirectory.standardizedFileURL.path {
                    Section {
                        Button {
                            directory = directory.deletingLastPathComponent()
                            reload()
                        } label: {
                            Label("پوشهٔ بالاتر", systemImage: "arrow.up")
                                .foregroundStyle(Color.primaryText)
                        }
                    }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("انصراف") { dismiss() }
                }
            }
        }
        .onAppear { reload() }
    }

    private func reload() {
        let all = (try? FileSystemService.listDirectory(directory, includeHidden: false)) ?? []
        folders = all.filter { $0.isDirectory }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private func pick() {
        let chosen = directory
        let callback = onPick
        dismiss()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
            callback(chosen)
        }
    }
}
