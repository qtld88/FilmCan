import XCTest
@testable import FilmCan

/// Thread-safe flag for driving `FanOutCopier.Configuration.shouldCancel`.
private final class CardHistoryStopFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var stopped = false
    func set() { lock.lock(); stopped = true; lock.unlock() }
    func get() -> Bool { lock.lock(); defer { lock.unlock() }; return stopped }
}

/// A source root that already carries an `ascmhl/` history (a card offloaded before,
/// a shuttle drive): the history is never copied as media, and when it can be trusted
/// it is continued at each destination. Real files in temp folders, no mocks.
final class CardHistoryTests: XCTestCase {

    private var tmp: URL!
    private let fm = FileManager.default

    override func setUpWithError() throws {
        let raw = fm.temporaryDirectory.appendingPathComponent("cardhistory-\(UUID().uuidString)")
        try fm.createDirectory(at: raw, withIntermediateDirectories: true)
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        tmp = realpath(raw.path, &buffer) != nil ? URL(fileURLWithPath: String(cString: buffer)) : raw
    }

    override func tearDownWithError() throws {
        try? fm.removeItem(at: tmp)
    }

    // MARK: Helpers

    private func randomData(_ n: Int) -> Data {
        Data((0..<n).map { _ in UInt8.random(in: 0...255) })
    }

    private func dir(_ rel: String) throws -> URL {
        let url = tmp.appendingPathComponent(rel)
        try fm.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func write(_ data: Data, _ url: URL) throws {
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url)
    }

    private func config(sources: [URL], dests: [URL], preset: OrganizationPreset? = nil,
                        copyFolderContents: Bool = false) -> FanOutCopier.Configuration {
        var c = FanOutCopier.Configuration(
            sources: sources.map(\.path),
            destinations: dests.map {
                DestWriter.Config(destPath: $0.path, displayName: $0.lastPathComponent,
                                  verifyMode: .fast, requiresFullFsync: false, chunkSize: 32768)
            },
            verifyMode: .fast, mhlBasePath: nil, dryRun: false, progressHandler: nil)
        c.organizationPreset = preset
        c.copyFolderContents = copyFolderContents
        return c
    }

    private func xxh(_ url: URL) throws -> String {
        try XCTUnwrap(Hashing.hash(for: url, algorithm: .xxh128))
    }

    /// The reference card: one generation written by the reference `ascmhl` tool.
    private func referenceCard(_ name: String = "CARD") throws -> URL {
        let card = try dir(name)
        try write(ReferenceCardFixture.clipA, card.appendingPathComponent("Clips/A.mov"))
        try write(ReferenceCardFixture.clipB, card.appendingPathComponent("B.wav"))
        try write(Data(ReferenceCardFixture.generation.utf8),
                  card.appendingPathComponent("ascmhl/\(ReferenceCardFixture.generationName)"))
        try write(Data(ReferenceCardFixture.chain.utf8),
                  card.appendingPathComponent("ascmhl/ascmhl_chain.xml"))
        return card
    }

    /// A card whose `ascmhl/` holds `generations` sealed FilmCan generations, each
    /// listing every media file with its real xxh128.
    @discardableResult
    private func filmCanCard(_ name: String, files: [String: Data], generations: Int = 2,
                             override: [String: String] = [:]) async throws -> URL {
        let card = try dir(name)
        for (rel, data) in files { try write(data, card.appendingPathComponent(rel)) }
        let asc = card.appendingPathComponent("ascmhl")
        for _ in 0..<generations {
            let w = try ASCMHLWriter(ascmhlDir: asc, rollName: name)
            for rel in files.keys.sorted() {
                let url = card.appendingPathComponent(rel)
                let modified = try fm.attributesOfItem(atPath: url.path)[.modificationDate] as? Date
                try await w.append(relPath: rel, size: Int64(files[rel]!.count),
                                   hash: override[rel] ?? xxh(url),
                                   mtime: modified.map { Int64($0.timeIntervalSince1970) })
            }
            try await w.seal()
        }
        return card
    }

    private func refs(_ ascDir: URL) throws -> [ASCMHLChain.Ref] {
        try ASCMHLChain.readStrict(ascmhlDir: ascDir)
    }

    /// Every chained generation is on disk, its bytes match the chain's C4, and it reads.
    private func assertChainConsistent(_ ascDir: URL, file: StaticString = #filePath, line: UInt = #line) throws {
        let chain = try refs(ascDir)
        XCTAssertEqual(chain.map(\.seq), Array(1...max(1, chain.count)).prefix(chain.count).map { $0 },
                       "sequence numbers run 1…N", file: file, line: line)
        for r in chain {
            let data = try Data(contentsOf: ascDir.appendingPathComponent(r.path))
            XCTAssertEqual(C4Hash.id(of: data), r.c4, "C4 of \(r.path)", file: file, line: line)
            XCTAssertNoThrow(try ASCMHLReader.read(url: ascDir.appendingPathComponent(r.path)),
                             file: file, line: line)
        }
        let onDisk = ASCMHLChain.manifestFilesOnDisk(ascmhlDir: ascDir).map { $0.url.lastPathComponent }
        XCTAssertEqual(Set(onDisk), Set(chain.map(\.path)), "no stray generation", file: file, line: line)
    }

    private func entries(_ ascDir: URL, _ name: String) throws -> [ASCMHLReader.Entry] {
        try ASCMHLReader.read(url: ascDir.appendingPathComponent(name))
    }

    // MARK: 1. History continued

    /// The reference tool's card: its generation and chain land in the roll's
    /// `ascmhl/`, FilmCan's generation follows as number 2, and nothing of `ascmhl/`
    /// is copied, hashed or planned as media.
    func test_referenceCard_historyIsContinued_notCopiedAsMedia() async throws {
        let card = try referenceCard()
        let dest = try dir("dest")
        XCTAssertEqual(C4Hash.id(of: Data(ReferenceCardFixture.generation.utf8)),
                       "c44tbUadNRMsVcUwrT34G89mUeHQAM75YEmJUhnoBfbSmL6i1h5bCF8KwdjcvV5LeN7syEhJV5wKZzRCMmY9MNHrnk",
                       "FilmCan's C4 agrees with the reference tool's")
        let copier = FanOutCopier(config: config(sources: [card], dests: [dest]))
        let results = try await copier.run()
        let r = try XCTUnwrap(results.first)
        XCTAssertTrue(r.success)
        XCTAssertEqual(r.historyNotes, [], "a trusted history needs no warning")
        XCTAssertEqual(r.filesTransferred, 2, "only the media")

        let plan = await copier.runPlan
        XCTAssertEqual(Set(plan.files.map(\.relPath)), ["Clips/A.mov", "B.wav"])

        let asc = dest.appendingPathComponent("CARD/ascmhl")
        let chain = try refs(asc)
        XCTAssertEqual(chain.map(\.seq), [1, 2])
        XCTAssertEqual(chain.first?.path, ReferenceCardFixture.generationName)
        XCTAssertEqual(try Data(contentsOf: asc.appendingPathComponent(ReferenceCardFixture.generationName)),
                       Data(ReferenceCardFixture.generation.utf8), "the card's generation, byte for byte")
        try assertChainConsistent(asc)
        let ours = try entries(asc, chain[1].path)
        XCTAssertEqual(Set(ours.map(\.relPath)), ["Clips/A.mov", "B.wav"], "our generation lists only media")
        XCTAssertTrue(chain[1].path.hasPrefix("0002_"))
    }

