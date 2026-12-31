import SwiftUI

/// Live progress sheet with current entry, percentage bar, byte counts and Cancel.
struct ProgressSheet: View {
    @ObservedObject var operation: OperationController
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 10) {
                Image(systemName: "archivebox")
                    .font(.title2)
                    .foregroundStyle(Theme.accent)
                Text(operation.title)
                    .font(.title3.weight(.semibold))
                Spacer()
            }

            if operation.isIndeterminate {
                VStack(alignment: .leading, spacing: 10) {
                    ProgressView()
                        .progressViewStyle(.linear)
                        .tint(Theme.accent)
                    if !operation.currentEntry.isEmpty {
                        Text(operation.currentEntry)
                            .font(.footnote)
                            .foregroundStyle(Color.secondaryText)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    ProgressView(value: operation.displayFraction)
                        .progressViewStyle(.linear)
                        .tint(Theme.accent)
                    HStack {
                        Text(FileSizeFormatter.formatPercent(operation.displayFraction * 100))
                            .font(.headline.monospacedDigit())
                        Spacer()
                        if operation.totalBytes > 0 {
                            Text("\(FileSizeFormatter.formatBytes(operation.processedBytes)) از \(FileSizeFormatter.formatBytes(operation.totalBytes))")
                                .font(.footnote)
                                .foregroundStyle(Color.secondaryText)
                        } else if operation.entryCount > 0 {
                            Text("آیتم \(FileSizeFormatter.formatCount(min(operation.entryIndex + 1, operation.entryCount))) از \(FileSizeFormatter.formatCount(operation.entryCount))")
                                .font(.footnote)
                                .foregroundStyle(Color.secondaryText)
                        }
                    }
                    if !operation.currentEntry.isEmpty {
                        Text(operation.currentEntry)
                            .font(.footnote)
                            .foregroundStyle(Color.secondaryText)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
            }

            Spacer(minLength: 0)

            Button {
                onCancel()
            } label: {
                Text(operation.isCancelling ? "در حال لغو…" : "لغو")
                    .font(.body.weight(.medium))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .tint(Theme.danger)
            .disabled(operation.isCancelling)
        }
        .padding(22)
        .interactiveDismissDisabled()
        .presentationDetents([.height(300)])
    }
}
