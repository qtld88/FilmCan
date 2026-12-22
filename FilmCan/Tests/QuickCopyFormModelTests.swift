import XCTest
@testable import FilmCan

final class QuickCopyFormModelTests: XCTestCase {

    // MARK: helpers
    private func dir(_ name: String, _ kind: SourceMediaKind = .camera) -> QuickCopyFormModel.Item {
        .init(path: "/Volumes/CARD/\(name)", isDirectory: true, kind: kind)
    }

    private func date(_ y: Int, _ m: Int, _ d: Int) -> Date {
        var c = DateComponents()
        c.year = y; c.month = m; c.day = d; c.hour = 12
        return Calendar.current.date(from: c)!
    }

    private func folderPath(_ preset: OrganizationPreset, source: String, kind: SourceMediaKind,
                            day: String, project: String, on when: Date) -> String {
        OrganizationTemplate.resolve(
            preset: preset, sourcePath: source, destinationRoot: "/Volumes/SSD",
            counter: 0, date: when,
            metadata: ShootMetadata(episode: project, day: day), mediaKind: kind
        ).folderPath
    }

    /// What the Movie picker does for a movie that has its own settings record.
    private func pick(_ preset: OrganizationPreset, in form: inout QuickCopyFormModel) {
        var film = BackupConfiguration()
        film.name = "Test movie"
        film.cameraFolderTemplate = ""
        film.soundFolderTemplate = ""
        var own = preset
        own.ownerFilmId = film.id
        film.selectedOrganizationPresetId = own.id
        form.savedPresets.removeAll { $0.id == own.id }
        form.savedPresets.append(own)
        form.savedFilms = [film]
        form.selectedFilmId = film.id
    }

    // MARK: sanitizing
    func test_sanitizeName_spacesAndProhibitedChars() {
        XCTAssertEqual(QuickCopyFormModel.sanitizeName("Docu Truc"), "Docu_Truc")
        XCTAssertEqual(QuickCopyFormModel.sanitizeName("A/B:C"), "A_B_C")
        XCTAssertEqual(QuickCopyFormModel.sanitizeName("  x   y "), "x_y")
        XCTAssertEqual(QuickCopyFormModel.sanitizeName("   "), "")
    }

    // MARK: organization modes
    func test_none_hasNoRunPreset_andNoOrganization() {
        let form = QuickCopyFormModel(items: [dir("A001")])
        XCTAssertNil(form.runPreset())
        XCTAssertFalse(form.organizationActive)
    }

    func test_dateOnly_templates() throws {
        var form = QuickCopyFormModel(items: [dir("A001"), dir("ZOOM", .sound)])
        form.organization = .dateOnly
        let preset = try XCTUnwrap(form.runPreset())
        XCTAssertTrue(preset.useFolderTemplate)
        XCTAssertEqual(preset.folderTemplate, "{date}/Camera_Media")
        XCTAssertEqual(preset.soundFolderTemplate, "{date}/Sound_Media")
        let d = date(2026, 10, 14)
        XCTAssertEqual(folderPath(preset, source: "/x/A001", kind: .camera, day: "", project: "", on: d),
                       "20261014/Camera_Media")
        XCTAssertEqual(folderPath(preset, source: "/x/ZOOM", kind: .sound, day: "", project: "", on: d),
                       "20261014/Sound_Media")
    }

    func test_projectAndDay_templates_andEmptyDaySqueezes() throws {
        var form = QuickCopyFormModel(items: [dir("A001")])
        form.organization = .projectAndDay
        form.project = "Docu Truc"
        form.day = "itw Machin"
        let preset = try XCTUnwrap(form.runPreset())
        let d = date(2026, 10, 14)
        XCTAssertEqual(folderPath(preset, source: "/x/A001", kind: .camera,
                                  day: form.sanitizedDay, project: form.sanitizedProject, on: d),
                       "20261014_Docu_Truc_itw_Machin/Camera_Media")
        form.day = ""
        XCTAssertEqual(folderPath(preset, source: "/x/A001", kind: .camera,
                                  day: form.sanitizedDay, project: form.sanitizedProject, on: d),
                       "20261014_Docu_Truc/Camera_Media")
    }

    func test_pickedDate_setsCustomDateOnRunPreset_only() throws {
        var form = QuickCopyFormModel(items: [dir("A001")])
        form.organization = .dateOnly
        XCTAssertFalse(try XCTUnwrap(form.runPreset()).useCustomDate)
        let picked = date(2026, 3, 2)
        form.pickedDate = picked
        let preset = try XCTUnwrap(form.runPreset())
        XCTAssertTrue(preset.useCustomDate)
        XCTAssertEqual(preset.customDate, picked)
    }

    // MARK: saved preset
    private func netflixLike(projectName: String = "") -> OrganizationPreset {
        var p = OrganizationPreset()
        p.name = "Netflix Ingest"
        p.useFolderTemplate = true
        p.folderTemplate = "{date}_{episode}_{day}_{unit}/Camera_Media/{cameraFormat}"
        p.soundFolderTemplate = "{date}_{episode}_{day}_{unit}/Sound_Media"
        p.projectName = projectName
        return p
    }

    func test_savedPreset_fieldVisibility() {
        var form = QuickCopyFormModel(items: [dir("A001")])
        let withName = netflixLike(projectName: "Show")
        let noName = netflixLike()
        form.savedPresets = [withName, noName]

        pick(noName, in: &form)
        XCTAssertTrue(form.organizationActive)
        XCTAssertTrue(form.showsProjectField)
        XCTAssertTrue(form.showsDayField)

        pick(withName, in: &form)
        XCTAssertFalse(form.showsProjectField)
        XCTAssertEqual(form.sanitizedProject, "Show")
    }

