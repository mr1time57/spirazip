import SwiftUI

/// Archive Explorer: browse inside an archive without extracting it.
struct ArchiveExplorerView: View {
    @StateObject private var model: ArchiveViewModel

    init(archiveURL: URL) {
        _model = StateObject(wrappedValue: ArchiveViewModel(archiveURL: archiveURL))
    }

    var body: some View {
        ZStack {
            Color.appBackground.ignoresSafeArea()
            content
        }
        .navigationTitle(model.archiveURL.lastPathComponent)
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $model.searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: "جست‌وجو در آرشیو")
        .toolbar { toolbarContent }
        .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar }
        .sheet(isPresented: $model.showPasswordSheet) {
            PasswordSheet(title: passwordTitle, message: passwordMessage) { candidate, completion in
                model.submitPassword(candidate, completion: completion)
            }
        }
        .sheet(item: $model.activeSheet) { sheet in
            sheetContent(sheet)
        }
        .sheet(item: $model.activeOperation) { operation in
            ProgressSheet(operation: operation, onCancel: { operation.requestCancel() })
        }
        .confirmationDialog("مقصد استخراج", isPresented: $model.showExtractOptions, titleVisibility: .visible) {
            Button("به پوشهٔ هم‌نام (\(model.listing?.suggestedFolderName ?? "آرشیو"))") {
                model.performChosenStrategy(.subfolder)
            }
            Button("در همین پوشه") {
                model.performChosenStrategy(.here)
            }
            Button("انتخاب پوشهٔ دلخواه…") {
                model.openFolderPickerForPending()
            }
            Button("انصراف", role: .cancel) {}
        } message: {
            Text(model.pendingExtractSelection == nil ? "همهٔ محتویات آرشیو استخراج می‌شود." : "موارد انتخاب‌شده استخراج می‌شوند.")
        }
        .alert(model.resultMessage?.title ?? "", isPresented: resultBinding) {
            Button("باشه", role: .cancel) { model.resultMessage = nil }
        } message: {
            Text(model.resultMessage?.message ?? "")
        }
    }

    // MARK: - Password sheet text

    private var passwordTitle: String {
        switch model.passwordPromptKind {
        case .unlock, .changePassword: return "رمز آرشیو"
        case .extract: return "رمز برای استخراج"
        case .test: return "رمز برای تست آرشیو"
        }
    }

    private var passwordMessage: String {
        switch model.passwordPromptKind {
        case .unlock:
            return "این آرشیو رمزگذاری شده است. برای دیدن محتویات، رمز را وارد کنید."
        case .changePassword:
            return "رمز جدید آرشیو را وارد کنید. رمز در همین دستگاه برای باز کردن نگه داشته می‌شود."
        case .extract:
            return "برای استخراج این آرشیو رمز لازم است."
        case .test:
            return "برای بررسی سالم‌بودن این آرشیو رمز لازم است."
        }
    }

    // MARK: - Content

    @ViewBuilder private var content: some View {
        switch model.state {
        case .loading:
            VStack(spacing: 12) {
                ProgressView()
                Text("در حال خواندن آرشیو…")
                    .font(.footnote)
                    .foregroundStyle(Color.secondaryText)
            }
        case .needsPassword(let message):
            ContentUnavailableView {
                Label("آرشیو رمزگذاری‌شده", systemImage: "lock.shield")
            } description: {
                Text(message ?? "برای دیدن محتویات این آرشیو رمز لازم است.")
            } actions: {
                Button("وارد کردن رمز") {
                    model.passwordPromptKind = .unlock
                    model.showPasswordSheet = true
                }
                .buttonStyle(.borderedProminent)
            }
        case .failed(let message):
            ContentUnavailableView {
                Label("آرشیو باز نشد", systemImage: "exclamationmark.triangle")
            } description: {
                Text(message)
            } actions: {
                Button("تلاش دوباره") { model.reload() }
                    .buttonStyle(.borderedProminent)
            }
        case .loaded:
            if let listing = model.listing {
                VStack(spacing: 0) {
                    summary(listing)
                    archiveBreadcrumb(listing)
                    archiveList(listing)
                }
            }
        }
    }

    private func summary(_ listing: ArchiveListing) -> some View {
        let savedText: String
        if let saved = listing.savedPercent {
            savedText = "\(FileSizeFormatter.formatCount(saved))٪"
        } else {
            savedText = "نامشخص"
        }
        let items: [SummaryStrip.SummaryItem] = [
            SummaryStrip.SummaryItem(id: "files", title: "فایل", value: FileSizeFormatter.formatCount(listing.fileCount)),
            SummaryStrip.SummaryItem(id: "size", title: "حجم اصلی", value: FileSizeFormatter.formatBytes(listing.totalUncompressed)),
            SummaryStrip.SummaryItem(id: "archive", title: "حجم آرشیو", value: FileSizeFormatter.formatBytes(listing.archiveSize)),
            SummaryStrip.SummaryItem(id: "saved", title: "کاهش حجم", value: savedText)
        ]
        return VStack(spacing: 8) {
            SummaryStrip(items: items)
            HStack(spacing: 8) {
                FormatBadge(text: listing.format.displayName)
                if listing.isEncrypted {
                    Label("رمزگذاری‌شده", systemImage: "lock.fill")
                        .font(.caption)
                        .foregroundStyle(Theme.accentDeep)
                }
                if listing.unsafeEntryCount > 0 {
                    Label("\(FileSizeFormatter.formatCount(listing.unsafeEntryCount)) مسیر ناامن", systemImage: "exclamationmark.shield.fill")
                        .font(.caption)
                        .foregroundStyle(Theme.danger)
                }
                Spacer()
            }
            .padding(.horizontal, Theme.pagePadding)
        }
        .padding(.top, 10)
        .padding(.bottom, 6)
    }

    private func archiveBreadcrumb(_ listing: ArchiveListing) -> some View {
        let parts = model.currentPath.split(separator: "/").map(String.init)
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                Button {
                    model.goTo(path: "")
                } label: {
                    Text("ریشه")
                        .font(.footnote.weight(parts.isEmpty ? .semibold : .regular))
                        .foregroundStyle(parts.isEmpty ? Color.primaryText : Color.secondaryText)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(parts.isEmpty ? Theme.accent.opacity(0.14) : Color.clear, in: Capsule())
                }
                .buttonStyle(.plain)

                ForEach(Array(parts.enumerated()), id: \.offset) { index, part in
                    Image(systemName: "chevron.left")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Color.secondaryText.opacity(0.6))
                    Button {
                        model.goTo(path: parts.prefix(index + 1).joined(separator: "/"))
                    } label: {
                        Text(part)
                            .font(.footnote.weight(index == parts.count - 1 ? .semibold : .regular))
                            .foregroundStyle(index == parts.count - 1 ? Color.primaryText : Color.secondaryText)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(index == parts.count - 1 ? Theme.accent.opacity(0.14) : Color.clear, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, Theme.pagePadding)
            .padding(.vertical, 6)
        }
        .background(.bar)
    }

    @ViewBuilder private func archiveList(_ listing: ArchiveListing) -> some View {
        let query = model.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let nodes: [ArchiveTreeNode] = query.isEmpty ? model.currentNodes : model.searchResults(query)
        if nodes.isEmpty {
            if query.isEmpty {
                ContentUnavailableView {
                    Label("این بخش خالی است", systemImage: "folder")
                } description: {
                    Text("چیزی داخل این پوشه از آرشیو نیست.")
                }
            } else {
                ContentUnavailableView.search(text: model.searchText)
            }
        } else {
            List {
                ForEach(nodes) { node in
                    ArchiveNodeRow(node: node, isSelecting: model.isSelecting, isSelected: model.selection.contains(node.path), showFullPath: !query.isEmpty)
                        .contentShape(Rectangle())
                        .onTapGesture { model.handleTap(node) }
                        .contextMenu { nodeMenu(node) }
                        .listRowBackground(Color.rowSurface)
                        .listRowSeparatorTint(Color.hairline.opacity(0.5))
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            if model.isSelecting {
                Button("پایان") { model.clearSelection() }
            } else {
                Menu {
                    Button {
                        model.presentExtractOptions(for: nil)
                    } label: {
                        Label("استخراج همه…", systemImage: "arrow.down.to.line")
                    }
                    Button {
                        model.requestTest()
                    } label: {
                        Label("تست سالم‌بودن", systemImage: "checkmark.seal")
                    }
                    if model.listing?.isEncrypted == true {
                        Button {
                            model.requestChangePassword()
                        } label: {
                            Label("تغییر رمز", systemImage: "key")
                        }
                    }
                    Button {
                        model.selectAllCurrent()
                    } label: {
                        Label("انتخاب همه", systemImage: "checkmark.circle")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityLabel(Text("گزینه‌های آرشیو"))
            }
        }
    }

    // MARK: - Bottom bar

    @ViewBuilder private var bottomBar: some View {
        VStack(spacing: 0) {
            Divider()
            if model.state == .loaded {
                if model.isSelecting {
                    VStack(spacing: 0) {
                        HStack {
                            Text("\(FileSizeFormatter.formatCount(model.selection.count)) مورد انتخاب شد")
                                .font(.caption)
                                .foregroundStyle(Color.secondaryText)
                            Spacer()
                        }
                        .padding(.horizontal, Theme.pagePadding)
                        .padding(.top, 6)
                        HStack(spacing: 0) {
                            ActionBarButton(title: "استخراج انتخاب‌ها", systemImage: "arrow.down.to.line", isEnabled: !model.selection.isEmpty) {
                                model.presentExtractOptions(for: model.selectedFilePaths())
                            }
                            ActionBarButton(title: "انتخاب همه", systemImage: "checkmark.circle") {
                                model.selectAllCurrent()
                            }
                            ActionBarButton(title: "لغو انتخاب", systemImage: "xmark.circle", tint: .secondary) {
                                model.clearSelection()
                            }
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 4)
                    }
                } else {
                    HStack(spacing: 0) {
                        ActionBarButton(title: "استخراج همه", systemImage: "arrow.down.doc") {
                            model.presentExtractOptions(for: nil)
                        }
                        ActionBarButton(title: "تست سالم‌بودن", systemImage: "checkmark.seal") {
                            model.requestTest()
                        }
                        ActionBarButton(title: "انتخاب", systemImage: "checkmark.circle") {
                            model.isSelecting = true
                        }
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 4)
                }
            }
        }
        .background(.bar)
    }

    // MARK: - Context menu & sheets

    @ViewBuilder private func nodeMenu(_ node: ArchiveTreeNode) -> some View {
        if node.isDirectory {
            Button {
                model.goTo(path: node.path)
            } label: {
                Label("باز کردن", systemImage: "folder")
            }
            Button {
                model.presentExtractOptions(for: model.filePaths(for: node))
            } label: {
                Label("استخراج این پوشه…", systemImage: "arrow.down.to.line")
            }
        } else {
            Button {
                model.activeSheet = .entry(node)
            } label: {
                Label("اطلاعات و عملیات", systemImage: "info.circle")
            }
            Button {
                model.preview(entry: node)
            } label: {
                Label("پیش‌نمایش", systemImage: "eye")
            }
            Button {
                model.requestExtract(selection: [node.path], strategy: .here)
            } label: {
                Label("استخراج در همین پوشه", systemImage: "arrow.down.doc")
            }
        }
    }

    @ViewBuilder private func sheetContent(_ sheet: ArchiveSheet) -> some View {
        switch sheet {
        case .entry(let node):
            if let listing = model.listing {
                ArchiveEntrySheet(
                    node: node,
                    listing: listing,
                    onExtractHere: { model.requestExtract(selection: [node.path], strategy: .here) },
                    onExtractSubfolder: { model.requestExtract(selection: [node.path], strategy: .subfolder) },
                    onExtractChosen: { model.activeSheet = .folderPicker(selection: [node.path]) },
                    onPreview: { model.preview(entry: node) }
                )
            }
        case .folderPicker(let selection):
            FolderPickerView(title: "انتخاب مقصد استخراج") { destination in
                model.requestExtract(selection: selection, strategy: .chosen(destination))
            }
        case .quickLook(let url):
            QuickLookPreview(url: url)
                .ignoresSafeArea()
        case .share(let urls):
            ShareSheet(items: urls)
        }
    }

    private var resultBinding: Binding<Bool> {
        Binding(
            get: { model.resultMessage != nil },
            set: { newValue in if !newValue { model.resultMessage = nil } }
        )
    }
}

/// Row showing one node inside an archive.
struct ArchiveNodeRow: View {
    let node: ArchiveTreeNode
    let isSelecting: Bool
    let isSelected: Bool
    let showFullPath: Bool

    var body: some View {
        HStack(spacing: 12) {
            if isSelecting {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 22))
                    .foregroundStyle(isSelected ? Theme.accent : Color.secondary.opacity(0.6))
            }
            Image(systemName: node.isDirectory ? "folder.fill" : fileSymbol)
                .font(.system(size: 24))
                .foregroundStyle(node.isDirectory ? Theme.folder : Theme.accent)
                .frame(width: 32)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(node.name)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(Color.primaryText)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    if node.isEncrypted {
                        Image(systemName: "lock.fill")
                            .font(.caption)
                            .foregroundStyle(Theme.accentDeep)
                    }
                    if node.hasUnsafePath {
                        Image(systemName: "exclamationmark.shield.fill")
                            .font(.caption)
                            .foregroundStyle(Theme.danger)
                    }
                }
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(Color.secondaryText)
                    .lineLimit(1)
                if showFullPath {
                    Text(node.path)
                        .font(.caption2)
                        .foregroundStyle(Color.secondaryText.opacity(0.8))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            Spacer(minLength: 4)
            if node.isDirectory && !isSelecting {
                Image(systemName: "chevron.left")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.secondaryText.opacity(0.5))
            }
        }
        .padding(.vertical, 5)
    }

    private var fileSymbol: String {
        let ext = (node.name as NSString).pathExtension.lowercased()
        return FileIcon.symbol(forExtension: ext)
    }

    private var subtitle: String {
        if node.isDirectory {
            return "\(FileSizeFormatter.formatCount(node.fileCount)) فایل · \(FileSizeFormatter.formatBytes(node.totalSize))"
        }
        var parts: [String] = [FileSizeFormatter.formatBytes(node.totalSize)]
        if let entry = node.entry, let compressed = entry.compressedSize, entry.uncompressedSize > 0,
           let saved = FileSizeFormatter.savedPercent(compressed: compressed, original: entry.uncompressedSize), saved > 0 {
            parts.append("کاهش \(FileSizeFormatter.formatCount(saved))٪")
        }
        if let date = node.entry?.modificationDate {
            parts.append(PersianDate.date(date))
        }
        return parts.joined(separator: " · ")
    }
}

