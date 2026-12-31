import SwiftUI

/// Simple single-field sheet for "New Folder" and "New Text File".
struct NameEntrySheet: View {
    let title: String
    let placeholder: String
    let confirmTitle: String
    let hint: String?
    let onConfirm: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var text: String
    @FocusState private var isFocused: Bool

    init(title: String, placeholder: String, initialText: String = "", confirmTitle: String, hint: String? = nil, onConfirm: @escaping (String) -> Void) {
        self.title = title
        self.placeholder = placeholder
        self.confirmTitle = confirmTitle
        self.hint = hint
        self.onConfirm = onConfirm
        _text = State(initialValue: initialText)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(placeholder, text: $text)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .focused($isFocused)
                        .submitLabel(.done)
                        .onSubmit {
                            if canSubmit { submit() }
                        }
                } footer: {
                    if let hint {
                        Text(hint)
                    }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("انصراف") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(confirmTitle) { submit() }
                        .disabled(!canSubmit)
                }
            }
            .onAppear { isFocused = true }
        }
        .presentationDetents([.height(230)])
    }

    private var canSubmit: Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func submit() {
        let value = text
        dismiss()
        let callback = onConfirm
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            callback(value)
        }
    }
}

/// Rename sheet with one-tap `.zip` ↔ `.ipa` shortcut when applicable.
struct RenameSheet: View {
    let item: FileItem
    let onRename: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var text: String
    @FocusState private var isFocused: Bool

    private let shortcut: (title: String, newName: String)?

    init(item: FileItem, onRename: @escaping (String) -> Void) {
        self.item = item
        self.onRename = onRename
        _text = State(initialValue: item.name)

        let lowered = item.name.lowercased()
        var suggestion: (String, String)?
        if lowered.hasSuffix(".ipa"), item.name.count > 4 {
            let base = String(item.name.dropLast(4))
            suggestion = ("تبدیل به .zip", base + ".zip")
        } else if lowered.hasSuffix(".zip"), item.name.count > 4 {
            if ZipCentralDirectory.fileContainsIPAPayload(item.url) {
                let base = String(item.name.dropLast(4))
                suggestion = ("تبدیل به .ipa (بستهٔ iOS)", base + ".ipa")
            }
        }
        self.shortcut = suggestion
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("نام جدید") {
                    TextField("نام", text: $text)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .focused($isFocused)
                        .submitLabel(.done)
                }
                if let shortcut {
                    Section("میان‌بر پسوند") {
                        Button {
                            text = shortcut.newName
                        } label: {
                            Label(shortcut.title, systemImage: "arrow.triangle.2.circlepath")
                        }
                    }
                }
                if item.isDirectory {
                    Section {
                        Text("پسوند پوشه‌ها تغییر نمی‌کند.")
                            .font(.footnote)
                            .foregroundStyle(Color.secondaryText)
                    }
                }
            }
            .navigationTitle("تغییر نام")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("انصراف") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("ذخیره") { submit() }
                        .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || text == item.name)
                }
            }
            .onAppear { isFocused = true }
        }
        .presentationDetents([.height(shortcut == nil ? 220 : 300)])
    }

    private func submit() {
        let value = text
        dismiss()
        let callback = onRename
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            callback(value)
        }
    }
}