    /// A card with two FilmCan generations: continued as 1, 2 + ours 3; a second run
    /// skips every clip on our generation and adds no generation number twice.
    func test_twoGenerationCard_continued_andResumeSkipsMediaOnly() async throws {
        let card = try await filmCanCard("A001", files: ["C001.MOV": randomData(4096), "SUB/C002.MOV": randomData(2048)])
        let dest = try dir("dest")
        let cfg = config(sources: [card], dests: [dest])
        let first = try await FanOutCopier(config: cfg).run()
        XCTAssertEqual(first.first?.success, true)
        XCTAssertEqual(first.first?.historyNotes, [])
        let asc = dest.appendingPathComponent("A001/ascmhl")
        XCTAssertEqual(try refs(asc).map(\.seq), [1, 2, 3])
        try assertChainConsistent(asc)

        let second = try await FanOutCopier(config: cfg).run()
        XCTAssertEqual(second.first?.success, true)
        XCTAssertEqual(second.first?.filesSkipped, 2)
        XCTAssertEqual(second.first?.filesTransferred, 0)
        try assertChainConsistent(asc)
        let latest = try XCTUnwrap(ASCMHLChain.latestManifestPath(ascmhlDir: asc))
        XCTAssertEqual(Set(try entries(asc, latest).map(\.relPath)), ["C001.MOV", "SUB/C002.MOV"])
    }

    // MARK: 2. Proof

    /// Our generation damaged: resume must not fall back to a card generation and
    /// trust the card's hashes as proof that the destination files are good.
    func test_proof_cardGenerationNeverProvesResume() async throws {
        let card = try await filmCanCard("A001", files: ["C001.MOV": randomData(4096), "C002.MOV": randomData(4096)])
        let dest = try dir("dest")
        let cfg = config(sources: [card], dests: [dest])
        _ = try await FanOutCopier(config: cfg).run()
        let asc = dest.appendingPathComponent("A001/ascmhl")
        let ours = try XCTUnwrap(try refs(asc).last)
        XCTAssertEqual(ours.seq, 3)
        try Data("not xml".utf8).write(to: asc.appendingPathComponent(ours.path))

        let second = try await FanOutCopier(config: cfg).run()
        let r = try XCTUnwrap(second.first)
        XCTAssertEqual(r.filesSkipped, 0, "a card generation is no proof")
        XCTAssertEqual(r.verifiedSourcePaths.count, 2, "proof comes from this run's copies only")
    }

    /// A run stopped before its seal imports nothing: the destination holds only our
    /// partial, numbered above the card's generations. The next run copies what the
    /// partial does not prove, then imports the card history once.
    func test_proof_and_numbering_interruptedRunImportsNothing() async throws {
        var files: [String: Data] = [:]
        for i in 1...6 { files[String(format: "C%03d.MOV", i)] = randomData(256 * 1024) }
        let card = try await filmCanCard("A001", files: files)
        let dest = try dir("dest")
        let flag = CardHistoryStopFlag()
        var cfg = config(sources: [card], dests: [dest])
        cfg.progressHandler = { prog in if prog.verifyBytesCompleted >= 256 * 1024 { flag.set() } }
        cfg.shouldCancel = { flag.get() }
        let stopped = try await FanOutCopier(config: cfg).run()
        XCTAssertEqual(stopped.first?.success, false)

        let asc = dest.appendingPathComponent("A001/ascmhl")
        let onDisk = ASCMHLChain.manifestFilesOnDisk(ascmhlDir: asc)
        XCTAssertEqual(onDisk.count, 1, "only our partial, no card generation")
        XCTAssertEqual(onDisk.first?.seq, 3, "numbered after the card's highest (2)")
        XCTAssertEqual(try refs(asc), [], "a partial is never chained")
        let partialNames = Set(try entries(asc, onDisk[0].url.lastPathComponent).map(\.relPath))
        XCTAssertFalse(partialNames.isEmpty)

        let resumed = try await FanOutCopier(config: config(sources: [card], dests: [dest])).run()
        let r = try XCTUnwrap(resumed.first)
        XCTAssertTrue(r.success)
        XCTAssertEqual(r.filesSkipped, partialNames.count, "only what our partial proves is skipped")
        XCTAssertEqual(r.historyNotes, [])
        XCTAssertEqual(try refs(asc).map(\.seq), [1, 2, 3])
        try assertChainConsistent(asc)
    }

    // MARK: 3. Layout

    /// "Copy folder contents" pours the card into the destination root: the card's
    /// paths no longer resolve under the roll folder. No import, a warning, and the
    /// history is still never copied as media.
    func test_layout_copyFolderContents_doesNotImport_andWarns() async throws {
        let card = try referenceCard()
        let dest = try dir("dest")
        let results = try await FanOutCopier(config: config(sources: [card], dests: [dest],
                                                            copyFolderContents: true)).run()
        let r = try XCTUnwrap(results.first)
        XCTAssertTrue(r.success)
        XCTAssertEqual(r.historyNotes.count, 2, "why it was refused, then where it was kept")
        XCTAssertFalse(fm.fileExists(atPath: dest.appendingPathComponent("ascmhl/\(ReferenceCardFixture.generationName)").path))
        XCTAssertFalse(fm.fileExists(atPath: dest.appendingPathComponent("CARD/ascmhl/\(ReferenceCardFixture.generationName)").path))
        XCTAssertTrue(fm.fileExists(atPath: dest.appendingPathComponent("Clips/A.mov").path))
    }

