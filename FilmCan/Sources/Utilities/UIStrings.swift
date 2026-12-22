import Foundation

enum UIStrings {
    enum Alerts {
        static let validationTitle = L("This backup can\u{2019}t start yet")
        static let insufficientSpaceTitle = L("Insufficient Space")
        static let insufficientSpaceCancel = L("Cancel")
        static let insufficientSpaceContinue = L("Continue Anyway")
    }

    enum DuplicatePrompt {
        static let title = L("Duplicate found")
        static let sourceLabel = L("Source")
        static let destinationLabel = L("Destination")
        static let applyToAll = L("Apply to all duplicates in this transfer")
        static func applyToRemaining(_ n: Int) -> String {
            n == 1 ? L("Apply to this file only")
                     : LF("Apply to this file and the %lld after it", n - 1)
        }
        static func conflictCount(_ n: Int, current: Int) -> String {
            LF("%lld files are already at the destination — file %lld of %lld:", n, current, n)
        }
        static let skip = L("Skip")
        static let verifyHashList = L("Verify using hash list")
        static let overwrite = L("Overwrite")
        static let addCounter = L("Add counter")
        static let cancelRun = L("Cancel Run")
        static let noHashList = L("No hash list found")
        static let counterStyleTitle = L("Counter style")
        static let counterStylePlaceholder = "_001"
        static let counterStyleHint = L("Used when you choose \"Add counter\".")
    }

    enum FolderPicker {
        static let title = L("Select Folder")
        static let pathPlaceholder = L("Path")
        static let chooseButton = L("Choose…")
        static let cancel = L("Cancel")
        static let select = L("Select")
    }
}
