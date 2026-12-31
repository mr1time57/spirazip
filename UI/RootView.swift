import SwiftUI
import Combine
import UniformTypeIdentifiers

/// Navigation routes inside the app.
enum Route: Hashable {
    case folder(URL)
    case archive(URL)
}

/// App root: NavigationStack over the Documents folder, plus "Open in SpiraZip" handling.
struct RootView: View {
    @EnvironmentObject private var settings: AppSettings
    @State private var path: [Route] = []

    var body: some View {
        NavigationStack(path: $path) {
            FolderView(directory: FileSystemService.documentsDirectory, path: $path)
                .navigationDestination(for: Route.self) { route in
                    switch route {
                    case .folder(let url):
                        FolderView(directory: url, path: $path)
                    case .archive(let url):
                        ArchiveExplorerView(archiveURL: url)
                    }
                }
        }
        .onReceive(NotificationCenter.default.publisher(for: .spiraZipOpenURL)) { notification in
            if let url = notification.object as? URL {
                openExternal(url)
            }
        }
        .onOpenURL { url in
            openExternal(url)
        }
    }

    /// Handles a file opened from Files, Safari, Telegram or Mail.
    private func openExternal(_ url: URL) {
        let docs = FileSystemService.documentsDirectory
        var target = url

        let docsPath = docs.standardizedFileURL.path
        if !url.standardizedFileURL.path.hasPrefix(docsPath + "/") {
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }
            let imports = docs.appendingPathComponent("Imports", isDirectory: true)
            try? FileManager.default.createDirectory(at: imports, withIntermediateDirectories: true)
            let destination = FileSystemService.uniqueURL(forName: url.lastPathComponent, in: imports)
            do {
                try FileManager.default.copyItem(at: url, to: destination)
            } catch {
                return
            }
            target = destination
        }

        guard FileManager.default.fileExists(atPath: target.path) else { return }

        let parent = target.deletingLastPathComponent()
        var newPath: [Route] = []
        let parentComponents = parent.standardizedFileURL.pathComponents
        let docComponents = docs.standardizedFileURL.pathComponents
        if parentComponents.count > docComponents.count {
            var cursor = docs
            for component in parentComponents[docComponents.count...] {
                cursor = cursor.appendingPathComponent(component)
                newPath.append(.folder(cursor))
            }
        }
        if FormatDetector.isArchive(target.lastPathComponent) {
            newPath.append(.archive(target))
        }
        path = newPath
    }
}

/// File browser for one folder.
struct FolderView: View {
    let directory: URL
    @Binding var path: [Route]

    @EnvironmentObject private var settings: AppSettings
    @StateObject private var model: FolderViewModel
    @State private var importerPresented: Bool = false

    init(directory: URL, path: Binding<[Route]>) {
        self.directory = directory
        self._path = path
        self._model = StateObject(wrappedValue: FolderViewModel(directory: directory))
    }

    private var displayedItems: [FileItem] {
        settings.prepare(model.items, search: model.searchText)
    }

    private var isRootDirectory: Bool {
        directory.standardizedFileURL.path == FileSystemService.documentsDirectory.standardizedFileURL.path
    }

    private var crumbs: [BreadcrumbBar.Segment] {
        var segments: [BreadcrumbBar.Segment] = [BreadcrumbBar.Segment(id: 0, title: "SpiraZip", depth: 0)]
        let folders = path.compactMap { route -> URL? in
            if case .folder(let url) = route { return url }
            return nil
        }
        for (index, folder) in folders.enumerated() {
            segments.append(BreadcrumbBar.Segment(id: index + 1, title: folder.lastPathComponent, depth: index + 1))
        }
        return segments
    }