    /// The Netflix layout nests the roll under day/Camera_Media/format but keeps the
    /// card's tree 1:1 below the roll folder: the history is continued there.
    func test_layout_netflix_isOneToOne_andImports() async throws {
        let card = try referenceCard("A001")
        let dest = try dir("dest")
        var cfg = config(sources: [card], dests: [dest], preset: OrganizationPreset.netflixIngest())
        cfg.shootMetadata = ShootMetadata(episode: "EP01", day: "D01", unit: "MU", cameraFormat: "ALEXA")
        let copier = FanOutCopier(config: cfg)
        let rs = try await copier.run()
        let r = try XCTUnwrap(rs.first)
        XCTAssertTrue(r.success)
        XCTAssertEqual(r.historyNotes, [])
        let roll = try XCTUnwrap(r.rollFolders[card.path])
        let asc = URL(fileURLWithPath: roll).appendingPathComponent("ascmhl")
        XCTAssertEqual(try refs(asc).map(\.seq), [1, 2])
        try assertChainConsistent(asc)
        XCTAssertTrue(fm.fileExists(atPath: URL(fileURLWithPath: roll).appendingPathComponent("Clips/A.mov").path))
    }

    /// A file the card's history lists but the run leaves out (exclude pattern): the
    /// continued history would describe a file that is not there. No import.
    func test_layout_excludedListedFile_doesNotImport() async throws {
        let card = try referenceCard()
        let dest = try dir("dest")
        var preset = OrganizationPreset()
        preset.excludePatterns = ["B.wav"]
        let rs = try await FanOutCopier(config: config(sources: [card], dests: [dest], preset: preset)).run()
        let r = try XCTUnwrap(rs.first)
        XCTAssertTrue(r.success)
        XCTAssertEqual(r.historyNotes.count, 2, "why it was refused, then where it was kept")
        let asc = dest.appendingPathComponent("CARD/ascmhl")
        XCTAssertEqual(try refs(asc).map(\.seq), [1], "our generation only, no card generation")
        XCTAssertEqual(Set(try entries(asc, try refs(asc)[0].path).map(\.relPath)), ["Clips/A.mov"])
    }

    // MARK: 4. The card's hash disagrees

    /// The card's history records another xxh128 than FilmCan reads now: the copy is
    /// still verified against the source, but the history is not continued and the
    /// run says which file disagrees.
    func test_cardHashDisagrees_warns_andDoesNotImport() async throws {
        let card = try await filmCanCard("A001", files: ["C001.MOV": randomData(4096), "C002.MOV": randomData(4096)],
                                         generations: 1,
                                         override: ["C002.MOV": String(repeating: "0", count: 32)])
        let dest = try dir("dest")
        let rs = try await FanOutCopier(config: config(sources: [card], dests: [dest])).run()
        let r = try XCTUnwrap(rs.first)
        XCTAssertTrue(r.success, "the copy itself is verified by FilmCan")
        XCTAssertEqual(r.historyErrors.count, 1, "a disagreement is an error, not a harmless note")
        XCTAssertTrue(r.historyErrors.first?.contains("C002.MOV") == true)
        XCTAssertEqual(r.historyNotes.count, 1, "only where the refused history was kept")
        XCTAssertFalse(r.historyNotes.contains { $0.contains("C002.MOV") })
        let asc = dest.appendingPathComponent("A001/ascmhl")
        let chain = try refs(asc)
        XCTAssertEqual(chain.map(\.seq), [1], "our generation takes its own number, no hole")
        XCTAssertEqual(r.mhlPath, asc.appendingPathComponent(chain[0].path).path, "the result points at the final file")
        XCTAssertEqual(r.mhlPaths, [asc.appendingPathComponent(chain[0].path).path])
        try assertChainConsistent(asc)
        // Our generation may share the card generation's name (same roll, same second):
        // what matters is that only ours is there, and it is FilmCan's own list.
        XCTAssertEqual(ASCMHLChain.manifestFilesOnDisk(ascmhlDir: asc).map(\.url.lastPathComponent), [chain[0].path])
        let cardGen = try XCTUnwrap(ASCMHLChain.manifestFilesOnDisk(ascmhlDir: card.appendingPathComponent("ascmhl")).first)
        XCTAssertNotEqual(try Data(contentsOf: asc.appendingPathComponent(chain[0].path)), try Data(contentsOf: cardGen.url))
    }

    /// A refusal that is not a disagreement (a listed file not in the hash list) stays
    /// a warning.
    func test_listedFileMissing_isWarningNotError() async throws {
        let card = try referenceCard()
        let history = try loadedHistory(card)
        let asc = try dir("dest/CARD").appendingPathComponent("ascmhl")
        let w = try ASCMHLWriter(ascmhlDir: asc, rollName: "CARD",
                                 cardHistory: CardHistoryImport(history: history, alreadyImported: false))
        try await w.append(relPath: "B.wav", size: 7, hash: try xxh(card.appendingPathComponent("B.wav")), mtime: nil)
        try await w.seal()
        let found = await w.cardHistoryNote()
        XCTAssertEqual(found?.disagrees, false)
    }

    /// A history with only md5 for a clip cannot be checked (FilmCan hashes xxh128):
    /// not continued, with a warning.
    func test_md5OnlyHistory_isNotImported() throws {
        let card = try dir("CARD")
        try write(Data("hello".utf8), card.appendingPathComponent("A.mov"))
        let gen = """
            <?xml version="1.0" encoding="UTF-8"?>
            <hashlist version="2.0" xmlns="urn:ASC:MHL:v2.0">
              <creatorinfo><creationdate>2026-01-01T00:00:00+00:00</creationdate><hostname>h</hostname><tool version="1">other</tool></creatorinfo>
              <hashes><hash><path size="5">A.mov</path><md5 action="original" hashdate="2026-01-01T00:00:00+00:00">5d41402abc4b2a76b9719d911017c592</md5></hash></hashes>
            </hashlist>
            """
        try writeHistory(card, generations: [("0001_x.mhl", Data(gen.utf8))])
        guard case .loaded(let history) = CardHistory.load(sourceRoot: card) else {
            return XCTFail("a well-formed history loads")
        }
        XCTAssertEqual(history.uncheckablePaths, ["A.mov"])
    }

    // MARK: 5. Hostile or broken history

