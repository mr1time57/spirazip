import Foundation
import SwiftUI

/// Where selected entries should be extracted to.
enum ExtractStrategy {
    case here
    case subfolder
    case chosen(URL)
}

/// Sheets presented inside the Archive Explorer.
enum ArchiveSheet: Identifiable {
    case entry(ArchiveTreeNode)
    case folderPicker(selection: Set<String>?)
    case quickLook(URL)
    case share([URL])

    var id: String {
        switch self {
        case .entry(let node): return "entry:" + node.path
        case .folderPicker(let selection): return "folderPicker:" + (selection?.sorted().joined(separator: ",") ?? "all")
        case .quickLook(let url): return "quickLook:" + url.path
        case .share(let urls): return "share:" + urls.map { $0.path }.joined(separator: "|")
        }
    }
}

/// View model of the Archive Explorer (peek inside an archive without extracting).
final class ArchiveViewModel: ObservableObject {
    enum LoadState: Equatable {
        case loading
        case loaded
        case needsPassword(String?)
        case failed(String)
    }

    enum PasswordPromptKind {
        case unlock
        case extract
        case test
        case changePassword
    }

    let archiveURL: URL

    @Published var state: LoadState = .loading
    @Published var listing: ArchiveListing?
    @Published var tree: [ArchiveTreeNode] = []
    @Published var currentPath: String = ""
    @Published var searchText: String = ""
    @Published var isSelecting: Bool = false
    @Published var selection: Set<String> = []
    @Published var activeSheet: ArchiveSheet?
    @Published var activeOperation: OperationController?
    @Published var resultMessage: ResultMessage?
    @Published var showPasswordSheet: Bool = false
    @Published var passwordPromptKind: PasswordPromptKind = .unlock
    @Published var password: String?
    @Published var showExtractOptions: Bool = false
    @Published var pendingExtractSelection: Set<String>?

    init(archiveURL: URL) {
        self.archiveURL = archiveURL
        load()
    }

    // MARK: - Loading

    func reload() {
        load(password: password)
    }

