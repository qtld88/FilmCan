import XCTest
import PDFKit
@testable import FilmCan

/// The card's health verdict reaches history, the PDF report and notifications.
@MainActor
final class SourceHealthSurfaceTests: XCTestCase {

    private let card = "/Volumes/A001"

    private func health(_ body: (inout SourceHealth) -> Void) -> [String: SourceHealth] {
        var h = SourceHealth()
        body(&h)
        return [card: h]
    }

    // MARK: - SourceHealth fields

    func test_noteFile_cappedAndSorted_overflowFlagged() {
        var h = SourceHealth()
        for i in (0..<12).reversed() { h.note(file: "C\(String(format: "%02d", i)).MOV") }
        h.note(file: "C00.MOV")
        XCTAssertEqual(h.files.count, SourceHealth.maxListedFiles)
        XCTAssertTrue(h.moreFiles)
        XCTAssertEqual(h.files, h.files.sorted())
    }

    func test_disconnected_staysOutOfVerdict() {
        var h = SourceHealth()
        h.disconnected = true
        XCTAssertEqual(h.verdict, .good, "a pulled card is reported apart, never as worn or failing")
    }

    func test_sourceHealth_codableRoundTrip_andLegacyDecode() throws {
        var h = SourceHealth(retriedReads: 2, spotMismatches: 1)
        h.disconnected = true
        h.note(file: "CLIP/C001.MOV")
        let back = try JSONDecoder().decode(SourceHealth.self, from: JSONEncoder().encode(h))
        XCTAssertEqual(back, h)

        let legacy = #"{"retriedReads":1,"slowReads":0,"failedReads":0,"spotMismatches":0,"filesReadDifferently":0}"#
        let old = try JSONDecoder().decode(SourceHealth.self, from: Data(legacy.utf8))
        XCTAssertEqual(old.retriedReads, 1)
        XCTAssertFalse(old.disconnected)
        XCTAssertEqual(old.files, [])
    }

    func test_sourceReads_disconnect_setsFlag_notCounted() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("sh-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("C001.MOV")
        try Data(repeating: 1, count: 4096).write(to: file)
        let reads = SourceReads(policy: SourceReadPolicy(pauses: [0.01]), shouldCancel: nil,
                                attemptHook: { _, _, _ in throw POSIXError(.ENXIO) })
        reads.reset(roots: [dir.path])
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        do {
            _ = try await reads.readChunk(fd: handle.fileDescriptor, path: file.path, root: dir.path,
                                          offset: 0, count: 4096)
            XCTFail("a disconnected card throws")
        } catch {}
        let h = try XCTUnwrap(reads.snapshot[dir.path])
        XCTAssertTrue(h.disconnected)
        XCTAssertEqual(h.failedReads, 0)
        XCTAssertEqual(h.verdict, .good)
    }

