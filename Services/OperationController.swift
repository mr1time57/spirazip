import Foundation

/// Observable state for a single long-running operation, shown in `ProgressSheet`.
final class OperationController: ObservableObject, Identifiable, @unchecked Sendable {
    let id = UUID()
    @Published var title: String
    @Published var currentEntry: String = ""
    @Published var fraction: Double?
    @Published var processedBytes: UInt64 = 0
    @Published var totalBytes: UInt64 = 0
    @Published var entryIndex: Int = 0
    @Published var entryCount: Int = 0
    @Published var isIndeterminate: Bool = false
    @Published var isCancelling: Bool = false
    let cancelFlag = CancellationFlag()

    init(title: String, indeterminate: Bool = false) {
        self.title = title
        self.isIndeterminate = indeterminate
    }

    /// Applies a progress snapshot (must be called on the main thread).
    func apply(_ progress: ArchiveProgress) {
        if let value = progress.fraction { fraction = value }
        if !progress.currentEntry.isEmpty { currentEntry = progress.currentEntry }
        processedBytes = progress.processedBytes
        if progress.totalBytes > 0 { totalBytes = progress.totalBytes }
        entryIndex = progress.entryIndex
        if progress.entryCount > 0 { entryCount = progress.entryCount }
    }

    var displayFraction: Double {
        if let fraction { return min(1, max(0, fraction)) }
        if totalBytes > 0 { return min(1, Double(processedBytes) / Double(totalBytes)) }
        if entryCount > 0 { return min(1, Double(entryIndex) / Double(entryCount)) }
        return 0
    }

    func requestCancel() {
        cancelFlag.cancel()
        isCancelling = true
    }
}

/// Alert payload used across screens.
struct ResultMessage: Identifiable {
    let id = UUID()
    let title: String
    let message: String
}