    /// Writes generations and a chain that names them with their real C4.
    private func writeHistory(_ card: URL, generations: [(String, Data)],
                              chainPaths: [String]? = nil, seqs: [String]? = nil) throws {
        var xml = #"<?xml version="1.0" encoding="UTF-8"?>"# + "\n"
        xml += #"<ascmhldirectory xmlns="urn:ASC:MHL:DIRECTORY:v2.0">"# + "\n"
        for (i, g) in generations.enumerated() {
            try write(g.1, card.appendingPathComponent("ascmhl/\(g.0)"))
            let seq = seqs?[i] ?? "\(i + 1)"
            xml += "<hashlist sequencenr=\"\(seq)\"><path>\(chainPaths?[i] ?? g.0)</path><c4>\(C4Hash.id(of: g.1))</c4></hashlist>\n"
        }
        xml += "</ascmhldirectory>\n"
        try write(Data(xml.utf8), card.appendingPathComponent("ascmhl/ascmhl_chain.xml"))
    }

    private var oneGeneration: Data {
        Data("""
            <?xml version="1.0" encoding="UTF-8"?>
            <hashlist version="2.0" xmlns="urn:ASC:MHL:v2.0">
              <hashes><hash><path size="5">A.mov</path><xxh128 action="original">00</xxh128></hash></hashes>
            </hashlist>

            """.utf8)
    }

    private func assertRefused(_ card: URL, _ what: String, limits: CardHistory.Limits = .standard,
                               file: StaticString = #filePath, line: UInt = #line) {
        guard case .refused = CardHistory.load(sourceRoot: card, limits: limits) else {
            return XCTFail("\(what) must be refused", file: file, line: line)
        }
    }

    func test_hostileHistory_isRefused() throws {
        for (i, path) in ["../../elsewhere.mhl", "/etc/hosts", "sub/0001_x.mhl", "0001_x.txt", ".0001_x.mhl", "0002_x.mhl"].enumerated() {
            let card = try dir("CARD\(i)")
            try writeHistory(card, generations: [("0001_x.mhl", oneGeneration)], chainPaths: [path])
            assertRefused(card, "chain path \(path)")
        }
        for (i, seq) in ["0", "-1", "100000", "9223372036854775807"].enumerated() {
            let card = try dir("SEQ\(i)")
            try writeHistory(card, generations: [("0001_x.mhl", oneGeneration)], seqs: [seq])
            assertRefused(card, "sequence \(seq)")
        }
        // Not 1…N.
        let gap = try dir("GAP")
        try writeHistory(gap, generations: [("0001_x.mhl", oneGeneration), ("0003_x.mhl", oneGeneration)],
                         seqs: ["1", "3"])
        assertRefused(gap, "a hole in the numbering")
        // C4 does not match the chain.
        let tampered = try dir("TAMPERED")
        try writeHistory(tampered, generations: [("0001_x.mhl", oneGeneration)])
        try Data("<hashlist/>".utf8).write(to: tampered.appendingPathComponent("ascmhl/0001_x.mhl"))
        assertRefused(tampered, "a generation whose C4 differs from the chain")
        // A listed path that climbs out of the roll.
        let climbing = try dir("CLIMB")
        try writeHistory(climbing, generations: [("0001_x.mhl", Data("""
            <?xml version="1.0" encoding="UTF-8"?>
            <hashlist version="2.0" xmlns="urn:ASC:MHL:v2.0"><hashes><hash><path size="1">../x</path><xxh128 action="original">00</xxh128></hash></hashes></hashlist>

            """.utf8))])
        assertRefused(climbing, "an entry path with ..")
        // Generations but no chain.
        let noChain = try dir("NOCHAIN")
        try write(oneGeneration, noChain.appendingPathComponent("ascmhl/0001_x.mhl"))
        assertRefused(noChain, "generations without a chain")
        // Oversized.
        let big = try dir("BIG")
        try writeHistory(big, generations: [("0001_x.mhl", oneGeneration)])
        var small = CardHistory.Limits.standard
        small.generationBytes = 16
        assertRefused(big, "an oversized generation", limits: small)
        XCTAssertNotEqual(CardHistory.load(sourceRoot: big), .none, "the standard limits read it")
    }

    func test_linkedHistory_isRefused() throws {
        let elsewhere = try dir("elsewhere")
        try write(oneGeneration, elsewhere.appendingPathComponent("0001_x.mhl"))
        // The generation is a link.
        let card = try dir("CARD")
        try writeHistory(card, generations: [("0001_x.mhl", oneGeneration)])
        try fm.removeItem(at: card.appendingPathComponent("ascmhl/0001_x.mhl"))
        try fm.createSymbolicLink(at: card.appendingPathComponent("ascmhl/0001_x.mhl"),
                                  withDestinationURL: elsewhere.appendingPathComponent("0001_x.mhl"))
        assertRefused(card, "a linked generation")
        // ascmhl/ itself is a link to a valid history.
        let source = try dir("SRC")
        try writeHistory(source, generations: [("0001_x.mhl", oneGeneration)])
        let linked = try dir("LINKED")
        try fm.createSymbolicLink(at: linked.appendingPathComponent("ascmhl"),
                                  withDestinationURL: source.appendingPathComponent("ascmhl"))
        assertRefused(linked, "a linked ascmhl/")
    }

    /// A hostile history: media backed up normally, nothing of `ascmhl/` copied, and a
    /// warning on the result.
    func test_hostileHistory_mediaBackedUp_historyIgnoredWithWarning() async throws {
        let card = try dir("CARD")
        try write(Data("hello".utf8), card.appendingPathComponent("A.mov"))
        try writeHistory(card, generations: [("0001_x.mhl", oneGeneration)], chainPaths: ["../../x.mhl"])
        let dest = try dir("dest")
        let rs = try await FanOutCopier(config: config(sources: [card], dests: [dest])).run()
        let r = try XCTUnwrap(rs.first)
        XCTAssertTrue(r.success)
        XCTAssertEqual(r.historyNotes.count, 2, "why it was refused, then where it was kept")
        let asc = dest.appendingPathComponent("CARD/ascmhl")
        XCTAssertEqual(try refs(asc).map(\.seq), [1])
        XCTAssertFalse(fm.fileExists(atPath: asc.appendingPathComponent("0001_x.mhl").path))
        XCTAssertEqual(try entries(asc, try refs(asc)[0].path).map(\.relPath), ["A.mov"])
    }

    // MARK: 5b. A refused history is kept, never lost

    private func refusedCopy(_ roll: URL) -> URL {
        roll.appendingPathComponent(".filmcan/\(CardHistory.refusedCopyFolderName)")
    }

