import AppKit
import AVFoundation
import MediaToolbox
import QuickLookThumbnailing
import VideoToolbox

enum BackupReportWriter {
    static func reportPath(forLog logFilePath: String) -> String {
        ((logFilePath as NSString).deletingPathExtension) + "_report.pdf"
    }

    // MARK: - Thumbnails and durations

    private static let thumbnailSize = CGSize(width: 160, height: 90)

    /// Lets AVFoundation open MXF through Apple's Pro Video Formats readers when they are
    /// installed; a no-op otherwise. Must run before the first AVURLAsset of the process.
    private static let proVideoFormatsRegistered: Void = {
        MTRegisterProfessionalVideoWorkflowFormatReaders()
        VTRegisterProfessionalVideoWorkflowVideoDecoders()
    }()

    private static func withTimeout<T>(_ work: @escaping () async -> T?) async -> T? {
        await withTaskGroup(of: T?.self) { group in
            group.addTask { await work() }
            group.addTask {
                try? await Task.sleep(nanoseconds: 10_000_000_000)
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    /// Stills at 1 s, the middle and the end of the clip; nil when AVFoundation can't
    /// decode it (BRAW, R3D, ARRIRAW, or MXF without Pro Video Formats: see `RawStills`).
    private static func frameStrip(_ url: URL) async -> [NSImage]? {
        _ = proVideoFormatsRegistered
        let asset = AVURLAsset(url: url)
        guard let duration = try? await asset.load(.duration), duration.seconds.isFinite,
              duration.seconds > 0 else { return nil }
        let d = duration.seconds
        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: thumbnailSize.width * 2, height: thumbnailSize.height * 2)
        var stills: [NSImage] = []
        for t in [min(1, d / 2), d / 2, max(0, d - 1)] {
            guard let (cg, _) = try? await gen.image(at: CMTime(seconds: t, preferredTimescale: 600))
            else { continue }
            stills.append(NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height)))
        }
        return stills.isEmpty ? nil : stills
    }

    /// Up to three stills for a video (start, middle, end); one image otherwise.
    static func stills(for path: String, isVideo: Bool, isAudio: Bool) async -> [NSImage] {
        await stills(for: path, isVideo: isVideo, isAudio: isAudio, raw: nil).images
    }

