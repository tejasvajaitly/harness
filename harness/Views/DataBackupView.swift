import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct DataBackupView: View {
    @Environment(\.modelContext) private var modelContext

    @State private var exportDocument: HarnessBackupDocument?
    @State private var isExporting = false
    @State private var isImporting = false
    @State private var pendingRestore: HarnessBackup?
    @State private var notice: Notice?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Data backup")
                        .font(HarnessTheme.sessionDetailsFont(40))
                        .foregroundStyle(HarnessTheme.textPrimary)

                    Text("Save a complete copy of your workouts, plans, and exercises to Files.")
                        .font(HarnessTheme.bodyFont(15, weight: .medium))
                        .foregroundStyle(HarnessTheme.textSecondary)
                        .lineSpacing(5)
                }

                backupButton(
                    title: "Create backup",
                    detail: "Choose iCloud Drive or another safe location.",
                    systemImage: "square.and.arrow.up",
                    action: createBackup
                )

                backupButton(
                    title: "Restore backup",
                    detail: "Choose a Harness JSON backup from Files.",
                    systemImage: "square.and.arrow.down",
                    action: { isImporting = true }
                )

                Text("Restoring first validates the entire file, then replaces the current local data in one save. If that save fails, the change is rolled back.")
                    .font(HarnessTheme.captionFont(12, weight: .medium))
                    .foregroundStyle(HarnessTheme.textSecondary)
                    .lineSpacing(4)
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(HarnessTheme.background.ignoresSafeArea())
        .navigationTitle("Backup")
        .navigationBarTitleDisplayMode(.inline)
        .fileExporter(
            isPresented: $isExporting,
            document: exportDocument,
            contentType: .json,
            defaultFilename: defaultFilename
        ) { result in
            exportDocument = nil
            if case .failure(let error) = result {
                notice = Notice(title: "Backup failed", message: error.localizedDescription)
            } else {
                notice = Notice(title: "Backup created", message: "Keep the file somewhere outside this iPhone.")
            }
        }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.json]) { result in
            loadBackup(result)
        }
        .confirmationDialog(
            "Replace current data?",
            isPresented: Binding(
                get: { pendingRestore != nil },
                set: { if !$0 { pendingRestore = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Restore backup", role: .destructive, action: restoreBackup)
            Button("Cancel", role: .cancel) { pendingRestore = nil }
        } message: {
            if let backup = pendingRestore {
                Text("This valid backup contains \(backup.workoutCount) workout sessions. Current local data will be replaced.")
            }
        }
        .alert(item: $notice) { notice in
            Alert(title: Text(notice.title), message: Text(notice.message), dismissButton: .cancel(Text("OK")))
        }
    }

    private func backupButton(
        title: String,
        detail: String,
        systemImage: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: systemImage)
                    .font(.system(size: 19, weight: .semibold))
                    .frame(width: 28)

                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(HarnessTheme.bodyFont(17, weight: .semibold))
                    Text(detail)
                        .font(HarnessTheme.captionFont(12, weight: .medium))
                        .foregroundStyle(HarnessTheme.textSecondary)
                }

                Spacer(minLength: 0)
            }
            .foregroundStyle(HarnessTheme.textPrimary)
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(HarnessTheme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityHint(detail)
    }

    private func createBackup() {
        do {
            exportDocument = HarnessBackupDocument(data: try HarnessBackup.make(from: modelContext).encoded())
            isExporting = true
        } catch {
            notice = Notice(title: "Backup failed", message: error.localizedDescription)
        }
    }

    private func loadBackup(_ result: Result<URL, Error>) {
        do {
            let url = try result.get()
            let isAccessing = url.startAccessingSecurityScopedResource()
            defer { if isAccessing { url.stopAccessingSecurityScopedResource() } }
            let fileSize = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard fileSize <= 100_000_000 else { throw ImportError.fileTooLarge }
            pendingRestore = try HarnessBackup.decoded(from: Data(contentsOf: url))
        } catch {
            notice = Notice(title: "Invalid backup", message: error.localizedDescription)
        }
    }

    private enum ImportError: LocalizedError {
        case fileTooLarge

        var errorDescription: String? { "This backup is larger than the 100 MB safety limit." }
    }

    private func restoreBackup() {
        guard let backup = pendingRestore else { return }
        pendingRestore = nil
        do {
            try backup.restore(in: modelContext)
            notice = Notice(title: "Backup restored", message: "Restored \(backup.workoutCount) workout sessions.")
        } catch {
            notice = Notice(title: "Restore failed", message: error.localizedDescription)
        }
    }

    private var defaultFilename: String {
        "Harness Backup \(Date.now.formatted(.iso8601.year().month().day()))"
    }
}

private extension DataBackupView {
    struct Notice: Identifiable {
        let id = UUID()
        let title: String
        let message: String
    }
}