    func test_savedPreset_askPolicyMapsToSkip() {
        var form = QuickCopyFormModel(items: [dir("A001")])
        var p = netflixLike()
        p.duplicatePolicy = .ask
        form.savedPresets = [p]
        pick(p, in: &form)
        XCTAssertEqual(form.effectiveDuplicatePolicy, .skip)
        XCTAssertTrue(form.duplicatePolicyWasMapped)
    }

    func test_savedPreset_pickedDateAppliedToCopy_notToStoredPreset() throws {
        var form = QuickCopyFormModel(items: [dir("A001")])
        let p = netflixLike()
        form.savedPresets = [p]
        pick(p, in: &form)
        form.pickedDate = date(2026, 1, 5)
        let run = try XCTUnwrap(form.runPreset())
        XCTAssertTrue(run.useCustomDate)
        XCTAssertFalse(form.savedPresets[0].useCustomDate)
    }

    // MARK: temporary configuration
    func test_makeConfiguration_noPreset() {
        var form = QuickCopyFormModel(items: [dir("A001"), dir("ZOOM", .sound)])
        form.destinations = ["/Volumes/SSD1", "/Volumes/SSD2"]
        form.verification = .paranoid
        form.duplicatePolicy = .overwrite
        form.copyFolderContents = true
        form.organization = .projectAndDay
        form.project = "Docu Truc"
        form.day = "itw/1"
        let c = form.makeConfiguration()
        XCTAssertEqual(c.name, "Docu_Truc")
        XCTAssertEqual(c.sourcePaths, ["/Volumes/CARD/A001", "/Volumes/CARD/ZOOM"])
        XCTAssertEqual(c.destinationPaths, ["/Volumes/SSD1", "/Volumes/SSD2"])
        XCTAssertEqual(c.sourceMediaKinds["/Volumes/CARD/ZOOM"], .sound)
        XCTAssertEqual(c.sourceMediaKinds["/Volumes/CARD/A001"], .camera)
        XCTAssertEqual(c.episode, "Docu_Truc")
        XCTAssertEqual(c.day, "itw_1")
        XCTAssertEqual(c.engineOptions.verificationMode, .paranoid)
        XCTAssertEqual(c.duplicatePolicy, .overwrite)
        XCTAssertTrue(c.copyFolderContents)
        XCTAssertTrue(c.logEnabled)
        XCTAssertEqual(c.hashListStyle, .ascMHL)
        XCTAssertNil(c.selectedOrganizationPresetId)
    }

    func test_makeConfiguration_withPreset_usesPresetValues() {
        var form = QuickCopyFormModel(items: [dir("A001")])
        var p = netflixLike(projectName: "Show")
        p.engineOptions.verificationMode = .off
        p.duplicatePolicy = .increment
        p.copyFolderContents = true
        p.hashListStyle = .simpleHidden
        p.runInParallel = true
        form.savedPresets = [p]
        pick(p, in: &form)
        form.destinations = ["/Volumes/SSD"]
        form.verification = .paranoid   // ignored: preset wins
        let c = form.makeConfiguration()
        XCTAssertTrue(c.runInParallel)
        XCTAssertEqual(c.selectedOrganizationPresetId, p.id)
        XCTAssertEqual(c.engineOptions.verificationMode, .off)
        XCTAssertEqual(c.duplicatePolicy, .increment)
        XCTAssertTrue(c.copyFolderContents)
        XCTAssertEqual(c.hashListStyle, .simpleHidden)
        XCTAssertEqual(c.episode, "Show")
    }

    // MARK: Run blockers
    func test_blockers() {
        var form = QuickCopyFormModel(items: [dir("A001")])
        form.pathExists = { _ in true }
        XCTAssertEqual(form.blocker, .noDestination)
        XCTAssertFalse(form.canRun)

        form.destinations = ["/Volumes/SSD"]
        XCTAssertNil(form.blocker)
        XCTAssertTrue(form.canRun)

        form.pathExists = { $0 != "/Volumes/SSD" }
        XCTAssertEqual(form.blocker, .noConnectedDestination)
        XCTAssertNil(form.missingDestinationWarning)

        form.destinations = ["/Volumes/SSD", "/Volumes/RAID"]
        XCTAssertNil(form.blocker)
        XCTAssertEqual(form.connectedDestinations, ["/Volumes/RAID"])
        XCTAssertEqual(form.missingDestinationWarning, "SSD is not connected. Copying to 1 drive only.")
        form.destinations = ["/Volumes/RAID"]
        XCTAssertNil(form.missingDestinationWarning)
        form.destinations = ["/Volumes/SSD"]

        form.pathExists = { _ in true }
        form.organization = .projectAndDay
        XCTAssertEqual(form.blocker, .missingProject)
        form.project = "Docu"
        XCTAssertEqual(form.blocker, .missingDay)
        form.day = "Day01"
        XCTAssertNil(form.blocker)
    }

    func test_blocker_dayOnlyWhenTheLayoutUsesIt() {
        var form = QuickCopyFormModel(items: [dir("A001")])
        let p = netflixLike(projectName: "Show")   // {day} in both templates
        form.savedPresets = [p]
        pick(p, in: &form)
        form.destinations = ["/Volumes/SSD"]
        form.pathExists = { _ in true }
        XCTAssertEqual(form.blocker, .missingDay)
        XCTAssertTrue(QuickCopyFormModel.Blocker.missingDay.isNextStep)
        form.day = "Day03"
        XCTAssertNil(form.blocker)

        var noDay = p
        noDay.id = UUID()
        noDay.folderTemplate = "{date}/Camera_Media"
        noDay.soundFolderTemplate = "{date}/Sound_Media"
        pick(noDay, in: &form)
        form.day = ""
        XCTAssertNil(form.blocker, "a layout without the day never asks for it")
    }

