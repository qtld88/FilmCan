import XCTest
import PDFKit
@testable import FilmCan

/// Sony clip XML (`<clip>M01.XML`) read from the destination copy and shown in the
/// report. Fixtures follow AlphaReplica's `SonyTests` (GPL-3.0, like FilmCan).
@MainActor
final class SonyClipXMLTests: XCTestCase {
    private var tmp: URL!
    private let fm = FileManager.default

    override func setUp() async throws {
        tmp = fm.temporaryDirectory.appendingPathComponent("SonyClipXML-\(UUID().uuidString)")
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? fm.removeItem(at: tmp)
    }

    /// A VENICE-style document (CameraAttributes, no Device element).
    static func veniceXML(codec: String = "F55_X-OCN_LT_8192_4320") -> String {
        """
        <?xml version="1.0" encoding="UTF-8" standalone="no" ?>
        <NonRealTimeMeta xmlns="urn:schemas-professionalDisc:nonRealTimeMeta:ver.2.00" xmlns:lib="urn:schemas-professionalDisc:lib:ver.2.00">
          <Duration value="240"/>
          <LtcChangeTable tcFps="24">
            <LtcChange frameCount="0" status="increment" value="15304210"/>
            <LtcChange frameCount="239" status="end" value="14394210"/>
          </LtcChangeTable>
          <VideoFormat>
            <VideoRecPort port="MXF"/>
            <VideoFrame captureFps="24p" formatFps="24p" videoCodec="\(codec)"/>
            <VideoLayout aspectRatio="256:135" numOfVerticalLine="4320" pixel="8192" pixelAspect="1:1"/>
          </VideoFormat>
          <AudioFormat numOfChannel="4"/>
          <AcquisitionRecord>
            <Group name="LensUnitMetadataSet">
              <Item name="IrisTNumber" value="2.80"/>
              <Item name="LensZoomActualFocalLength" value="40.00mm"/>
            </Group>
            <Group name="CameraUnitMetadataSet">
              <Item name="ExposureIndexOfPhotoMeter" value="800"/>
              <Item name="NeutralDensityFilterWheelSetting" value="4"/>
              <Item name="ShutterSpeed_Angle" value="180.00deg"/>
              <Item name="ISOSensitivity" value="800"/>
              <Item name="WhiteBalance" value="5600"/>
              <Item name="TintCorrection" value="0"/>
              <Item name="CaptureGammaEquation" value="s-log3-cine"/>
              <Item name="CaptureColorPrimaries" value="s-gamut3-cine"/>
              <Item name="CameraAttributes" value="MPC-3628 0001234 Version1.00"/>
            </Group>
          </AcquisitionRecord>
        </NonRealTimeMeta>
        """
    }