    private func assertSameFiles(_ a: URL, _ b: URL, file: StaticString = #filePath, line: UInt = #line) throws {
        let names = try fm.contentsOfDirectory(atPath: a.path).sorted()
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: b.path).sorted(), names, file: file, line: line)
        for n in names {
            XCTAssertEqual(try Data(contentsOf: a.appendingPathComponent(n)),
                           try Data(contentsOf: b.appendingPathComponent(n)), n, file: file, line: line)
        }
    }

    /// A history refused when it is read: copied as it is next to the roll, out of the
    /// roll's hash list, and the note says where.
    func test_refusedAtLoad_historyCopiedAsIs_outsideTheHashList() async throws {
        let card = try dir("CARD")
        try write(Data("hello".utf8), card.appendingPathComponent("A.mov"))
        try writeHistory(card, generations: [("0001_x.mhl", oneGeneration)], chainPaths: ["../../x.mhl"])
        let dest = try dir("dest")
        let rs = try await FanOutCopier(config: config(sources: [card], dests: [dest])).run()
        let r = try XCTUnwrap(rs.first)
        XCTAssertTrue(r.success)
        let kept = refusedCopy(dest.appendingPathComponent("CARD"))
        try assertSameFiles(card.appendingPathComponent("ascmhl"), kept)
        XCTAssertTrue(r.historyNotes.contains { $0.contains(".filmcan/\(CardHistory.refusedCopyFolderName)") },
                      "\(r.historyNotes)")
        let asc = dest.appendingPathComponent("CARD/ascmhl")
        XCTAssertEqual(try entries(asc, try refs(asc)[0].path).map(\.relPath), ["A.mov"], "never in the hash list")
    }

    /// Refused at seal (the card's checksum disagrees): kept the same way.
    func test_refusedAtSeal_historyCopiedAsIs() async throws {
        let card = try await filmCanCard("A001", files: ["C001.MOV": randomData(4096)], generations: 1,
                                         override: ["C001.MOV": String(repeating: "0", count: 32)])
        let dest = try dir("dest")
        _ = try await FanOutCopier(config: config(sources: [card], dests: [dest])).run()
        try assertSameFiles(card.appendingPathComponent("ascmhl"), refusedCopy(dest.appendingPathComponent("A001")))
    }

    /// A continued history needs no copy.
    func test_continuedHistory_noRefusedCopy() async throws {
        let card = try referenceCard()
        let dest = try dir("dest")
        _ = try await FanOutCopier(config: config(sources: [card], dests: [dest])).run()
        XCTAssertFalse(fm.fileExists(atPath: refusedCopy(dest.appendingPathComponent("CARD")).path))
    }

    /// The same refused history again: no second copy. Another folder of that name is
    /// never overwritten: the copy gets a stamped name beside it.
    func test_refusedCopy_sameAgainReused_otherFolderNeverOverwritten() async throws {
        let card = try dir("CARD")
        try write(Data("hello".utf8), card.appendingPathComponent("A.mov"))
        try writeHistory(card, generations: [("0001_x.mhl", oneGeneration)], chainPaths: ["../../x.mhl"])
        let dest = try dir("dest")
        _ = try await FanOutCopier(config: config(sources: [card], dests: [dest])).run()
        try write(Data("more".utf8), card.appendingPathComponent("B.mov"))
        _ = try await FanOutCopier(config: config(sources: [card], dests: [dest])).run()
        let filmcan = dest.appendingPathComponent("CARD/.filmcan")
        let copies = { try self.fm.contentsOfDirectory(atPath: filmcan.path)
            .filter { $0.hasPrefix(CardHistory.refusedCopyFolderName) } }
        XCTAssertEqual(try copies(), [CardHistory.refusedCopyFolderName])

        let other = try dir("dest2/CARD/.filmcan/\(CardHistory.refusedCopyFolderName)")
        try Data("mine".utf8).write(to: other.appendingPathComponent("note.txt"))
        let dest2 = tmp.appendingPathComponent("dest2")
        let rs2 = try await FanOutCopier(config: config(sources: [card], dests: [dest2])).run()
        let r = try XCTUnwrap(rs2.first)
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: other.path), ["note.txt"], "never overwritten")
        let stamped = try fm.contentsOfDirectory(atPath: other.deletingLastPathComponent().path)
            .filter { $0.hasPrefix(CardHistory.refusedCopyFolderName + "-") }
        XCTAssertEqual(stamped.count, 1)
        let name = try XCTUnwrap(stamped.first)
        try assertSameFiles(card.appendingPathComponent("ascmhl"),
                            other.deletingLastPathComponent().appendingPathComponent(name))
        XCTAssertTrue(r.historyNotes.contains { $0.contains(name) }, "\(r.historyNotes)")
    }

    /// An oversized history is refused on its listing, before a byte is read: an
    /// unreadable oversized file fails as too large, not as unreadable.
    func test_refusedCopy_oversized_refusedBeforeReading() throws {
        let card = try dir("CARD")
        let big = card.appendingPathComponent("ascmhl/0001_x.mhl")
        try write(randomData(200), big)
        try fm.setAttributes([.posixPermissions: 0o000], ofItemAtPath: big.path)
        defer { try? fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: big.path) }
        let roll = try dir("dest/CARD")
        XCTAssertThrowsError(try RefusedCardHistory.keep(sourceRoot: card, rollFolder: roll, maxBytes: 100)) {
            XCTAssertEqual(($0 as? CocoaError)?.code, .fileReadTooLarge, "\($0)")
        }
        XCTAssertFalse(fm.fileExists(atPath: refusedCopy(roll).path))
    }

    /// An earlier copy with another listing is not read: an unreadable file in it is
    /// never opened, and the new copy is written beside it.
    func test_refusedCopy_existingCopyWithOtherListing_notReadStampedBeside() throws {
        let card = try dir("CARD")
        try write(Data("history".utf8), card.appendingPathComponent("ascmhl/0001_x.mhl"))
        let roll = try dir("dest/CARD")
        let old = refusedCopy(roll).appendingPathComponent("0001_x.mhl")
        try write(Data("a longer, other history".utf8), old)
        try fm.setAttributes([.posixPermissions: 0o000], ofItemAtPath: old.path)
        defer { try? fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: old.path) }
        let snap = try XCTUnwrap(try RefusedCardHistory.snapshot(sourceRoot: card))
        XCTAssertEqual(snap.sizes, ["0001_x.mhl": 7])
        let kept = try RefusedCardHistory.keep(snap, rollFolder: roll)
        XCTAssertNotEqual(kept.lastPathComponent, CardHistory.refusedCopyFolderName)
        XCTAssertEqual(try Data(contentsOf: kept.appendingPathComponent("0001_x.mhl")), Data("history".utf8))
        // The same snapshot again reuses that copy.
        XCTAssertEqual(try RefusedCardHistory.keep(snap, rollFolder: roll).standardizedFileURL.path, kept.standardizedFileURL.path)
    }

    /// Two destinations refuse the same card history: both keep it.
    func test_refusedAtLoad_twoDestinations_bothKeepTheHistory() async throws {
        let card = try dir("CARD")
        try write(Data("hello".utf8), card.appendingPathComponent("A.mov"))
        try writeHistory(card, generations: [("0001_x.mhl", oneGeneration)], chainPaths: ["../../x.mhl"])
        let d1 = try dir("d1"), d2 = try dir("d2")
        let rs = try await FanOutCopier(config: config(sources: [card], dests: [d1, d2])).run()
        for d in [d1, d2] {
            let r = try XCTUnwrap(rs.first { $0.destinationPath == d.path })
            XCTAssertTrue(r.success)
            try assertSameFiles(card.appendingPathComponent("ascmhl"), refusedCopy(d.appendingPathComponent("CARD")))
        }
    }

    /// A destination that failed keeps no copy of the refused history; the others do.
    func test_refusedHistory_failedDestination_keepsNoCopy() async throws {
        let card = try dir("CARD")
        try write(Data("hello".utf8), card.appendingPathComponent("A.mov"))
        try writeHistory(card, generations: [("0001_x.mhl", oneGeneration)], chainPaths: ["../../x.mhl"])
        let d1 = try dir("d1"), d2 = try dir("d2")
        var cfg = config(sources: [card], dests: [d1, d2])
        let victim = d2.path
        cfg._testOnDestReread = { destPath, _, _ in
            // d2's copy is gone before its re-read: d2 fails verification.
            guard destPath == victim else { return }
            try? FileManager.default.removeItem(atPath: destPath + "/CARD/A.mov")
        }
        let rs = try await FanOutCopier(config: cfg).run()
        let r1 = try XCTUnwrap(rs.first { $0.destinationPath == d1.path })
        let r2 = try XCTUnwrap(rs.first { $0.destinationPath == d2.path })
        XCTAssertTrue(r1.success)
        XCTAssertFalse(r2.success)
        try assertSameFiles(card.appendingPathComponent("ascmhl"), refusedCopy(d1.appendingPathComponent("CARD")))
        XCTAssertFalse(fm.fileExists(atPath: refusedCopy(d2.appendingPathComponent("CARD")).path))
    }

    /// A refused history that cannot be kept is said in the result, not only in the log.
    func test_refusedHistory_keepFails_noteInTheResult() async throws {
        let card = try dir("CARD")
        try write(Data("hello".utf8), card.appendingPathComponent("A.mov"))
        try writeHistory(card, generations: [("0001_x.mhl", oneGeneration)], chainPaths: ["../../x.mhl"])
        let dest = try dir("dest")
        // The roll's .filmcan folder cannot be written into.
        let filmcan = try dir("dest/CARD/.filmcan")
        try fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: filmcan.path)
        defer { try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: filmcan.path) }
        let rs = try await FanOutCopier(config: config(sources: [card], dests: [dest])).run()
        let r = try XCTUnwrap(rs.first)
        XCTAssertTrue(r.historyNotes.contains { $0.contains("could not be kept") }, "\(r.historyNotes)")
        XCTAssertFalse(fm.fileExists(atPath: refusedCopy(dest.appendingPathComponent("CARD")).path))
    }

    /// The destination roll already holds another FilmCan history (no card refs):
    /// mixing would need renumbering. No import, a warning.
    func test_destinationWithOtherHistory_doesNotImport() async throws {
        let plain = try dir("A001")
        try write(randomData(1024), plain.appendingPathComponent("C001.MOV"))
        let dest = try dir("dest")
        _ = try await FanOutCopier(config: config(sources: [plain], dests: [dest])).run()
        // The same card later carries a history (offloaded by another tool meanwhile).
        try await filmCanCardHistory(plain, rel: "C001.MOV")
        try write(randomData(1024), plain.appendingPathComponent("C002.MOV"))
        let rs = try await FanOutCopier(config: config(sources: [plain], dests: [dest])).run()
        let r = try XCTUnwrap(rs.first)
        XCTAssertTrue(r.success)
        XCTAssertEqual(r.historyNotes.count, 2, "why it was refused, then where it was kept")
        let asc = dest.appendingPathComponent("A001/ascmhl")
        XCTAssertEqual(try refs(asc).map(\.seq), [1, 2], "FilmCan's own chain, unchanged numbering")
        try assertChainConsistent(asc)
    }

    private func filmCanCardHistory(_ card: URL, rel: String) async throws {
        let w = try ASCMHLWriter(ascmhlDir: card.appendingPathComponent("ascmhl"), rollName: "other")
        try await w.append(relPath: rel, size: Int64(try Data(contentsOf: card.appendingPathComponent(rel)).count),
                           hash: try xxh(card.appendingPathComponent(rel)), mtime: nil)
        try await w.seal()
    }

    // MARK: 6. Card seal and plain sources

    /// The plan (and so the card seal) covers media only; a nested `ascmhl/` is out of
    /// scope and stays ordinary content.
    func test_enumeration_skipsOnlyTheRootHistory() async throws {
        let card = try referenceCard()
        try write(Data("x".utf8), card.appendingPathComponent("Clips/ascmhl/keep.mhl"))
        let walked = await FileEnumerator.enumerateFiles(sources: [card.path], preset: nil)
        XCTAssertEqual(Set(walked.entries.map(\.relativePath)), ["Clips/A.mov", "B.wav", "Clips/ascmhl/keep.mhl"])
        var preset = OrganizationPreset()
        preset.excludePatterns = ["*.tmp"]   // a preset's own excludes replace the defaults
        let withPreset = await FileEnumerator.enumerateFiles(sources: [card.path], preset: preset)
        XCTAssertFalse(withPreset.entries.contains { $0.relativePath.hasPrefix("ascmhl/") })
    }

    /// A card without `ascmhl/` behaves exactly as before: generation 1, no warning.
    func test_sourceWithoutHistory_unchanged() async throws {
        let card = try dir("A001")
        try write(randomData(2048), card.appendingPathComponent("C001.MOV"))
        let dest = try dir("dest")
        let rs = try await FanOutCopier(config: config(sources: [card], dests: [dest])).run()
        let r = try XCTUnwrap(rs.first)
        XCTAssertTrue(r.success)
        XCTAssertEqual(r.historyNotes, [])
        let asc = dest.appendingPathComponent("A001/ascmhl")
        XCTAssertEqual(try refs(asc).map(\.seq), [1])
        XCTAssertEqual(CardHistory.load(sourceRoot: card), .none)
    }
}
// MARK: - Review fixes: numbering at seal, cleanup, proof floor