    func test_blocker_twoLooseFiles_butFoldersAreFine() {
        let f1 = QuickCopyFormModel.Item(path: "/x/a.mov", isDirectory: false, kind: .camera)
        let f2 = QuickCopyFormModel.Item(path: "/x/b.mov", isDirectory: false, kind: .camera)
        var form = QuickCopyFormModel(items: [f1, dir("A001")])
        form.destinations = ["/Volumes/SSD"]
        form.pathExists = { _ in true }
        XCTAssertNil(form.blocker)                 // one loose file + a folder
        form.items = [f1, f2]
        XCTAssertEqual(form.blocker, .multipleFiles)
    }

    func test_blocker_presetWithEpisodeToken_needsProject() {
        var form = QuickCopyFormModel(items: [dir("A001")])
        let p = netflixLike()          // {episode} in template, empty projectName
        form.savedPresets = [p]
        pick(p, in: &form)
        form.destinations = ["/Volumes/SSD"]
        form.pathExists = { _ in true }
        XCTAssertEqual(form.blocker, .missingProject)
        form.project = "Docu"
        form.day = "Day01"
        XCTAssertNil(form.blocker)

        let named = netflixLike(projectName: "Show")
        form.savedPresets = [named]
        pick(named, in: &form)
        form.project = ""
        XCTAssertNil(form.blocker)     // preset supplies the project name
    }

    func test_blocker_prohibitedRollName_onlyUnderNetflixPreset() {
        let bad = QuickCopyFormModel.Item(path: "/Volumes/CARD/A@001", isDirectory: true, kind: .camera)
        var form = QuickCopyFormModel(items: [bad])
        form.destinations = ["/Volumes/SSD"]
        form.pathExists = { _ in true }
        XCTAssertNil(form.blocker)     // Preset = None: no Netflix rules

        var p = netflixLike(projectName: "Show")
        p.name = OrganizationPreset.netflixIngestName
        form.savedPresets = [p]
        pick(p, in: &form)
        form.day = "Day01"
        XCTAssertEqual(form.blocker, .invalidRollName("A@001"))
        XCTAssertTrue(form.blocker?.message.contains("A@001") == true)
        XCTAssertTrue(form.blocker?.message.contains("@") == true)

        var other = p
        other.name = "Something else"
        form.savedPresets = [other]
        pick(other, in: &form)
        XCTAssertNil(form.blocker)
    }

    // MARK: Summary line
    func test_presetChips_mappedAskBecomesSkipWithHelp() {
        var form = QuickCopyFormModel(items: [dir("A001")])
        var p = netflixLike()
        p.duplicatePolicy = .ask
        form.savedPresets = [p]
        pick(p, in: &form)
        let chips = form.presetChips ?? []
        XCTAssertTrue(chips.contains("Fast check"), "\(chips)")
        XCTAssertTrue(chips.contains("Skip existing files"), "\(chips)")
        XCTAssertTrue(chips.contains("ASC MHL"), "\(chips)")
        XCTAssertEqual(chips.count, 4)
        XCTAssertTrue(form.presetChipsHelp?.contains("Ask each time") == true)
        form.selectFilm(nil)
        XCTAssertNil(form.presetChips)
        XCTAssertNil(form.presetChipsHelp)
    }

    func test_presetChips_overwriteHasNoHelp() {
        var form = QuickCopyFormModel(items: [dir("A001")])
        var p = netflixLike()
        p.duplicatePolicy = .overwrite
        form.savedPresets = [p]
        pick(p, in: &form)
        XCTAssertTrue(form.presetChips?.contains("Overwrite existing files") == true)
        XCTAssertNil(form.presetChipsHelp)
    }

    // MARK: Folder tree preview
    private func previewForm() -> QuickCopyFormModel {
        var form = QuickCopyFormModel(items: [dir("A001"), dir("ZOOM_F8", .sound)])
        form.organization = .projectAndDay
        form.project = "Docu Truc"
        form.day = "itw"
        form.today = date(2026, 10, 14)
        form.pathExists = { _ in false }
        return form
    }

    func test_treePreview_projectAndDay() {
        let lines = previewForm().treePreview(for: "/Volumes/SSD")
        XCTAssertEqual(lines.map(\.name), [
            "20261014_Docu_Truc_itw", "Camera_Media", "A001", "Sound_Media", "ZOOM_F8"])
        XCTAssertEqual(lines.map(\.depth), [0, 1, 2, 1, 2])
        XCTAssertTrue(lines.allSatisfy(\.isNew))
    }

    func test_treePreview_marksExistingFolderNotNew() {
        var form = previewForm()
        form.pathExists = { $0 == "/Volumes/SSD/20261014_Docu_Truc_itw" }
        let lines = form.treePreview(for: "/Volumes/SSD")
        XCTAssertFalse(lines[0].isNew)
        XCTAssertTrue(lines[1].isNew)
    }

    func test_treePreview_noOrganization_isJustTheRoll() {
        var form = QuickCopyFormModel(items: [dir("A001")])
        form.pathExists = { _ in false }
        let lines = form.treePreview(for: "/Volumes/SSD")
        XCTAssertEqual(lines.map(\.name), ["A001"])
    }

    func test_treePreview_copyContents_showsFlatContentsOnly() {
        var form = QuickCopyFormModel(items: [dir("A001")])
        form.copyFolderContents = true
        form.organization = .dateOnly
        form.today = date(2026, 10, 14)
        form.pathExists = { _ in false }
        let lines = form.treePreview(for: "/Volumes/SSD")
        XCTAssertEqual(lines.map(\.name), [
            "20261014", "Camera_Media", "contents of A001"])
        XCTAssertEqual(lines.map(\.depth), [0, 1, 2])
        XCTAssertTrue(lines.allSatisfy(\.isNew))
    }

