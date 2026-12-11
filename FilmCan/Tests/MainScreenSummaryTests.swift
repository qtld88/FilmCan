import XCTest
@testable import FilmCan

final class MainScreenSummaryTests: XCTestCase {

    // MARK: - Shoot-day stepper

    func testStepKeepsPrefixAndWidth() {
        XCTAssertEqual(ShootDayStepper.step("Day02", by: 1), "Day03")
        XCTAssertEqual(ShootDayStepper.step("Day02", by: -1), "Day01")
        XCTAssertEqual(ShootDayStepper.step("D9", by: 1), "D10")
        XCTAssertEqual(ShootDayStepper.step("Day099", by: 1), "Day100")
        XCTAssertEqual(ShootDayStepper.step("Day100", by: -1), "Day099")
        // A number at the Int limit is left alone instead of trapping.
        XCTAssertEqual(ShootDayStepper.step("D9223372036854775807", by: 1), "D9223372036854775807")
        XCTAssertEqual(ShootDayStepper.step("7", by: 1), "8")
        XCTAssertEqual(ShootDayStepper.step("J 04", by: 1), "J 05")
    }

    func testStepNeverGoesBelowOne() {
        XCTAssertEqual(ShootDayStepper.step("Day01", by: -1), "Day01")
        XCTAssertFalse(ShootDayStepper.canStepBack("Day01"))
        XCTAssertTrue(ShootDayStepper.canStepBack("Day02"))
    }

    func testStepOnEmptyOrTextOnlyDay() {
        XCTAssertEqual(ShootDayStepper.step("", by: 1), "Day01")
        XCTAssertEqual(ShootDayStepper.step("", by: -1), "")
        XCTAssertEqual(ShootDayStepper.step("Pickups", by: 1), "Pickups")
        XCTAssertFalse(ShootDayStepper.canStepForward("Pickups"))
        XCTAssertFalse(ShootDayStepper.canStepBack(""))
        XCTAssertTrue(ShootDayStepper.canStepForward(""))
    }

    /// Stepping forward agrees with the automatic day counter on a new calendar day.
    func testStepForwardMatchesTheDayCounter() {
        let cal = Calendar(identifier: .gregorian)
        let yesterday = Date(timeIntervalSince1970: 1_700_000_000)
        let today = yesterday.addingTimeInterval(86_400 * 2)
        for day in ["Day01", "D9", "Day099", "3"] {
            XCTAssertEqual(ShootDayStepper.step(day, by: 1),
                           ShootDayCounter.advance(day: day, lastRun: yesterday, now: today, calendar: cal))
        }
    }

    func testDayShownOnlyWhenTheFilmUsesIt() {
        XCTAssertFalse(ShootDayStepper.usesShootDay(nil))
        var preset = OrganizationPreset()
        preset.useFolderTemplate = true
        preset.folderTemplate = "PROJ/{date}/{source}"
        XCTAssertFalse(ShootDayStepper.usesShootDay(preset))
        preset.folderTemplate = "PROJ/{day}/{source}"
        XCTAssertTrue(ShootDayStepper.usesShootDay(preset))
        preset.useFolderTemplate = false
        XCTAssertFalse(ShootDayStepper.usesShootDay(preset), "an unused template does not count")
        preset.useFolderTemplate = true
        preset.folderTemplate = "PROJ/{source}"
        preset.soundFolderTemplate = "PROJ/{day}/Sound"
        XCTAssertTrue(ShootDayStepper.usesShootDay(preset))
        preset.soundFolderTemplate = ""
        preset.useRenameTemplate = true
        preset.renameTemplate = "{day}_{filename}"
        XCTAssertTrue(ShootDayStepper.usesShootDay(preset))
    }

    func testNetflixPresetShowsTheDay() {
        XCTAssertTrue(ShootDayStepper.usesShootDay(OrganizationPreset.netflixIngest()))
    }

    // MARK: - Run subtitle

