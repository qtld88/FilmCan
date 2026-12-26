import Foundation

/// Logic behind the calmer main screen: the shoot-day stepper in the film header and
/// the sentence under the Run button.
/// Pure functions; the views only lay the results out.

enum ShootDayStepper {
    /// Moves the trailing number of `day` by `delta`, keeping its prefix and width
    /// ("Day02" → "Day03", "D9" → "D10", "Day100" → "Day099"). Never goes below 1.
    /// Empty day: stepping forward gives "Day01" (same first value as the day counter).
    /// A day without a trailing number is returned unchanged.
    static func step(_ day: String, by delta: Int) -> String {
        let trimmed = day.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return delta > 0 ? "Day01" : day }
        let digits = String(trimmed.reversed().prefix { $0.isASCII && $0.isNumber }.reversed())
        guard !digits.isEmpty, let value = Int(digits) else { return day }
        let prefix = String(trimmed.dropLast(digits.count))
        let (sum, overflow) = value.addingReportingOverflow(delta)
        guard !overflow else { return day }
        let next = String(max(1, sum))
        let padded = String(repeating: "0", count: max(0, digits.count - next.count)) + next
        return prefix + padded
    }

    /// False when stepping back would change nothing (day 1, no number, empty).
    static func canStepBack(_ day: String) -> Bool { step(day, by: -1) != day }

    /// False for a day the stepper cannot move forward (text without a trailing number).
    static func canStepForward(_ day: String) -> Bool { step(day, by: 1) != day }

    /// The header only shows the day when the film's folders or file names use it.
    static func usesShootDay(_ preset: OrganizationPreset?) -> Bool {
        guard let preset else { return false }
        let token = "{day}"
        if preset.useFolderTemplate,
           preset.folderTemplate.contains(token) || preset.soundFolderTemplate.contains(token) {
            return true
        }
        return preset.useRenameTemplate && preset.renameTemplate.contains(token)
    }

    /// The film's folders or file names use the shoot day but it is empty: `{day}` would
    /// resolve to nothing and its folder level would vanish. A layout without the day
    /// never needs one.
    static func isDayMissing(_ preset: OrganizationPreset?, day: String) -> Bool {
        usesShootDay(preset) && day.trimmingCharacters(in: .whitespaces).isEmpty
    }
}

enum RunSubtitle {
    /// Listed while a copy runs that does not include them.
    static func joinsNextCopy(_ paths: [String], running: [String]) -> Bool {
        !running.isEmpty && paths.contains { !running.contains($0) }
    }

    /// One short sentence saying what pressing Run will do, or what is missing.
    /// `newFoldersPerDrive` holds one count per included drive. When every drive
    /// gets the same folders the sentence says so ("3 folders per drive"), so a
    /// two-drive backup does not read as 6 separate folders.
    /// `forceRecopy`: every file is copied again, so the "skipped" sentence would lie.
    static func text(sourceCount: Int, driveCount: Int, newFoldersPerDrive: [Int], isRunning: Bool,
                     dayMissing: Bool = false, forceRecopy: Bool = false,
                     duplicatePolicy: OrganizationPreset.DuplicatePolicy = .skip) -> String {
        if isRunning { return L("Backup in progress") }
        if sourceCount == 0 { return L("Add a card or a folder to copy") }
        if driveCount == 0 { return L("Add a drive to save to") }
        if dayMissing { return dayMissingSubtitle }
        if forceRecopy { return L("Every file is copied again, except files another app put there") }
        let counts = newFoldersPerDrive.filter { $0 > 0 }
        guard let first = counts.first else {
            // Also true of an empty folder: nothing is new, nothing is there yet.
            switch duplicatePolicy {
            case .skip: return L("Into existing folders: files already there are skipped")
            case .overwrite: return L("Into existing folders: a different file of the same name is replaced")
            case .increment: return L("Into existing folders: a different file of the same name is kept, the new one gets a counter")
            case .ask, .verify: return L("Into existing folders: FilmCan asks about a different file of the same name")
            }
        }
        let sameOnEveryDrive = counts.count == newFoldersPerDrive.count && counts.allSatisfy { $0 == first }
        if newFoldersPerDrive.count > 1 && sameOnEveryDrive {
            return first == 1 ? L("1 folder per drive will be created")
                              : LF("%@ folders per drive will be created", String(describing: first))
        }
        let total = counts.reduce(0, +)
        let noun = total == 1 ? L("1 folder") : LF("%@ folders", String(describing: total))
        if newFoldersPerDrive.count > 1 {
            let drives = counts.count == 1 ? L("1 drive") : LF("%@ drives", String(describing: counts.count))
            return LF("%@ will be created on %@", String(describing: noun), String(describing: drives))
        }
        return LF("%@ will be created", String(describing: noun))
    }