    func test_sourceReads_retriedRead_listsTheFileRelativeToTheCard() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("sh-\(UUID().uuidString)")
        let sub = dir.appendingPathComponent("CLIP")
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = sub.appendingPathComponent("C001.MOV")
        try Data(repeating: 1, count: 4096).write(to: file)
        let reads = SourceReads(policy: SourceReadPolicy(pauses: [0.01]), shouldCancel: nil,
                                attemptHook: { _, _, attempt in if attempt == 1 { throw POSIXError(.EIO) } })
        reads.reset(roots: [dir.path])
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        _ = try await reads.readChunk(fd: handle.fileDescriptor, path: file.path, root: dir.path,
                                      offset: 0, count: 4096)
        XCTAssertEqual(reads.snapshot[dir.path]?.files, ["CLIP/C001.MOV"])
    }

    // MARK: - Wording

    func test_notices_goodCard_none() {
        XCTAssertEqual(SourceHealthNotice.notices(for: [card: SourceHealth()]), [])
        XCTAssertNil(SourceHealthNotice.messageLine(for: [card: SourceHealth()]))
    }

    func test_notices_suspect_wornCard_withCounters() throws {
        let n = try XCTUnwrap(SourceHealthNotice.notices(for: health {
            $0.retriedReads = 3; $0.slowReads = 1; $0.note(file: "C001.MOV")
        }).first)
        XCTAssertEqual(n.level, .worn)
        XCTAssertEqual(n.title, "Check card")
        XCTAssertEqual(n.card, "A001")
        XCTAssertTrue(n.sentence.contains("3 reads worked only after a retry"), n.sentence)
        XCTAssertTrue(n.sentence.contains("1 read took more than 5 seconds"), n.sentence)
        XCTAssertEqual(n.files, ["C001.MOV"])
    }

    /// Slow reads do not say which of the two is at fault.
    func test_notices_slowReads_doNotBlameTheCardAlone() throws {
        let n = try XCTUnwrap(SourceHealthNotice.notices(for: health { $0.slowReads = 9 }).first)
        XCTAssertEqual(n.sentence, "9 reads took more than 5 seconds. Every read worked in the end. "
                       + "The card or the card reader may be the cause. Try another reader to find out.")
    }

    func test_notices_unreliable_failingCard() throws {
        let n = try XCTUnwrap(SourceHealthNotice.notices(for: health {
            $0.retriedReads = 1; $0.spotMismatches = 2; $0.filesReadDifferently = 1; $0.failedReads = 1
        }).first)
        XCTAssertEqual(n.level, .failing)
        XCTAssertEqual(n.title, "Failing card")
        XCTAssertTrue(n.sentence.contains("1 file gave different data when read twice"), n.sentence)
        XCTAssertTrue(n.sentence.contains("2 pieces gave different data when read twice"), n.sentence)
        XCTAssertTrue(n.sentence.contains("1 read failed every try"), n.sentence)
        XCTAssertTrue(n.sentence.contains("Do not format this card"), n.sentence)
    }

    func test_notices_disconnectedOnly_saysDisconnected_neverGood() throws {
        let n = try XCTUnwrap(SourceHealthNotice.notices(for: health { $0.disconnected = true }).first)
        XCTAssertEqual(n.level, .disconnected)
        XCTAssertEqual(n.title, "Card disconnected")
    }

    func test_messageLine_namesVerdictAndCard() throws {
        let line = try XCTUnwrap(SourceHealthNotice.messageLine(for: health { $0.failedReads = 1 }))
        XCTAssertTrue(line.hasPrefix("Failing card A001"), line)
        XCTAssertEqual(SourceHealthNotice.worstVerdict(health { $0.slowReads = 3 }), .suspect)
    }

    // MARK: - History

    func test_explode_carriesSourceHealthToEveryDestination() {
        var fan = TransferResult(configurationName: "P", destination: "/d1", startTime: Date())
        fan.sourceHealth = health { $0.retriedReads = 1 }
        fan.destinationResults = [DestResult(destinationPath: "/d1", displayName: "d1"),
                                  DestResult(destinationPath: "/d2", displayName: "d2")]
        let exploded = TransferViewModel().explodeFanOutResult(fan, configName: "P")
        XCTAssertEqual(exploded.count, 2)
        XCTAssertTrue(exploded.allSatisfy { $0.sourceHealth[card]?.retriedReads == 1 })
    }

    func test_historyRecord_roundTrip_andLegacyEntryDecodes() throws {
        var r = TransferResult(configurationName: "P", destination: "/d1", startTime: Date())
        r.sourceHealth = health { $0.spotMismatches = 1 }
        let record = TransferResultRecord(from: r)
        XCTAssertEqual(record.sourceHealth[card]?.verdict, .unreliable)
        let back = try JSONDecoder().decode(TransferResultRecord.self, from: JSONEncoder().encode(record))
        XCTAssertEqual(back.sourceHealth, record.sourceHealth)

        let legacy = """
        {"id":"\(UUID().uuidString)","configName":"P","startedAt":0,"endedAt":1,"success":true,
         "sources":["/Volumes/A001"],"destinations":["/d1"],"hashRoots":[],
         "results":[{"destination":"/d1","success":true,"filesTransferred":1,"filesSkipped":0,
                     "bytesTransferred":10,"startTime":0}],
         "options":{"copyFolderContents":false,"runInParallel":false,"logEnabled":true}}
        """
        let entry = try JSONDecoder().decode(TransferHistoryEntry.self, from: Data(legacy.utf8))
        XCTAssertEqual(entry.results.first?.sourceHealth, [:])
    }

    // MARK: - Throw path

    func test_failedRunResult_keepsSourceHealth_inTheHistoryRecord() {
        let failed = TransferViewModel.failedRunResult(
            message: FanOutCopier.Error.sourceReadFailed("/Volumes/A001/C001.MOV").localizedDescription,
            configName: "P", destination: "/d1", startedAt: Date(),
            sourceHealth: health { $0.filesReadDifferently = 1 })
        XCTAssertFalse(failed.success)
        XCTAssertEqual(TransferResultRecord(from: failed).sourceHealth[card]?.verdict, .unreliable)
    }

    #if DEBUG
    func test_aClipThatReadsDifferently_theResultHasSourceHealth() async throws {
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory.appendingPathComponent("sh-throw-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: tmp) }
        let src = tmp.appendingPathComponent("A001"), dest = tmp.appendingPathComponent("d1")
        try fm.createDirectory(at: src, withIntermediateDirectories: true)
        try fm.createDirectory(at: dest, withIntermediateDirectories: true)
        var bytes = [UInt8](repeating: 0, count: 4 * 1024 * 1024)
        bytes.withUnsafeMutableBytes { arc4random_buf($0.baseAddress, $0.count) }
        try Data(bytes).write(to: src.appendingPathComponent("C001.MOV"))

        let service = CustomCopierService()
        let reads = ReadCounter()
        service._testAdjustConfig = { cfg in
            cfg.sourceReadPolicy = SourceReadPolicy(pauses: [0.01, 0.01, 0.01, 0.01])
            // Every read after the copy's first returns other bytes: the card lies.
            cfg._testSourceReadMutate = { _, offset, b in
                if offset == 0, reads.bump() > 1 { b[0] ^= 0xFF }
            }
        }
        let result = try await service.runCopyFanOut(
                sources: [src.path],
                fanOutDestinations: [DestWriter.Config(destPath: dest.path, displayName: "d1", verifyMode: .fast,
                                                       requiresFullFsync: false, chunkSize: nil)],
                configName: "P", organizationPreset: nil, copyFolderContents: false,
                duplicatePolicy: .skip, duplicateCounterTemplate: "_001", duplicateResolver: nil,
                verifyMode: .fast, dryRun: false, progressHandler: nil)
        XCTAssertFalse(result.success)
        XCTAssertEqual(result.sourceHealth[src.path]?.verdict, .unreliable)
        XCTAssertEqual(result.sourceHealth[src.path]?.files, ["C001.MOV"])
    }

    private func engineConfig(source: URL, dest: URL, verify: VerifyMode) -> FanOutCopier.Configuration {
        var cfg = FanOutCopier.Configuration(
            sources: [source.path],
            destinations: [DestWriter.Config(destPath: dest.path, displayName: "d1", verifyMode: verify,
                                             requiresFullFsync: false, chunkSize: nil)],
            verifyMode: verify, mhlBasePath: nil, dryRun: false, progressHandler: nil)
        cfg.sourceReadPolicy = SourceReadPolicy(pauses: [0.01, 0.01, 0.01, 0.01])
        return cfg
    }

    private func makeCard(_ size: Int) throws -> (URL, URL, URL) {
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory.appendingPathComponent("sh-engine-\(UUID().uuidString)")
        let src = tmp.appendingPathComponent("A001"), dest = tmp.appendingPathComponent("d1")
        try fm.createDirectory(at: src, withIntermediateDirectories: true)
        try fm.createDirectory(at: dest, withIntermediateDirectories: true)
        var bytes = [UInt8](repeating: 0, count: size)
        bytes.withUnsafeMutableBytes { arc4random_buf($0.baseAddress, $0.count) }
        try Data(bytes).write(to: src.appendingPathComponent("clip.mov"))
        return (tmp, src, dest)
    }

    func test_engine_paranoidSourceMismatch_countsAsFileReadDifferently() async throws {
        let (tmp, src, dest) = try makeCard(64 * 1024)
        defer { try? FileManager.default.removeItem(at: tmp) }
        var cfg = engineConfig(source: src, dest: dest, verify: .paranoid)
        cfg._testCorruptSourceRereadFileNames = ["clip.mov"]
        let copier = FanOutCopier(config: cfg)
        let results = try await copier.run()
        XCTAssertFalse(results[0].success)
        let h = try XCTUnwrap(copier.sourceHealth[src.path])
        XCTAssertEqual(h.filesReadDifferently, 1)
        XCTAssertEqual(h.files, ["clip.mov"])
        XCTAssertEqual(h.verdict, .unreliable)
    }

    func test_engine_pulledCard_flaggedDisconnected_notGood() async throws {
        let (tmp, src, dest) = try makeCard(40 * 1024 * 1024)
        defer { try? FileManager.default.removeItem(at: tmp) }
        var cfg = engineConfig(source: src, dest: dest, verify: .fast)
        cfg._testSourceReadAttempt = { path, offset, _ in
            if path.hasSuffix("clip.mov"), offset > 0 { throw POSIXError(.ENXIO) }
        }
        let copier = FanOutCopier(config: cfg)
        let results = try await copier.run()
        XCTAssertFalse(results.allSatisfy(\.success))
        let h = try XCTUnwrap(copier.sourceHealth[src.path])
        XCTAssertTrue(h.disconnected)
        XCTAssertEqual(SourceHealthNotice.notices(for: copier.sourceHealth).map(\.title), ["Card disconnected"])
    }
    #endif

    // MARK: - Re-read open failure

    func test_rereadOpenFails_cardGone_flaggedDisconnected() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("sh-gone-\(UUID().uuidString)")
        let reads = SourceReads(policy: SourceReadPolicy(pauses: [0.01]), shouldCancel: nil)
        reads.reset(roots: [root.path])
        do {
            _ = try await FanOutCopier.rereadHashDetached(
                url: root.appendingPathComponent("C001.MOV"), chunkSz: 4096, dropCache: false,
                sourceReads: reads, sourceRoot: root.path)
            XCTFail("a missing file cannot be re-read")
        } catch {}
        let h = try XCTUnwrap(reads.snapshot[root.path])
        XCTAssertTrue(h.disconnected)
        XCTAssertEqual(h.failedReads, 0)
    }

    func test_rereadOpenFails_cardStillThere_countsFailedRead() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("sh-open-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let reads = SourceReads(policy: SourceReadPolicy(pauses: [0.01]), shouldCancel: nil)
        reads.reset(roots: [root.path])
        do {
            _ = try await FanOutCopier.rereadHashDetached(
                url: root.appendingPathComponent("C001.MOV"), chunkSz: 4096, dropCache: false,
                sourceReads: reads, sourceRoot: root.path)
            XCTFail("a missing file cannot be re-read")
        } catch {}
        let h = try XCTUnwrap(reads.snapshot[root.path])
        XCTAssertFalse(h.disconnected)
        XCTAssertEqual(h.failedReads, 1)
        XCTAssertEqual(h.files, ["C001.MOV"])
    }

    func test_engine_sourceMissingAtStart_flaggedDisconnected() async throws {
        let (tmp, src, dest) = try makeCard(1024)
        defer { try? FileManager.default.removeItem(at: tmp) }
        try FileManager.default.removeItem(at: src)
        let copier = FanOutCopier(config: engineConfig(source: src, dest: dest, verify: .fast))
        do {
            _ = try await copier.run()
            XCTFail("a missing source stops the run")
        } catch FanOutCopier.Error.sourceNotFound {}
        XCTAssertEqual(copier.sourceHealth[src.path]?.disconnected, true)
    }

    #if DEBUG
    /// The source moved between the copy and the Paranoid re-read: a change during
    /// the copy, not the card reading differently.
    func test_engine_paranoidMismatch_sourceChanged_notCountedAgainstCard() async throws {
        let (tmp, src, dest) = try makeCard(64 * 1024)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let clip = src.appendingPathComponent("clip.mov").path
        var cfg = engineConfig(source: src, dest: dest, verify: .paranoid)
        cfg._testCorruptSourceRereadFileNames = ["clip.mov"]
        let reads = ReadCounter()
        cfg._testSourceReadAttempt = { path, offset, _ in
            guard path.hasSuffix("clip.mov"), offset == 0, reads.bump() == 2 else { return }
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -3600)],
                                                  ofItemAtPath: clip)
        }
        let copier = FanOutCopier(config: cfg)
        do { _ = try await copier.run() } catch {}
        XCTAssertEqual(copier.sourceHealth[src.path]?.filesReadDifferently, 0)
        XCTAssertEqual(copier.sourceHealth[src.path]?.verdict, .good)
    }
    #endif

    // MARK: - Destination card in the app

    /// The card's trouble is said once, on the card it is about, not on every drive.
    func test_cardHealth_isShownOnTheSource_notOnTheDrives() {
        func result(_ dest: String, _ change: (inout SourceHealth) -> Void) -> TransferResult {
            var r = TransferResult(configurationName: "P", destination: dest, startTime: Date())
            r.warningMessage = "Manifest not sealed."
            r.sourceHealth = health(change)
            return r
        }
        let vm = TransferViewModel()
        XCTAssertTrue(vm.sourceNotices(for: nil).isEmpty)
        vm.results = [result("/d1") { $0.slowReads = 3 }, result("/d2") { $0.filesReadDifferently = 1 }]

        for r in vm.results {
            XCTAssertEqual(TransferViewModel.DestinationPresentation.warningText(for: r), "Manifest not sealed.")
            let text = QuickCopyResultText.of(r, verification: .fast, unreadableNote: nil)
            XCTAssertEqual(text.lines.map(\.text), ["Manifest not sealed."])
        }
        XCTAssertEqual(vm.sourceNotices(for: nil).mapValues(\.title), [card: "Failing card"], "the most serious one")
    }

    // MARK: - Report

    func test_report_failingCardBlock_unreliable_noneWhenGood() throws {
        var r = TransferResult(configurationName: "P", destination: "/d1", startTime: Date())
        var config = BackupConfiguration()
        config.name = "P"
        XCTAssertEqual(BackupReport.build(result: r, config: config, appVersion: "1").sourceHealthNotices, [])

        r.sourceHealth = health { $0.spotMismatches = 1 }
        let report = BackupReport.build(result: r, config: config, appVersion: "1")
        XCTAssertEqual(report.sourceHealthNotices.map(\.title), ["Failing card"])

        r.sourceHealth = health { $0.slowReads = 3 }
        XCTAssertEqual(BackupReport.build(result: r, config: config, appVersion: "1")
            .sourceHealthNotices.map(\.title), ["Check card"])
    }

    func test_report_rendersTheBlock() throws {
        var r = TransferResult(configurationName: "P", destination: "/d1", startTime: Date())
        r.sourceHealth = health { $0.filesReadDifferently = 1; $0.note(file: "C001.MOV") }
        var config = BackupConfiguration()
        config.name = "P"
        let report = BackupReport.build(result: r, config: config, appVersion: "1")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("sh-\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        try BackupReportWriter.render(report, thumbnails: [:], durations: [:], to: url)
        let text = try XCTUnwrap(PDFDocument(url: url)?.string)
        XCTAssertTrue(text.contains("Failing card"), text)
        XCTAssertTrue(text.contains("C001.MOV"), text)
    }

    func test_report_longBlock_isNotClipped() throws {
        // No underscores: PDF text extraction drops the glyph order around them.
        let files = (0..<12).map { "PRIVATE/M4ROOT/CLIP/LONGFOLDERNAME\($0)/C00\($0)AVERYLONGCLIPNAMEFORTESTING.MXF" }
        var r = TransferResult(configurationName: "P", destination: "/d1", startTime: Date())
        r.sourceHealth = health { h in
            h.retriedReads = 12; h.slowReads = 3; h.failedReads = 2; h.spotMismatches = 5
            h.filesReadDifferently = 4; h.disconnected = true
            files.forEach { h.note(file: $0) }
        }
        var config = BackupConfiguration()
        config.name = "P"
        let report = BackupReport.build(result: r, config: config, appVersion: "1")
        let last = try XCTUnwrap(report.sourceHealthNotices.first?.files.last)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("sh-\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        try BackupReportWriter.render(report, thumbnails: [:], durations: [:], to: url)
        let text = try XCTUnwrap(PDFDocument(url: url)?.string).replacingOccurrences(of: "\n", with: "")
        XCTAssertTrue(text.contains("also disconnected"), text)
        XCTAssertTrue(text.contains("Do not format"), text)
        XCTAssertTrue(text.contains((last as NSString).lastPathComponent), text)
        XCTAssertTrue(text.contains("and more"), text)
    }

    func test_report_manyCardBlocks_breakOntoNextPage() throws {
        var r = TransferResult(configurationName: "P", destination: "/d1", startTime: Date())
        for i in 0..<20 {
            var h = SourceHealth(filesReadDifferently: 1)
            (0..<10).forEach { h.note(file: "CLIP/C\(i)X\($0)LONGCLIPNAME.MXF") }
            r.sourceHealth["/Volumes/CARD\(String(format: "%02d", i))"] = h
        }
        var config = BackupConfiguration()
        config.name = "P"
        let report = BackupReport.build(result: r, config: config, appVersion: "1")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("sh-\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        try BackupReportWriter.render(report, thumbnails: [:], durations: [:], to: url)
        let doc = try XCTUnwrap(PDFDocument(url: url))
        XCTAssertGreaterThan(doc.pageCount, 1)
        XCTAssertTrue((doc.string ?? "").contains("CARD19"))
    }

    // MARK: - Notifications

    private var settings: NotificationSettings {
        NotificationSettings(notifyOnComplete: true, notifyOnError: true, ntfyEnabled: true, ntfyURL: "x",
                             ntfyTitleTemplate: "", ntfyMessageTemplate: "{movie} done",
                             webhookEnabled: false, webhookURL: "", webhookIncludeFullPaths: false)
    }

    func test_destinationSummary_mentionsVerdict_evenWithCustomTemplate() {
        var config = BackupConfiguration()
        config.name = "P"
        var r = TransferResult(configurationName: "P", destination: "/d1", startTime: Date(), endTime: Date())
        r.sourceHealth = health { $0.retriedReads = 1 }
        let s = NotificationSummaryBuilder.destinationSummary(
            sources: [card], config: config, result: r, totalFiles: 1, totalBytes: 1, settings: settings)
        XCTAssertTrue(s.body.contains("Check card A001"), s.body)
        XCTAssertTrue(s.messageBody.contains("Check card A001"), s.messageBody)
        XCTAssertTrue(s.fields["{cardHealth}"]?.contains("Check card") == true)

        r.sourceHealth = [card: SourceHealth()]
        let clean = NotificationSummaryBuilder.destinationSummary(
            sources: [card], config: config, result: r, totalFiles: 1, totalBytes: 1, settings: settings)
        XCTAssertFalse(clean.body.contains("card A001"))
        XCTAssertEqual(clean.messageBody, "P done")
    }

    func test_aggregatedMessage_mentionsVerdict() {
        var config = BackupConfiguration()
        config.name = "P"
        var r = TransferResult(configurationName: "P", destination: "/d1", startTime: Date(), success: false)
        r.sourceHealth = health { $0.filesReadDifferently = 1 }
        let msg = NotificationDispatcher.aggregatedMessage(sources: [card], config: config, results: [r])
        XCTAssertTrue(msg.body.contains("Failing card A001"), msg.body)
        XCTAssertEqual(msg.verdict, "unreliable")

        r.sourceHealth = health { $0.disconnected = true }
        let pulled = NotificationDispatcher.aggregatedMessage(sources: [card], config: config, results: [r])
        XCTAssertEqual(pulled.verdict, "disconnected", "a pulled card is never sent as good")
        XCTAssertEqual(SourceHealthNotice.label(for: [card: SourceHealth()]), "good")
    }

    // MARK: - Card history disagreement is an error

    private let disagreement = "A001: the card's own ASC MHL history (its ascmhl folder) was not continued: it records another checksum than FilmCan read from the card for 1 file(s): C002.MOV."

    func test_explode_historyError_isAlert_notWarning() {
        var dr = DestResult(destinationPath: "/d1", displayName: "d1", success: true)
        dr.historyErrors = [disagreement]
        dr.historyNotes = ["harmless"]
        var fan = TransferResult(configurationName: "P", destination: "/d1", startTime: Date())
        fan.destinationResults = [dr]
        let r = TransferViewModel().explodeFanOutResult(fan, configName: "P")[0]
        XCTAssertEqual(r.alertMessage, disagreement)
        XCTAssertEqual(r.warningMessage, "harmless")
        XCTAssertTrue(r.success, "display severity only")
        let rec = TransferResultRecord(from: r)
        let back = try? JSONDecoder().decode(TransferResultRecord.self, from: JSONEncoder().encode(rec))
        XCTAssertEqual(back?.alertMessage, disagreement)
    }

    func test_destinationPresentation_alertSeparateFromWarning() {
        var r = TransferResult(configurationName: "P", destination: "/d1", startTime: Date())
        r.alertMessage = disagreement
        r.warningMessage = "harmless"
        XCTAssertEqual(TransferViewModel.DestinationPresentation.alertText(for: r), disagreement)
        XCTAssertFalse(TransferViewModel.DestinationPresentation.warningText(for: r)?.contains("C002") ?? false)
    }

    func test_report_alert_isDrawn() throws {
        var r = TransferResult(configurationName: "P", destination: "/d1", startTime: Date())
        r.alertMessage = disagreement
        var config = BackupConfiguration()
        config.name = "P"
        let report = BackupReport.build(result: r, config: config, appVersion: "1")
        XCTAssertEqual(report.alert, disagreement)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("al-\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        try BackupReportWriter.render(report, thumbnails: [:], durations: [:], to: url)
        let text = try XCTUnwrap(PDFDocument(url: url)?.string).replacingOccurrences(of: "\n", with: " ")
        XCTAssertTrue(text.contains("C002.MOV"), text)
    }

    func test_notifications_alwaysSayTheDisagreement() {
        var config = BackupConfiguration()
        config.name = "P"
        var r = TransferResult(configurationName: "P", destination: "/d1", startTime: Date(), endTime: Date())
        r.alertMessage = disagreement
        let s = NotificationSummaryBuilder.destinationSummary(
            sources: [card], config: config, result: r, totalFiles: 1, totalBytes: 1, settings: settings)
        XCTAssertTrue(s.body.contains("C002.MOV"), s.body)
        XCTAssertTrue(s.messageBody.contains("C002.MOV"), s.messageBody)
        let msg = NotificationDispatcher.aggregatedMessage(sources: [card], config: config, results: [r])
        XCTAssertTrue(msg.body.contains("C002.MOV"), msg.body)
    }
}

private final class ReadCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var n = 0
    func bump() -> Int { lock.lock(); defer { lock.unlock() }; n += 1; return n }
}