    func test_revealPath_isTopCreatedFolder() {
        XCTAssertEqual(previewForm().revealPath(for: "/Volumes/SSD"),
                       "/Volumes/SSD/20261014_Docu_Truc_itw")
        let plain = QuickCopyFormModel(items: [dir("A001")])
        XCTAssertEqual(plain.revealPath(for: "/Volumes/SSD"), "/Volumes/SSD/A001")
    }

    // MARK: Review fixes
    func test_sanitizedProject_hiddenFieldIgnoresStaleTypedValue() {
        var form = QuickCopyFormModel(items: [dir("A001")])
        form.project = "Foo"
        XCTAssertEqual(form.sanitizedProject, "Foo")
        let named = netflixLike(projectName: "Show")
        form.savedPresets = [named]
        pick(named, in: &form)
        XCTAssertFalse(form.showsProjectField)
        XCTAssertEqual(form.sanitizedProject, "Show")
    }

    func test_sanitizedProject_visibleFieldUsesTypedValue() {
        var form = QuickCopyFormModel(items: [dir("A001")])
        let unnamed = netflixLike()
        form.savedPresets = [unnamed]
        pick(unnamed, in: &form)
        form.project = "Foo"
        XCTAssertTrue(form.showsProjectField)
        XCTAssertEqual(form.sanitizedProject, "Foo")
    }

    func test_runPreset_storedUseCustomDateIgnoredWithoutPickedDate() throws {
        var form = QuickCopyFormModel(items: [dir("A001")])
        var p = netflixLike()
        p.useCustomDate = true
        form.savedPresets = [p]
        pick(p, in: &form)
        let run = try XCTUnwrap(form.runPreset())
        XCTAssertFalse(run.useCustomDate)
        XCTAssertTrue(form.savedPresets[0].useCustomDate)
    }

    func test_blocker_noSources() {
        var form = QuickCopyFormModel(items: [])
        form.destinations = ["/Volumes/SSD"]
        form.pathExists = { _ in true }
        XCTAssertEqual(form.blocker, .noSources)
    }

    func test_revealPath_contentsMode_noOrganization_isDestination() {
        var form = QuickCopyFormModel(items: [dir("A001")])
        form.copyFolderContents = true
        XCTAssertEqual(form.revealPath(for: "/Volumes/SSD"), "/Volumes/SSD")
    }

    func test_showsDayField_falseWhenTemplatesHaveNoDayToken() {
        var form = QuickCopyFormModel(items: [dir("A001")])
        var p = netflixLike()
        p.folderTemplate = "{date}/Camera_Media"
        p.soundFolderTemplate = "{date}/Sound_Media"
        form.savedPresets = [p]
        pick(p, in: &form)
        XCTAssertTrue(form.organizationActive)
        XCTAssertFalse(form.showsDayField)
    }

    // MARK: gate feedback (2026-11-03)
    private func cameraOnlyPreset() -> OrganizationPreset {
        var p = OrganizationPreset()
        p.name = "DCM"
        p.useFolderTemplate = true
        p.folderTemplate = "DCM_{day}_{date}/Camera_Media"
        return p
    }

    func test_presetWithoutSoundTemplate_sendsSoundToSoundMedia() throws {
        var form = QuickCopyFormModel(items: [dir("261103_", .sound)])
        let p = cameraOnlyPreset()
        form.savedPresets = [p]
        pick(p, in: &form)
        form.today = date(2026, 11, 3)
        form.day = "J07"
        XCTAssertTrue(form.showsMediaKind)
        XCTAssertEqual(form.relativePaths(for: "/Volumes/SSD"), ["DCM_J07_20261103/Sound_Media/261103_"])
        XCTAssertEqual(form.savedPresets[0].soundFolderTemplate, "", "stored preset untouched")
    }

    func test_presetWithoutMediaFolder_requiresTypedNamePerKind() {
        var form = QuickCopyFormModel(items: [dir("A001"), dir("ZOOM", .sound)])
        var p = cameraOnlyPreset()
        p.folderTemplate = "{date}"
        form.savedPresets = [p]
        pick(p, in: &form)
        form.destinations = ["/Volumes/SSD"]
        form.pathExists = { $0 == "/Volumes/SSD" }
        form.today = date(2026, 11, 3)
        XCTAssertTrue(form.showsMediaKind)
        XCTAssertTrue(form.lacksMediaFolder)
        XCTAssertEqual(form.blocker, .missingMediaFolder(.camera))
        let missing = form.treePreview(for: "/Volumes/SSD").filter { $0.mediaKind != nil }
        XCTAssertEqual(missing.map(\.name), ["", ""])
        form.mediaFolderNames[.camera] = "Cam"
        XCTAssertEqual(form.blocker, .missingMediaFolder(.sound))
        form.mediaFolderNames[.sound] = "Son Pro"
        XCTAssertNil(form.blocker)
        XCTAssertEqual(form.relativePaths(for: "/Volumes/SSD"),
                       ["20261103/Cam/A001", "20261103/Son_Pro/ZOOM"])
        let named = form.treePreview(for: "/Volumes/SSD").filter { $0.mediaKind != nil }
        XCTAssertEqual(named.map(\.name), ["Cam", "Son_Pro"])
        XCTAssertEqual(named.map(\.depth), [1, 1])
    }

    func test_rootFolderName_prefilledThenOverridesBothTemplates() {
        var form = QuickCopyFormModel(items: [dir("A001"), dir("ZOOM", .sound)])
        form.organization = .dateOnly
        form.today = date(2026, 11, 3)
        XCTAssertEqual(form.defaultRootFolderName, "20261103")
        form.rootFolderName = "DCM J07 {x}"
        XCTAssertEqual(form.relativePaths(for: "/Volumes/SSD"),
                       ["DCM_J07_x/Camera_Media/A001", "DCM_J07_x/Sound_Media/ZOOM"])
        XCTAssertEqual(form.defaultRootFolderName, "20261103")
        XCTAssertEqual(form.copyFolders(for: "/Volumes/SSD"),
                       ["/Volumes/SSD/DCM_J07_x/Camera_Media", "/Volumes/SSD/DCM_J07_x/Sound_Media"])
    }