    func testRunSubtitleSaysWhatIsMissingFirst() {
        XCTAssertEqual(RunSubtitle.text(sourceCount: 0, driveCount: 0, newFoldersPerDrive: [], isRunning: false),
                       "Add a card or a folder to copy")
        XCTAssertEqual(RunSubtitle.text(sourceCount: 1, driveCount: 0, newFoldersPerDrive: [], isRunning: false),
                       "Add a drive to save to")
    }

    func testRunSubtitleCountsNewFoldersPerDriveWhenEveryDriveMatches() {
        XCTAssertEqual(RunSubtitle.text(sourceCount: 1, driveCount: 2, newFoldersPerDrive: [3, 3], isRunning: false),
                       "3 folders per drive will be created")
        XCTAssertEqual(RunSubtitle.text(sourceCount: 1, driveCount: 2, newFoldersPerDrive: [1, 1], isRunning: false),
                       "1 folder per drive will be created")
    }

    func testRunSubtitleSingleDriveSaysPlainCount() {
        XCTAssertEqual(RunSubtitle.text(sourceCount: 1, driveCount: 1, newFoldersPerDrive: [1], isRunning: false),
                       "1 folder will be created")
        XCTAssertEqual(RunSubtitle.text(sourceCount: 1, driveCount: 1, newFoldersPerDrive: [3], isRunning: false),
                       "3 folders will be created")
    }

    func testRunSubtitleNamesHowManyDrivesWhenCountsDiffer() {
        XCTAssertEqual(RunSubtitle.text(sourceCount: 1, driveCount: 2, newFoldersPerDrive: [3, 0], isRunning: false),
                       "3 folders will be created on 1 drive")
        XCTAssertEqual(RunSubtitle.text(sourceCount: 1, driveCount: 2, newFoldersPerDrive: [3, 1], isRunning: false),
                       "4 folders will be created on 2 drives")
    }

    func testRunSubtitleNothingNewOrRunning() {
        XCTAssertEqual(RunSubtitle.text(sourceCount: 1, driveCount: 2, newFoldersPerDrive: [0, 0], isRunning: false),
                       "Into existing folders: files already there are skipped")
        XCTAssertEqual(RunSubtitle.text(sourceCount: 1, driveCount: 2, newFoldersPerDrive: [3, 3], isRunning: true),
                       "Backup in progress")
    }

    /// QA 2026-12-10 #20a: force re-copy still said "only missing files are copied".
    func testRunSubtitleForceRecopy() {
        XCTAssertEqual(RunSubtitle.text(sourceCount: 1, driveCount: 1, newFoldersPerDrive: [0],
                                        isRunning: false, forceRecopy: true),
                       "Every file is copied again")
    }

    func testNewFolderCountIgnoresFilesExistingFoldersAndUnnamedLines() {
        let lines = [
            FolderTreeLine(depth: 0, name: "P", isNew: false),
            FolderTreeLine(depth: 1, name: "Day02", isNew: true),
            FolderTreeLine(depth: 2, name: "A003", isNew: true, role: .copiedFolder),
            FolderTreeLine(depth: 2, name: "clip.mov", isNew: true, role: .copiedFile),
            FolderTreeLine(depth: 2, name: "contents of X", isNew: true, role: .contents),
            FolderTreeLine(depth: 1, name: "", isNew: true, mediaKind: .camera),
        ]
        XCTAssertEqual(RunSubtitle.newFolderCount(in: lines), 2)
    }

    // MARK: - Chrome

    func testPathLineHiddenOnlyForAWholeDrive() {
        XCTAssertFalse(MainScreenChrome.showsPathLine(for: "/Volumes/A003"))
        XCTAssertFalse(MainScreenChrome.showsPathLine(for: "/Volumes/A003/"))
        XCTAssertTrue(MainScreenChrome.showsPathLine(for: "/Volumes/A003/DCIM"))
        XCTAssertTrue(MainScreenChrome.showsPathLine(for: "/Users/me/Footage/A003"))
        XCTAssertTrue(MainScreenChrome.showsPathLine(for: "/Volumes"))
    }