    /// An FX-style document (Device and Lens elements, XAVC, 23.98p).
    static let fxXML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <NonRealTimeMeta xmlns="urn:schemas-professionalDisc:nonRealTimeMeta:ver.2.00">
          <Duration value="48"/>
          <LtcChangeTable tcFps="24"><LtcChange frameCount="0" status="increment" value="00000001"/></LtcChangeTable>
          <VideoFormat><VideoFrame videoCodec="AVC_3840_2160_HP@L51" captureFps="23.98p" formatFps="23.98p"/>
            <VideoLayout pixel="3840" numOfVerticalLine="2160" aspectRatio="16:9"/></VideoFormat>
          <Device manufacturer="Sony" modelName="TEST-CAM" serialNo="9990001"/>
          <Lens modelName="Test Zoom 24-70mm"/>
        </NonRealTimeMeta>
        """

    // MARK: - Parser

    func test_parse_veniceDocument_extractsEveryField() throws {
        let m = try XCTUnwrap(SonyClipXML.parse(Data(Self.veniceXML().utf8)))
        XCTAssertEqual(m.timecode, "10:42:30:15")
        XCTAssertEqual(m.codec, "X-OCN LT")
        XCTAssertEqual(m.resolution, "8192×4320")
        XCTAssertEqual(m.fps, "24")
        XCTAssertEqual(m.camera, "VENICE 2")
        XCTAssertEqual(m.serial, "0001234")
        XCTAssertEqual(m.iso, "800")
        XCTAssertEqual(m.whiteBalance, "5600")
        XCTAssertEqual(m.tint, "0")
        XCTAssertNil(m.lens)
        XCTAssertEqual(m.focalLength, "40mm")
        XCTAssertEqual(m.shutter, "180°")
        XCTAssertEqual(m.iris, "T2.8")
        XCTAssertEqual(m.nd, "1/4")
        XCTAssertEqual(m.sensorFps, "24")
        XCTAssertEqual(m.gamma, "s-gamut3-cine / s-log3-cine")
    }

    func test_parse_deviceAndLensElements() throws {
        let m = try XCTUnwrap(SonyClipXML.parse(Data(Self.fxXML.utf8)))
        XCTAssertEqual(m.codec, "AVC HP@L51")
        XCTAssertEqual(m.fps, "23.976")
        XCTAssertEqual(m.timecode, "01:00:00:00")
        XCTAssertEqual(m.camera, "TEST-CAM")
        XCTAssertEqual(m.serial, "9990001")
        XCTAssertEqual(m.lens, "Test Zoom 24-70mm")
        XCTAssertNil(m.iso)
        XCTAssertNil(m.nd)
    }

    func test_parse_otherOrGarbledDocuments_giveNil() {
        XCTAssertNil(SonyClipXML.parse(Data("<Other><Item name=\"WhiteBalance\" value=\"5600\"/></Other>".utf8)))
        XCTAssertNil(SonyClipXML.parse(Data("not xml".utf8)))
        XCTAssertNil(SonyClipXML.parse(Data()))
        let truncated = String(Self.veniceXML().prefix(400))
        XCTAssertNil(SonyClipXML.parse(Data(truncated.utf8)))
        XCTAssertNil(SonyClipXML.parse(Data("<NonRealTimeMeta/>".utf8)), "a Sony document with nothing in it")
    }

    /// No external entity is fetched: the document still parses, the entity stays unread.
    func test_parse_externalEntity_isNotResolved() throws {
        let secret = tmp.appendingPathComponent("secret.txt")
        try "TOPSECRET".write(to: secret, atomically: true, encoding: .utf8)
        let xml = """
            <?xml version="1.0"?>
            <!DOCTYPE NonRealTimeMeta [<!ENTITY x SYSTEM "\(secret.absoluteString)">]>
            <NonRealTimeMeta><Device modelName="&x;"/><Item name="WhiteBalance" value="5600"/></NonRealTimeMeta>
            """
        let m = SonyClipXML.parse(Data(xml.utf8))
        XCTAssertFalse((m?.camera ?? "").contains("TOPSECRET"))
    }

    /// Values come from a card: control characters go, long values are cut.
    func test_parse_untrustedValues_areCleaned() throws {
        let long = String(repeating: "L", count: 500)
        let xml = """
            <NonRealTimeMeta><Device modelName="CAM&#10;ONE" serialNo="\(long)"/></NonRealTimeMeta>
            """
        let m = try XCTUnwrap(SonyClipXML.parse(Data(xml.utf8)))
        XCTAssertEqual(m.camera, "CAM ONE")
        XCTAssertLessThanOrEqual(m.serial?.count ?? 0, SonyClipXML.maxValueLength)
    }

    func test_helpers_timecodeRateCodec() {
        XCTAssertEqual(SonyClipXML.timecode("04104808"), "08:48:10:04")
        XCTAssertEqual(SonyClipXML.timecode("40000001"), "01:00:00;00", "drop-frame flag")
        XCTAssertNil(SonyClipXML.timecode("zz"))
        XCTAssertNil(SonyClipXML.timecode("0A000010"), "not BCD")
        XCTAssertNil(SonyClipXML.timecode("00000025"), "hour 25")
        XCTAssertEqual(SonyClipXML.rate("25p"), 25)
        XCTAssertEqual(SonyClipXML.rate("59.94i") ?? 0, 60000.0 / 1001, accuracy: 0.0001)
        XCTAssertNil(SonyClipXML.rate("p"))
        XCTAssertEqual(SonyClipXML.codecName("F55_X-OCN_XT_8192_4320"), "X-OCN XT")
        XCTAssertEqual(SonyClipXML.codecName("ProRes4444_4096_2160"), "ProRes 4444")
        XCTAssertEqual(SonyClipXML.trimNumber("6.90"), "6.9")
        XCTAssertEqual(SonyClipXML.trimNumber("0.00000"), "0")
    }

    // MARK: - Sidecar on disk

    func test_info_readsTheSidecarBesideTheClip() throws {
        let clip = tmp.appendingPathComponent("C0001.MP4")
        try Data(repeating: 1, count: 64).write(to: clip)
        XCTAssertNil(SonyClipXML.sidecar(for: clip))
        XCTAssertNil(SonyClipXML.info(for: clip))
        try Self.veniceXML().write(to: tmp.appendingPathComponent("C0001M01.xml"), atomically: true, encoding: .utf8)
        XCTAssertEqual(SonyClipXML.info(for: clip)?.timecode, "10:42:30:15")
        let other = tmp.appendingPathComponent("C0003.MXF")
        try Data(repeating: 1, count: 64).write(to: other)
        XCTAssertNil(SonyClipXML.info(for: other), "another clip's XML is not used")
    }

    func test_info_oversizedOrSymlinkedSidecar_isIgnored() throws {
        let clip = tmp.appendingPathComponent("C0002.MXF")
        try Data(repeating: 1, count: 64).write(to: clip)
        let xml = tmp.appendingPathComponent("C0002M01.XML")
        let padding = String(repeating: " ", count: SonyClipXML.maxSidecarBytes)
        try (Self.veniceXML() + padding).write(to: xml, atomically: true, encoding: .utf8)
        XCTAssertNil(SonyClipXML.info(for: clip), "over the size cap")

        try fm.removeItem(at: xml)
        let elsewhere = tmp.appendingPathComponent("elsewhere.xml")
        try Self.veniceXML().write(to: elsewhere, atomically: true, encoding: .utf8)
        try fm.createSymbolicLink(at: xml, withDestinationURL: elsewhere)
        XCTAssertNil(SonyClipXML.info(for: clip), "a link is not followed")
    }

    // MARK: - Report

    /// Real fan-out run of a Sony card (C0001.MP4 + its XML, C0002.MP4 without one).
    private func runSonyBackup() async throws -> (TransferResult, BackupConfiguration, URL, URL) {
        let card = tmp.appendingPathComponent("SONY")
        let clipDir = card.appendingPathComponent("PRIVATE/M4ROOT/CLIP")
        try fm.createDirectory(at: clipDir, withIntermediateDirectories: true)
        for n in ["C0001.MP4", "C0002.MP4"] {
            try Data((0..<16 * 1024).map { _ in UInt8.random(in: 0...255) }).write(to: clipDir.appendingPathComponent(n))
        }
        try Self.veniceXML(codec: "AVC_3840_2160_HP@L51").write(
            to: clipDir.appendingPathComponent("C0001M01.XML"), atomically: true, encoding: .utf8)
        let dest = tmp.appendingPathComponent("dest")
        try fm.createDirectory(at: dest, withIntermediateDirectories: true)
        let cfg = FanOutCopier.Configuration(
            sources: [card.path],
            destinations: [DestWriter.Config(destPath: dest.path, displayName: "D1",
                                             verifyMode: .fast, requiresFullFsync: false, chunkSize: 32768)],
            verifyMode: .fast, mhlBasePath: nil, dryRun: false, progressHandler: nil)
        let results = try await FanOutCopier(config: cfg).run()
        var fan = TransferResult(configurationName: "Proj", destination: dest.path,
                                 startTime: Date(), endTime: Date(), success: true)
        fan.destinationResults = results
        let exploded = TransferViewModel().explodeFanOutResult(fan, configName: "Proj")
        var config = BackupConfiguration()
        config.name = "Proj"
        return (exploded[0], config, card, dest)
    }

    private func clip(_ report: BackupReport, _ suffix: String) throws -> BackupReport.Clip {
        try XCTUnwrap(report.rolls.flatMap(\.clips).first { $0.relPath.hasSuffix(suffix) })
    }

    /// Read from the destination copy: the card's XML can be gone, the values stay.
    func test_build_readsTheXMLFromTheDestination() async throws {
        let (result, config, card, dest) = try await runSonyBackup()
        try fm.removeItem(at: card.appendingPathComponent("PRIVATE/M4ROOT/CLIP/C0001M01.XML"))
        let report = BackupReport.build(result: result, config: config, appVersion: "1")
        let c1 = try clip(report, "C0001.MP4")
        XCTAssertEqual(c1.camera?.timecode, "10:42:30:15")
        XCTAssertEqual(c1.camera?.iso, "800")
        XCTAssertNil(try clip(report, "C0002.MP4").camera)
        XCTAssertNil(try clip(report, "C0001M01.XML").camera, "only clips get camera values")

        let destXML = try XCTUnwrap(SonyClipXML.sidecar(for: URL(fileURLWithPath: c1.absolutePath)))
        XCTAssertTrue(destXML.path.hasPrefix(dest.path), destXML.path)
        try fm.removeItem(at: destXML)
        XCTAssertNil(try clip(BackupReport.build(result: result, config: config, appVersion: "1"), "C0001.MP4").camera)
    }

    func test_json_carriesCameraObject_nullWhenAbsent() async throws {
        let (result, config, _, _) = try await runSonyBackup()
        let report = BackupReport.build(result: result, config: config, appVersion: "1")
        let obj = try XCTUnwrap(JSONSerialization.jsonObject(with: BackupReportWriter.jsonData(report)) as? [String: Any])
        XCTAssertEqual(obj["schemaVersion"] as? Int, 1)
        let files = try XCTUnwrap(obj["files"] as? [[String: Any]])
        let f1 = try XCTUnwrap(files.first { ($0["path"] as? String)?.hasSuffix("C0001.MP4") == true })
        let cam = try XCTUnwrap(f1["camera"] as? [String: Any])
        XCTAssertEqual(cam["timecode"] as? String, "10:42:30:15")
        XCTAssertEqual(cam["model"] as? String, "VENICE 2")
        XCTAssertNil(cam["camera"], "files[].camera.model, not files[].camera.camera")
        XCTAssertEqual(cam["iso"] as? String, "800")
        XCTAssertEqual(cam["whiteBalance"] as? String, "5600")
        XCTAssertEqual(cam["shutter"] as? String, "180°")
        XCTAssertEqual(cam["nd"] as? String, "1/4")
        XCTAssertEqual(cam["gamma"] as? String, "s-gamut3-cine / s-log3-cine")
        XCTAssertTrue(cam["lens"] is NSNull, "every camera key is present, null when unknown")
        XCTAssertEqual(Set(cam.keys), Set(SonyClipXML.Metadata.jsonKeys))
        let f2 = try XCTUnwrap(files.first { ($0["path"] as? String)?.hasSuffix("C0002.MP4") == true })
        XCTAssertTrue(f2["camera"] is NSNull)
        // CSV unchanged.
        XCTAssertEqual(BackupReportWriter.csvText(report).components(separatedBy: "\r\n").first,
                       "roll,path,size,status,xxh128,destination,note")
    }

    func test_pdf_showsCameraValuesUnderTheStills() async throws {
        let (result, config, _, _) = try await runSonyBackup()
        let report = BackupReport.build(result: result, config: config, appVersion: "1")
        let url = tmp.appendingPathComponent("r.pdf")
        try BackupReportWriter.render(report, thumbnails: [:], durations: [:], to: url)
        let text = try XCTUnwrap(PDFDocument(url: url)?.string)
        for token in ["TC 10:42:30:15", "VENICE 2", "EI 800", "5600K", "180°", "ND 1/4", "T2.8", "s-log3-cine"] {
            XCTAssertTrue(text.contains(token), "\(token) missing: \(text)")
        }
    }

    /// Many Sony clips: rows stay on the page, nothing overlaps the footer.
    func test_pdf_manyCameraRows_paginate() throws {
        let meta = try XCTUnwrap(SonyClipXML.parse(Data(Self.veniceXML().utf8)))
        let clips = (0..<30).map { i -> BackupReport.Clip in
            var c = BackupReport.Clip(relPath: String(format: "C%04d.MP4", i), absolutePath: "/d/A/C\(i).MP4",
                                      size: 10, checksum: "abc", checksumAlgorithm: "xxh128",
                                      isVideo: true, isAudio: false)
            c.camera = meta
            return c
        }
        let report = BackupReport(projectName: "P", episode: "", day: "", unit: "", destinationPath: "/d",
                                  destinationVolumeName: "D", startedAt: Date(), endedAt: Date(),
                                  success: true, verified: true, warning: nil,
                                  rolls: [.init(name: "A", folderPath: "/d/A", mediaKind: .camera, clips: clips)],
                                  appVersion: "1")
        let url = tmp.appendingPathComponent("many.pdf")
        try BackupReportWriter.render(report, thumbnails: [:], durations: [:], to: url)
        let doc = try XCTUnwrap(PDFDocument(url: url))
        XCTAssertGreaterThan(doc.pageCount, 3)
        XCTAssertTrue(doc.string?.contains("C0029.MP4") == true)
    }
}