    private func load(password: String? = nil) {
        state = .loading
        let url = archiveURL
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let listing = try ArchiveService.list(url: url, password: password)
                DispatchQueue.main.async {
                    self.password = password
                    self.apply(listing)
                }
            } catch {
                DispatchQueue.main.async {
                    if let archiveError = error as? ArchiveOperationError, archiveError == .passwordRequired || archiveError == .wrongPassword {
                        self.listing = nil
                        self.tree = []
                        self.state = .needsPassword(archiveError == .wrongPassword ? "رمز نادرست است." : nil)
                        if archiveError == .passwordRequired {
                            self.passwordPromptKind = .unlock
                            self.showPasswordSheet = true
                        }
                    } else {
                        self.state = .failed(error.localizedDescription)
                    }
                }
            }
        }
    }

    private func apply(_ listing: ArchiveListing) {
        self.listing = listing
        self.tree = ArchiveTreeBuilder.build(from: listing.entries)
        self.currentPath = ""
        self.selection = []
        self.isSelecting = false
        self.state = .loaded
    }

    // MARK: - Tree browsing

    var currentNodes: [ArchiveTreeNode] {
        if currentPath.isEmpty { return tree }
        return ArchiveTreeBuilder.findNode(path: currentPath, in: tree)?.children ?? []
    }

    func goTo(path: String) {
        currentPath = path
    }

    func handleTap(_ node: ArchiveTreeNode) {
        if isSelecting {
            toggleSelection(node)
            return
        }
        if node.isDirectory {
            goTo(path: node.path)
        } else {
            activeSheet = .entry(node)
        }
    }

    func searchResults(_ query: String) -> [ArchiveTreeNode] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        var results: [ArchiveTreeNode] = []
        func walk(_ nodes: [ArchiveTreeNode]) {
            for node in nodes {
                if PersianText.matches(name: node.name, query: trimmed) {
                    results.append(node)
                }
                if node.isDirectory {
                    walk(node.children)
                }
            }
        }
        walk(tree)
        return results
    }

    // MARK: - Selection

    func toggleSelection(_ node: ArchiveTreeNode) {
        if selection.contains(node.path) {
            selection.remove(node.path)
        } else {
            selection.insert(node.path)
        }
    }

    func selectAllCurrent() {
        isSelecting = true
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let nodes = query.isEmpty ? currentNodes : searchResults(query)
        selection = Set(nodes.map { $0.path })
    }

    func clearSelection() {
        selection.removeAll()
        isSelecting = false
    }

    /// Expands the selected nodes into archive file paths.
    func selectedFilePaths() -> Set<String> {
        var result = Set<String>()
        for path in selection {
            guard let node = ArchiveTreeBuilder.findNode(path: path, in: tree) else { continue }
            for entry in ArchiveTreeBuilder.entries(under: node) where !entry.hasUnsafePath {
                result.insert(entry.path)
            }
        }
        return result
    }

    func filePaths(for node: ArchiveTreeNode) -> Set<String> {
        var result = Set<String>()
        for entry in ArchiveTreeBuilder.entries(under: node) where !entry.hasUnsafePath {
            result.insert(entry.path)
        }
        return result
    }

    // MARK: - Password prompt

    func submitPassword(_ candidate: String, completion: @escaping (Bool, String?) -> Void) {
        let kind = passwordPromptKind
        let url = archiveURL
        let currentListing = listing
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                switch kind {
                case .unlock:
                    let listing = try ArchiveService.list(url: url, password: candidate)
                    DispatchQueue.main.async {
                        self.password = candidate
                        self.apply(listing)
                        completion(true, nil)
                    }
                case .extract, .test, .changePassword:
                    guard let currentListing else {
                        DispatchQueue.main.async { completion(false, "آرشیو باز نشده است.") }
                        return
                    }
                    let valid = try ArchiveService.verifyPassword(url: url, password: candidate, listing: currentListing)
                    DispatchQueue.main.async {
                        guard valid else {
                            completion(false, "رمز نادرست است. دوباره تلاش کنید.")
                            return
                        }
                        self.password = candidate
                        completion(true, nil)
                        let action = self.pendingPasswordAction
                        self.pendingPasswordAction = nil
                        if let action {
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                                action()
                            }
                        }
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    if let archiveError = error as? ArchiveOperationError, archiveError == .wrongPassword || archiveError == .passwordRequired {
                        completion(false, "رمز نادرست است. دوباره تلاش کنید.")
                    } else {
                        completion(false, error.localizedDescription)
                    }
                }
            }
        }
    }

    private var pendingPasswordAction: (() -> Void)?

    func requestChangePassword() {
        pendingPasswordAction = nil
        passwordPromptKind = .changePassword
        showPasswordSheet = true
    }

    // MARK: - Extraction

    func presentExtractOptions(for selection: Set<String>?) {
        if let selection, selection.isEmpty {
            showResult(title: "موردی انتخاب نشده", message: "برای استخراج، دست‌کم یک مورد را انتخاب کنید.")
            return
        }
        pendingExtractSelection = selection
        showExtractOptions = true
    }

    func performChosenStrategy(_ strategy: ExtractStrategy) {
        requestExtract(selection: pendingExtractSelection, strategy: strategy)
    }

    func openFolderPickerForPending() {
        let selection = pendingExtractSelection
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
            self.activeSheet = .folderPicker(selection: selection)
        }
    }

    func requestExtract(selection: Set<String>?, strategy: ExtractStrategy) {
        guard let listing else { return }
        if listing.isEncrypted && password == nil {
            pendingPasswordAction = { [weak self] in
                self?.requestExtract(selection: selection, strategy: strategy)
            }
            passwordPromptKind = .extract
            showPasswordSheet = true
            return
        }
        performExtract(selection: selection, strategy: strategy)
    }

    private func resolvedDestination(for strategy: ExtractStrategy, listing: ArchiveListing) -> URL {
        let parent = listing.url.deletingLastPathComponent()
        switch strategy {
        case .here:
            return parent
        case .subfolder:
            return parent.appendingPathComponent(listing.suggestedFolderName, isDirectory: true)
        case .chosen(let url):
            return url
        }
    }

    private func performExtract(selection: Set<String>?, strategy: ExtractStrategy) {
        guard let listing else { return }
        let destinationURL = resolvedDestination(for: strategy, listing: listing)
        let op = OperationController(title: selection == nil ? "در حال استخراج" : "در حال استخراج انتخاب‌شده‌ها")
        activeOperation = op
        let sourceURL = listing.url
        let password = self.password

        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let summary = try ArchiveService.extract(
                    url: sourceURL,
                    password: password,
                    destination: destinationURL,
                    selection: selection,
                    listing: listing,
                    progress: { progress in
                        DispatchQueue.main.async { op.apply(progress) }
                    },
                    cancellation: op.cancelFlag
                )
                DispatchQueue.main.async {
                    self.activeOperation = nil
                    self.clearSelection()
                    var message = "\(FileSizeFormatter.formatCount(summary.filesExtracted)) فایل استخراج شد."
                    if summary.skippedUnsafe > 0 {
                        message += "\n\(FileSizeFormatter.formatCount(summary.skippedUnsafe)) مسیر ناامن رد شد."
                    }
                    if summary.skippedSymlinks > 0 {
                        message += "\n\(FileSizeFormatter.formatCount(summary.skippedSymlinks)) پیوند نمادین رد شد."
                    }
                    message += "\nمقصد: \(destinationURL.lastPathComponent)"
                    self.showResult(title: "استخراج کامل شد", message: message)
                }
            } catch {
                DispatchQueue.main.async {
                    self.activeOperation = nil
                    if let archiveError = error as? ArchiveOperationError {
                        if archiveError == .wrongPassword || archiveError == .passwordRequired {
                            self.password = nil
                            self.pendingPasswordAction = { [weak self] in
                                self?.requestExtract(selection: selection, strategy: strategy)
                            }
                            self.passwordPromptKind = .extract
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                                self.showPasswordSheet = true
                            }
                            return
                        }
                        if archiveError == .cancelled {
                            self.showResult(title: "لغو شد", message: "استخراج لغو شد.")
                            return
                        }
                    }
                    self.showResult(title: "خطا در استخراج", message: error.localizedDescription)
                }
            }
        }
    }

    // MARK: - Integrity test

    func requestTest() {
        guard let listing else { return }
        if listing.isEncrypted && password == nil {
            pendingPasswordAction = { [weak self] in self?.requestTest() }
            passwordPromptKind = .test
            showPasswordSheet = true
            return
        }
        performTest()
    }

    private func performTest() {
        guard let listing else { return }
        let op = OperationController(title: "تست سالم‌بودن آرشیو", indeterminate: true)
        activeOperation = op
        let sourceURL = listing.url
        let password = self.password

        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let result = try ArchiveService.test(
                    url: sourceURL,
                    password: password,
                    listing: listing,
                    progress: { progress in
                        DispatchQueue.main.async { op.apply(progress) }
                    },
                    cancellation: op.cancelFlag
                )
                DispatchQueue.main.async {
                    self.activeOperation = nil
                    self.showResult(
                        title: "آرشیو سالم است",
                        message: "\(FileSizeFormatter.formatCount(result.filesChecked)) فایل بررسی شد و \(FileSizeFormatter.formatBytes(result.totalBytes)) داده بدون خطا خوانده شد."
                    )
                }
            } catch {
                DispatchQueue.main.async {
                    self.activeOperation = nil
                    if let archiveError = error as? ArchiveOperationError {
                        if archiveError == .wrongPassword || archiveError == .passwordRequired {
                            self.password = nil
                            self.pendingPasswordAction = { [weak self] in self?.requestTest() }
                            self.passwordPromptKind = .test
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                                self.showPasswordSheet = true
                            }
                            return
                        }
                        if archiveError == .cancelled {
                            self.showResult(title: "لغو شد", message: "تست آرشیو لغو شد.")
                            return
                        }
                    }
                    self.showResult(title: "آرشیو سالم نیست", message: error.localizedDescription)
                }
            }
        }
    }

    // MARK: - Preview

    func preview(entry: ArchiveTreeNode) {
        guard let listing, !entry.isDirectory else { return }
        let previewDirectory = FileManager.default.temporaryDirectory.appendingPathComponent("SpiraZipPreview-\(UUID().uuidString)", isDirectory: true)
        let op = OperationController(title: "در حال آماده‌سازی پیش‌نمایش")
        activeOperation = op
        let sourceURL = listing.url
        let password = self.password
        let selection: Set<String> = [entry.path]

        DispatchQueue.global(qos: .userInitiated).async {
            do {
                _ = try ArchiveService.extract(
                    url: sourceURL,
                    password: password,
                    destination: previewDirectory,
                    selection: selection,
                    listing: listing,
                    progress: { progress in
                        DispatchQueue.main.async { op.apply(progress) }
                    },
                    cancellation: op.cancelFlag
                )
                let previewURL = previewDirectory.appendingPathComponent(entry.path)
                DispatchQueue.main.async {
                    self.activeOperation = nil
                    if FileManager.default.fileExists(atPath: previewURL.path) {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                            self.activeSheet = .quickLook(previewURL)
                        }
                    } else {
                        self.showResult(title: "پیش‌نمایش ممکن نشد", message: "فایل استخراج نشد.")
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    self.activeOperation = nil
                    if let archiveError = error as? ArchiveOperationError, archiveError == .wrongPassword || archiveError == .passwordRequired {
                        self.password = nil
                        self.pendingPasswordAction = { [weak self] in self?.preview(entry: entry) }
                        self.passwordPromptKind = .extract
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                            self.showPasswordSheet = true
                        }
                        return
                    }
                    self.showResult(title: "پیش‌نمایش ممکن نشد", message: error.localizedDescription)
                }
            }
        }
    }

    // MARK: - Alerts

    func showResult(title: String, message: String) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            self.resultMessage = ResultMessage(title: title, message: message)
        }
    }
}
