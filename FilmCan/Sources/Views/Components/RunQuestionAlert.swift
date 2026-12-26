import SwiftUI

/// The question a Run is waiting on, shown whichever movie is on screen.
struct RunQuestionAlert: ViewModifier {
    let question: RunPreparation.Question?
    let onCancel: (RunPreparation.Question) -> Void
    let onAnswer: (_ question: RunPreparation.Question, _ addingFolders: Bool) -> Void

    private var title: String {
        switch question?.step {
        case .previousDay: return L("Yesterday's sound was not backed up")
        case .earlierCopy: return L("Card already copied under another name")
        default: return UIStrings.Alerts.insufficientSpaceTitle.loc
        }
    }

    func body(content: Content) -> some View {
        // Every way out of the alert is a button, and each button answers.
        content.alert(title, isPresented: Binding(get: { question != nil }, set: { _ in }), presenting: question) { asked in
            switch asked.step {
            case .previousDay:
                Button("Add and Copy") { onAnswer(asked, true) }
                Button("Copy Without It") { onAnswer(asked, false) }
                Button("Cancel", role: .cancel) { onCancel(asked) }
            case .earlierCopy:
                Button("Cancel", role: .cancel) { onCancel(asked) }
                Button("Copy Anyway") { onAnswer(asked, false) }
            default:
                Button(UIStrings.Alerts.insufficientSpaceCancel.loc, role: .cancel) { onCancel(asked) }
                Button(UIStrings.Alerts.insufficientSpaceContinue.loc, role: .destructive) { onAnswer(asked, false) }
            }
        } message: { asked in
            Text(verbatim: LF("Movie: %@", asked.movie) + "\n\n" + asked.message)
        }
    }
}