/// Detail sheet for one file inside an archive.
struct ArchiveEntrySheet: View {
    let node: ArchiveTreeNode
    let listing: ArchiveListing
    let onExtractHere: () -> Void
    let onExtractSubfolder: () -> Void
    let onExtractChosen: () -> Void
    let onPreview: () -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("مشخصات") {
                    LabeledContent("نام", value: node.name)
                    LabeledContent("مسیر در آرشیو", value: node.path)
                    LabeledContent("حجم اصلی", value: FileSizeFormatter.formatBytes(node.totalSize))
                    if let entry = node.entry, let compressed = entry.compressedSize {
                        LabeledContent("حجم فشرده", value: FileSizeFormatter.formatBytes(compressed))
                        if let saved = FileSizeFormatter.savedPercent(compressed: compressed, original: entry.uncompressedSize) {
                            LabeledContent("کاهش حجم", value: "\(FileSizeFormatter.formatCount(saved))٪")
                        }
                    }
                    if let date = node.entry?.modificationDate {
                        LabeledContent("تاریخ تغییر", value: PersianDate.dateTime(date))
                    }
                    if node.isEncrypted {
                        LabeledContent("وضعیت", value: "رمزگذاری‌شده")
                    }
                    if node.hasUnsafePath {
                        LabeledContent("هشدار", value: "مسیر ناامن؛ استخراج نمی‌شود")
                    }
                }

                Section("عملیات") {
                    Button {
                        run(onPreview)
                    } label: {
                        Label("پیش‌نمایش", systemImage: "eye")
                    }
                    Button {
                        run(onExtractHere)
                    } label: {
                        Label("استخراج در همین پوشه", systemImage: "arrow.down.doc")
                    }
                    Button {
                        run(onExtractSubfolder)
                    } label: {
                        Label("استخراج به پوشهٔ هم‌نام", systemImage: "folder")
                    }
                    Button {
                        run(onExtractChosen)
                    } label: {
                        Label("استخراج به پوشهٔ دلخواه…", systemImage: "folder.badge.gearshape")
                    }
                }
                .disabled(node.hasUnsafePath)

                Section {
                    Text("مبدأ: \(listing.url.lastPathComponent)")
                        .font(.footnote)
                        .foregroundStyle(Color.secondaryText)
                }
            }
            .navigationTitle("فایل داخل آرشیو")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("بستن") { dismiss() }
                }
            }
        }
    }

    private func run(_ action: @escaping () -> Void) {
        dismiss()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
            action()
        }
    }
}