    func test_rootFolderName_satisfiesMissingProject() {
        var form = QuickCopyFormModel(items: [dir("A001")])
        form.destinations = ["/Volumes/SSD"]
        form.pathExists = { _ in true }
        form.organization = .projectAndDay
        XCTAssertEqual(form.blocker, .missingProject)
        form.rootFolderName = "Docu"
        XCTAssertNil(form.blocker)
        form.rootFolderName = "   "
        XCTAssertEqual(form.blocker, .missingProject)
    }

    func test_copyFolders_noOrganization_isDestination() {
        let form = QuickCopyFormModel(items: [dir("A001")])
        XCTAssertEqual(form.copyFolders(for: "/Volumes/SSD"), ["/Volumes/SSD"])
    }

    func test_mediaFolderRename_replacesOnlyThatKindsFolder() {
        var form = previewForm()
        XCTAssertEqual(form.defaultMediaFolderName(for: .camera), "Camera_Media")
        XCTAssertEqual(form.defaultMediaFolderName(for: .sound), "Sound_Media")
        form.setFolderName("Cam A", root: false, kind: .camera)
        XCTAssertEqual(form.relativePaths(for: "/Volumes/SSD"),
                       ["20261014_Docu_Truc_itw/Cam_A/A001", "20261014_Docu_Truc_itw/Sound_Media/ZOOM_F8"])
        XCTAssertTrue(form.isFolderNameEdited(root: false, kind: .camera))
        XCTAssertFalse(form.isFolderNameEdited(root: false, kind: .sound))
        form.setFolderName("Camera_Media", root: false, kind: .camera)
        XCTAssertNil(form.mediaFolderNames[.camera], "typing the suggestion back clears the override")
    }

    func test_treePreview_marksRootAndMediaFoldersEditable() {
        let lines = previewForm().treePreview(for: "/Volumes/SSD")
        XCTAssertEqual(lines.map(\.isRoot), [true, false, false, false, false])
        XCTAssertEqual(lines.map(\.mediaKind), [nil, .camera, nil, .sound, nil])
    }

    func test_netflixTemplate_mediaFolderIsCameraMediaNotFormat() {
        XCTAssertEqual(QuickCopyFormModel.mediaComponentIndex(
            in: "{date}_{episode}_{day}_{unit}/Camera_Media/{cameraFormat}", kind: .camera), 1)
        XCTAssertEqual(QuickCopyFormModel.replacingComponent(
            1, of: "{date}/Camera_Media/{cameraFormat}", with: "CAM"), "{date}/CAM/{cameraFormat}")
    }

    // MARK: folder vs contents from the preview (2026-11-05)
    func test_copyModeOverride_flipsTreeAndConfig_withoutTouchingPreset() {
        var p = OrganizationPreset()
        p.name = "P"
        p.copyFolderContents = true
        var form = QuickCopyFormModel(items: [dir("A001")])
        form.savedPresets = [p]
        pick(p, in: &form)
        form.destinations = ["/Volumes/SSD"]
        XCTAssertTrue(form.treePreview(for: "/Volumes/SSD").contains { $0.role == .contents })

        form.setCopyFolderContents(false)
        XCTAssertEqual(form.copyFolderContentsOverride, false)
        let lines = form.treePreview(for: "/Volumes/SSD")
        XCTAssertEqual(lines.last?.role, .copiedFolder)
        XCTAssertFalse(lines.contains { $0.role == .contents })
        XCTAssertFalse(form.makeConfiguration().copyFolderContents)
        XCTAssertTrue(form.savedPresets[0].copyFolderContents)

        form.setCopyFolderContents(true)
        XCTAssertNil(form.copyFolderContentsOverride)
    }

    func test_copyModeWithoutPreset_editsBasicOption() {
        var form = QuickCopyFormModel(items: [dir("A001")])
        form.setCopyFolderContents(true)
        XCTAssertTrue(form.copyFolderContents)
        XCTAssertNil(form.copyFolderContentsOverride)
    }

    // MARK: film
    private func film(name: String = "TLF", preset: OrganizationPreset?) -> BackupConfiguration {
        var f = BackupConfiguration()
        f.name = name
        f.selectedOrganizationPresetId = preset?.id
        f.episode = "TLF"
        f.day = "DAY03"
        f.unit = "MAIN"
        f.cameraFormat = "ARRI"
        f.sourcePaths = ["/Volumes/FILM_OWN_SOURCE"]
        return f
    }

    func test_selectFilm_loadsItsOwnSettingsProjectAndDay() {
        var form = QuickCopyFormModel(items: [dir("A001")])
        var f = film(preset: nil)
        var own = OrganizationPreset.netflixIngest()
        own.ownerFilmId = f.id
        f.selectedOrganizationPresetId = own.id
        form.savedPresets = [own]
        form.savedFilms = [f]
        form.selectFilm(f.id)
        XCTAssertEqual(form.selectedPresetId, own.id)
        XCTAssertEqual(form.project, "TLF")
        XCTAssertEqual(form.day, "DAY03")
        XCTAssertTrue(form.organizationActive)
    }

    func test_noMovie_dropsTheMoviesProjectAndDay_butKeepsTypedOnes() {
        var form = QuickCopyFormModel(items: [dir("A001")])
        let f = film(preset: nil)
        form.savedFilms = [f]
        form.selectFilm(f.id)
        form.selectFilm(nil)
        XCTAssertEqual(form.project, "")
        XCTAssertEqual(form.day, "")
        XCTAssertNotEqual(form.makeConfiguration().name, "TLF")

        form.selectFilm(f.id)
        form.project = "Mine"
        form.day = "DAY09"
        form.selectFilm(nil)
        XCTAssertEqual(form.project, "Mine")
        XCTAssertEqual(form.day, "DAY09")
    }

