import AppKit
import AVFoundation
import MediaToolbox
import QuickLookThumbnailing
import UniformTypeIdentifiers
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

    enum Timed<T> {
        case done(T?)
        case timedOut
    }

    /// `work`, or `.timedOut` after `seconds`. Does not wait for work that ignores its
    /// cancellation: a read stuck on a drive that no longer answers is left behind.
    static func withTimeout<T>(seconds: TimeInterval = 10, _ work: @escaping () async -> T?) async -> Timed<T> {
        let lock = NSLock()
        var waiting: CheckedContinuation<Timed<T>, Never>?
        func finish(_ value: Timed<T>) {
            lock.lock()
            let c = waiting
            waiting = nil
            lock.unlock()
            c?.resume(returning: value)
        }
        return await withTaskCancellationHandler {
            await withCheckedContinuation { c in
                lock.withLock { waiting = c }
                let task = Task.detached(priority: .utility) { finish(.done(await work())) }
                if Task.isCancelled { finish(.timedOut) }
                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + seconds) {
                    finish(.timedOut)
                    task.cancel()
                }
            }
        } onCancel: {
            finish(.timedOut)
        }
    }

    /// Two reads in a row without an answer: the drive is not asked for the other pictures,
    /// or a report of hundreds of clips would wait for each of them.
    final class DriveAnswers: @unchecked Sendable {
        private let lock = NSLock()
        private var inARow = 0
        private var stopped = false
        var gaveUp: Bool { lock.withLock { stopped } }
        func answered() { lock.withLock { inARow = 0 } }
        /// A report cut short did not wait for the drive.
        func timedOut() {
            guard !Task.isCancelled else { return }
            lock.withLock { inARow += 1; if inARow >= 2 { stopped = true } }
        }
        static let note = L("The drive stopped answering while the pictures were read: some clips have none.")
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
        await stills(for: path, isVideo: isVideo, isAudio: isAudio, raw: nil, drive: DriveAnswers()).images
    }

    /// The same; when AVFoundation cannot decode the video, `raw` (a RAW tool) is asked next.
    /// `hint` says why a RAW clip has no still: its tool is not installed, or stopped answering.
    private static func stills(for path: String, isVideo: Bool, isAudio: Bool,
                               raw: (() async -> RawStills.Outcome)?,
                               drive: DriveAnswers) async -> (images: [NSImage], hint: String?) {
        if isAudio {
            let cfg = NSImage.SymbolConfiguration(pointSize: 40, weight: .regular)
            if let wave = NSImage(systemSymbolName: "waveform", accessibilityDescription: nil)?
                .withSymbolConfiguration(cfg) { return ([wave], nil) }
        }
        // The icon of the file's type: the drive is not read for it.
        let typeIcon = { () -> [NSImage] in
            let type = UTType(filenameExtension: (path as NSString).pathExtension) ?? .data
            return [NSWorkspace.shared.icon(for: type)]
        }
        guard !isAudio, !drive.gaveUp, !Task.isCancelled else { return (typeIcon(), nil) }
        let url = URL(fileURLWithPath: path)
        if isVideo {
            switch await withTimeout({ () async -> [NSImage]? in await frameStrip(url) }) {
            case .done(let strip?): drive.answered(); return (strip, nil)
            case .done(nil): drive.answered()
            case .timedOut: drive.timedOut(); return (typeIcon(), nil)
            }
        }
        var hint: String?
        if isVideo, let raw, !Task.isCancelled {
            let outcome = await raw()
            if !outcome.images.isEmpty {
                return (outcome.images.map { NSImage(cgImage: $0, size: NSSize(width: $0.width, height: $0.height)) }, nil)
            }
            hint = outcome.missing?.installHint ?? outcome.tripped?.notAnsweringHint
        }
        let request = QLThumbnailGenerator.Request(
            fileAt: url, size: thumbnailSize, scale: 2, representationTypes: .thumbnail)
        switch await withTimeout({ () async -> NSImage? in
            try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).nsImage
        }) {
        case .done(let image?): drive.answered(); return ([image], hint)
        case .done(nil): drive.answered()
        case .timedOut: drive.timedOut()
        }
        return (typeIcon(), hint)
    }

    static func duration(for path: String, drive: DriveAnswers = DriveAnswers()) async -> TimeInterval? {
        guard !drive.gaveUp, !Task.isCancelled else { return nil }
        _ = proVideoFormatsRegistered
        let answer = await withTimeout { () async -> TimeInterval? in
            let asset = AVURLAsset(url: URL(fileURLWithPath: path))
            guard let t = try? await asset.load(.duration) else { return nil }
            let s = t.seconds
            return s.isFinite && s >= 0 ? s : nil
        }
        guard case .done(let seconds) = answer else { return nil }
        return seconds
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
            text(LF("Page %@", String(describing: number)), x: BackupReportWriter.pageWidth - m - 100, y: fy, w: 100,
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
        let line = "\(clip.checksumAlgorithm ?? L("hash")): \(sum)"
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
        case (.copiedNotVerified?, let note?): return L("Copied, not verified") + labelSeparator + note
        case (.copiedNotVerified?, nil): return L("Copied, not verified")
        case (_, let note?): return note
        case (let status?, nil): return status.text
        default: return nil
        }
    }

    /// Orange points at a file to look at, not at one that was checked.
    private static func noteColor(_ clip: BackupReport.Clip) -> NSColor {
        clip.note == nil && clip.status != .copiedNotVerified ? .darkGray : .orange
    }

    /// A tinted box: "Failing card" in red, "Check card" / "Card disconnected" in amber,
    /// one sentence with what happened, then the files concerned.
    private static func healthBlock(_ notice: SourceHealthNotice, on page: Page, y start: CGFloat,
                                    width: CGFloat, maxY: CGFloat, red: NSColor) -> CGFloat {
        let amber = NSColor(calibratedRed: 0.75, green: 0.45, blue: 0.0, alpha: 1)
        let color = notice.level == .failing ? red : amber
        var filesLine: String?
        if !notice.files.isEmpty {
            filesLine = L("Files") + labelSeparator + notice.files.joined(separator: listSeparator) + (notice.moreFiles ? L(", and more") : "")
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
    /// Returns the number of pages drawn.
    @discardableResult
    static func render(_ report: BackupReport, thumbnails: [String: [NSImage]],
                       durations: [String: TimeInterval], notes: [String] = [], to url: URL) throws -> Int {
        var box = CGRect(x: 0, y: 0, width: pageWidth, height: pageHeight)
        guard let ctx = CGContext(url as CFURL, mediaBox: &box, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        let df = DateFormatter()
        df.dateStyle = .medium
        df.timeStyle = .short
        let page = Page(ctx: ctx, generatedAt: LF("Generated %@", String(describing: df.string(from: Date()))))
        let contentW = pageWidth - 2 * margin
        let maxY = pageHeight - margin - footerHeight

        page.begin()

        // Header
        var y = page.text(L("FilmCan backup report"), x: margin, y: page.y, w: contentW, h: 26, size: 20, bold: true)
        y += 4
        y = page.text(report.projectName, x: margin, y: y, w: contentW, h: 18, size: 13, bold: true)
        let shoot = [report.episode, report.day, report.unit].filter { !$0.isEmpty }.joined(separator: " · ")
        if !shoot.isEmpty { y = page.text(shoot, x: margin, y: y, w: contentW, size: 10, color: .darkGray) }
        y = page.text(LF("Destination: %@ — %@", String(describing: report.destinationVolumeName), String(describing: report.destinationPath)),
                      x: margin, y: y, w: contentW, size: 10)
        let secs = max(0, report.endedAt.timeIntervalSince(report.startedAt))
        let red = NSColor(calibratedRed: 0.8, green: 0.1, blue: 0.1, alpha: 1)
        let green = NSColor(calibratedRed: 0.1, green: 0.55, blue: 0.2, alpha: 1)
        let status: (String, NSColor)
        if let recreated = report.recreated {
            y = page.text(LF("Backed up %@", String(describing: df.string(from: report.startedAt))), x: margin, y: y, w: contentW, size: 10)
            y = page.text(LF("Report created after the backup, on %@, from what is on the drive.", String(describing: df.string(from: recreated.createdAt))),
                          x: margin, y: y, w: contentW, size: 10)
            status = (recreated.statusText,
                      recreated.hasProblems ? red : recreated.isFullyRechecked ? green : .darkGray)
        } else {
            y = page.text("\(df.string(from: report.startedAt)) → \(df.string(from: report.endedAt))  (\(formatClock(secs)))",
                          x: margin, y: y, w: contentW, size: 10)
            if let repaired = report.repairedAt {
                y = page.text(LF("Failed at first, completed on %@.", df.string(from: repaired)), x: margin, y: y, w: contentW, size: 10)
            }
            // Counted per file: never one "verified" for files the run did not check.
            status = (report.statusLine, !report.success ? red : report.verified ? green : .darkGray)
        }
        // Whole, over several lines if needed: it ends with the counts of what is wrong.
        y = wrappedNote(status.0, on: page, y: y + 2, width: contentW, maxY: maxY, size: 12, color: status.1, bold: true)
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
        y = page.text(L("Summary"), x: margin, y: y, w: contentW, h: 16, size: 12, bold: true)
        for roll in report.rolls {
            let lines: CGFloat = roll.checksumList == nil ? 14 : 14 + 12 + 12
            if y + lines > maxY {
                page.end(); page.begin()
                y = page.y
            }
            y = page.text("\(roll.name)  ·  \(roll.mediaKind.displayName)  ·  \(UIStrings.files(roll.clips.count))  ·  \(formatBytes(roll.totalBytes))"
                          + (roll.outcomeText.map { "  ·  \($0)" } ?? ""),
                          x: margin, y: y, w: contentW, size: 10)
            if let list = roll.checksumList {
                // The full hash on its own line: a truncated one proves nothing.
                y = page.text(LF("Checksum list %@, SHA-256:", String(describing: list.fileName)), x: margin + 12, y: y,
                              w: contentW - 12, h: 12, size: 8, color: .darkGray)
                y = page.text(list.sha256, x: margin + 12, y: y, w: contentW - 12, h: 12,
                              size: 7, mono: true, color: .darkGray, lineBreak: .byClipping)
            }
        }
        func fileList(_ title: String, _ names: [String]) {
            guard !names.isEmpty else { return }
            let shown = names.prefix(12).map { $0 } + (names.count > 12 ? [LF("and %@ more", String(describing: names.count - 12))] : [])
            y += 6
            if y + 14 + CGFloat(shown.count) * 14 > maxY {
                page.end(); page.begin()
                y = page.y
            }
            y = page.text(title, x: margin, y: y, w: contentW, h: 14, size: 10, bold: true, color: red)
            for name in shown { y = page.text(name, x: margin, y: y, w: contentW, size: 8, color: .darkGray) }
        }
        fileList(report.leftOut.contains(where: LeftOutItem.isLink) ? L("Left out of this backup")
                 : L("Could not be read on the card, left out of this backup"), report.leftOut)
        fileList(L("Not on this drive"), report.missingFiles)
        fileList(L("In the checksum list, missing from the drive"), report.recreated?.missingFiles ?? [])
        fileList(L("Never copied to this drive"), report.recreated?.lacking ?? [])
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
                page.y = page.text(cont ? LF("%@ (cont.)", String(describing: roll.name)) : roll.name,
                                   x: margin, y: page.y, w: contentW, h: 18, size: 13, bold: true) + 2
                page.line(y: page.y)
                page.y += 4
            }
            if page.y + 18 + 4 + rowHeight > maxY {
                page.end(); page.begin()
            }
            rollTitle(cont: false)

            for row in BackupReport.rows(roll.clips) {
                let clip = row.clip
                let group = row.others.count + 1
                let size = row.others.reduce(clip.size) { $0 + $1.size }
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
                        page.text(note, x: margin, y: top + 14, w: contentW, size: 7, color: noteColor(clip))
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
                page.text(formatBytes(size), x: tx + textW - sideW, y: top + 6, w: sideW, size: 10, align: .right)
                if group > 1 {
                    page.text(LF("to %@", String(describing: row.last.name)), x: tx, y: top + 21, w: textW - sideW, size: 10, bold: true)
                    let folder = (clip.relPath as NSString).deletingLastPathComponent
                    page.text(folder.isEmpty ? LF("%@ pictures", String(describing: group))
                                : LF("%@ pictures in %@", String(describing: group), folder), x: tx, y: top + 36,
                              w: textW, size: 8, color: .gray)
                } else {
                    page.text(clip.relPath, x: tx, y: top + 21, w: textW - sideW, size: 8, color: .gray)
                }
                if let d = durations[clip.absolutePath] {
                    page.text(formatClock(d), x: tx + textW - sideW, y: top + 21, w: sideW,
                              size: 9, color: .darkGray, align: .right)
                }
                if clip.checksum != nil, group > 1 {
                    let status = clip.status.map { "\($0.text)  ·  " } ?? ""
                    page.text(status + L("checksums in the CSV file next to this report"), x: margin, y: top + stillH + 8,
                              w: contentW, size: 8, color: .darkGray)
                } else if let sum = clip.checksum {
                    page.text(checksumLine(clip, sum), x: margin, y: top + stillH + 8,
                              w: contentW, size: 7, mono: true, color: .darkGray)
                } else if let note = noteLine(clip) {
                    page.text(note, x: margin, y: top + stillH + 8, w: contentW, size: 8, color: noteColor(clip))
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
        return page.number
    }

    /// Drawing into a full drive reports nothing: the file is opened again before it
    /// replaces a report or is copied anywhere.
    static func checkWritten(_ url: URL, pages: Int) throws {
        guard let handle = try? FileHandle(forReadingFrom: url), let end = try? handle.seekToEnd() else {
            throw CocoaError(.fileWriteUnknown)
        }
        defer { try? handle.close() }
        try handle.seek(toOffset: end > 32 ? end - 32 : 0)
        let tail = String(decoding: try handle.readToEnd() ?? Data(), as: UTF8.self)
        guard tail.contains("%%EOF"), let doc = CGPDFDocument(url as CFURL), doc.numberOfPages == pages else {
            throw CocoaError(.fileWriteOutOfSpace)
        }
    }

    // MARK: - Entry point

    /// Writes the report next to the log, or where the log would have gone when the
    /// log is off (falls back to the app's log folder when that place is not writable).
    static func generate(result: TransferResult, config: BackupConfiguration,
                         preset: OrganizationPreset? = nil, sources: [String] = [], plan: RunPlan? = nil,
                         mediaKinds: [String: SourceMediaKind]? = nil,
                         startedAt: Date = Date(), folderDate: Date? = nil,
                         repairedAt: Date? = nil) async -> String? {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let report = BackupReport.build(result: result, config: config, plan: plan,
                                        mediaKinds: mediaKinds, repairedAt: repairedAt, appVersion: version)
        let path = ReservedPaths.shared.claim {
            reportPath(for: result, config: config, preset: preset, sources: sources,
                       startedAt: startedAt, folderDate: folderDate)
        }
        defer { ReservedPaths.shared.release(path) }
        return await write(report, toPath: path)
    }

    /// Paths of reports being written: two drives with one report folder never pick the same name.
    final class ReservedPaths: @unchecked Sendable {
        static let shared = ReservedPaths()
        private let lock = NSRecursiveLock()
        private var paths: Set<String> = []
        func claim(_ find: () -> String) -> String { lock.withLock { let path = find(); paths.insert(path); return path } }
        func release(_ path: String) { lock.withLock { _ = paths.remove(path) } }
        func isTaken(_ path: String) -> Bool {
            lock.withLock { paths.contains(path) } || FileManager.default.fileExists(atPath: path)
        }
    }

    /// `path`, or "<name> 2.pdf", "<name> 3.pdf", … when a file is already there.
    static func freePath(_ path: String, taken: (String) -> Bool = { ReservedPaths.shared.isTaken($0) }) -> String {
        guard taken(path) else { return path }
        let stem = (path as NSString).deletingPathExtension, ext = (path as NSString).pathExtension
        return (2...999).lazy.map { "\(stem) \($0).\(ext)" }.first { !taken($0) } ?? path
    }

    static func reportPath(for result: TransferResult, config: BackupConfiguration,
                           preset: OrganizationPreset?, sources: [String],
                           startedAt: Date = Date(), folderDate: Date? = nil) -> String {
        if let log = result.logFilePath { return freePath(reportPath(forLog: log)) }
        let destination = result.destinationResults.first?.destinationPath ?? result.destination
        let planned = reportPath(forLog: BackupLogWriter.plannedLogPath(
            config: config, destination: destination, sources: sources, preset: preset,
            date: startedAt, folderDate: folderDate))
        let dir = (planned as NSString).deletingLastPathComponent
        let fm = FileManager.default
        // Without a log nothing kept this name free: another destination of the same
        // second may have taken it in a shared folder.
        if (try? fm.createDirectory(atPath: dir, withIntermediateDirectories: true)) != nil,
           fm.isWritableFile(atPath: dir) {
            return freePath(planned)
        }
        return freePath((BackupLogWriter.appSupportLogDirectory() as NSString)
            .appendingPathComponent((planned as NSString).lastPathComponent))
    }

    /// Creates a report after the fact for one roll of the catalog on one connected
    /// drive, in the reports folder on this Mac. `recheck` re-reads every file (slow).
    /// Returns the PDF's path, nil when the roll is not reachable or the PDF failed.
    static func recreate(roll: CatalogRoll, copy: CatalogCopy, recheck: Bool,
                         base: URL = ReportArchive.baseURL(), now: Date = Date()) async -> String? {
        guard let rollFolder = ReportRecreation.currentRollFolder(
            copy: copy, mountedRootsByUUID: ReportRecreation.mountedRootsByUUID(),
            exists: { FileManager.default.fileExists(atPath: $0) }) else { return nil }
        let checksums = ReportRecreation.checksums(rollFolder: rollFolder)
        let visible = MediaCatalogStore.listFiles(inRollFolder: rollFolder, only: copy.flatRollFiles)
        // The catalog leaves hidden files out; those of the checksum list are the card's.
        let hidden = copy.flatRollFiles == nil ? checksums.byRelPath.keys.filter { HistoryRecorder.isHiddenPath("/" + $0) } : []
        let files = visible + (hidden.isEmpty ? [] : MediaCatalogStore.listFiles(inRollFolder: rollFolder, only: hidden))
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
        // An earlier report stays: it may hold a full re-check that took hours.
        let path = ReservedPaths.shared.claim { freePath(target.path) }
        defer { ReservedPaths.shared.release(path) }
        return await write(report, toPath: path)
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
            // One picture for a folder of thousands: memory does not grow with them.
            BackupReport.rows(roll.clips).map(\.clip).filter(\.isMedia).map { (clip: $0, rollFolder: URL(fileURLWithPath: roll.folderPath)) }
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
        let drive = DriveAnswers()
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
                    async let img = stills(for: c.absolutePath, isVideo: c.isVideo, isAudio: c.isAudio, raw: raw, drive: drive)
                    async let dur = c.isImage ? nil : duration(for: c.absolutePath, drive: drive)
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
        if drive.gaveUp { media.rawHints.append(DriveAnswers.note) }
        if Task.isCancelled { media.rawHints = [L("This report was ended early to eject the drive: some clips have no picture.")] }
        return media
    }

    /// Thumbnails, durations, then the PDF at `finalPath`, then
    /// its CSV and JSON next to it.
    static func write(_ report: BackupReport, toPath finalPath: String,
                      tools: RawStillTools = RawStillTools.discover(),
                      rawTimeout: TimeInterval = RawStills.defaultTimeout,
                      draw: (BackupReport, Media, URL) throws -> Int = {
                          try render($0, thumbnails: $1.thumbnails, durations: $1.durations, notes: $1.rawHints, to: $2)
                      }) async -> String? {
        let media = await collectMedia(report, tools: tools, rawTimeout: rawTimeout)
        let tmpURL = URL(fileURLWithPath: finalPath + ".tmp")
        let finalURL = URL(fileURLWithPath: finalPath)
        do {
            // Rendered on this (background) task, never on the main thread: a report
            // of hundreds of clips would otherwise freeze the window.
            try checkWritten(tmpURL, pages: draw(report, media, tmpURL))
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
