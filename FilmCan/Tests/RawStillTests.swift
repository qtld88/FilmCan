import XCTest
import ImageIO
import PDFKit
import UniformTypeIdentifiers
@testable import FilmCan

/// The vendors' tools are not installed here: fake executables (shell scripts) answer like
/// REDline, art-cmd and the braw-still helper, as AlphaReplica's ProviderTests do.
final class RawStillTests: XCTestCase {
    var root: URL!
    var roll: URL!
    var frame: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("RawStillTests-\(UUID().uuidString)")
        roll = root.appendingPathComponent("dest/A001")
        try FileManager.default.createDirectory(at: roll, withIntermediateDirectories: true)
        frame = root.appendingPathComponent("frame.png")
        try png().write(to: frame)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func png() throws -> Data {
        let ctx = CGContext(data: nil, width: 64, height: 36, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(red: 0.2, green: 0.6, blue: 0.9, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 64, height: 36))
        let d = NSMutableData()
        let dest = CGImageDestinationCreateWithData(d, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
        CGImageDestinationFinalize(dest)
        return d as Data
    }

    private func script(_ name: String, _ body: String) throws -> URL {
        let dir = root.appendingPathComponent("bin")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let u = dir.appendingPathComponent(name)
        try ("#!/bin/bash\n" + body).write(to: u, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: u.path)
        return u
    }

    private var callLog: URL { root.appendingPathComponent("calls.log") }
    private func calls() -> [String] {
        ((try? String(contentsOf: callLog, encoding: .utf8)) ?? "")
            .split(separator: "\n").map(String.init)
    }

    /// REDline: `--printMeta 1` prints "Key: value" lines, a render writes an image into `--outDir`.
    private func fakeREDline(frames: Int = 240) throws -> URL {
        try script("REDline", """
        echo "$*" >> "\(callLog.path)"
        if [[ " $* " == *" --printMeta 1 "* ]]; then
          echo "Frame Width: 8192"; echo "Record FPS: 24"; echo "Total Frames: \(frames)"; exit 0
        fi
        dir=""; prev=""; for a in "$@"; do [ "$prev" = --outDir ] && dir="$a"; prev="$a"; done
        cp "\(frame.path)" "$dir/still.000001.png"
        """)
    }

    private func fakeArtCmd() throws -> URL {
        try script("art-cmd", """
        echo "$*" >> "\(callLog.path)"
        mode="$1"; shift; out=""; prev=""
        for a in "$@"; do [ "$prev" = --output ] && out="$a"; prev="$a"; done
        [ "$mode" = process ] || exit 2
        cp "\(frame.path)" "$(dirname "$out")/0000000.tif"
        """)
    }

    /// Parses its arguments like Tools/braw-still/main.mm: mode, file, then flag pairs; an
    /// unknown flag fails.
    private func fakeBRAW() throws -> URL {
        try script("braw-still", """
        echo "$*" >> "\(callLog.path)"
        [ "$1" = still ] || exit 2
        file="$2"; shift 2; out=""; fraction=""
        while [ $# -gt 1 ]; do
          case "$1" in
            --fraction) fraction="$2";;
            --max) ;;
            --out) out="$2";;
            *) exit 3;;
          esac
          shift 2
        done
        [ -n "$out" ] && [ -n "$fraction" ] && [ -f "$file" ] || exit 4
        cp "\(frame.path)" "$out"
        """)
    }

    private func clip(_ rel: String) throws -> URL {
        let u = roll.appendingPathComponent(rel)
        try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 0, count: 100).write(to: u)
        return u
    }

    private func report(_ rels: [String]) -> BackupReport {
        let clips = rels.map { rel -> BackupReport.Clip in
            let ext = (rel as NSString).pathExtension.lowercased()
            return BackupReport.Clip(relPath: rel, absolutePath: roll.appendingPathComponent(rel).path, size: 100,
                                     checksum: nil, checksumAlgorithm: nil,
                                     isVideo: BackupReport.videoExtensions.contains(ext), isAudio: false)
        }
        return BackupReport(
            projectName: "Raw", episode: "", day: "", unit: "",
            destinationPath: root.appendingPathComponent("dest").path, destinationVolumeName: "dest",
            startedAt: Date(), endedAt: Date(), success: true, verified: false, warning: nil,
            rolls: [BackupReport.Roll(name: "A001", folderPath: roll.path, mediaKind: .camera, clips: clips)],
            appVersion: "test")
    }

