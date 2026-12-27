import Foundation

/// What a Quick Copy drive card says. Green only when nothing is held back.
struct QuickCopyResultText: Equatable {
    enum Tone { case good, warning, danger }
    struct Line: Equatable {
        var text: String
        var isAlert: Bool
    }

    var headline: String
    var tone: Tone
    var lines: [Line]

    static func of(_ result: TransferResult, verification: VerifyMode, unreadableNote: String?) -> QuickCopyResultText {
        let alert = result.alertMessage.flatMap { $0.isEmpty ? nil : $0 }
        // The card's own trouble is said once, above the drives, but no drive is green then.
        let cardTrouble = !SourceHealthNotice.notices(for: result.sourceHealth).isEmpty
        let warning = TransferViewModel.DestinationPresentation.warningText(for: result)
        let lines = [alert.map { Line(text: $0, isAlert: true) }, warning.map { Line(text: $0, isAlert: false) }]
            .compactMap { $0 }
        guard result.success else {
            let stopped = result.destinationResults.first?.failureReason == .userCancel && alert == nil
            return QuickCopyResultText(headline: result.errorMessage ?? L("Failed"), tone: stopped ? .warning : .danger, lines: lines)
        }
        let verified = verification != .off
        let headline: String
        if let left = unreadableNote {
            headline = (verified ? L("Copied and verified, but incomplete. ") : L("Copied, but incomplete. ")) + left
        } else {
            headline = verified ? L("Copied and verified") : L("Copied")
        }
        let tone: Tone = alert != nil ? .danger : (warning != nil || unreadableNote != nil || cardTrouble) ? .warning : .good
        return QuickCopyResultText(headline: headline, tone: tone, lines: lines)
    }

    static func alreadyBackedUp(warnings: [String]) -> QuickCopyResultText {
        QuickCopyResultText(headline: L("Already backed up — nothing to copy"),
                            tone: warnings.isEmpty ? .good : .warning,
                            lines: warnings.map { Line(text: $0, isAlert: false) })
    }
}
