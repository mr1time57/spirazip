import SwiftUI

/// Create-archive sheet: format, compression level, optional AES-256 password, output name.
struct CompressSheet: View {
    let items: [URL]
    let destinationDirectory: URL
    let onStart: (String, CreateFormatKind, CompressionOption, String?) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var baseName: String
    @State private var format: CreateFormatKind = .zip
    @State private var option: CompressionOption = .normal
    @State private var usePassword: Bool = false
    @State private var password: String = ""
    @State private var showPassword: Bool = false

    private let columns = [GridItem(.adaptive(minimum: 86), spacing: 8)]

    init(items: [URL], destinationDirectory: URL, onStart: @escaping (String, CreateFormatKind, CompressionOption, String?) -> Void) {
        self.items = items
        self.destinationDirectory = destinationDirectory
        self.onStart = onStart
        _baseName = State(initialValue: FormatDetector.suggestedArchiveBaseName(for: items))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("نام آرشیو", text: $baseName)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    Text("نام خروجی: \(ArchiveService.outputFileName(baseName: baseName, format: format))")
                        .font(.footnote)
                        .foregroundStyle(Color.secondaryText)
                } header: {
                    Text("نام خروجی")
                }

                Section {
                    LazyVGrid(columns: columns, spacing: 8) {
                        ForEach(CreateFormatKind.allCases) { kind in
                            Button {
                                format = kind
                            } label: {
                                Text(kind.displayName)
                                    .font(.subheadline.weight(.medium))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 9)
                                    .background(format == kind ? Theme.accent.opacity(0.20) : Color.secondary.opacity(0.10), in: RoundedRectangle(cornerRadius: Theme.smallRadius, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: Theme.smallRadius, style: .continuous)
                                            .stroke(format == kind ? Theme.accent : Color.clear, lineWidth: 1.5)
                                    )
                                    .foregroundStyle(format == kind ? Theme.accentDeep : Color.primaryText)
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(format == kind ? .isSelected : [])
                        }
                    }
                    .padding(.vertical, 4)
                    Text(format.note)
                        .font(.footnote)
                        .foregroundStyle(Color.secondaryText)
                } header: {
                    Text("قالب")
                }

                Section {
                    Picker("سطح فشرده‌سازی", selection: $option) {
                        ForEach(CompressionOption.allCases) { level in
                            Text(level.title).tag(level)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    Text(option.detail)
                        .font(.footnote)
                        .foregroundStyle(Color.secondaryText)
                } header: {
                    Text("سطح فشرده‌سازی")
                }

                Section {
                    if format.supportsPassword {
                        Toggle("محافظت با رمز", isOn: $usePassword)
                        if usePassword {
                            HStack(spacing: 8) {
                                Group {
                                    if showPassword {
                                        TextField("رمز", text: $password)
                                    } else {
                                        SecureField("رمز", text: $password)
                                    }
                                }
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                Button {
                                    showPassword.toggle()
                                } label: {
                                    Image(systemName: showPassword ? "eye.slash" : "eye")
                                        .foregroundStyle(Theme.accent)
                                }
                                .buttonStyle(.plain)
                            }
                            Text("رمزگذاری AES-256؛ برای باز کردن در SpiraZip یا برنامه‌های پشتیبان AES.")
                                .font(.footnote)
                                .foregroundStyle(Color.secondaryText)
                        }
                    } else {
                        Text("رمزگذاری فقط برای قالب ZIP (AES-256) پشتیبانی می‌شود.")
                            .font(.footnote)
                            .foregroundStyle(Color.secondaryText)
                    }
                } header: {
                    Text("رمزگذاری")
                }

                Section {
                    HStack {
                        Image(systemName: "folder.fill")
                            .foregroundStyle(Theme.folder)
                        Text("مقصد: \(destinationDirectory.lastPathComponent)")
                        Spacer()
                        Text("\(FileSizeFormatter.formatCount(items.count)) مورد")
                            .foregroundStyle(Color.secondaryText)
                    }
                    .font(.footnote)
                }
            }
            .navigationTitle("فشرده‌سازی")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("انصراف") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("فشرده‌سازی") { start() }
                        .disabled(!canStart)
                }
            }
            .onChange(of: format) { _, newFormat in
                if !newFormat.supportsPassword {
                    usePassword = false
                }
            }
        }
    }

    private var canStart: Bool {
        let trimmed = baseName.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return false }
        if format.supportsPassword && usePassword && password.isEmpty { return false }
        return true
    }

    private func start() {
        let name = baseName
        let chosenFormat = format
        let chosenOption = option
        let pw = (chosenFormat.supportsPassword && usePassword && !password.isEmpty) ? password : nil
        let callback = onStart
        dismiss()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
            callback(name, chosenFormat, chosenOption, pw)
        }
    }
}