    func test_selectFilm_ignoresARecordOwnedByAnotherMovie_andNoMovieMeansNoRecord() {
        var form = QuickCopyFormModel(items: [dir("A001")])
        var foreign = OrganizationPreset.netflixIngest()
        foreign.ownerFilmId = UUID()
        let f = film(preset: foreign)
        form.savedPresets = [foreign]
        form.savedFilms = [f]
        form.selectFilm(f.id)
        XCTAssertNil(form.selectedPresetId)
        form.selectFilm(nil)
        XCTAssertNil(form.selectedPresetId)
        XCTAssertNil(form.runPreset())
    }

    func test_switchingMovie_neverWritesTheMovie() {
        var form = QuickCopyFormModel(items: [dir("A001")])
        var a = film(name: "A", preset: nil)
        var recordA = OrganizationPreset.netflixIngest()
        recordA.ownerFilmId = a.id
        a.selectedOrganizationPresetId = recordA.id
        let b = film(name: "B", preset: nil)
        form.savedPresets = [recordA]
        form.savedFilms = [a, b]
        let presetsBefore = form.savedPresets, filmsBefore = form.savedFilms
        form.selectFilm(a.id)
        form.setCopyFolderContents(true)
        form.pickedDate = date(2026, 1, 5)
        form.project = "Other"
        _ = form.runPreset()
        form.selectFilm(b.id)
        XCTAssertNil(form.selectedPresetId, "movie B has no record: basic options")
        form.selectFilm(a.id)
        XCTAssertEqual(form.savedPresets, presetsBefore)
        XCTAssertEqual(form.savedFilms, filmsBefore)
    }

    func test_pdfReport_followsTheSelectedMovie() {
        var form = QuickCopyFormModel(items: [dir("A001")])
        // No movie: no report (Quick Copy as before).
        XCTAssertFalse(form.makeConfiguration().reportEnabled)
        var on = film(name: "With report", preset: nil)
        on.reportEnabled = true
        var off = film(name: "Without report", preset: nil)
        off.reportEnabled = false
        form.savedFilms = [on, off]
        form.selectFilm(on.id)
        XCTAssertTrue(form.makeConfiguration().reportEnabled)
        form.selectFilm(off.id)
        XCTAssertFalse(form.makeConfiguration().reportEnabled)
        form.selectFilm(nil)
        XCTAssertFalse(form.makeConfiguration().reportEnabled)
    }

    func test_recordName_filmThenProjectThenQuickCopy() {
        var form = QuickCopyFormModel(items: [dir("A001")])
        XCTAssertEqual(form.makeConfiguration().name, "Quick Copy")
        form.organization = .projectAndDay
        form.project = "Docu Truc"
        XCTAssertEqual(form.makeConfiguration().name, "Docu_Truc")
        let f = film(name: "The Long Film", preset: nil)
        form.savedFilms = [f]
        form.selectFilm(f.id)
        XCTAssertEqual(form.makeConfiguration().name, "The Long Film")
    }

    func test_film_keepsQuickCopySources_andTemporaryId() {
        var form = QuickCopyFormModel(items: [dir("A001")])
        let f = film(preset: nil)
        form.savedFilms = [f]
        form.selectFilm(f.id)
        let c = form.makeConfiguration()
        XCTAssertNotEqual(c.id, f.id)
        XCTAssertEqual(c.sourcePaths, ["/Volumes/CARD/A001"])
        XCTAssertEqual(c.unit, "MAIN")
        XCTAssertEqual(c.cameraFormat, "ARRI")
    }

    func test_film_netflixTemplates_driveRunPresetAndPreview() {
        var netflix = OrganizationPreset.netflixIngest()
        var form = QuickCopyFormModel(items: [dir("A001")])
        var f = film(preset: netflix)
        netflix.ownerFilmId = f.id
        form.savedPresets = [netflix]
        f.cameraFolderTemplate = "{episode}_{day}_{unit}/CAM/{cameraFormat}"
        form.savedFilms = [f]
        form.selectFilm(f.id)
        XCTAssertEqual(form.runPreset()?.folderTemplate, f.cameraFolderTemplate)
        let rel = form.relativePaths(for: "/Volumes/SSD").first ?? ""
        XCTAssertTrue(rel.hasPrefix("TLF_DAY03_MAIN/CAM/ARRI/"), rel)

        form.selectFilm(nil)
        XCTAssertNotEqual(form.runPreset()?.folderTemplate, f.cameraFolderTemplate)
    }

    // MARK: recording
    func test_recordConfig_filesUnderFilm_keepsRunContent() {
        var run = BackupConfiguration()
        run.name = "Quick Copy"
        run.sourcePaths = ["/Volumes/CARD/A001"]
        let filmId = UUID()
        let record = TransferViewModel.recordConfig(run, recordAs: (id: filmId, name: "TLF"))
        XCTAssertEqual(record.id, filmId)
        XCTAssertEqual(record.name, "TLF")
        XCTAssertEqual(record.sourcePaths, run.sourcePaths)
        XCTAssertEqual(TransferViewModel.recordConfig(run, recordAs: nil).id, run.id)
    }