    static let preparing = L("Checking the cards and drives…")

    /// Run copies the cards that are there; the others are named before the click.
    static func notConnected(_ names: [String], others: Int) -> String {
        let list = names.prefix(3).joined(separator: listSeparator)
            + (names.count > 3 ? LF(", and %@ more", String(names.count - 3)) : "")
        return others == 0 ? LF("Not connected: %@", list) : LF("Not connected, will not be copied: %@", list)
    }

    /// `names`: roll names given to some of these cards; the others keep their folder's.
    static func sameNames(_ cards: [String], names: [String: String]) -> String? {
        let written = names.compactMapValues(OrganizationTemplate.rollNameAsWritten)
        func name(_ path: String) -> String { written[path] ?? (path as NSString).lastPathComponent }
        let clashes = Dictionary(grouping: cards.sorted(), by: { TakenNames.key(name($0)) }).values.filter { $0.count > 1 }
        guard !clashes.isEmpty else { return nil }
        let map = FanOutCopier.plannedRootNames(directorySources: cards, rollNames: names)
        let lines = clashes.sorted { name($0[0]) < name($1[0]) }.map { same in
            "• \(name(same[0])) → " + same.compactMap { map[$0] }.joined(separator: listSeparator)
        }
        return LF("Several sources share the same name. To keep each card separate — its own folder and checksum manifest — they'll be saved as:\n\n%@\n\nContinue, or cancel to rename them yourself.", lines.joined(separator: "\n"))
    }

    static let dayMissingSubtitle = L("Set the shoot day first")
    static let dayMissingMessage = L("This movie's folders or file names use the shoot day, but no day is set. Set it with the arrows next to the movie name, or in Movie settings › Destinations › Naming.")

    /// Folders that do not exist yet, among the lines of one drive's preview.
    static func newFolderCount(in lines: [FolderTreeLine]) -> Int {
        lines.filter { $0.isNew && ($0.role == .folder || $0.role == .copiedFolder) && !$0.name.isEmpty }.count
    }
}

enum MainScreenChrome {
    /// A whole drive (`/Volumes/NAME`) already shows its name: its path line adds nothing
    /// and moves to the tooltip. A folder inside a drive, or on the Mac, keeps its path.
    static func showsPathLine(for path: String) -> Bool {
        let components = (path as NSString).standardizingPath.split(separator: "/")
        return !(components.count == 2 && components[0] == "Volumes")
    }

    /// Order numbers only help when there are several rows to tell apart.
    static func displayNumbers<ID: Hashable>(for ids: [ID], isIncluded: (ID) -> Bool) -> [ID: Int] {
        guard ids.count > 1 else { return [:] }
        return DriveIncludeColumn.numbers(for: ids, isIncluded: isIncluded)
    }

    /// The folder preview stays open only when it has something new to show.
    static func treeStartsCollapsed(_ lines: [FolderTreeLine]) -> Bool {
        !lines.isEmpty && !lines.contains { $0.isNew }
    }

    /// The lines that lead to something new (the new folders and their parents); the
    /// branches already on the drive are left out. `hidden` counts what was left out.
    static func newBranches(_ lines: [FolderTreeLine]) -> (lines: [FolderTreeLine], hidden: Int) {
        var keep = [Bool](repeating: false, count: lines.count)
        for (index, line) in lines.enumerated() where line.isNew {
            keep[index] = true
            var depth = line.depth
            var parent = index - 1
            while parent >= 0, depth > 0 {
                if lines[parent].depth < depth {
                    keep[parent] = true
                    depth = lines[parent].depth
                }
                parent -= 1
            }
        }
        let kept = lines.indices.filter { keep[$0] }.map { lines[$0] }
        return (kept, lines.count - kept.count)
    }
}
