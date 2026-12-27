import SwiftUI

/// Renders a list of DestResult rows, surfacing a "Retry" button on each
/// failed result that opens RetryRepairSheet. The repair itself is delegated
/// to the supplied closure so this panel stays UI-only.
struct FailedDestRetryPanel: View {
    let results: [DestResult]
    /// The repair under way, if any: no other one can start meanwhile.
    var repair: (destination: String, progress: RepairControl.Progress, isStopping: Bool)?
    var onStop: () -> Void = {}
    /// True when the card in the reader is the one the run copied.
    let cardIsMounted: () async -> Bool
    let onRepair: (_ failed: DestResult, _ sibling: DestResult, _ choice: RetryRepairSheet.RepairChoice) -> Void

    /// What the sheet offers, read once when it opens.
    private struct Pending: Identifiable {
        let failed: DestResult
        let siblings: [DestResult]
        let sourceAvailable: Bool
        var id: String { failed.destinationPath }
    }

    @State private var pending: Pending?
    @State private var isOpening = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(results, id: \.destinationPath) { result in
                let canRetry = !result.success && repair == nil && results.contains(where: \.success)
                DestResultRow(result: result, onRetry: canRetry ? { presentRetry(for: result) } : nil)
                if let repair, repair.destination == result.destinationPath { progressRow(repair) }
            }
        }
        .sheet(item: $pending) { offer in
            RetryRepairSheet(
                failedDest: offer.failed,
                siblings: offer.siblings,
                sourceAvailable: offer.sourceAvailable,
                onPick: { origin in
                    // The sheet closes at once: the row shows how far the repair is.
                    pending = nil
                    switch origin {
                    case .source:
                        guard let any = results.first(where: \.success) else { return }
                        onRepair(offer.failed, any, .fromSource)
                    case .drive(let path):
                        guard let drive = offer.siblings.first(where: { $0.destinationPath == path }) else { return }
                        onRepair(offer.failed, drive, .fromSibling)
                    }
                },
                onCancel: { pending = nil }
            )
        }
    }

    private func progressRow(_ repair: (destination: String, progress: RepairControl.Progress, isStopping: Bool)) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(repair.isStopping ? L("Stopping the repair…") : L("Repairing. Keep this drive connected."))
                    .font(FCType.metaStrong)
                Spacer()
                Button("Stop", action: onStop)
                    .controlSize(.small)
                    .disabled(repair.isStopping)
            }
            if repair.progress.bytesTotal > 0 {
                ProgressView(value: repair.progress.fraction)
                Text(LF("%@ of %@", FilmCanFormatters.bytes(repair.progress.bytesDone, style: .file),
                        FilmCanFormatters.bytes(repair.progress.bytesTotal, style: .file))
                     + (repair.progress.file.isEmpty ? "" : " · " + (repair.progress.file as NSString).lastPathComponent))
                    .font(FCType.meta)
                    .foregroundColor(FilmCanTheme.textSecondary)
                    .lineLimit(1)
            } else {
                ProgressView().progressViewStyle(.linear)
            }
        }
        .padding(8)
    }

    private func presentRetry(for failed: DestResult) {
        // The check takes a moment: a second click must not open a second sheet.
        guard !isOpening, pending == nil else { return }
        isOpening = true
        let candidates = results
        Task { @MainActor in
            let available = await cardIsMounted()
            let siblings = await Task.detached(priority: .userInitiated) {
                Self.siblings(of: failed, among: candidates,
                              isMounted: { FileManager.default.fileExists(atPath: $0) },
                              speed: { DriveSpeedClassifier.expectedSpeedMBps(DriveSpeedClassifier.info(for: $0)) })
            }.value
            pending = Pending(failed: failed, siblings: siblings, sourceAvailable: available)
            isOpening = false
        }
    }

    /// The drives connected now that hold the whole backup, fastest first.
    nonisolated static func siblings(of failed: DestResult, among results: [DestResult],
                                     isMounted: (String) -> Bool, speed: (String) -> Double) -> [DestResult] {
        results.filter { $0.success && $0.destinationPath != failed.destinationPath && isMounted($0.destinationPath) }
            .map { ($0, speed($0.destinationPath)) }
            .sorted { $0.1 > $1.1 }
            .map(\.0)
    }
}

extension DestResult: Identifiable {
    var id: String { destinationPath }
}