    func test_catalog_groupsLegacyQuickCopyProjects() throws {
        let json = """
        [{"projectName":"Quick Copy — HAWAII","shootDay":"2026-11-01","rollName":"A001",
          "mediaKind":"camera","sourcePath":"/Volumes/A001","firstBackedUp":"2026-11-01T10:00:00Z",
          "files":[],"copies":[],"id":"\(UUID().uuidString)"},
         {"projectName":"TLF","shootDay":"2026-11-01","rollName":"A002",
          "mediaKind":"camera","sourcePath":"/Volumes/A002","firstBackedUp":"2026-11-01T10:00:00Z",
          "files":[],"copies":[],"id":"\(UUID().uuidString)"}]
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let rolls = try decoder.decode([CatalogRoll].self, from: Data(json.utf8))
        let grouped = MediaCatalogStore.groupingLegacyQuickCopy(rolls)
        XCTAssertEqual(grouped.map(\.projectName), ["Quick Copy", "TLF"])
    }

    // MARK: movie drives
    func test_selectFilm_addsMovieDrives_besideOpeningCard() {
        var form = QuickCopyFormModel(items: [dir("A001")])
        form.destinations = ["/Volumes/LAST"]
        let f = film(preset: nil)
        form.savedFilms = [f]
        form.selectFilm(f.id, drives: (sources: [dir("A001"), dir("A001/DCIM"), dir("A002"), dir("ZOOM", .sound)],
                                       destinations: ["/Volumes/LAST", "/Volumes/RAID"]))
        XCTAssertEqual(form.items.map(\.name), ["A001", "A002", "ZOOM"])
        XCTAssertEqual(form.items.last?.kind, .sound)
        XCTAssertEqual(form.destinations, ["/Volumes/LAST", "/Volumes/RAID"])
        XCTAssertEqual(form.filmAddedSources, ["/Volumes/CARD/A002", "/Volumes/CARD/ZOOM"])
        XCTAssertEqual(form.filmAddedDestinations, ["/Volumes/RAID"])
    }

    func test_changingFilm_dropsPreviousMovieDrives_keepsUsers() {
        var form = QuickCopyFormModel(items: [dir("A001")])
        form.destinations = ["/Volumes/LAST"]
        let first = film(name: "One", preset: nil)
        let second = film(name: "Two", preset: nil)
        form.savedFilms = [first, second]
        form.selectFilm(first.id, drives: (sources: [dir("A002")], destinations: ["/Volumes/RAID"]))
        form.selectFilm(second.id, drives: (sources: [dir("B001")], destinations: []))
        XCTAssertEqual(form.items.map(\.name), ["A001", "B001"])
        XCTAssertEqual(form.destinations, ["/Volumes/LAST"])
        form.selectFilm(nil)
        XCTAssertEqual(form.items.map(\.name), ["A001"])
        XCTAssertNil(form.selectedFilmId)
    }

    private func followingForm() -> QuickCopyFormModel {
        var form = QuickCopyFormModel(items: [])
        let f = film(preset: nil)
        form.savedFilms = [f]
        form.selectFilm(f.id, drives: (sources: [dir("A001")], destinations: ["/Volumes/RAID"]))
        return form
    }

    func test_updateFilmDrives_addsNewDrives_keepsWhatTheUserTyped() {
        var form = followingForm()
        form.project = "Typed"
        form.day = "D9"
        XCTAssertTrue(form.updateFilmDrives((sources: [dir("A001"), dir("A002")],
                                             destinations: ["/Volumes/RAID", "/Volumes/RAID2"]), gone: []))
        XCTAssertEqual(form.items.map(\.name), ["A001", "A002"])
        XCTAssertEqual(form.destinations, ["/Volumes/RAID", "/Volumes/RAID2"])
        XCTAssertEqual(form.project, "Typed")
        XCTAssertEqual(form.day, "D9")
        XCTAssertFalse(form.updateFilmDrives((sources: [dir("A001"), dir("A002")],
                                              destinations: ["/Volumes/RAID", "/Volumes/RAID2"]), gone: []))
    }

    func test_updateFilmDrives_removedByUser_staysOutUntilPluggedInAgain() {
        var form = followingForm()
        let card = dir("A001")
        form.items = []
        XCTAssertFalse(form.updateFilmDrives((sources: [card], destinations: ["/Volumes/RAID"]), gone: []))
        XCTAssertTrue(form.items.isEmpty)
        _ = form.updateFilmDrives((sources: [], destinations: ["/Volumes/RAID"]), gone: [card.path])
        _ = form.updateFilmDrives((sources: [card], destinations: ["/Volumes/RAID"]), gone: [])
        XCTAssertEqual(form.items.map(\.name), ["A001"])
    }

    func test_updateFilmDrives_unpluggedCardLeaves_destinationAndUsersOwnCardStay() {
        var form = followingForm()
        let mine = dir("MINE")
        form.items.append(mine)
        XCTAssertTrue(form.updateFilmDrives((sources: [], destinations: []), gone: [dir("A001").path, mine.path]))
        XCTAssertEqual(form.items.map(\.name), ["MINE"])
        XCTAssertEqual(form.destinations, ["/Volumes/RAID"])
    }

    func test_movieDrives_neverAddThisWindowsDestinationAsSource() {
        var form = QuickCopyFormModel(items: [])
        form.destinations = ["/Volumes/CARD/SHUTTLE/TLF"]
        let f = film(preset: nil)
        form.savedFilms = [f]
        form.selectFilm(f.id, drives: (sources: [dir("SHUTTLE", .sound), dir("A001")], destinations: []))
        XCTAssertEqual(form.items.map(\.name), ["A001"])
    }

    // MARK: generic card names
    private func genericForm(_ names: [String], existing: [String] = []) -> QuickCopyFormModel {
        var form = QuickCopyFormModel(items: names.map { dir($0) })
        form.existingRollNames = { _ in existing }
        return form
    }

    func test_genericItem_folderMode_getsNumberedOverride_andRunRollNames() {
        var form = genericForm(["Untitled"])
        form.refreshGenericRollNames()
        XCTAssertEqual(form.rollNameOverrides["/Volumes/CARD/Untitled"], "Untitled_01")
        XCTAssertEqual(form.makeConfiguration().runRollNames, ["/Volumes/CARD/Untitled": "Untitled_01"])
    }

    func test_nonGenericItem_getsNoOverride() {
        var form = genericForm(["A001R2EC"])
        form.refreshGenericRollNames()
        XCTAssertTrue(form.rollNameOverrides.isEmpty)
        XCTAssertTrue(form.makeConfiguration().runRollNames.isEmpty)
    }

    func test_secondGenericItem_continuesTheNumbering() {
        var form = genericForm(["Untitled", "Untitled 1"])
        form.refreshGenericRollNames()
        XCTAssertEqual(form.rollNameOverrides["/Volumes/CARD/Untitled"], "Untitled_01")
        XCTAssertEqual(form.rollNameOverrides["/Volumes/CARD/Untitled 1"], "Untitled_02")
    }

    func test_existingFoldersOnDestination_areSkipped() {
        var form = genericForm(["Untitled"], existing: ["Untitled_01", "Untitled_02"])
        form.refreshGenericRollNames()
        XCTAssertEqual(form.rollNameOverrides["/Volumes/CARD/Untitled"], "Untitled_03")
    }

    func test_editedValue_survivesRefresh() {
        var form = genericForm(["Untitled"])
        form.refreshGenericRollNames()
        form.setRollNameOverride("Day1_CamA", for: "/Volumes/CARD/Untitled")
        form.refreshGenericRollNames()
        XCTAssertEqual(form.rollNameOverrides["/Volumes/CARD/Untitled"], "Day1_CamA")
    }

    func test_clearedValue_meansOriginalName_andStaysCleared() {
        var form = genericForm(["Untitled"])
        form.refreshGenericRollNames()
        form.setRollNameOverride("", for: "/Volumes/CARD/Untitled")
        form.refreshGenericRollNames()
        XCTAssertNil(form.rollNameOverrides["/Volumes/CARD/Untitled"])
        XCTAssertTrue(form.makeConfiguration().runRollNames.isEmpty)
    }

    func test_suggestionFollowsDestinationChanges() {
        var form = genericForm(["Untitled"])
        form.refreshGenericRollNames()
        form.existingRollNames = { _ in ["Untitled_01"] }
        form.refreshGenericRollNames()
        XCTAssertEqual(form.rollNameOverrides["/Volumes/CARD/Untitled"], "Untitled_02")
    }

    func test_contentsMode_raisesWarning_dismissStaysDismissed() {
        var form = genericForm(["Untitled"])
        form.copyFolderContents = true
        XCTAssertEqual(form.pendingGenericWarning?.name, "Untitled")
        form.dismissGenericWarning()
        XCTAssertNil(form.pendingGenericWarning)
        form.refreshGenericRollNames()
        XCTAssertNil(form.pendingGenericWarning)
        XCTAssertTrue(form.rollNameOverrides.isEmpty)
    }

    func test_contentsMode_accept_setsOverride() {
        var form = genericForm(["Untitled"])
        form.copyFolderContents = true
        form.acceptGenericWarning()
        XCTAssertEqual(form.rollNameOverrides["/Volumes/CARD/Untitled"], "Untitled_01")
        XCTAssertNil(form.pendingGenericWarning)
        XCTAssertEqual(form.rollFolderFieldValue(for: form.items[0]), "Untitled_01")
    }

    func test_togglingContentsOn_withGenericItemAndNoOverride_raisesWarning() {
        var form = genericForm(["Untitled"])
        XCTAssertNil(form.pendingGenericWarning)
        form.setCopyFolderContents(true)
        XCTAssertNotNil(form.pendingGenericWarning)
    }

    func test_contentsMode_doesNotWriteSuggestions() {
        var form = genericForm(["Untitled"])
        form.copyFolderContents = true
        form.refreshGenericRollNames()
        XCTAssertTrue(form.rollNameOverrides.isEmpty)
        XCTAssertNil(form.rollFolderFieldValue(for: form.items[0]))
    }

    func test_removedItem_dropsItsOverride() {
        var form = genericForm(["Untitled", "Untitled 1"])
        form.refreshGenericRollNames()
        form.items.removeAll { $0.name == "Untitled" }
        form.refreshGenericRollNames()
        XCTAssertEqual(form.rollNameOverrides, ["/Volumes/CARD/Untitled 1": "Untitled_01"])
    }

    func test_destinationsShortOfSpace_blocksOnlyDrivesTooSmall() {
        let caps: [String: (total: Int64?, available: Int64?)] = [
            "/Volumes/BIG": (total: 1_000, available: 600),
            "/Volumes/SMALL": (total: 1_000, available: 100),
            "/Volumes/HELD": (total: 1_000, available: 10),
            "/Volumes/UNKNOWN": (total: nil, available: nil),
        ]
        let short = QuickCopyFormModel.destinationsShortOfSpace(
            ["/Volumes/BIG", "/Volumes/SMALL", "/Volumes/HELD", "/Volumes/UNKNOWN"],
            totalBytes: 500, capacities: caps, holdsBackup: { $0 == "/Volumes/HELD" })
        XCTAssertEqual(short, ["/Volumes/SMALL"])

        XCTAssertEqual(QuickCopyFormModel.destinationsShortOfSpace(
            ["/Volumes/SMALL"], totalBytes: 0, capacities: caps, holdsBackup: { _ in false }), [],
            "sizes still being read: never block")
        XCTAssertEqual(QuickCopyFormModel.destinationsShortOfSpace(
            ["/Volumes/BIG"], totalBytes: 600, capacities: caps, holdsBackup: { _ in false }), [],
            "exactly enough space is enough")

        let blocker = QuickCopyFormModel.Blocker.notEnoughSpace(short)
        XCTAssertFalse(blocker.isNextStep)
        XCTAssertTrue(blocker.message.contains("SMALL"))
    }
}
