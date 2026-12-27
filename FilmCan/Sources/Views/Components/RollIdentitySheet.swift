import SwiftUI

/// Shown when a roll with the same name already exists at a destination from a prior
/// run. Presents the engine's recommendation (resume the same card vs save as a new
/// "-N" roll) pre-selected, while letting the user override.
struct RollIdentitySheet: View {
    let prompt: RollIdentityPrompt
    var movie: String?
    /// `true` to resume into the existing roll, `false` to save as a new roll.
    let onDecision: (_ isResume: Bool) -> Void

    private var recommendIsResume: Bool {
        RollIdentityResolver.defaultDecisionIsResume(prompt.recommendation)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            PromptMovieLine(movie: movie)
            Text(LF("A roll named “%@” already exists", String(describing: prompt.rollName)))
                .font(.headline)
            Text(explanation.loc)
                .fixedSize(horizontal: false, vertical: true)
            if let recorded = prompt.recordedVolumeName {
                Text(LF("Existing roll came from “%@”%@", String(describing: recorded), String(describing: lastSeenSuffix)))
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            HStack {
                Spacer()
                Button(LF("Save as “%@”", String(describing: prompt.proposedNewName))) { onDecision(false) }
                    .keyboardShortcut(recommendIsResume ? nil : .defaultAction)
                Button(LF("Resume “%@”", String(describing: prompt.rollName))) { onDecision(true) }
                    .keyboardShortcut(recommendIsResume ? .defaultAction : nil)
            }
        }
        .padding(20)
        .frame(width: 470)
    }

    private var explanation: String {
        switch prompt.recommendation {
        case .resumeSameCard:
            return LF("This looks like the SAME card (matching volume “%@”). Recommended: Resume — only new or changed files are added to the existing roll.", String(describing: prompt.sourceVolumeName))
        case .newCard:
            return LF("This is a DIFFERENT card from the one already backed up under this name. Recommended: save it as “%@” so the two cards stay separate, each with its own checksums.", String(describing: prompt.proposedNewName))
        case .reusedCard:
            return LF("The clips saved in this roll are no longer on the card: it was emptied and used again. Recommended: save it as “%@” so that the earlier clips stay as they are.", String(describing: prompt.proposedNewName))
        case .unknown:
            return LF("We can't confirm whether this is the same card (no identity was recorded, or the card has no stable ID). Resume if it's the same card; otherwise save it as “%@” to keep them separate.", String(describing: prompt.proposedNewName))
        }
    }

    private var lastSeenSuffix: String {
        guard let date = prompt.recordedLastSeen else { return "" }
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        return LF(" · last backup %@", String(describing: f.string(from: date)))
    }
}
