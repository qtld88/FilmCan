import Foundation

enum UIStrings {
    enum Alerts {
        static let validationTitle = "This backup can\u{2019}t start yet"
        static let insufficientSpaceTitle = "Insufficient Space"
        static let insufficientSpaceCancel = "Cancel"
        static let insufficientSpaceContinue = "Continue Anyway"
    }

    enum DuplicatePrompt {
        static let title = "Duplicate found"
        static let sourceLabel = "Source"
        static let destinationLabel = "Destination"
        static let applyToAll = "Apply to all duplicates in this transfer"
        static func applyToRemaining(_ n: Int) -> String {
            n == 1 ? "Apply to this file only" : "Apply to this file and the \(n - 1) after it"
        }
        static func conflictCount(_ n: Int, current: Int) -> String {
            "\(n) files are already at the destination — file \(current) of \(n):"
        }
        static let skip = "Skip"
        static let verifyHashList = "Verify using hash list"
        static let overwrite = "Overwrite"
        static let addCounter = "Add counter"
        static let cancelRun = "Cancel Run"
        static let noHashList = "No hash list found"
        static let counterStyleTitle = "Counter style"
        static let counterStylePlaceholder = "_001"
        static let counterStyleHint = "Used when you choose \"Add counter\"."
    }

    enum FolderPicker {
        static let title = "Select Folder"
        static let pathPlaceholder = "Path"
        static let chooseButton = "Choose…"
        static let cancel = "Cancel"
        static let select = "Select"
    }
}