    /// The same; when AVFoundation cannot decode the video, `raw` (a RAW tool) is asked next.
    /// `hint` says why a RAW clip has no still: its tool is not installed, or stopped answering.
    private static func stills(for path: String, isVideo: Bool, isAudio: Bool,
                               raw: (() async -> RawStills.Outcome)?) async -> (images: [NSImage], hint: String?) {
        let fallback = { [NSWorkspace.shared.icon(forFile: path)] }
        if isAudio {
            let cfg = NSImage.SymbolConfiguration(pointSize: 40, weight: .regular)
            guard let wave = NSImage(systemSymbolName: "waveform", accessibilityDescription: nil)?
                .withSymbolConfiguration(cfg) else { return (fallback(), nil) }
            return ([wave], nil)
        }
        let url = URL(fileURLWithPath: path)
        if isVideo, let strip = await withTimeout({ () async -> [NSImage]? in await frameStrip(url) }) {
            return (strip, nil)
        }
        var hint: String?
        if isVideo, let raw {
            let outcome = await raw()
            if !outcome.images.isEmpty {
                return (outcome.images.map { NSImage(cgImage: $0, size: NSSize(width: $0.width, height: $0.height)) }, nil)
            }
            hint = outcome.missing?.installHint ?? outcome.tripped?.notAnsweringHint
        }
        let request = QLThumbnailGenerator.Request(
            fileAt: url, size: thumbnailSize, scale: 2, representationTypes: .thumbnail)
        if let image = await withTimeout({ () async -> NSImage? in
            try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).nsImage
        }) {
            return ([image], hint)
        }
        return (fallback(), hint)
    }

    static func duration(for path: String) async -> TimeInterval? {
        _ = proVideoFormatsRegistered
        return await withTimeout { () async -> TimeInterval? in
            let asset = AVURLAsset(url: URL(fileURLWithPath: path))
            guard let t = try? await asset.load(.duration) else { return nil }
            let s = t.seconds
            return s.isFinite && s >= 0 ? s : nil
        }
    }

    // MARK: - PDF rendering

    private static let pageWidth: CGFloat = 595
    private static let pageHeight: CGFloat = 842
    private static let margin: CGFloat = 36
    private static let rowHeight: CGFloat = 76
    private static let compactRowHeight: CGFloat = 26
    private static let stillW: CGFloat = 96
    private static let stillH: CGFloat = 54
    private static let stillGap: CGFloat = 4
    private static let footerHeight: CGFloat = 24
    private static let cameraLineHeight: CGFloat = 11
    /// Clearance between the checksum line and the first camera line.
    private static let cameraLineGap: CGFloat = 2

    private static func formatBytes(_ b: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: b, countStyle: .file)
    }

    private static func formatClock(_ t: TimeInterval) -> String {
        let total = Int(t.rounded())
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%02d:%02d", m, s)
    }

    private final class Page {
        let ctx: CGContext
        var y: CGFloat = BackupReportWriter.margin
        var number = 0
        let generatedAt: String

        init(ctx: CGContext, generatedAt: String) {
            self.ctx = ctx
            self.generatedAt = generatedAt
        }

        func begin() {
            number += 1
            ctx.beginPDFPage(nil)
            ctx.saveGState()
            ctx.translateBy(x: 0, y: BackupReportWriter.pageHeight)
            ctx.scaleBy(x: 1, y: -1)
            y = BackupReportWriter.margin
        }

        func end() {
            let m = BackupReportWriter.margin
            let fy = BackupReportWriter.pageHeight - m + 6
            text(generatedAt, x: m, y: fy, w: 300, size: 8, color: .gray)
            text("Page \(number)", x: BackupReportWriter.pageWidth - m - 100, y: fy, w: 100,
                 size: 8, color: .gray, align: .right)
            ctx.restoreGState()
            ctx.endPDFPage()
        }

        @discardableResult
        func text(_ s: String, x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat = 14,
                  size: CGFloat, bold: Bool = false, mono: Bool = false,
                  color: NSColor = .black, align: NSTextAlignment = .left,
                  lineBreak: NSLineBreakMode = .byTruncatingMiddle) -> CGFloat {
            let font: NSFont = mono
                ? NSFont.monospacedSystemFont(ofSize: size, weight: .regular)
                : (bold ? NSFont.boldSystemFont(ofSize: size) : NSFont.systemFont(ofSize: size))
            let para = NSMutableParagraphStyle()
            para.alignment = align
            para.lineBreakMode = lineBreak
            let attrs: [NSAttributedString.Key: Any] = [
                .font: font, .foregroundColor: color, .paragraphStyle: para]
            let prev = NSGraphicsContext.current
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
            (s as NSString).draw(with: NSRect(x: x, y: y, width: w, height: h),
                                 options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                                 attributes: attrs)
            NSGraphicsContext.current = prev
            return y + h
        }

        func image(_ img: NSImage, in box: NSRect) {
            let s = img.size
            guard s.width > 0, s.height > 0 else { return }
            let scale = min(box.width / s.width, box.height / s.height)
            let r = NSRect(x: box.minX + (box.width - s.width * scale) / 2,
                           y: box.minY + (box.height - s.height * scale) / 2,
                           width: s.width * scale, height: s.height * scale)
            let prev = NSGraphicsContext.current
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
            img.draw(in: r, from: .zero, operation: .sourceOver, fraction: 1,
                     respectFlipped: true, hints: nil)
            NSGraphicsContext.current = prev
        }

        func line(y: CGFloat) {
            ctx.setStrokeColor(NSColor.lightGray.cgColor)
            ctx.setLineWidth(0.5)
            ctx.move(to: CGPoint(x: BackupReportWriter.margin, y: y))
            ctx.addLine(to: CGPoint(x: BackupReportWriter.pageWidth - BackupReportWriter.margin, y: y))
            ctx.strokePath()
        }
    }

    /// Height of `text` wrapped to `width` in the system font of `size`, so a block is
    /// sized to hold all of it, never cut.
    static func wrappedHeight(_ text: String, width: CGFloat, size: CGFloat, bold: Bool = false) -> CGFloat {
        let font = bold ? NSFont.boldSystemFont(ofSize: size) : NSFont.systemFont(ofSize: size)
        let rect = (text as NSString).boundingRect(
            with: NSSize(width: width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin], attributes: [.font: font])
        return ceil(rect.height) + 2
    }

    /// A note drawn whole, wrapped over as many lines as it needs (next page if it
    /// does not fit). Returns the y below it.
    private static func wrappedNote(_ text: String, on page: Page, y start: CGFloat, width: CGFloat,
                                    maxY: CGFloat, size: CGFloat, color: NSColor, bold: Bool = false) -> CGFloat {
        let h = wrappedHeight(text, width: width, size: size, bold: bold)
        var y = start
        if y + h > maxY, y > BackupReportWriter.margin {
            page.end(); page.begin()
            y = page.y
        }
        return page.text(text, x: margin, y: y, w: width, h: min(h, maxY - y), size: size, bold: bold,
                         color: color, lineBreak: .byWordWrapping)
    }

    /// "xxh128: <hash>", followed by what this backup says about the file.
    private static func checksumLine(_ clip: BackupReport.Clip, _ sum: String) -> String {
        let line = "\(clip.checksumAlgorithm ?? "hash"): \(sum)"
        guard let status = clip.status else { return line }
        return "\(line)  ·  \(status.text)"
    }

    /// The clip's camera values (Sony clip XML), at most two lines; none without values.
    private static func cameraLines(_ clip: BackupReport.Clip) -> [String] {
        guard let cam = clip.camera else { return [] }
        return [cam.exposureLine, cam.imageLine].compactMap { $0 }
    }

    private static func noteLine(_ clip: BackupReport.Clip) -> String? {
        switch (clip.status, clip.note) {
        case (.copiedNotVerified?, let note?): return "Copied, not verified: \(note)"
        case (.copiedNotVerified?, nil): return "Copied, not verified"
        case (_, let note?): return note
        default: return nil
        }
    }

    /// A tinted box: "Failing card" in red, "Worn card" / "Card disconnected" in amber,
    /// one sentence with what happened, then the files concerned.
    private static func healthBlock(_ notice: SourceHealthNotice, on page: Page, y start: CGFloat,
                                    width: CGFloat, maxY: CGFloat, red: NSColor) -> CGFloat {
        let amber = NSColor(calibratedRed: 0.75, green: 0.45, blue: 0.0, alpha: 1)
        let color = notice.level == .failing ? red : amber
        var filesLine: String?
        if !notice.files.isEmpty {
            filesLine = "Files: " + notice.files.joined(separator: ", ") + (notice.moreFiles ? ", and more" : "")
        }
        let inner = width - 16
        // Sized from the wrapped text so the advice and the last file are never cut.
        let sentenceH = wrappedHeight(notice.sentence, width: inner, size: 9)
        let filesH = filesLine.map { wrappedHeight($0, width: inner, size: 8) } ?? 0
        let height = 6 + 16 + sentenceH + filesH + 6
        var top = start
        if top + height > maxY {
            page.end(); page.begin()
            top = page.y
        }
        let box = CGRect(x: margin, y: top, width: width, height: height)
        page.ctx.setFillColor(color.withAlphaComponent(0.08).cgColor)
        page.ctx.fill(box)
        page.ctx.setStrokeColor(color.cgColor)
        page.ctx.setLineWidth(1)
        page.ctx.stroke(box)
        var y = page.text("\(notice.title): \(notice.card)", x: margin + 8, y: top + 6, w: inner, h: 16,
                          size: 11, bold: true, color: color)
        y = page.text(notice.sentence, x: margin + 8, y: y, w: inner, h: sentenceH, size: 9,
                      lineBreak: .byWordWrapping)
        if let filesLine {
            page.text(filesLine, x: margin + 8, y: y, w: inner, h: filesH, size: 8, color: .darkGray,
                          lineBreak: .byWordWrapping)
        }
        return top + height + 4
    }

    /// Safe off the main thread: draws only into its own PDF `CGContext`, through an
    /// `NSGraphicsContext` made for it and set as current on the calling thread only.
    static func render(_ report: BackupReport, thumbnails: [String: [NSImage]],
                       durations: [String: TimeInterval], notes: [String] = [], to url: URL) throws {
        var box = CGRect(x: 0, y: 0, width: pageWidth, height: pageHeight)
        guard let ctx = CGContext(url as CFURL, mediaBox: &box, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        let df = DateFormatter()
        df.dateStyle = .medium
        df.timeStyle = .short
        let page = Page(ctx: ctx, generatedAt: "Generated \(df.string(from: Date()))")
        let contentW = pageWidth - 2 * margin
        let maxY = pageHeight - margin - footerHeight

        page.begin()

        // Header
        var y = page.text("FilmCan backup report", x: margin, y: page.y, w: contentW, h: 26, size: 20, bold: true)
        y += 4
        y = page.text(report.projectName, x: margin, y: y, w: contentW, h: 18, size: 13, bold: true)
        let shoot = [report.episode, report.day, report.unit].filter { !$0.isEmpty }.joined(separator: " · ")
        if !shoot.isEmpty { y = page.text(shoot, x: margin, y: y, w: contentW, size: 10, color: .darkGray) }
        y = page.text("Destination: \(report.destinationVolumeName) — \(report.destinationPath)",
                      x: margin, y: y, w: contentW, size: 10)
        let secs = max(0, report.endedAt.timeIntervalSince(report.startedAt))
        let red = NSColor(calibratedRed: 0.8, green: 0.1, blue: 0.1, alpha: 1)
        let green = NSColor(calibratedRed: 0.1, green: 0.55, blue: 0.2, alpha: 1)
        let status: (String, NSColor)
        if let recreated = report.recreated {
            y = page.text("Backed up \(df.string(from: report.startedAt))", x: margin, y: y, w: contentW, size: 10)
            y = page.text("Report created after the backup, on \(df.string(from: recreated.createdAt)), from what is on the drive.",
                          x: margin, y: y, w: contentW, size: 10)
            status = (recreated.statusText,
                      recreated.hasProblems ? red : recreated.isFullyRechecked ? green : .darkGray)
        } else {
            y = page.text("\(df.string(from: report.startedAt)) → \(df.string(from: report.endedAt))  (\(formatClock(secs)))",
                          x: margin, y: y, w: contentW, size: 10)
            // Counted per file: never one "verified" for files the run did not check.
            status = (report.statusLine, !report.success ? red : report.verified ? green : .darkGray)
        }
        y = page.text(status.0, x: margin, y: y + 2, w: contentW, h: 16, size: 12, bold: true, color: status.1)
        if let a = report.alert, !a.isEmpty {
            y = wrappedNote(a, on: page, y: y, width: contentW, maxY: maxY, size: 9, color: red, bold: true)
        }
        if let w = report.warning, !w.isEmpty {
            y = wrappedNote(w, on: page, y: y, width: contentW, maxY: maxY, size: 9, color: .orange)
        }
        for notice in report.sourceHealthNotices {
            y = healthBlock(notice, on: page, y: y + 4, width: contentW, maxY: maxY, red: red)
        }
        y = page.text("FilmCan \(report.appVersion)", x: margin, y: y, w: contentW, size: 8, color: .gray)
        y += 8
        page.line(y: y)
        y += 8

        // Summary
        y = page.text("Summary", x: margin, y: y, w: contentW, h: 16, size: 12, bold: true)
        for roll in report.rolls {
            let lines: CGFloat = roll.checksumList == nil ? 14 : 14 + 12 + 12
            if y + lines > maxY {
                page.end(); page.begin()
                y = page.y
            }
            y = page.text("\(roll.name)  ·  \(roll.mediaKind.displayName)  ·  \(UIStrings.files(roll.clips.count))  ·  \(formatBytes(roll.totalBytes))",
                          x: margin, y: y, w: contentW, size: 10)
            if let list = roll.checksumList {
                // The full hash on its own line: a truncated one proves nothing.
                y = page.text("Checksum list \(list.fileName), SHA-256:", x: margin + 12, y: y,
                              w: contentW - 12, h: 12, size: 8, color: .darkGray)
                y = page.text(list.sha256, x: margin + 12, y: y, w: contentW - 12, h: 12,
                              size: 7, mono: true, color: .darkGray, lineBreak: .byClipping)
            }
        }
        if let missing = report.recreated?.missingFiles, !missing.isEmpty {
            y += 6
            y = page.text("In the checksum list, missing from the drive", x: margin, y: y, w: contentW,
                          h: 14, size: 10, bold: true, color: red)
            for name in missing.prefix(12) {
                y = page.text(name, x: margin, y: y, w: contentW, size: 8, color: .darkGray)
            }
            if missing.count > 12 {
                y = page.text("and \(missing.count - 12) more", x: margin, y: y, w: contentW, size: 8, color: .darkGray)
            }
        }
        // Which free tool would give stills of the RAW clips left without one.
        if !notes.isEmpty { y += 4 }
        for note in notes {
            if y + 12 > maxY {
                page.end(); page.begin()
                y = page.y
            }
            y = page.text(note, x: margin, y: y, w: contentW, h: 12, size: 8, color: .darkGray)
        }
        y += 10
        page.y = y

        // Rolls
        for roll in report.rolls {
            func rollTitle(cont: Bool) {
                page.y = page.text(cont ? "\(roll.name) (cont.)" : roll.name,
                                   x: margin, y: page.y, w: contentW, h: 18, size: 13, bold: true) + 2
                page.line(y: page.y)
                page.y += 4
            }
            if page.y + 18 + 4 + rowHeight > maxY {
                page.end(); page.begin()
            }
            rollTitle(cont: false)

            for clip in roll.clips {
                let cameraLines = cameraLines(clip)
                let cameraBlock = cameraLines.isEmpty ? 0 : cameraLineGap + CGFloat(cameraLines.count) * cameraLineHeight
                let height = clip.isMedia ? rowHeight + cameraBlock : compactRowHeight
                if page.y + height > maxY {
                    page.end(); page.begin()
                    rollTitle(cont: true)
                }
                let top = page.y
                guard clip.isMedia else {
                    page.text(clip.relPath, x: margin, y: top + 3, w: contentW - 80, size: 8, color: .darkGray)
                    page.text(formatBytes(clip.size), x: pageWidth - margin - 80, y: top + 3, w: 80,
                              size: 8, color: .darkGray, align: .right)
                    if let sum = clip.checksum {
                        page.text(checksumLine(clip, sum), x: margin, y: top + 14,
                                  w: contentW, size: 7, mono: true, color: .gray)
                    } else if let note = noteLine(clip) {
                        page.text(note, x: margin, y: top + 14, w: contentW, size: 7, color: .orange)
                    }
                    page.y = top + height
                    continue
                }
                for (i, img) in (thumbnails[clip.absolutePath] ?? []).prefix(3).enumerated() {
                    let x = margin + CGFloat(i) * (stillW + stillGap)
                    page.image(img, in: NSRect(x: x, y: top + 5, width: stillW, height: stillH))
                }
                let tx = margin + 3 * stillW + 2 * stillGap + 10
                let textW = contentW - (tx - margin)
                let sideW: CGFloat = 70
                page.text(clip.name, x: tx, y: top + 6, w: textW - sideW, size: 10, bold: true)
                page.text(formatBytes(clip.size), x: tx + textW - sideW, y: top + 6, w: sideW, size: 10, align: .right)
                page.text(clip.relPath, x: tx, y: top + 21, w: textW - sideW, size: 8, color: .gray)
                if let d = durations[clip.absolutePath] {
                    page.text(formatClock(d), x: tx + textW - sideW, y: top + 21, w: sideW,
                              size: 9, color: .darkGray, align: .right)
                }
                if let sum = clip.checksum {
                    page.text(checksumLine(clip, sum), x: margin, y: top + stillH + 8,
                              w: contentW, size: 7, mono: true, color: .darkGray)
                } else if let note = noteLine(clip) {
                    page.text(note, x: margin, y: top + stillH + 8, w: contentW, size: 8, color: .orange)
                }
                for (i, line) in cameraLines.enumerated() {
                    page.text(line, x: margin, y: top + rowHeight - 4 + cameraLineGap + CGFloat(i) * cameraLineHeight,
                              w: contentW, size: 7, color: .darkGray)
                }
                page.y = top + height
            }
            page.y += 10
        }

        page.end()
        ctx.closePDF()
    }

    // MARK: - Entry point

    /// Writes the report next to the log, or where the log would have gone when the
    /// log is off (falls back to the app's log folder when that place is not writable).
    static func generate(result: TransferResult, config: BackupConfiguration,
                         preset: OrganizationPreset? = nil, sources: [String] = []) async -> String? {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let report = BackupReport.build(result: result, config: config, appVersion: version)
        return await write(report, toPath: reportPath(for: result, config: config,
                                                      preset: preset, sources: sources))
    }

    static func reportPath(for result: TransferResult, config: BackupConfiguration,
                           preset: OrganizationPreset?, sources: [String]) -> String {
        if let log = result.logFilePath { return reportPath(forLog: log) }
        let destination = result.destinationResults.first?.destinationPath ?? result.destination
        let planned = reportPath(forLog: BackupLogWriter.plannedLogPath(
            config: config, destination: destination, sources: sources, preset: preset))
        let dir = (planned as NSString).deletingLastPathComponent
        let fm = FileManager.default
        if (try? fm.createDirectory(atPath: dir, withIntermediateDirectories: true)) != nil,
           fm.isWritableFile(atPath: dir) {
            return planned
        }
        return (BackupLogWriter.appSupportLogDirectory() as NSString)
            .appendingPathComponent((planned as NSString).lastPathComponent)
    }

    /// Creates a report after the fact for one roll of the catalog on one connected
    /// drive, in the reports folder on this Mac. `recheck` re-reads every file (slow).
    /// Returns the PDF's path, nil when the roll is not reachable or the PDF failed.
    static func recreate(roll: CatalogRoll, copy: CatalogCopy, recheck: Bool,
                         base: URL = ReportArchive.baseURL(), now: Date = Date()) async -> String? {
        guard let rollFolder = ReportRecreation.currentRollFolder(
            copy: copy, mountedRootsByUUID: ReportRecreation.mountedRootsByUUID(),
            exists: { FileManager.default.fileExists(atPath: $0) }) else { return nil }
        let files = MediaCatalogStore.listFiles(inRollFolder: rollFolder, only: copy.flatRollFiles)
        let checksums = ReportRecreation.checksums(rollFolder: rollFolder)
        let rechecked = recheck && checksums.found
            ? ReportRecreation.recheck(rollFolder: rollFolder, filesOnDisk: files, checksums: checksums)
            : nil
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        var report = ReportRecreation.build(
            roll: roll, copy: copy, rollFolder: rollFolder, filesOnDisk: files,
            checksums: checksums, rechecked: rechecked,
            existsOnDrive: { FileManager.default.fileExists(atPath: (rollFolder as NSString).appendingPathComponent($0)) },
            now: now, appVersion: version)
        if !report.rolls.isEmpty {
            report.rolls[0].checksumList = .latestASCMHL(rollFolder: rollFolder)
            for i in report.rolls[0].clips.indices {
                report.rolls[0].clips[i].camera = BackupReport.cameraMetadata(for: report.rolls[0].clips[i])
            }
        }
        let target = ReportRecreation.outputURL(roll: roll, copy: copy, base: base)
        do {
            try FileManager.default.createDirectory(at: target.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
        } catch {
            DebugLog.warn("Report: cannot create \(target.deletingLastPathComponent().path): \(error.localizedDescription)")
            return nil
        }
        return await write(report, toPath: target.path)
    }

    /// What the PDF draws beside the report: stills, durations, and one line per RAW format
    /// whose tool is not installed.
    struct Media {
        var thumbnails: [String: [NSImage]] = [:]
        var durations: [String: TimeInterval] = [:]
        var rawHints: [String] = []
    }

    static func collectMedia(_ report: BackupReport, tools: RawStillTools,
                             rawTimeout: TimeInterval = RawStills.defaultTimeout) async -> Media {
        let targets = report.rolls.flatMap { roll in
            roll.clips.filter(\.isMedia).map { (clip: $0, rollFolder: URL(fileURLWithPath: roll.folderPath)) }
        }
        // An .ari/.arx file is one frame: only the first of its folder is handed to art-cmd,
        // picked here once rather than by listing a folder of thousands for every frame.
        var firstFrame: [String: String] = [:]
        for (c, _) in targets where ["ari", "arx"].contains((c.absolutePath as NSString).pathExtension.lowercased()) {
            let dir = (c.absolutePath as NSString).deletingLastPathComponent
            if firstFrame[dir].map({ c.absolutePath < $0 }) ?? true { firstFrame[dir] = c.absolutePath }
        }
        func asksRawTool(_ path: String) -> Bool {
            guard ["ari", "arx"].contains((path as NSString).pathExtension.lowercased()) else { return true }
            return firstFrame[(path as NSString).deletingLastPathComponent] == path
        }
        RawStills.removeStaleWorkFolders()
        let breaker = RawToolBreaker()
        var media = Media()
        var hints = Set<String>()
        var index = 0
        await withTaskGroup(of: (String, [NSImage], TimeInterval?, String?).self) { group in
            func addNext() {
                guard index < targets.count else { return }
                let (c, rollFolder) = targets[index]; index += 1
                let clipURL = URL(fileURLWithPath: c.absolutePath)
                let raw: (() async -> RawStills.Outcome)? = asksRawTool(c.absolutePath) ? {
                    await RawStills.stillsInBackground(clip: clipURL, rollFolder: rollFolder,
                                                       tools: tools, timeout: rawTimeout, breaker: breaker)
                } : nil
                group.addTask {
                    async let img = stills(for: c.absolutePath, isVideo: c.isVideo, isAudio: c.isAudio, raw: raw)
                    async let dur = duration(for: c.absolutePath)
                    let (images, miss) = await img
                    return (c.absolutePath, images, await dur, miss)
                }
            }
            for _ in 0..<4 { addNext() }
            while let (path, img, dur, miss) = await group.next() {
                if !img.isEmpty { media.thumbnails[path] = img }
                if let dur { media.durations[path] = dur }
                if let miss { hints.insert(miss) }
                addNext()
            }
        }
        media.rawHints = RawStillFormat.allCases.flatMap { [$0.installHint, $0.notAnsweringHint] }.filter(hints.contains)
        return media
    }

    /// Thumbnails, durations, then the PDF at `finalPath` (replaced if present), then
    /// its CSV and JSON next to it.
    static func write(_ report: BackupReport, toPath finalPath: String,
                      tools: RawStillTools = RawStillTools.discover(),
                      rawTimeout: TimeInterval = RawStills.defaultTimeout) async -> String? {
        let media = await collectMedia(report, tools: tools, rawTimeout: rawTimeout)
        let tmpURL = URL(fileURLWithPath: finalPath + ".tmp")
        let finalURL = URL(fileURLWithPath: finalPath)
        do {
            // Rendered on this (background) task, never on the main thread: a report
            // of hundreds of clips would otherwise freeze the window.
            try render(report, thumbnails: media.thumbnails, durations: media.durations,
                       notes: media.rawHints, to: tmpURL)
            if FileManager.default.fileExists(atPath: finalPath) {
                _ = try FileManager.default.replaceItemAt(finalURL, withItemAt: tmpURL)
            } else {
                try FileManager.default.moveItem(at: tmpURL, to: finalURL)
            }
            writeCompanions(report, pdfPath: finalPath)
            return finalPath
        } catch {
            try? FileManager.default.removeItem(at: tmpURL)
            DebugLog.warn("Backup report failed: \(error)")
            return nil
        }
    }
}