    var body: some View {
        ZStack {
            Color.appBackground.ignoresSafeArea()
            VStack(spacing: 0) {
                if !path.isEmpty {
                    BreadcrumbBar(segments: crumbs) { depth in
                        path = Array(path.prefix(depth))
                    }
                }
                content
            }
        }
        .navigationTitle(isRootDirectory ? "SpiraZip" : directory.lastPathComponent)
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $model.searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: "جست‌وجو")
        .toolbar { toolbarContent }
        .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar }
        .fileImporter(isPresented: $importerPresented, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
            handleImport(result)
        }
        .sheet(item: $model.activeSheet) { sheet in
            sheetContent(sheet)
        }
        .sheet(item: $model.activeOperation) { operation in
            ProgressSheet(operation: operation, onCancel: { operation.requestCancel() })
        }
        .confirmationDialog("حذف", isPresented: deleteBinding, titleVisibility: .visible) {
            Button("حذف", role: .destructive) { model.confirmDelete() }
            Button("انصراف", role: .cancel) { model.pendingDeletion = nil }
        } message: {
            Text(deleteMessage)
        }
        .alert(model.resultMessage?.title ?? "", isPresented: resultBinding) {
            Button("باشه", role: .cancel) { model.resultMessage = nil }
        } message: {
            Text(model.resultMessage?.message ?? "")
        }
        .onAppear { model.load() }
    }

    // MARK: - Content

    @ViewBuilder private var content: some View {
        if let error = model.loadError {
            ContentUnavailableView {
                Label("پوشه خوانده نشد", systemImage: "exclamationmark.triangle")
            } description: {
                Text(error)
            } actions: {
                Button("تلاش دوباره") { model.load() }
            }
        } else if displayedItems.isEmpty {
            if model.searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                ContentUnavailableView {
                    Label("این پوشه خالی است", systemImage: "folder")
                } description: {
                    Text("فایل وارد کنید، پوشه بسازید یا از برنامهٔ Files کپی کنید.")
                } actions: {
                    Button("ورود فایل") { importerPresented = true }
                        .buttonStyle(.borderedProminent)
                }
            } else {
                ContentUnavailableView.search(text: model.searchText)
            }
        } else if settings.layout == .grid {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 12)], spacing: 12) {
                    ForEach(displayedItems) { item in
                        gridCell(item)
                    }
                }
                .padding(.horizontal, Theme.pagePadding)
                .padding(.top, 10)
                .padding(.bottom, 24)
            }
            .refreshable { model.load() }
        } else {
            List {
                ForEach(displayedItems) { item in
                    row(item)
                        .listRowBackground(Color.rowSurface)
                        .listRowSeparatorTint(Color.hairline.opacity(0.5))
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .refreshable { model.load() }
        }
    }

    private func row(_ item: FileItem) -> some View {
        FileRowView(item: item, isSelecting: model.isSelecting, isSelected: model.selection.contains(item.id))
            .onTapGesture { handleTap(item) }
            .contextMenu { contextMenu(for: item) }
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                if !model.isSelecting {
                    Button(role: .destructive) {
                        model.requestDelete([item])
                    } label: {
                        Label("حذف", systemImage: "trash")
                    }
                    Button {
                        model.showInfo(item)
                    } label: {
                        Label("اطلاعات", systemImage: "info.circle")
                    }
                    .tint(Theme.accent)
                    Button {
                        model.showRename(item)
                    } label: {
                        Label("تغییر نام", systemImage: "pencil")
                    }
                    .tint(.orange)
                }
            }
    }

    private func gridCell(_ item: FileItem) -> some View {
        FileGridCell(item: item, isSelecting: model.isSelecting, isSelected: model.selection.contains(item.id))
            .onTapGesture { handleTap(item) }
            .contextMenu { contextMenu(for: item) }
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            if model.isSelecting {
                Button("پایان") { model.clearSelection() }
            } else {
                Menu {
                    Section("مرتب‌سازی") {
                        Picker("مرتب‌سازی بر اساس", selection: $settings.sortOption) {
                            ForEach(SortOption.allCases) { option in
                                Label(option.title, systemImage: option.symbol).tag(option)
                            }
                        }
                        Button {
                            settings.sortAscending.toggle()
                        } label: {
                            Label(settings.sortAscending ? "صعودی" : "نزولی", systemImage: settings.sortAscending ? "arrow.up" : "arrow.down")
                        }
                    }
                    Section {
                        Button {
                            settings.layout = settings.layout == .list ? .grid : .list
                        } label: {
                            Label(settings.layout == .list ? "نمای شبکه‌ای" : "نمای فهرستی", systemImage: settings.layout == .list ? "square.grid.2x2" : "list.bullet")
                        }
                        Button {
                            settings.showHidden.toggle()
                        } label: {
                            Label(settings.showHidden ? "پنهان کردن فایل‌های مخفی" : "نمایش فایل‌های مخفی", systemImage: settings.showHidden ? "eye.slash" : "eye")
                        }
                        Button {
                            model.selectAll(displayedItems)
                        } label: {
                            Label("انتخاب همه", systemImage: "checkmark.circle")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityLabel(Text("گزینه‌های بیشتر"))
            }
        }
        ToolbarItem(placement: .topBarLeading) {
            if !model.isSelecting {
                Button {
                    settings.layout = settings.layout == .list ? .grid : .list
                } label: {
                    Image(systemName: settings.layout == .list ? "square.grid.2x2" : "list.bullet")
                }
                .accessibilityLabel(Text(settings.layout == .list ? "نمای شبکه‌ای" : "نمای فهرستی"))
            }
        }
    }

    // MARK: - Bottom bar

    @ViewBuilder private var bottomBar: some View {
        VStack(spacing: 0) {
            Divider()
            if model.isSelecting {
                VStack(spacing: 0) {
                    HStack {
                        Text("\(FileSizeFormatter.formatCount(model.selection.count)) مورد انتخاب شد")
                            .font(.caption)
                            .foregroundStyle(Color.secondaryText)
                        Spacer()
                        Button("انتخاب همه") { model.selectAll(displayedItems) }
                            .font(.caption)
                    }
                    .padding(.horizontal, Theme.pagePadding)
                    .padding(.top, 6)
                    HStack(spacing: 0) {
                        ActionBarButton(title: "فشرده‌سازی", systemImage: "archivebox", isEnabled: !model.selection.isEmpty) {
                            model.showCompress(model.selectedItems().map { $0.url })
                        }
                        ActionBarButton(title: "کپی", systemImage: "doc.on.doc", isEnabled: !model.selection.isEmpty) {
                            model.requestCopy(model.selectedItems().map { $0.url })
                        }
                        ActionBarButton(title: "جابه‌جایی", systemImage: "folder", isEnabled: !model.selection.isEmpty) {
                            model.requestMove(model.selectedItems().map { $0.url })
                        }
                        ActionBarButton(title: "اشتراک", systemImage: "square.and.arrow.up", isEnabled: !model.selection.isEmpty) {
                            model.showShare(model.selectedItems().map { $0.url })
                        }
                        ActionBarButton(title: "حذف", systemImage: "trash", tint: Theme.danger, isEnabled: !model.selection.isEmpty) {
                            model.requestDelete(model.selectedItems())
                        }
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 4)
                }
            } else {
                HStack(spacing: 0) {
                    ActionBarButton(title: "پوشهٔ جدید", systemImage: "folder.badge.plus", tint: Theme.folder) {
                        model.activeSheet = .newFolder
                    }
                    ActionBarButton(title: "فایل متنی", systemImage: "doc.badge.plus") {
                        model.activeSheet = .newTextFile
                    }
                    ActionBarButton(title: "ورود فایل", systemImage: "tray.and.arrow.down") {
                        importerPresented = true
                    }
                    ActionBarButton(title: "انتخاب", systemImage: "checkmark.circle") {
                        model.isSelecting = true
                    }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
            }
        }
        .background(.bar)
    }

    // MARK: - Actions

    private func handleTap(_ item: FileItem) {
        if model.isSelecting {
            model.toggleSelection(item)
            return
        }
        if item.isDirectory {
            path.append(.folder(item.url))
        } else if item.archiveFormat != nil {
            path.append(.archive(item.url))
        } else {
            model.showQuickLook(item.url)
        }
    }

    @ViewBuilder private func contextMenu(for item: FileItem) -> some View {
        Button {
            handleTap(item)
        } label: {
            Label(
                item.isDirectory ? "باز کردن" : (item.isArchive ? "باز کردن آرشیو" : "پیش‌نمایش"),
                systemImage: item.isDirectory ? "folder" : (item.isArchive ? "archivebox" : "eye")
            )
        }
        Button {
            model.showRename(item)
        } label: {
            Label("تغییر نام", systemImage: "pencil")
        }
        Button {
            model.showCompress([item.url])
        } label: {
            Label("فشرده‌سازی", systemImage: "archivebox")
        }
        Button {
            model.requestCopy([item.url])
        } label: {
            Label("کپی به…", systemImage: "doc.on.doc")
        }
        Button {
            model.requestMove([item.url])
        } label: {
            Label("جابه‌جایی به…", systemImage: "folder")
        }
        Button {
            model.showShare([item.url])
        } label: {
            Label("اشتراک‌گذاری", systemImage: "square.and.arrow.up")
        }
        Button {
            model.showInfo(item)
        } label: {
            Label("اطلاعات", systemImage: "info.circle")
        }
        Divider()
        Button(role: .destructive) {
            model.requestDelete([item])
        } label: {
            Label("حذف", systemImage: "trash")
        }
    }

    private func handleImport(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            model.importFiles(from: urls)
        case .failure(let error):
            model.showResult(title: "ورود فایل انجام نشد", message: error.localizedDescription)
        }
    }

    // MARK: - Sheet content

    @ViewBuilder private func sheetContent(_ sheet: FolderSheet) -> some View {
        switch sheet {
        case .newFolder:
            NameEntrySheet(title: "پوشهٔ جدید", placeholder: "نام پوشه", confirmTitle: "ایجاد") { name in
                model.createFolder(named: name)
            }
        case .newTextFile:
            NameEntrySheet(title: "فایل متنی جدید", placeholder: "نام فایل", initialText: "یادداشت.txt", confirmTitle: "ایجاد", hint: "یک فایل متنی خالی با این نام ساخته می‌شود.") { name in
                model.createTextFile(named: name)
            }
        case .rename(let item):
            RenameSheet(item: item) { newName in
                model.rename(item, to: newName)
            }
        case .info(let item):
            FileInfoSheet(url: item.url)
        case .compress(let urls):
            CompressSheet(items: urls, destinationDirectory: directory) { name, format, option, password in
                model.startCompress(items: urls, fileName: name, format: format, option: option, password: password)
            }
        case .folderPicker(let purpose):
            FolderPickerView(title: purpose.title) { destination in
                model.handleFolderPick(purpose, destination: destination)
            }
        case .share(let urls):
            ShareSheet(items: urls)
        case .quickLook(let url):
            QuickLookPreview(url: url)
                .ignoresSafeArea()
        }
    }

    // MARK: - Alert / dialog bindings

    private var deleteBinding: Binding<Bool> {
        Binding(
            get: { model.pendingDeletion != nil },
            set: { newValue in if !newValue { model.pendingDeletion = nil } }
        )
    }

    private var resultBinding: Binding<Bool> {
        Binding(
            get: { model.resultMessage != nil },
            set: { newValue in if !newValue { model.resultMessage = nil } }
        )
    }

    private var deleteMessage: String {
        guard let items = model.pendingDeletion else { return "" }
        if items.count == 1 {
            return "«\(items[0].name)» برای همیشه حذف شود؟"
        }
        return "\(FileSizeFormatter.formatCount(items.count)) مورد انتخاب‌شده برای همیشه حذف شوند؟"
    }
}