    /// A still from a tool is the fake frame (64 px wide), never the file icon.
    private func frames(_ media: BackupReportWriter.Media, _ rel: String) -> Int {
        (media.thumbnails[roll.appendingPathComponent(rel).path] ?? []).filter { Int($0.size.width) == 64 }.count
    }

    /// The centre pixel of a still, as drawn: the fake frame is (0.2, 0.6, 0.9).
    private func isFakeFrame(_ image: NSImage) -> Bool {
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 64, pixelsHigh: 36, bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return false }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(x: 0, y: 0, width: 64, height: 36))
        NSGraphicsContext.restoreGraphicsState()
        guard let c = rep.colorAt(x: 32, y: 18)?.usingColorSpace(.deviceRGB) else { return false }
        return abs(c.redComponent - 0.2) < 0.08 && abs(c.greenComponent - 0.6) < 0.08 && abs(c.blueComponent - 0.9) < 0.08
    }

    // MARK: - Stills per format

    func test_r3d_threeStillsFromREDline() async throws {
        _ = try clip("A001_C002.RDC/A001_C002_001.R3D")
        let tools = RawStillTools(redline: try fakeREDline())
        let media = await BackupReportWriter.collectMedia(report(["A001_C002.RDC/A001_C002_001.R3D"]), tools: tools)
        XCTAssertEqual(frames(media, "A001_C002.RDC/A001_C002_001.R3D"), 3)
        let stills = media.thumbnails[roll.appendingPathComponent("A001_C002.RDC/A001_C002_001.R3D").path] ?? []
        XCTAssertTrue(stills.allSatisfy(isFakeFrame), "the stills are the tool's frame")
        XCTAssertTrue(media.rawHints.isEmpty)
        let renders = calls().filter { $0.contains("--outDir") }
        XCTAssertEqual(renders.count, 3)
        XCTAssertTrue(renders.contains { $0.contains("--start 0 ") })
        XCTAssertTrue(renders.contains { $0.contains("--start 239 ") })
    }

    func test_arriraw_stillFromArtCmd() async throws {
        let name = "A_0001C001_240504_104800_a12NR.mxf"
        _ = try clip(name)
        let tools = RawStillTools(artCmd: try fakeArtCmd())
        let media = await BackupReportWriter.collectMedia(report([name]), tools: tools)
        // art-cmd cannot tell the clip's length here: the first frame only.
        XCTAssertEqual(frames(media, name), 1)
        XCTAssertTrue(media.rawHints.isEmpty)
        XCTAssertTrue(calls().allSatisfy { $0.hasPrefix("process --input ") })
    }

    func test_ari_oneRequestPerFolder() async throws {
        let rels = ["A001C001/A001C001.0000001.ari", "A001C001/A001C001.0000002.ari"]
        for r in rels { _ = try clip(r) }
        let tools = RawStillTools(artCmd: try fakeArtCmd())
        let media = await BackupReportWriter.collectMedia(report(rels), tools: tools)
        XCTAssertEqual(frames(media, rels[0]), 1)
        XCTAssertEqual(frames(media, rels[1]), 0)
        XCTAssertEqual(calls().count, 1)
    }

    func test_braw_threeStillsFromHelper() async throws {
        _ = try clip("A001_08121432_C001.braw")
        let tools = RawStillTools(brawHelper: try fakeBRAW())
        let media = await BackupReportWriter.collectMedia(report(["A001_08121432_C001.braw"]), tools: tools)
        XCTAssertEqual(frames(media, "A001_08121432_C001.braw"), 3)
        XCTAssertEqual(calls().count, 3)
        XCTAssertTrue(calls().contains { $0.contains("--fraction 0.500") })
    }

    // MARK: - Missing, failing, hanging tools

    func test_missingTools_giveInstallHints_andReportIsWritten() async throws {
        let rels = ["A001_C002.RDC/A001_C002_001.R3D", "A_0001C001_240504_104800_a12NR.mxf", "C001.braw"]
        for r in rels { _ = try clip(r) }
        let media = await BackupReportWriter.collectMedia(report(rels), tools: RawStillTools())
        XCTAssertEqual(Set(media.rawHints), Set([RawStillFormat.r3d.installHint,
                                                  RawStillFormat.arriraw.installHint,
                                                  RawStillFormat.braw.installHint]))
        XCTAssertTrue(RawStillFormat.r3d.installHint.contains("REDCINE-X PRO"))
        let pdf = root.appendingPathComponent("r_report.pdf").path
        let written = await BackupReportWriter.write(report(rels), toPath: pdf, tools: RawStillTools())
        XCTAssertEqual(written, pdf)
        let text = PDFDocument(url: URL(fileURLWithPath: pdf))?.string ?? ""
        XCTAssertTrue(text.contains("REDCINE-X PRO"), text)
    }

    func test_otherMXF_givesNoARRIHint() async throws {
        _ = try clip("C0001.MXF")
        let media = await BackupReportWriter.collectMedia(report(["C0001.MXF"]), tools: RawStillTools())
        XCTAssertTrue(media.rawHints.isEmpty)
    }

    func test_hangingTool_isKilled_noStill_reportWritten() async throws {
        let pidFile = root.appendingPathComponent("pid")
        let hang = try script("REDline", """
        echo $$ > "\(pidFile.path)"
        exec sleep 60
        """)
        _ = try clip("C001_001.R3D")
        let start = Date()
        let pdf = root.appendingPathComponent("h_report.pdf").path
        let written = await BackupReportWriter.write(report(["C001_001.R3D"]), toPath: pdf,
                                                     tools: RawStillTools(redline: hang), rawTimeout: 1)
        XCTAssertLessThan(Date().timeIntervalSince(start), 15)
        XCTAssertEqual(written, pdf)
        XCTAssertTrue(FileManager.default.fileExists(atPath: pdf))
        let pid = try XCTUnwrap(Int32(String(contentsOf: pidFile, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)))
        XCTAssertNotEqual(kill(pid, 0), 0, "the hanging tool is still running")
    }

    func test_nonZeroExit_givesNoStill() async throws {
        let failing = try script("braw-still", """
        out=""; prev=""; for a in "$@"; do [ "$prev" = --out ] && out="$a"; prev="$a"; done
        cp "\(frame.path)" "$out"
        exit 1
        """)
        _ = try clip("C001.braw")
        let media = await BackupReportWriter.collectMedia(report(["C001.braw"]), tools: RawStillTools(brawHelper: failing))
        XCTAssertEqual(frames(media, "C001.braw"), 0)
        XCTAssertTrue(media.rawHints.isEmpty)
    }

    // MARK: - Safety

    func test_symlinkedClip_isRefused() throws {
        let outside = root.appendingPathComponent("outside")
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        let real = outside.appendingPathComponent("C001.braw")
        try Data(repeating: 0, count: 10).write(to: real)
        let link = roll.appendingPathComponent("C001.braw")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)
        let dirLink = roll.appendingPathComponent("linked")
        try FileManager.default.createSymbolicLink(at: dirLink, withDestinationURL: outside)
        let inLinkedDir = dirLink.appendingPathComponent("C001.braw")
        let ok = try clip("C002.braw")

        XCTAssertFalse(RawStills.isSafeClip(link, rollFolder: roll))
        XCTAssertFalse(RawStills.isSafeClip(inLinkedDir, rollFolder: roll))
        XCTAssertTrue(RawStills.isSafeClip(ok, rollFolder: roll))

        let tools = RawStillTools(brawHelper: try fakeBRAW())
        let out = RawStills.stills(clip: link, rollFolder: roll, tools: tools, timeout: 10)
        XCTAssertTrue(out.images.isEmpty)
        XCTAssertTrue(calls().isEmpty)
    }

    func test_rdc_oneClipPerSegmentSet() async throws {
        let rels = ["A001_C002.RDC/A001_C002_001.R3D", "A001_C002.RDC/A001_C002_002.R3D",
                    "A001_C002.RDC/A001_C002_003.R3D"]
        for r in rels { _ = try clip(r) }
        let tools = RawStillTools(redline: try fakeREDline())
        let media = await BackupReportWriter.collectMedia(report(rels), tools: tools)
        XCTAssertEqual(frames(media, rels[0]), 3)
        XCTAssertEqual(frames(media, rels[1]), 0)
        XCTAssertEqual(frames(media, rels[2]), 0)
        XCTAssertFalse(calls().contains { $0.contains("_002.R3D") || $0.contains("_003.R3D") })
        XCTAssertEqual(calls().filter { $0.contains("--outDir") }.count, 3, "same as a one-segment clip")
    }

    // MARK: - Hanging tools, grandchildren, output, leftovers

    func test_breaker_stopsAskingAfterTwoTimeoutsInARow() async throws {
        let hang = try script("braw-still", """
        echo "$*" >> "\(callLog.path)"
        exec sleep 60
        """)
        let rels = (1...5).map { "C00\($0).braw" }
        for r in rels { _ = try clip(r) }
        let start = Date()
        let media = await BackupReportWriter.collectMedia(report(rels), tools: RawStillTools(brawHelper: hang), rawTimeout: 1)
        XCTAssertEqual(calls().count, 2)
        XCTAssertLessThan(Date().timeIntervalSince(start), 15)
        XCTAssertEqual(media.rawHints, [RawStillFormat.braw.notAnsweringHint])
        XCTAssertEqual(RawStillFormat.braw.notAnsweringHint,
                       "BRAW stills: braw-still did not answer for 2 clips in a row; the other BRAW clips have no still.")
    }

    func test_breaker_resetsWhenAToolGivesAnImage() throws {
        let breaker = RawToolBreaker()
        breaker.record(.r3d, timedOut: true)
        breaker.record(.r3d, timedOut: false)
        breaker.record(.r3d, timedOut: true)
        XCTAssertFalse(breaker.isTripped(.r3d))
        breaker.record(.r3d, timedOut: true)
        XCTAssertTrue(breaker.isTripped(.r3d))
        XCTAssertFalse(breaker.isTripped(.braw))
    }

    func test_timeout_killsTheToolsChildrenToo() throws {
        let pidFile = root.appendingPathComponent("child")
        let tool = try script("braw-still", """
        sleep 60 &
        echo $! > "\(pidFile.path)"
        wait
        """)
        let session = RawToolSession(timeout: 1)
        XCTAssertNil(session.run(tool, []))
        XCTAssertTrue(session.timedOut)
        let pid = try XCTUnwrap(Int32(String(contentsOf: pidFile, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)))
        var alive = true
        for _ in 0..<30 where alive {
            alive = kill(pid, 0) == 0
            if alive { Thread.sleep(forTimeInterval: 0.1) }
        }
        XCTAssertFalse(alive, "the tool's child survived the timeout")
    }

    /// The tool runs at background priority: under CPU load it can be starved for
    /// seconds. The payload only just exceeds the cap and the deadline is generous, so
    /// the test checks the cap, not the machine's load.
    func test_toolOutput_isCapped() throws {
        let payload = RawToolSession.maxOutputBytes + 128 * 1024
        let tool = try script("REDline", """
        head -c \(payload) /dev/zero | tr '\\0' 'x'
        echo
        echo "Total Frames: 10"
        """)
        let session = RawToolSession(timeout: 180)
        XCTAssertEqual(session.run(tool, []), 0)
        XCTAssertEqual(session.lastOutput.utf8.count, RawToolSession.maxOutputBytes,
                       "the output past the cap is read and dropped")
    }

    func test_staleWorkFolders_areRemoved() throws {
        let base = root.appendingPathComponent("FilmCan-raw-stills")
        let old = base.appendingPathComponent("old"), fresh = base.appendingPathComponent("fresh")
        for u in [old, fresh] { try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true) }
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-2 * 86_400)],
                                              ofItemAtPath: old.path)
        RawStills.removeStaleWorkFolders(in: base)
        XCTAssertFalse(FileManager.default.fileExists(atPath: old.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: fresh.path))
    }

    // MARK: - .ari frames in the report

    func test_ariFrames_onlyFirstOfFolderIsAVideoRow() {
        var clips = (1...50).map { i in
            BackupReport.Clip(relPath: String(format: "A001C001/A001C001.%07d.ari", i), absolutePath: "/x/\(i)",
                              size: 1, checksum: nil, checksumAlgorithm: nil, isVideo: true, isAudio: false)
        }
        clips.append(BackupReport.Clip(relPath: "B/B.0000001.arx", absolutePath: "/x/b", size: 1, checksum: nil,
                                       checksumAlgorithm: nil, isVideo: true, isAudio: false))
        clips.append(BackupReport.Clip(relPath: "C.mov", absolutePath: "/x/c", size: 1, checksum: nil,
                                       checksumAlgorithm: nil, isVideo: true, isAudio: false))
        let out = BackupReport.oneVideoRowPerFrameFolder(clips)
        XCTAssertEqual(out.filter(\.isVideo).map(\.relPath),
                       ["A001C001/A001C001.0000001.ari", "B/B.0000001.arx", "C.mov"])
        XCTAssertEqual(out.filter(\.isMedia).count, 3, "later frames are compact rows")
    }

    func test_recreatedReport_listsOneVideoRowPerAriFolder() {
        let files = (1...50).map { CatalogFile(relPath: String(format: "F/F.%07d.ari", $0), size: 1) }
        let report = ReportRecreation.build(
            roll: CatalogRoll(configId: nil, projectName: "P", shootDay: "Day01", rollName: "A001", mediaKind: .camera,
                              sourceVolumeUUID: nil, sourcePath: "/Volumes/CARD", firstBackedUp: Date(), files: [], copies: []),
            copy: CatalogCopy(destVolumeUUID: nil, destVolumeName: "D", rollFolderPath: roll.path, verified: true, date: Date()),
            rollFolder: roll.path, filesOnDisk: files,
            checksums: ReportRecreation.Checksums(), now: Date(), appVersion: "t")
        XCTAssertEqual(report.rolls.first?.clips.filter(\.isVideo).count, 1)
    }

    // MARK: - Lookup

    func test_discover_findsToolsInFixedPlaces() throws {
        let apps = root.appendingPathComponent("Applications")
        let red = apps.appendingPathComponent("REDCINE-X Professional/REDCINE-X PRO.app/Contents/MacOS/REDline")
        let art = apps.appendingPathComponent("art-cmd_1.1.1_macos_universal/bin/art-cmd")
        let deepArt = apps.appendingPathComponent("art-cmd_1.1.1_macos_universal/docs/samples/x/art-cmd")
        let toolsFolder = root.appendingPathComponent("Tools")
        let braw = toolsFolder.appendingPathComponent("braw-still/braw-still")
        for u in [red, art, deepArt, braw] {
            try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
            try "#!/bin/bash\n".write(to: u, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: u.path)
        }
        let found = RawStillTools.discover(applications: apps, searchDirs: [], toolsFolder: toolsFolder)
        XCTAssertEqual(found.redline?.path, red.resolvingSymlinksInPath().path)
        XCTAssertEqual(found.artCmd?.path, art.resolvingSymlinksInPath().path)
        XCTAssertEqual(found.brawHelper?.path, braw.resolvingSymlinksInPath().path)

        // A vendor tool that is group-writable is still found (only the helper is held to that rule).
        try FileManager.default.setAttributes([.posixPermissions: 0o775], ofItemAtPath: red.path)
        XCTAssertEqual(RawStillTools.discover(applications: apps, searchDirs: [], toolsFolder: toolsFolder).redline?.path,
                       red.resolvingSymlinksInPath().path)

        // A helper other users can change is not used.
        try FileManager.default.setAttributes([.posixPermissions: 0o777], ofItemAtPath: braw.path)
        XCTAssertNil(RawStillTools.discover(applications: apps, searchDirs: [], toolsFolder: toolsFolder).brawHelper)
        XCTAssertNil(RawStillTools.discover(applications: root.appendingPathComponent("none"), searchDirs: [],
                                            toolsFolder: root.appendingPathComponent("none")).redline)
    }
}
