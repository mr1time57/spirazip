import Foundation
import SwiftUI

/// Modal sheets presented by the file browser.
enum FolderSheet: Identifiable {
    case newFolder
    case newTextFile
    case rename(FileItem)
    case info(FileItem)
    case compress([URL])
    case folderPicker(FolderPickerPurpose)
    case share([URL])
    case quickLook(URL)

    var id: String {
        switch self {
        case .newFolder: return "newFolder"
        case .newTextFile: return "newTextFile"
        case .rename(let item): return "rename:" + item.id
        case .info(let item): return "info:" + item.id
        case .compress(let urls): return "compress:" + urls.map { $0.path }.joined(separator: "|")
        case .folderPicker: return "folderPicker"
        case .share(let urls): return "share:" + urls.map { $0.path }.joined(separator: "|")
        case .quickLook(let url): return "quickLook:" + url.path
        }
    }
}

/// Why the folder picker was opened.
enum FolderPickerPurpose {
    case copy([URL])
    case move([URL])
    case compressDestinationNoop

    var title: String {
        switch self {
        case .copy: return "انتخاب مقصد کپی"
        case .move: return "انتخاب مقصد جابه‌جایی"
        case .compressDestinationNoop: return "انتخاب پوشه"
        }
    }

    var urls: [URL] {
        switch self {
        case .copy(let urls): return urls
        case .move(let urls): return urls
        case .compressDestinationNoop: return []
        }
    }

    var isMove: Bool {
        if case .move = self { return true }
        return false
    }
}

/// View model of one folder screen in the file manager.
final class FolderViewModel: ObservableObject {
    let directory: URL

    @Published var items: [FileItem] = []
    @Published var loadError: String?
    @Published var searchText: String = ""
    @Published var selection: Set<String> = []
    @Published var isSelecting: Bool = false
    @Published var activeSheet: FolderSheet?
    @Published var activeOperation: OperationController?
    @Published var pendingDeletion: [FileItem]?
    @Published var resultMessage: ResultMessage?

    init(directory: URL) {
        self.directory = directory
        load()
    }

    // MARK: - Loading

    func load() {
        do {
            items = try FileSystemService.listDirectory(directory, includeHidden: true)
            loadError = nil
        } catch {
            items = []
            loadError = error.localizedDescription
        }
    }

    // MARK: - Selection

    func toggleSelection(_ item: FileItem) {
        if selection.contains(item.id) {
            selection.remove(item.id)
        } else {
            selection.insert(item.id)
        }
    }

    func beginSelection(with item: FileItem) {
        isSelecting = true
        selection = [item.id]
    }

    func clearSelection() {
        selection.removeAll()
        isSelecting = false
    }

    func selectAll(_ visibleItems: [FileItem]) {
        isSelecting = true
        selection = Set(visibleItems.map { $0.id })
    }

    func selectedItems() -> [FileItem] {
        items.filter { selection.contains($0.id) }
    }

    // MARK: - Sheet helpers

    func showRename(_ item: FileItem) {
        activeSheet = .rename(item)
    }

    func showInfo(_ item: FileItem) {
        activeSheet = .info(item)
    }

    func showCompress(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        activeSheet = .compress(urls)
    }

    func showShare(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        activeSheet = .share(urls)
    }

    func showQuickLook(_ url: URL) {
        activeSheet = .quickLook(url)
    }

    func requestCopy(_ urls: [URL]) {
        activeSheet = .folderPicker(.copy(urls))
    }

    func requestMove(_ urls: [URL]) {
        activeSheet = .folderPicker(.move(urls))
    }

    // MARK: - Create / rename / delete

    func createFolder(named name: String) {
        do {
            _ = try FileSystemService.createFolder(named: name, in: directory)
            load()
        } catch {
            showResult(title: "خطا", message: error.localizedDescription)
        }
    }

    func createTextFile(named name: String) {
        do {
            _ = try FileSystemService.createTextFile(named: name, in: directory)
            load()
        } catch {
            showResult(title: "خطا", message: error.localizedDescription)
        }
    }