extension CardHistoryTests {

    private func loadedHistory(_ card: URL) throws -> CardHistory {
        guard case .loaded(let h) = CardHistory.load(sourceRoot: card) else {
            throw XCTSkip("fixture history must load")
        }
        return h
    }

    /// A listed file missing from our generation (it failed at this destination) is
    /// found at seal: the generation is renumbered to its own place (1, not N+1) and
    /// the in-progress N+1 file written by earlier flushes is gone.
    func test_refusedAtSeal_listedFileMissing_renumbers_noHole() async throws {
        let card = try referenceCard()
        let history = try loadedHistory(card)
        let asc = try dir("dest/CARD").appendingPathComponent("ascmhl")
        let w = try ASCMHLWriter(ascmhlDir: asc, rollName: "CARD",
                                 cardHistory: CardHistoryImport(history: history, alreadyImported: false))
        XCTAssertEqual(w.sequence, 2)
        try await w.append(relPath: "Clips/A.mov", size: 5, hash: try xxh(card.appendingPathComponent("Clips/A.mov")), mtime: nil)
        try await w.flush()
        let inProgress = w.manifestPath
        XCTAssertTrue(fm.fileExists(atPath: inProgress))
        try await w.seal()
        let note = await w.cardHistoryNote()
        XCTAssertTrue(note?.reason.contains("B.wav") == true)
        XCTAssertEqual(note?.alreadyContinued, false)
        XCTAssertEqual(w.sequence, 1)
        XCTAssertFalse(fm.fileExists(atPath: inProgress), "no N+1 file left")
        XCTAssertEqual(try refs(asc).map(\.seq), [1])
        XCTAssertEqual(asc.appendingPathComponent(try refs(asc)[0].path).path, w.manifestPath)
        XCTAssertFalse(fm.fileExists(atPath: asc.appendingPathComponent(ReferenceCardFixture.generationName).path))
        try assertChainConsistent(asc)
    }