    func testOrderNumbersOnlyWithSeveralRows() {
        XCTAssertTrue(MainScreenChrome.displayNumbers(for: ["a"], isIncluded: { _ in true }).isEmpty)
        XCTAssertEqual(MainScreenChrome.displayNumbers(for: ["a", "b", "c"], isIncluded: { $0 != "b" }),
                       ["a": 1, "c": 2])
    }

    func testTreeCollapsesOnlyWhenNothingIsNew() {
        let old = FolderTreeLine(depth: 0, name: "P", isNew: false)
        let new = FolderTreeLine(depth: 1, name: "Day02", isNew: true)
        XCTAssertTrue(MainScreenChrome.treeStartsCollapsed([old]))
        XCTAssertFalse(MainScreenChrome.treeStartsCollapsed([old, new]))
        XCTAssertFalse(MainScreenChrome.treeStartsCollapsed([]))
    }
}

@MainActor
final class ShootDayHeaderTests: XCTestCase {
    /// Counter off: the header edits the film's own day, like the field in Options.
    func testHeaderSetsTheFilmDayWhenTheCounterIsOff() {
        var config = BackupConfiguration()
        config.day = "Day02"
        let vm = BackupEditorViewModel(config: config)
        vm.setShootDayFromHeader(ShootDayStepper.step(vm.effectiveShootDay(), by: 1))
        XCTAssertEqual(vm.config.day, "Day03")
        XCTAssertEqual(vm.effectiveShootDay(), "Day03")
    }

    /// Counter on: the header sets today's day, the value the Options "Today" field
    /// shows (M3), and leaves the film's starting day alone.
    func testHeaderSetsTodayWhenTheCounterIsOn() {
        var config = BackupConfiguration()
        config.day = "Day01"
        config.dayAutoAdvance = true
        defer { RollNumberingStore.shared.remove(for: config.id) }
        let vm = BackupEditorViewModel(config: config)
        let before = vm.shootDayToday
        let next = ShootDayStepper.step(before, by: 1)
        vm.setShootDayFromHeader(next)
        XCTAssertEqual(vm.shootDayToday, next)
        XCTAssertEqual(vm.effectiveShootDay(), next)
        XCTAssertEqual(vm.config.day, "Day01")
        vm.setShootDayFromHeader(ShootDayStepper.step(next, by: -1))
        XCTAssertEqual(vm.shootDayToday, before)
    }

    func testHeaderIgnoresBlankAndUnchangedValues() {
        var config = BackupConfiguration()
        config.day = "Day02"
        let vm = BackupEditorViewModel(config: config)
        vm.setShootDayFromHeader("  ")
        vm.setShootDayFromHeader("Day02")
        XCTAssertEqual(vm.config.day, "Day02")
    }
}

/// QA 2026-12-10 #20: "1 files", and destination folders read as drive names.
final class ResultWordingTests: XCTestCase {
    func test_fileCount_singularAndPlural() {
        XCTAssertEqual(UIStrings.files(1), "1 file")
        XCTAssertEqual(UIStrings.files(0), "0 files")
        XCTAssertEqual(UIStrings.files(3), "3 files")
    }

    func test_alreadyBackedUp_namesDrives_addsFolderOnlyWhenADriveRepeats() {
        XCTAssertEqual(AlreadyBackedUpSheet.destinationNames(["/Volumes/SSD_A/m16", "/Volumes/SSD_B/m16"]),
                       "SSD_A, SSD_B")
        XCTAssertEqual(AlreadyBackedUpSheet.destinationNames(["/Volumes/SSD_A/m16", "/Volumes/SSD_A/m17"]),
                       "SSD_A/m16, SSD_A/m17")
        XCTAssertEqual(AlreadyBackedUpSheet.destinationNames(["/Users/me/Backups"]), "Backups")
    }
}
