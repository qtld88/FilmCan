import SwiftUI

struct DuplicatePromptSheet: View {
    let prompt: DuplicatePrompt
    let onDecision: (OrganizationPreset.DuplicatePolicy, Bool, String?) -> Void
    let onCancel: () -> Void
    @State private var applyToAll: Bool = false
    @State private var counterTemplate: String
    @State private var showCounterStyle: Bool = false
    @State private var showCounterSheet: Bool = false
    @FocusState private var isCounterFocused: Bool

    init(
        prompt: DuplicatePrompt,
        onDecision: @escaping (OrganizationPreset.DuplicatePolicy, Bool, String?) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.prompt = prompt
        self.onDecision = onDecision
        self.onCancel = onCancel
        _counterTemplate = State(initialValue: prompt.counterTemplate)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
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
            }

            if prompt.conflictCount > 1 {
                conflictList
            }

            Toggle(prompt.conflictCount > 1
                   ? UIStrings.DuplicatePrompt.applyToRemaining(prompt.conflictCount - prompt.position)
                   : UIStrings.DuplicatePrompt.applyToAll,
                   isOn: $applyToAll)
                .toggleStyle(.checkbox)
                .tint(FilmCanTheme.toggleTint)
                .controlSize(.small)

            ViewThatFits {
                HStack(spacing: 12) {
                    duplicateActionButtons
                }
                VStack(alignment: .trailing, spacing: 8) {
                    HStack(spacing: 12) {
                        duplicateActionButtonsPrefix
                    }
                    HStack(spacing: 12) {
                        duplicateActionButtonsSuffix
                    }
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            }

            if !prompt.canVerifyWithHashList && prompt.hashListMissing {
                Text(UIStrings.DuplicatePrompt.noHashList.loc)
                    .font(FCType.meta)
                    .foregroundColor(FilmCanTheme.textSecondary)
            }
        }
        .padding(20)
        .frame(minWidth: 420)
        .background(FilmCanTheme.background)
        .interactiveDismissDisabled(true)
        .sheet(isPresented: $showCounterSheet) {
            counterStyleSheet
        }
    }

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

    private var duplicateActionButtons: some View {
        Group {
            duplicateActionButtonsPrefix
            duplicateActionButtonsSuffix
        }
    }

    private var duplicateActionButtonsPrefix: some View {
        Group {
            Button(UIStrings.DuplicatePrompt.skip.loc) { onDecision(.skip, applyToAll, nil) }
                .buttonStyle(.bordered)
                .fixedSize(horizontal: true, vertical: false)
            Button {
                onDecision(.verify, applyToAll, nil)
            } label: {
                Text(UIStrings.DuplicatePrompt.verifyHashList.loc)
            }
            .buttonStyle(.bordered)
            .fixedSize(horizontal: true, vertical: false)
            .disabled(!prompt.canVerifyWithHashList)
            Button(UIStrings.DuplicatePrompt.overwrite.loc) { onDecision(.overwrite, applyToAll, nil) }
                .buttonStyle(.borderedProminent)
                .fixedSize(horizontal: true, vertical: false)
        }
    }

    private var duplicateActionButtonsSuffix: some View {
        Group {
            Button(UIStrings.DuplicatePrompt.addCounter.loc) {
                showCounterSheet = true
                showCounterStyle = true
                isCounterFocused = true
            }
            .buttonStyle(.bordered)
            .fixedSize(horizontal: true, vertical: false)
            Button(UIStrings.DuplicatePrompt.cancelRun.loc) { onCancel() }
                .buttonStyle(.bordered)
                .fixedSize(horizontal: true, vertical: false)
        }
    }

    private var counterStyleSheet: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(UIStrings.DuplicatePrompt.counterStyleTitle.loc)
                .font(FCType.cardTitle)
                .foregroundColor(FilmCanTheme.textPrimary)
            TextField(UIStrings.DuplicatePrompt.counterStylePlaceholder.loc, text: $counterTemplate)
                .textFieldStyle(.roundedBorder)
                .font(.system(.body, design: .monospaced))
                .frame(width: 160, alignment: .leading)
                .focused($isCounterFocused)
            Text(UIStrings.DuplicatePrompt.counterStyleHint.loc)
                .font(FCType.meta)
                .foregroundColor(FilmCanTheme.textSecondary)
            HStack(spacing: 12) {
                Spacer()
                Button("Cancel") { showCounterSheet = false }
                    .buttonStyle(.bordered)
                Button(UIStrings.DuplicatePrompt.addCounter.loc) {
                    let trimmed = counterTemplate.trimmingCharacters(in: .whitespacesAndNewlines)
                    let resolved = trimmed.isEmpty ? prompt.counterTemplate : trimmed
                    showCounterSheet = false
                    onDecision(.increment, applyToAll, resolved)
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
        .frame(minWidth: 280)
        .background(FilmCanTheme.background)
    }
}
