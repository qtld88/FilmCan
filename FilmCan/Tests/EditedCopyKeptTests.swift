import XCTest
@testable import FilmCan

private actor Asked { var n = 0; func add(_ k: Int) { n += k } }

/// A file on a backup drive that was changed there is never replaced without asking.
@MainActor
final class EditedCopyKeptTests: XCTestCase {
    private var tmp: URL!
    private let fm = FileManager.default

    override func setUp() async throws {
        let base = realpath(fm.temporaryDirectory.path, nil).map { p in defer { free(p) }; return String(cString: p) }
        tmp = URL(fileURLWithPath: base ?? fm.temporaryDirectory.path)
            .appendingPathComponent("editedcopy-\(UUID().uuidString)")
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? fm.removeItem(at: tmp)
    }

    private func url(_ rel: String) -> URL { tmp.appendingPathComponent(rel) }

    @discardableResult
    private func write(_ rel: String, _ n: Int = 40_000, date: Date? = nil) throws -> Data {
        try fm.createDirectory(at: url(rel).deletingLastPathComponent(), withIntermediateDirectories: true)
        var d = Data(count: n)
        d.withUnsafeMutableBytes { arc4random_buf($0.baseAddress, n) }
        try d.write(to: url(rel))
        if let date { try fm.setAttributes([.modificationDate: date], ofItemAtPath: url(rel).path) }
        return d
    }

    private func config(_ card: String, _ dests: [String]) throws -> FanOutCopier.Configuration {
        for d in dests { try fm.createDirectory(at: url(d), withIntermediateDirectories: true) }
        return FanOutCopier.Configuration(
            sources: [url(card).path],
            destinations: dests.map { DestWriter.Config(destPath: url($0).path, displayName: $0, verifyMode: .fast,
                                                        requiresFullFsync: false, chunkSize: nil) },
            verifyMode: .fast, mhlBasePath: nil, dryRun: false)
    }

    private func changedCopy(_ policy: OrganizationPreset.DuplicatePolicy, style: HashListStyle = .ascMHL,
                             change: (Data) -> Data) async throws -> (copy: Data, expected: Data, card: Data, asked: Int) {
        let card = try write("ZOOM/T1.WAV")
        var first = try config("ZOOM", ["d"]); first.hashListStyle = style
        _ = try await FanOutCopier(config: first).run()
        let edited = change(card)
        try edited.write(to: url("d/ZOOM/T1.WAV"))
        try write("ZOOM/T2.WAV")
        var cfg = first; cfg.duplicatePolicy = policy
        let asked = Asked()
        if policy == .ask { cfg.duplicateResolver = { await asked.add($0.count); return [:] } }
        _ = try await FanOutCopier(config: cfg).run()
        return (try Data(contentsOf: url("d/ZOOM/T1.WAV")), edited, card, await asked.n)
    }

    private func longer(_ d: Data) -> Data { d + Data("iXML: scene fixed".utf8) }
    private func shorterOtherStart(_ d: Data) -> Data {
        var out = d.prefix(20_000); out[out.startIndex] ^= 0xFF
        return Data(out)
    }

    func test_skip_leavesALongerEditedCopyUntouched() async throws {
        let r = try await changedCopy(.skip, change: longer)
        XCTAssertEqual(r.copy, r.expected)
    }

    func test_ask_asksBeforeReplacingALongerEditedCopy() async throws {
        let r = try await changedCopy(.ask, change: longer)
        XCTAssertEqual(r.copy, r.expected)
        XCTAssertEqual(r.asked, 1)
    }

    func test_ask_asksBeforeReplacingAShorterFileThatStartsDifferently() async throws {
        let r = try await changedCopy(.ask, change: shorterOtherStart)
        XCTAssertEqual(r.copy, r.expected)
        XCTAssertEqual(r.asked, 1)
    }

    func test_ask_asksBeforeReplacingAShorterFileThatDiffersOnlyAtItsEnd() async throws {
        let r = try await changedCopy(.ask) { d in
            var out = Data(d.prefix(20_000)); out[out.index(before: out.endIndex)] ^= 0xFF
            return out
        }
        XCTAssertEqual(r.copy, r.expected)
        XCTAssertEqual(r.asked, 1)
    }

    func test_simpleHashList_asksBeforeReplacingAnEditedCopy() async throws {
        for change in [longer, shorterOtherStart] {
            let r = try await changedCopy(.ask, style: .simpleHidden, change: change)
            XCTAssertEqual(r.copy, r.expected)
            XCTAssertEqual(r.asked, 1)
            try fm.removeItem(at: url("d"))
            try fm.removeItem(at: url("ZOOM"))
        }
    }

    func test_overwritePolicy_stillReplacesAnEditedCopy() async throws {
        let r = try await changedCopy(.overwrite, change: longer)
        XCTAssertEqual(r.copy, r.card)
    }
}
