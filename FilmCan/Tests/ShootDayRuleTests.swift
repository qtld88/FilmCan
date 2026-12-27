import XCTest
@testable import FilmCan

/// When a new shoot day starts, and which day a card already copied keeps.
final class ShootDayRuleTests: XCTestCase {
    private typealias State = RollNumberingStore.ConfigState

    private func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        Calendar.current.date(from: DateComponents(year: 2030, month: 6, day: day, hour: hour, minute: minute))!
    }

    private func movie() -> BackupConfiguration {
        var movie = BackupConfiguration()
        movie.day = "Day01"
        movie.dayAutoAdvance = true
        return movie
    }

    private func state(first: Date, last: Date, day: String = "Day03") -> State {
        var state = State()
        state.currentDay = day
        state.dayStartedAt = first
        state.lastRunDate = last
        return state
    }

    private func day(_ state: State, at now: Date) -> String {
        ShootDayCounter.day(of: movie(), state: state, now: now)
    }

    func test_aNightShoot_staysOnItsDayPastMidnight() {
        let night = state(first: date(10, 20), last: date(10, 23, 30))
        XCTAssertEqual(day(night, at: date(11, 0, 30)), "Day03")
        XCTAssertEqual(day(night, at: date(11, 6)), "Day03")
    }

    func test_eightHoursWithoutACopy_needANewDate() {
        let evening = state(first: date(10, 14), last: date(10, 22))
        XCTAssertEqual(day(evening, at: date(11, 5, 59)), "Day03")
        XCTAssertEqual(day(evening, at: date(11, 6)), "Day04")
        let morning = state(first: date(10, 7), last: date(10, 9))
        XCTAssertEqual(day(morning, at: date(10, 18)), "Day03", "nine hours later, same date")
        // Started before midnight: the date changed since the day's first copy.
        let night = state(first: date(10, 21), last: date(11, 4))
        XCTAssertEqual(day(night, at: date(11, 13)), "Day04")
    }

    func test_twelveHoursWithoutACopy_areEnough() {
        let early = state(first: date(10, 1), last: date(10, 5))
        XCTAssertEqual(day(early, at: date(10, 16, 59)), "Day03")
        XCTAssertEqual(day(early, at: date(10, 17)), "Day04")
    }

    func test_aStateSavedByAnOlderVersion_isStillRead() throws {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let old = try decoder.decode(State.self, from: Data(#"{"assignments":{},"currentDay":"Day02","lastRunDate":"2030-06-10T20:00:00Z"}"#.utf8))
        XCTAssertNil(old.dayStartedAt)
        XCTAssertEqual(ShootDayCounter.day(of: movie(), state: old, now: old.lastRunDate!.addingTimeInterval(13 * 3600)), "Day03")
    }

    func test_aDayTypedOnceANewDayWasDue_isKeptUntilItsFirstCopy() {
        var typed = state(first: date(10, 8), last: date(10, 20))
        XCTAssertEqual(day(typed, at: date(11, 9)), "Day04")
        typed.type("Day07", at: date(11, 9))
        XCTAssertEqual(day(typed, at: date(11, 22)), "Day07", "first card thirteen hours later")
        typed.noteCopy(of: "Day07", at: date(11, 22))
        XCTAssertEqual(day(typed, at: date(11, 23)), "Day07")
        XCTAssertEqual(day(typed, at: date(12, 10, 1)), "Day08")
    }

    func test_aDayCorrectedDuringTheDay_doesNotMoveTheNextOne() {
        var typed = state(first: date(10, 18), last: date(10, 23))
        typed.type("Day02", at: date(11, 1))
        XCTAssertEqual(day(typed, at: date(11, 2)), "Day02")
        XCTAssertEqual(day(typed, at: date(11, 18)), "Day03")
    }

    func test_theFirstCopyOfADay_isRemembered() {
        var state = state(first: date(10, 8), last: date(10, 20))
        state.noteCopy(of: "Day04", at: date(11, 9))
        XCTAssertEqual(state.dayStartedAt, date(11, 9))
        state.noteCopy(of: "Day04", at: date(11, 15))
        XCTAssertEqual(state.dayStartedAt, date(11, 9))
        XCTAssertEqual(state.lastRunDate, date(11, 15))
    }

    // MARK: Cards already copied

    private func roll(_ id: UUID, day: String, clips: [String], name: String = "A001") -> CatalogRoll {
        CatalogRoll(configId: id, projectName: "P", shootDay: day, rollName: name, mediaKind: .camera,
                    sourceVolumeUUID: nil, sourcePath: "/Volumes/Untitled", firstBackedUp: Date(timeIntervalSince1970: 1_000),
                    files: [], copies: [], clipKeys: clips)
    }

    func test_cardsAlreadyCopied_keepTheirDay() {
        let id = UUID()
        let a = ["A.MOV|5000000|1"], b = ["B.MOV|5000000|2"], new = ["C.MOV|5000000|3"]
        let rolls = [roll(id, day: "Day02", clips: a), roll(id, day: "Day02", clips: b)]
        XCTAssertEqual(ShootDayCounter.dayAlreadyCopied(cards: [a, b], movie: id, named: "P", rolls: rolls), "Day02")
        XCTAssertNil(ShootDayCounter.dayAlreadyCopied(cards: [a, new], movie: id, named: "P", rolls: rolls))
        XCTAssertNil(ShootDayCounter.dayAlreadyCopied(cards: [a + new], movie: id, named: "P", rolls: rolls), "new clips on the card")
        XCTAssertNil(ShootDayCounter.dayAlreadyCopied(cards: [a, []], movie: id, named: "P", rolls: rolls), "a card without clips says nothing")
        XCTAssertNil(ShootDayCounter.dayAlreadyCopied(cards: [a], movie: UUID(), named: "Other", rolls: rolls))
        let twoDays = [roll(id, day: "Day02", clips: a), roll(id, day: "Day03", clips: b)]
        XCTAssertNil(ShootDayCounter.dayAlreadyCopied(cards: [a, b], movie: id, named: "P", rolls: twoDays))
        XCTAssertNil(ShootDayCounter.dayAlreadyCopied(cards: [a], movie: id, named: "P", rolls: [roll(id, day: "2030-06-10", clips: a)]),
                     "copied before the movie had shoot days")
    }

    // MARK: Two cards, one identifier

    func test_aCardSharingNoClipWithItsRoll_isAnotherCard() {
        let id = UUID()
        let rolls = [roll(id, day: "Day01", clips: ["A.MOV|5000000|1", "B.MOV|5000000|2"])]
        func isNew(_ clips: [String], _ name: String = "A001") -> Bool {
            RollNumberer.isAnotherCard(clips: clips, rollName: name, movie: id, named: "P", rolls: rolls)
        }
        XCTAssertTrue(isNew(["A.MOV|5000000|9"]), "same name, shot at another time")
        XCTAssertFalse(isNew(["B.MOV|5000000|2", "C.MOV|5000000|3"]))
        XCTAssertFalse(isNew([]), "no clip to compare")
        XCTAssertFalse(isNew(["Z.MOV|5000000|9"], "A002"), "nothing known of that roll")
    }

    func test_anotherCard_getsANewNumber_andTheOldOneStaysTaken() {
        var settings = RollNumbering(); settings.enabled = true
        func assign(_ known: [String: String], another: Bool) -> (names: [String: String], assignments: [String: String]) {
            RollNumberer.assign(sources: ["/Volumes/Untitled"], isDirectory: { _ in true }, kinds: [:], settings: settings,
                                existing: known, keyFor: { _ in "nouuid|" }, isAnotherCard: { _, _ in another },
                                signatureFor: { _ in nil })
        }
        let one = assign([:], another: false)
        XCTAssertEqual(one.names["/Volumes/Untitled"], "A001")
        XCTAssertEqual(assign(one.assignments, another: false).names["/Volumes/Untitled"], "A001")
        let two = assign(one.assignments, another: true)
        XCTAssertEqual(two.names["/Volumes/Untitled"], "A002")
        XCTAssertTrue(two.assignments.values.contains("A001"))
    }

    func test_aReusedCard_getsItsOwnRollInTheCatalog() {
        func reused(_ day: String, _ clip: String) -> CatalogRoll {
            var roll = roll(UUID(uuidString: "00000000-0000-0000-0000-000000000001")!, day: day, clips: ["\(clip)|5000000|1"], name: "Untitled_01")
            roll.sourceVolumeUUID = "CARD"
            roll.files = [CatalogFile(relPath: clip, size: 5_000_000)]
            roll.copies = [CatalogCopy(destVolumeUUID: "SSD", destVolumeName: "SSD", rollFolderPath: "/Volumes/SSD/\(day)/Untitled_01",
                                       verified: true, date: Date())]
            return roll
        }
        let one = reused("Day01", "A.MOV"), two = reused("Day02", "B.MOV")
        var grown = two
        grown.clipKeys = ["B.MOV|5000000|1", "C.MOV|5000000|2"]
        let merged = MediaCatalog.merge(grown, into: MediaCatalog.merge(two, into: [one]))
        XCTAssertEqual(merged.map(\.shootDay), ["Day01", "Day02"])
        XCTAssertEqual(merged.last?.clipKeys?.count, 2, "more clips on the same card stay with its roll")
        var unread = two
        unread.clipKeys = nil
        XCTAssertEqual(MediaCatalog.merge(unread, into: merged).count, 2, "clips not read: no new roll")
    }

    // MARK: Dates in names

    func test_dates_useTheUsualCalendar() {
        let day = date(24, 12)
        XCTAssertEqual(NameDate.formatter("yyyyMMdd").string(from: day), "20300624")
        XCTAssertEqual(NameDate.formatter("yyyyMMdd").calendar.identifier, .gregorian)
        XCTAssertEqual(NameDate.formatter("yyyyMMdd").locale.identifier, "en_US_POSIX")
        var preset = OrganizationPreset()
        preset.useFolderTemplate = true
        preset.folderTemplate = "{date}"
        XCTAssertEqual(OrganizationTemplate.resolve(preset: preset, sourcePath: "/x/A", destinationRoot: "/y", counter: 0, date: day).folderPath, "20300624")
    }

    func test_aLogWrittenAfterMidnight_goesToTheDayTheCopyStarted() {
        var config = BackupConfiguration()
        config.name = "P"; config.day = "Day01"
        let preset = OrganizationPreset.netflixIngest()
        let path = BackupLogWriter.plannedLogPath(config: config, destination: "/Volumes/D", sources: ["/Volumes/A001"],
                                                  preset: preset, date: date(10, 23, 50))
        XCTAssertTrue(path.hasPrefix("/Volumes/D/20300610_"), path)
    }

    // MARK: Unknown name parts

    func test_unknownNameParts_areFound() {
        XCTAssertEqual(OrganizationTemplate.unknownTokens(in: "{date}/{Day}/{cam}_{cam}/{movie}"), ["{Day}", "{cam}"])
        XCTAssertEqual(OrganizationTemplate.unknownTokens(in: "{date}/{source}/{filename}{ext}"), [])
        XCTAssertEqual(OrganizationTemplate.unknownTokens(in: "{date"), ["{date"])
    }

    // MARK: Checks on the names written

    func test_sameNames_looksAtTheNamesWritten() {
        let cards = ["/Volumes/Untitled", "/Volumes/Untitled 1"]
        XCTAssertNil(RunSubtitle.sameNames(["/a/DJI", "/b/DJI"], names: ["/a/DJI": "A001", "/b/DJI": "A002"]))
        XCTAssertNotNil(RunSubtitle.sameNames(["/a/DJI", "/b/DJI"], names: [:]))
        XCTAssertNotNil(RunSubtitle.sameNames(cards, names: [cards[0]: "A001", cards[1]: "A001"]))
    }

    func test_netflixFix_startsFromTheNamesWritten() {
        let fixes = NetflixNameValidator.fixedRollNames(sources: ["/v/A#01", "/v/B"], names: ["/v/A#01": "A001", "/v/B": "B#2"])
        XCTAssertNil(fixes["/v/A#01"])
        XCTAssertEqual(fixes["/v/B"], "B_2")
    }
}
