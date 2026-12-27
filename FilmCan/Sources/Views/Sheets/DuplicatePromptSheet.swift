import SwiftUI

struct DuplicatePromptSheet: View {
    let prompt: DuplicatePrompt
    var movie: String?
    let onDecision: (OrganizationPreset.DuplicatePolicy, Bool, String?) -> Void
    let onCancel: () -> Void
    @State private var applyToAll: Bool = false
    @State private var counterTemplate: String

    init(
        prompt: DuplicatePrompt,
        movie: String? = nil,
        onDecision: @escaping (OrganizationPreset.DuplicatePolicy, Bool, String?) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.prompt = prompt
        self.movie = movie
        self.onDecision = onDecision
        self.onCancel = onCancel
        _counterTemplate = State(initialValue: prompt.counterTemplate)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            PromptMovieLine(movie: movie)
            Text(UIStrings.DuplicatePrompt.title.loc)
                .font(FilmCanFont.title(18))
                .foregroundColor(FilmCanTheme.textPrimary)

            VStack(alignment: .leading, spacing: 6) {
                Text(UIStrings.DuplicatePrompt.sourceLabel.loc)
                    .font(FCType.bodyStrong)
                    .foregroundColor(FilmCanTheme.textSecondary)
                Text(prompt.sourceName)
                    .font(FilmCanFont.body(14))
                    .foregroundColor(FilmCanTheme.textPrimary)
                Text(prompt.sourcePath)
                    .font(FCType.meta)
                    .foregroundColor(FilmCanTheme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(UIStrings.DuplicatePrompt.destinationLabel.loc)
                    .font(FCType.bodyStrong)
                    .foregroundColor(FilmCanTheme.textSecondary)
                Text(prompt.destinationName)
                    .font(FilmCanFont.body(14))
                    .foregroundColor(FilmCanTheme.textPrimary)
                Text(prompt.destinationPath)
                    .font(FCType.meta)
                    .foregroundColor(FilmCanTheme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if prompt.conflictCount > 1 {
                conflictList
            }

            if hasFilesAfterThis {
                Toggle(UIStrings.DuplicatePrompt.applyToRemaining(prompt.conflictCount - prompt.position),
                       isOn: $applyToAll)
                    .toggleStyle(.checkbox)
                    .tint(FilmCanTheme.toggleTint)
                    .controlSize(.small)
            }

            counterRow

            actionButtons
        }
        .padding(20)
        .frame(width: 600)
        .background(FilmCanTheme.background)
        .interactiveDismissDisabled(true)
    }

    private var hasFilesAfterThis: Bool { prompt.conflictCount - prompt.position > 1 }

    /// Every file in conflict, so the user knows what "apply to all" covers.
    private var conflictList: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(UIStrings.DuplicatePrompt.conflictCount(prompt.conflictCount, current: prompt.position + 1))
                .font(FCType.bodyStrong)
                .foregroundColor(FilmCanTheme.textSecondary)
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(prompt.conflictNames.enumerated()), id: \.offset) { index, path in
                        Text(path)
                            .font(FCType.meta)
                            .foregroundColor(index == prompt.position
                                             ? FilmCanTheme.textPrimary : FilmCanTheme.textTertiary)
                            .fontWeight(index == prompt.position ? .semibold : .regular)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 120)
        }
    }

    /// No choice is highlighted: which one is safe depends on the files, so the user decides.
    /// Cancel Run stops the whole run, so it stands apart from the choices for this file.
    private var actionButtons: some View {
        HStack(spacing: 12) {
            Button(UIStrings.DuplicatePrompt.cancelRun) { onCancel() }
            Spacer(minLength: 24)
            Button(UIStrings.DuplicatePrompt.skip) { onDecision(.skip, applyToAll && hasFilesAfterThis, nil) }
            Button(UIStrings.DuplicatePrompt.addCounter) {
                onDecision(.increment, applyToAll && hasFilesAfterThis, resolvedCounter)
            }
            Button(UIStrings.DuplicatePrompt.overwrite) { onDecision(.overwrite, applyToAll && hasFilesAfterThis, nil) }
        }
        .buttonStyle(.bordered)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var resolvedCounter: String {
        let trimmed = counterTemplate.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? prompt.counterTemplate : trimmed
    }

    /// The counter style sits in the sheet itself: "Add counter" acts at once, no second step.
    private var counterRow: some View {
        HStack(spacing: 8) {
            Text(UIStrings.DuplicatePrompt.counterStyleTitle)
                .font(FCType.meta)
                .foregroundColor(FilmCanTheme.textSecondary)
            TextField(UIStrings.DuplicatePrompt.counterStylePlaceholder, text: $counterTemplate)
                .textFieldStyle(.roundedBorder)
                .font(.system(.body, design: .monospaced))
                .frame(width: 90)
                .accessibilityLabel(UIStrings.DuplicatePrompt.counterStyleTitle)
            Text(UIStrings.DuplicatePrompt.counterPreview(
                Self.counterPreviewName(fileName: prompt.destinationName, template: resolvedCounter)))
                .font(FCType.meta)
                .foregroundColor(FilmCanTheme.textTertiary)
                .lineLimit(1)
                .truncationMode(.middle)
        }
    }

    /// First name "Add counter" would try, built like `DestWriter.findUnusedPath`.
    static func counterPreviewName(fileName: String, template: String) -> String {
        let url = URL(fileURLWithPath: fileName)
        let ext = url.pathExtension
        let stem = url.deletingPathExtension().lastPathComponent
        return ext.isEmpty ? stem + template : "\(stem)\(template).\(ext)"
    }
}