    func rename(_ item: FileItem, to newName: String) {
        do {
            let newURL = try FileSystemService.rename(item.url, to: newName)
            if selection.remove(item.id) != nil {
                selection.insert(newURL.path)
            }
            load()
        } catch {
            showResult(title: "تغییر نام انجام نشد", message: error.localizedDescription)
        }
    }

    func requestDelete(_ items: [FileItem]) {
        guard !items.isEmpty else { return }
        pendingDeletion = items
    }

    func confirmDelete() {
        guard let targets = pendingDeletion else { return }
        pendingDeletion = nil
        let urls = targets.map { $0.url }
        performFileWork(title: "در حال حذف") {
            try FileSystemService.delete(urls)
        }
    }

    // MARK: - Copy / move

    func handleFolderPick(_ purpose: FolderPickerPurpose, destination: URL) {
        let urls = purpose.urls
        if purpose.isMove {
            performFileWork(title: "در حال جابه‌جایی") {
                try FileSystemService.move(urls, to: destination)
            }
        } else {
            performFileWork(title: "در حال کپی") {
                try FileSystemService.copy(urls, to: destination)
            }
        }
    }

    // MARK: - Import

    func importFiles(from urls: [URL]) {
        guard !urls.isEmpty else { return }
        let destination = directory
        let op = OperationController(title: "در حال ورود فایل", indeterminate: true)
        activeOperation = op
        DispatchQueue.global(qos: .userInitiated).async {
            let result = FileSystemService.importFiles(from: urls, to: destination)
            DispatchQueue.main.async {
                self.activeOperation = nil
                self.load()
                if !result.failures.isEmpty {
                    self.showResult(title: "بعضی فایل‌ها وارد نشدند", message: "ورود این موارد ممکن نشد: " + result.failures.joined(separator: "، "))
                } else if let first = result.imported.first, result.imported.count == 1 {
                    self.showResult(title: "فایل وارد شد", message: "«\(first.lastPathComponent)» در این پوشه قرار گرفت.")
                }
            }
        }
    }

    // MARK: - Compress

    func startCompress(items urls: [URL], fileName: String, format: CreateFormatKind, option: CompressionOption, password: String?) {
        let op = OperationController(title: "در حال فشرده‌سازی")
        let destinationDirectory = directory
        activeOperation = op
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let output = try ArchiveService.create(
                    items: urls,
                    destinationDirectory: destinationDirectory,
                    fileName: fileName,
                    format: format,
                    option: option,
                    password: password,
                    progress: { progress in
                        DispatchQueue.main.async { op.apply(progress) }
                    },
                    cancellation: op.cancelFlag
                )
                DispatchQueue.main.async {
                    self.activeOperation = nil
                    self.clearSelection()
                    self.load()
                    self.showResult(title: "فشرده‌سازی کامل شد", message: "«\(output.lastPathComponent)» در همین پوشه ساخته شد.")
                }
            } catch {
                DispatchQueue.main.async {
                    self.activeOperation = nil
                    if let archiveError = error as? ArchiveOperationError, archiveError == .cancelled {
                        self.showResult(title: "لغو شد", message: "عملیات فشرده‌سازی لغو شد.")
                    } else {
                        self.showResult(title: "خطا در فشرده‌سازی", message: error.localizedDescription)
                    }
                }
            }
        }
    }

    // MARK: - Generic file work

    private func performFileWork(title: String, work: @escaping () throws -> Void) {
        let op = OperationController(title: title, indeterminate: true)
        activeOperation = op
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try work()
                DispatchQueue.main.async {
                    self.activeOperation = nil
                    self.clearSelection()
                    self.load()
                }
            } catch {
                DispatchQueue.main.async {
                    self.activeOperation = nil
                    self.clearSelection()
                    self.load()
                    self.showResult(title: "خطا", message: error.localizedDescription)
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