    /// Already continued here by an earlier run, then the card disagrees: the note says
    /// the history was continued before, not that the destination starts afresh.
    func test_alreadyContinued_disagreement_noteSaysSo() async throws {
        let card = try referenceCard()
        let history = try loadedHistory(card)
        let asc = try dir("dest/CARD").appendingPathComponent("ascmhl")
        let w = try ASCMHLWriter(ascmhlDir: asc, rollName: "CARD",
                                 cardHistory: CardHistoryImport(history: history, alreadyImported: true))
        try await w.append(relPath: "Clips/A.mov", size: 5, hash: String(repeating: "0", count: 32), mtime: nil)
        try await w.append(relPath: "B.wav", size: 7, hash: try xxh(card.appendingPathComponent("B.wav")), mtime: nil)
        try await w.seal()
        let found = await w.cardHistoryNote()
        let problem = try XCTUnwrap(found)
        XCTAssertTrue(problem.alreadyContinued)
        XCTAssertTrue(problem.disagrees)
        let note = CardHistoryPlanner.note(root: card.path, problem: problem)
        XCTAssertTrue(note.contains("already continued"), note)
        XCTAssertFalse(note.contains("starts with FilmCan's own"), note)
        XCTAssertTrue(note.contains("Clips/A.mov"), note)
    }

    /// The seal fails after the card was found to disagree: the reason is still there
    /// for the engine to report.
    func test_sealFails_cardProblemStillReported() async throws {
        let card = try referenceCard()
        let history = try loadedHistory(card)
        let asc = try dir("dest/CARD").appendingPathComponent("ascmhl")
        let w = try ASCMHLWriter(ascmhlDir: asc, rollName: "CARD",
                                 cardHistory: CardHistoryImport(history: history, alreadyImported: false))
        try await w.append(relPath: "Clips/A.mov", size: 5, hash: try xxh(card.appendingPathComponent("Clips/A.mov")), mtime: nil)
        try fm.createDirectory(at: asc, withIntermediateDirectories: true)
        try Data("<ascmhldirectory><hashlist".utf8).write(to: ASCMHLChain.chainURL(ascmhlDir: asc))
        do { try await w.seal(); XCTFail("an unreadable chain fails the seal") } catch {}
        let problem = await w.cardHistoryNote()
        XCTAssertTrue(problem?.reason.contains("B.wav") == true)
        XCTAssertFalse(fm.fileExists(atPath: CardHistoryMarker.url(ascmhlDir: asc).path), "nothing imported, no marker")
    }

    /// The chain write fails after the card's generations were written: they are
    /// removed again, never left unchained.
    func test_chainWriteFails_removesCardGenerationsJustWritten() async throws {
        let card = try referenceCard()
        let history = try loadedHistory(card)
        let asc = try dir("dest/CARD").appendingPathComponent("ascmhl")
        let w = try ASCMHLWriter(ascmhlDir: asc, rollName: "CARD",
                                 cardHistory: CardHistoryImport(history: history, alreadyImported: false))
        try await w.append(relPath: "Clips/A.mov", size: 5, hash: try xxh(card.appendingPathComponent("Clips/A.mov")), mtime: nil)
        try await w.append(relPath: "B.wav", size: 7, hash: try xxh(card.appendingPathComponent("B.wav")), mtime: nil)
        try fm.createDirectory(at: asc, withIntermediateDirectories: true)
        try Data("<ascmhldirectory><hashlist".utf8).write(to: ASCMHLChain.chainURL(ascmhlDir: asc))
        do {
            try await w.seal()
            XCTFail("an unreadable chain fails the seal")
        } catch {}
        XCTAssertFalse(fm.fileExists(atPath: asc.appendingPathComponent(ReferenceCardFixture.generationName).path),
                       "the card generation just written is removed")
        XCTAssertFalse(fm.fileExists(atPath: CardHistoryMarker.url(ascmhlDir: asc).path), "and so is the marker")
    }

