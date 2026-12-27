import SwiftUI

/// Before the copy: up to three bands saying what will slow this copy down and what to
/// do about it. After the copy: one sentence naming the slow link. Logic lives in
/// `SpeedAdvisor` / `SpeedNote`; this view only probes off the main thread and shows.
struct SpeedAdviceSection: View {
    @ObservedObject var viewModel: BackupEditorViewModel
    @ObservedObject var transferViewModel: TransferViewModel
    @ObservedObject private var notes = SpeedNoteStore.shared
    let bytesToCopy: Int64
    let heldBytes: [String: Int64]
    let refreshToken: Int
    @State private var advices: [SpeedAdvice] = []
    @State private var question: DriveKindQuestion?

    private var isCopying: Bool { transferViewModel.isTransferActive(for: viewModel.config.id) }

    private var probeKey: String {
        let parts: [String] = viewModel.includedSourcePaths + ["→"] + viewModel.includedDestinationPaths
            + [viewModel.destinationCopyMode.rawValue, String(bytesToCopy), String(refreshToken), String(isCopying),
               viewModel.config.engineOptions.verificationMode.rawValue]
        return parts.joined(separator: "|")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !isCopying {
                if let question {
                    DriveKindQuestionBand(question: question) { answer in
                        DriveKindAnswer.store(answer, for: question.key)
                        self.question = nil
                        Task { await refresh() }
                    }
                }
                ForEach(advices) { advice in
                    SpeedAdviceBand(
                        advice: advice,
                        onAction: { action in
                            viewModel.applySpeedAdvice(action)
                        },
                        onDismiss: {
                            SpeedAdviceDismissals().dismiss(advice)
                            advices.removeAll { $0.dismissKey == advice.dismissKey }
                        }
                    )
                }
                if let note = notes.notes[viewModel.config.id] {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "speedometer")
                            .foregroundColor(FilmCanTheme.textSecondary)
                        Text(note.loc)
                            .font(FCType.meta)
                            .foregroundColor(FilmCanTheme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                }
            }
        }
        .task(id: probeKey) { await refresh() }
    }

    @MainActor
    private func refresh() async {
        let sources = viewModel.includedSourcePaths
        let destinations = viewModel.includedDestinationPaths
        let mode = viewModel.destinationCopyMode
        let bytes = bytesToCopy
        guard !isCopying, bytes > 0, !destinations.isEmpty else {
            advices = []
            question = nil
            return
        }
        let dismissed = SpeedAdviceDismissals().keys
        let verifies = viewModel.config.engineOptions.verificationMode != .off
        let held = heldBytes
        let result = await Task.detached(priority: .utility) { () -> ([SpeedAdvice], DriveKindQuestion?) in
            let drives = destinations.map { SpeedAdviceProbe.drive(path: $0, role: .destination) }
            return (SpeedAdvisor.advices(
                sources: sources.map { SpeedAdviceProbe.drive(path: $0, role: .source) },
                destinations: drives,
                bytesToCopy: bytes,
                mode: mode,
                verifies: verifies,
                heldBytes: held,
                dismissed: dismissed), DriveKindQuestion.first(in: drives))
        }.value
        if !Task.isCancelled { (advices, question) = result }
    }
}

struct SpeedAdviceBand: View {
    let advice: SpeedAdvice
    let onAction: (SpeedAdvice.Action) -> Void
    let onDismiss: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "tortoise.fill")
                .foregroundColor(FilmCanTheme.brandOrange)
                .font(.system(size: 12, weight: .semibold))
            VStack(alignment: .leading, spacing: 4) {
                Text(advice.title.loc)
                    .font(FCType.bodyStrong)
                    .foregroundColor(FilmCanTheme.textPrimary)
                Text(advice.detail.loc)
                    .font(FCType.meta)
                    .foregroundColor(FilmCanTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    if let action = advice.action, case .copyFirst(_, let name) = action {
                        Button(LF("Copy to %@ first", String(describing: name))) { onAction(action) }
                            .controlSize(.small)
                    }
                    Button("Dismiss", action: onDismiss)
                        .controlSize(.small)
                        .buttonStyle(.borderless)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(FilmCanTheme.brandOrange.opacity(0.14))
        .cornerRadius(6)
    }
}

/// A drive that does not tell whether it is an SSD or a hard drive: only the user knows.
struct DriveKindQuestion: Equatable {
    var key: String
    var name: String

    static func first(in destinations: [SpeedDrive]) -> DriveKindQuestion? {
        destinations.lazy
            // The other formats are copied the same way whatever the drive.
            .filter { !$0.info.isExFAT && !$0.info.isNetwork }
            .compactMap { drive in
                drive.info.unknownKindKey.map { DriveKindQuestion(key: $0, name: drive.name) }
            }.first
    }
}

private struct DriveKindQuestionBand: View {
    let question: DriveKindQuestion
    let onAnswer: (DriveKindAnswer) -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "questionmark.circle.fill")
                .foregroundColor(FilmCanTheme.textSecondary)
                .font(.system(size: 12, weight: .semibold))
            VStack(alignment: .leading, spacing: 4) {
                Text(LF("What kind of drive is ‘%@’?", question.name))
                    .font(FCType.bodyStrong)
                    .foregroundColor(FilmCanTheme.textPrimary)
                Text("This drive does not say. The answer only sets the pace of the copy, and is asked once.")
                    .font(FCType.meta)
                    .foregroundColor(FilmCanTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    Button("SSD") { onAnswer(.ssd) }
                    Button("Hard drive") { onAnswer(.hardDrive) }
                    Button("I don’t know") { onAnswer(.unsure) }.buttonStyle(.borderless)
                }
                .controlSize(.small)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(FilmCanTheme.textSecondary.opacity(0.12))
        .cornerRadius(6)
    }
}