    /// Our generation damaged and the card's ascmhl/ erased since: resume must still
    /// not fall back to the card generation (another tool, numbered below ours), and
    /// a report made after the fact must not take its checksums either.
    func test_proof_floor_cardGenerationNotProofEvenWithoutSourceHistory() async throws {
        let card = try referenceCard()
        let dest = try dir("dest")
        let cfg = config(sources: [card], dests: [dest])
        _ = try await FanOutCopier(config: cfg).run()
        let asc = dest.appendingPathComponent("CARD/ascmhl")
        let chain = try refs(asc)
        XCTAssertEqual(chain.map(\.seq), [1, 2])
        try Data("not xml".utf8).write(to: asc.appendingPathComponent(chain[1].path))
        try fm.removeItem(at: card.appendingPathComponent("ascmhl"))

        XCTAssertEqual(ReportRecreation.checksums(rollFolder: dest.appendingPathComponent("CARD").path).byRelPath.count, 0,
                       "the card's checksums are not FilmCan's proof")
        let rs = try await FanOutCopier(config: cfg).run()
        let r = try XCTUnwrap(rs.first)
        XCTAssertEqual(r.filesSkipped, 0, "a card generation is no proof")
    }

    /// A shuttle drive that is an earlier FilmCan backup: its history says FilmCan too.
    /// Once continued, our newest generation damaged and the card's ascmhl/ gone from
    /// the source, neither resume nor a report made after the fact takes the card's
    /// hashes: the destination remembers how far the imported history goes.
    func test_proof_floor_filmCanAuthoredCardHistory_isNotProof() async throws {
        let card = try await filmCanCard("A001", files: ["C001.MOV": randomData(4096)], generations: 2)
        let dest = try dir("dest")
        let cfg = config(sources: [card], dests: [dest])
        let first = try await FanOutCopier(config: cfg).run()
        XCTAssertEqual(first.first?.historyNotes, [])
        let roll = dest.appendingPathComponent("A001")
        let asc = roll.appendingPathComponent("ascmhl")
        let chain = try refs(asc)
        XCTAssertEqual(chain.map(\.seq), [1, 2, 3])
        XCTAssertEqual(ASCMHLChain.proofFloor(ascmhlDir: asc), 2)
        try Data("not xml".utf8).write(to: asc.appendingPathComponent(chain[2].path))
        try fm.removeItem(at: card.appendingPathComponent("ascmhl"))

        XCTAssertEqual(ReportRecreation.checksums(rollFolder: roll.path).byRelPath.count, 0,
                       "the card's checksums are not FilmCan's proof")
        XCTAssertEqual(FanOutCopier.loadManifestEntries(destPath: dest.path, rootName: "A001", rollFolder: roll.path)
            .count, 0, "resume does not fall back to the card's generations")
        let rs = try await FanOutCopier(config: cfg).run()
        let r = try XCTUnwrap(rs.first)
        XCTAssertEqual(r.filesSkipped, 0, "a card generation is no proof, whoever wrote it")
    }

    /// A generation that does not say FilmCan wrote it is not proof either.
    func test_proof_generationWithoutFilmCanTool_isNotProof() async throws {
        let card = try dir("A001")
        try write(randomData(2048), card.appendingPathComponent("C001.MOV"))
        let dest = try dir("dest")
        let cfg = config(sources: [card], dests: [dest])
        _ = try await FanOutCopier(config: cfg).run()
        let asc = dest.appendingPathComponent("A001/ascmhl")
        let gen = asc.appendingPathComponent(try refs(asc)[0].path)
        let xml = try String(contentsOf: gen, encoding: .utf8).replacingOccurrences(of: ">FilmCan</tool>", with: ">other</tool>")
        try xml.write(to: gen, atomically: true, encoding: .utf8)
        let rs = try await FanOutCopier(config: cfg).run()
        XCTAssertEqual(rs.first?.filesSkipped, 0)
    }
}

/// AlphaReplica's `ascmhl-reference-card` fixture (written by the reference `ascmhl` 1.2 tool;
/// GPL-3, like FilmCan). Bytes kept exact: the chain pins the generation by its C4.
enum ReferenceCardFixture {
    static let generationName = "0001_card_2026-12-01_121121Z.mhl"
    static let generation = """
        <?xml version="1.0" encoding="UTF-8"?>
        <hashlist version="2.0" xmlns="urn:ASC:MHL:v2.0">
          <creatorinfo>
            <creationdate>2026-12-01T13:11:21+01:00</creationdate>
            <hostname>example-mac.local</hostname>
            <tool version="1.2">ascmhl</tool>
          </creatorinfo>
          <processinfo>
            <process>in-place</process>
            <roothash>
              <content>
                <xxh128 hashdate="2026-12-01T13:11:21.862411+01:00">e88e0a903d35ad38826292b304c620bc</xxh128>
              </content>
              <structure>
                <xxh128 hashdate="2026-12-01T13:11:21.862411+01:00">563731adc050df2022404938cda69d1b</xxh128>
              </structure>
            </roothash>
            <ignore>
              <pattern>.DS_Store</pattern>
              <pattern>ascmhl</pattern>
              <pattern>ascmhl/</pattern>
            </ignore>
          </processinfo>
          <hashes>
            <hash>
              <path size="5" lastmodificationdate="2026-12-01T13:11:21+01:00">Clips/A.mov</path>
              <xxh128 action="original" hashdate="2026-12-01T13:11:21.862320+01:00">b5e9c1ad071b3e7fc779cfaa5e523818</xxh128>
            </hash>
            <directoryhash>
              <path lastmodificationdate="2026-12-01T13:11:21+01:00">Clips</path>
              <content>
                <xxh128 hashdate="2026-12-01T13:11:21.862352+01:00">f91fa2c012147a5094b7d1a3eb7f796d</xxh128>
              </content>
              <structure>
                <xxh128 hashdate="2026-12-01T13:11:21.862352+01:00">05299bc09685201312f63a2f653167a5</xxh128>
              </structure>
            </directoryhash>
            <hash>
              <path size="7" lastmodificationdate="2026-12-01T13:11:21+01:00">B.wav</path>
              <xxh128 action="original" hashdate="2026-12-01T13:11:21.862393+01:00">2dd14c58de375af4baef15e081834146</xxh128>
            </hash>
          </hashes>
        </hashlist>
        """ + "\n"

    static let chain = """
        <?xml version="1.0" encoding="UTF-8"?>
        <ascmhldirectory xmlns="urn:ASC:MHL:DIRECTORY:v2.0">
          <hashlist sequencenr="1">
            <path>0001_card_2026-12-01_121121Z.mhl</path>
            <c4>c44tbUadNRMsVcUwrT34G89mUeHQAM75YEmJUhnoBfbSmL6i1h5bCF8KwdjcvV5LeN7syEhJV5wKZzRCMmY9MNHrnk</c4>
          </hashlist>
        </ascmhldirectory>
        """ + "\n"

    static let clipA = Data("hello".utf8)   // Clips/A.mov
    static let clipB = Data("world!!".utf8) // B.wav
}
