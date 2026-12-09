import Foundation
import ImageIO

// Stills of RAW clips for the PDF report, through the camera makers' own free tools.
// Ported from AlphaReplica (GPL-3.0, like FilmCan): ReplicaMedia/MediaProviders.swift
// (REDlineProvider, ARRIReferenceToolProvider, ExternalPlugin, Tool) and MediaTools.swift
// (the shallowest-match lookup and the plain-executable rule).
//
// FilmCan never links a vendor SDK: each tool is a separate program, given the clip's path as
// an argument (never through a shell), run from a temporary folder FilmCan owns, writing its
// image into another temporary folder. Nothing is written on the card or the destination.

enum RawStillFormat: String, CaseIterable {
    case r3d, arriraw, braw

    /// One short line in the report when the tool for this format is not installed.
    var installHint: String {
        switch self {
        case .r3d: return "R3D stills: install REDCINE-X PRO (free from RED, includes REDline)"
        case .arriraw: return "ARRIRAW stills: install ARRI Reference Tool CMD (art-cmd, free from ARRI)"
        case .braw: return "BRAW stills: build FilmCan's braw-still helper with the free Blackmagic RAW SDK"
        }
    }

    /// The RAW format of a file by its name; nil for anything else (an MXF only when it is
    /// named like an ARRI clip).
    static func of(_ url: URL) -> RawStillFormat? {
        switch url.pathExtension.lowercased() {
        case "r3d": return .r3d
        case "braw": return .braw
        case "ari", "arx": return .arriraw
        case "mxf": return ARTCmdStillProvider.isARRIClip(url) ? .arriraw : nil
        default: return nil
        }
    }
}

/// The tools found on this Mac. Each is an absolute path to a regular executable file.
struct RawStillTools: Equatable {
    var redline: URL?
    var artCmd: URL?
    var brawHelper: URL?

    init(redline: URL? = nil, artCmd: URL? = nil, brawHelper: URL? = nil) {
        self.redline = redline
        self.artCmd = artCmd
        self.brawHelper = brawHelper
    }

    /// Fixed folders only, never `$PATH`: what runs on the clips must not depend on the
    /// environment FilmCan was started with (AlphaReplica's rule).
    static let defaultSearchDirs = ["/usr/local/bin", "/opt/homebrew/bin", "/opt/local/bin"]

    /// `~/Library/Application Support/FilmCan/Tools`, where `Tools/braw-still/build.sh` installs the helper.
    static var defaultToolsFolder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("FilmCan/Tools", isDirectory: true)
    }

    static func discover(applications: URL = URL(fileURLWithPath: "/Applications", isDirectory: true),
                         searchDirs: [String] = defaultSearchDirs,
                         toolsFolder: URL = defaultToolsFolder) -> RawStillTools {
        let redDirs = [applications.appendingPathComponent("REDCINE-X Professional/REDCINE-X PRO.app/Contents/MacOS").path]
        let artDirs = ["art-cmd/bin", "art-cmd", "ARRI Reference Tool CMD/bin", "ARRI Reference Tool CMD"]
            .map { applications.appendingPathComponent($0).path }
        return RawStillTools(
            redline: locate("REDline", in: redDirs + searchDirs),
            artCmd: locate("art-cmd", in: artDirs + searchDirs) ?? findArtCmd(inApplications: applications),
            brawHelper: helper(toolsFolder.appendingPathComponent("braw-still/braw-still")))
    }

    private static func locate(_ name: String, in dirs: [String]) -> URL? {
        for d in dirs {
            if let u = executable(URL(fileURLWithPath: d).appendingPathComponent(name)) { return u }
        }
        return nil
    }

    /// ARRI ships art-cmd as a folder (`art-cmd_<version>_macos…/bin/art-cmd`): the shallowest
    /// `art-cmd` at most 3 folders down a top-level folder of /Applications named after it.
    private static func findArtCmd(inApplications apps: URL) -> URL? {
        let fm = FileManager.default
        let tops = ((try? fm.contentsOfDirectory(at: apps, includingPropertiesForKeys: nil,
                                                options: [.skipsHiddenFiles])) ?? [])
            .filter {
                let n = $0.lastPathComponent.lowercased()
                return $0.pathExtension.lowercased() != "app"
                    && (n.hasPrefix("art-cmd") || n.hasPrefix("arri reference tool cmd"))
            }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        for top in tops {
            guard let e = fm.enumerator(at: top, includingPropertiesForKeys: nil,
                                        options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { continue }
            var found: [URL] = []
            while let u = e.nextObject() as? URL {
                if e.level > 3 { e.skipDescendants(); continue }
                if u.lastPathComponent == "art-cmd", let exe = executable(u) { found.append(exe) }
            }
            if let best = found.min(by: { $0.pathComponents.count < $1.pathComponents.count }) { return best }
        }
        return nil
    }

    /// A vendor tool: the file's real absolute path (a link is followed) when it is a
    /// regular executable file.
    static func executable(_ u: URL) -> URL? {
        let real = u.resolvingSymlinksInPath()
        var st = stat()
        guard lstat(real.path, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG,
              FileManager.default.isExecutableFile(atPath: real.path) else { return nil }
        return real
    }

    /// The braw-still helper the user built: also refused when other users can change it
    /// (AlphaReplica's rule for plugins).
    static func helper(_ u: URL) -> URL? {
        guard let real = executable(u) else { return nil }
        var st = stat()
        guard lstat(real.path, &st) == 0, st.st_mode & (S_IWGRP | S_IWOTH) == 0 else { return nil }
        return real
    }

    func provider(for format: RawStillFormat) -> RawStillProvider? {
        switch format {
        case .r3d: return redline.map(REDlineStillProvider.init)
        case .arriraw: return artCmd.map(ARTCmdStillProvider.init)
        case .braw: return brawHelper.map(BRAWStillProvider.init)
        }
    }
}

/// Something that gives a still of a RAW clip by running a vendor tool. Blocking: call it
/// off the main thread (`RawStills.stills` does).
protocol RawStillProvider {
    var format: RawStillFormat { get }
    func canHandle(_ url: URL) -> Bool
    /// The frame at `fraction` (0 = first, 1 = last) of the clip, nil when the tool gave none.
    /// A provider that cannot place a frame other than the first returns nil for `fraction > 0`.
    func still(_ url: URL, at fraction: Double, session: RawToolSession) -> CGImage?
}

/// One clip's run: its time budget, its temporary folders, and the process runner.
final class RawToolSession {
    let deadline: Date
    let workFolder: URL
    private var outputCount = 0
    private var runCount = 0
    /// What the last run printed (stdout and stderr).
    private(set) var lastOutput = ""
    /// REDline's frame count for this clip, once asked: nil not asked, .some(nil) unknown.
    var frameCount: Int??

    init(timeout: TimeInterval) {
        deadline = Date().addingTimeInterval(timeout)
        workFolder = FileManager.default.temporaryDirectory
            .appendingPathComponent("FilmCan-raw-stills/\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: cwd, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: workFolder) }

    var expired: Bool { Date() >= deadline }

    /// Where tools run: some write a log into their current folder (art-cmd writes art.log),
    /// which must never be FilmCan's folder, a card or a destination.
    var cwd: URL { workFolder.appendingPathComponent("cwd", isDirectory: true) }

    /// A fresh, empty folder for one tool run's image.
    func newOutputFolder() -> URL {
        outputCount += 1
        let u = workFolder.appendingPathComponent("out-\(outputCount)", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    /// Runs `tool` with `args` (no shell), output to a log file. Returns the exit status, nil
    /// when it could not start or ran past the clip's deadline (then it is killed).
    func run(_ tool: URL, _ args: [String]) -> Int32? {
        guard !expired else { return nil }
        runCount += 1
        lastOutput = ""
        let log = workFolder.appendingPathComponent("tool-\(runCount).log")
        FileManager.default.createFile(atPath: log.path, contents: nil)
        let out = try? FileHandle(forWritingTo: log)
        defer { try? out?.close() }
        let p = Process()
        p.executableURL = tool
        p.arguments = args
        p.currentDirectoryURL = cwd
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = out ?? FileHandle.nullDevice
        p.standardError = out ?? FileHandle.nullDevice
        let done = DispatchSemaphore(value: 0)
        p.terminationHandler = { _ in done.signal() }
        do { try p.run() } catch {
            DebugLog.warn("Report stills: \(tool.lastPathComponent) did not start: \(error.localizedDescription)")
            return nil
        }
        if done.wait(timeout: .now() + max(0, deadline.timeIntervalSinceNow)) == .timedOut {
            p.terminate()
            if done.wait(timeout: .now() + 2) == .timedOut {
                kill(p.processIdentifier, SIGKILL)
                _ = done.wait(timeout: .now() + 2)
            }
            DebugLog.warn("Report stills: \(tool.lastPathComponent) timed out and was stopped")
            return nil
        }
        // Read back at most 1 MiB of what the tool printed.
        if let h = try? FileHandle(forReadingFrom: log) {
            lastOutput = String(decoding: (try? h.read(upToCount: 1 << 20)) ?? Data(), as: UTF8.self)
            try? h.close()
        }
        if p.terminationStatus != 0 {
            let last = lastOutput.split(whereSeparator: \.isNewline).last.map(String.init) ?? "no message"
            DebugLog.warn("Report stills: \(tool.lastPathComponent) failed (\(p.terminationStatus)): \(last.prefix(300))")
        }
        return p.terminationStatus
    }

    /// Images larger than this are not read back.
    static let maxImageBytes = 200 * 1024 * 1024
    /// Longest edge of a still read back (the PDF draws them 96 pt wide).
    static let maxEdge = 320

    /// The first image file in `dir` (regular file, not a link), scaled down.
    func image(in dir: URL) -> CGImage? {
        let names = ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).sorted()
        for name in names where ["jpg", "jpeg", "tif", "tiff", "png"].contains((name as NSString).pathExtension.lowercased()) {
            let u = dir.appendingPathComponent(name)
            var st = stat()
            guard lstat(u.path, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG,
                  st.st_size > 0, st.st_size <= Self.maxImageBytes,
                  // Read into memory: the folder is deleted once the clip is done.
                  let data = try? Data(contentsOf: u),
                  let src = CGImageSourceCreateWithData(data as CFData, nil) else { continue }
            let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                         kCGImageSourceThumbnailMaxPixelSize: Self.maxEdge,
                                         kCGImageSourceCreateThumbnailWithTransform: true]
            if let img = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) { return img }
        }
        return nil
    }
}

// MARK: - RED: REDline (REDCINE-X PRO), free from RED

/// One R3D clip is the set of segments in its `.RDC` folder (`…_001.R3D`, `…_002.R3D`): REDline
/// reads the whole clip from the first segment, so only that one is asked for stills.
struct REDlineStillProvider: RawStillProvider {
    let tool: URL
    var format: RawStillFormat { .r3d }

    func canHandle(_ url: URL) -> Bool {
        guard url.pathExtension.lowercased() == "r3d" else { return false }
        let base = url.deletingPathExtension().lastPathComponent
        guard let r = base.range(of: #"_(\d{3})$"#, options: .regularExpression) else { return true }
        return base[r] == "_001"
    }

    /// "Total Frames" from `--printMeta 1` ("Key: value" lines, sometimes prefixed with "[time]<thread>").
    private func frameCount(_ url: URL, session: RawToolSession) -> Int? {
        if let known = session.frameCount { return known }
        let n = readFrameCount(url, session: session)
        session.frameCount = .some(n)
        return n
    }

    private func readFrameCount(_ url: URL, session: RawToolSession) -> Int? {
        guard session.run(tool, ["--i", url.path, "--printMeta", "1"]) == 0 else { return nil }
        for raw in session.lastOutput.split(whereSeparator: \.isNewline) {
            var line = Substring(raw)
            while line.hasPrefix("["), let close = line.firstIndex(of: "]") { line = line[line.index(after: close)...] }
            if line.hasPrefix("<"), let close = line.firstIndex(of: ">") { line = line[line.index(after: close)...] }
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            guard ["total frames", "frame count"].contains(key) else { continue }
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            if let n = Int(value.prefix { $0.isNumber }), n > 0 { return n }
        }
        return nil
    }

    func still(_ url: URL, at fraction: Double, session: RawToolSession) -> CGImage? {
        var frame = 0
        if fraction > 0 {
            guard let n = frameCount(url, session: session) else { return nil }
            frame = Int((Double(n - 1) * min(1, fraction)).rounded(.down))
        }
        let dir = session.newOutputFolder()
        let args = ["--i", url.path, "--format", "3", "--start", "\(frame)", "--frameCount", "1", "--res", "4",
                    "--resizeX", "\(RawToolSession.maxEdge)", "--fit", "1", "--useMeta",
                    "--outDir", dir.path, "--o", "still"]
        guard session.run(tool, args) == 0 else { return nil }
        return session.image(in: dir)
    }
}

// MARK: - ARRI: ARRI Reference Tool CMD (art-cmd), free from ARRI

/// `art-cmd process --input <clip> --start N --duration 1 --target-colorspace Rec.709/D65/BT.1886
/// --output dir/%07d.tif` (ART CMD 1.1 user manual, as AlphaReplica uses it). FilmCan has no
/// way to learn an ARRI clip's length without ffprobe, so only the first frame is asked for.
struct ARTCmdStillProvider: RawStillProvider {
    let tool: URL
    var format: RawStillFormat { .arriraw }

    /// Only ARRI clips: new-style names carry a codec letter (a ARRIRAW, h HDE, c ARRICORE),
    /// old ones the ARRI pattern (AlphaReplica's rule).
    static func isARRIClip(_ url: URL) -> Bool {
        let n = url.lastPathComponent.lowercased()
        if ["ari", "arx"].contains(url.pathExtension.lowercased()) { return true }
        return n.range(of: #"^[a-z]_\d{4}c\d{3}_\d{6}_\d{6}_[ahc][0-9a-z]{4}\.mxf$"#, options: .regularExpression) != nil
            || n.range(of: #"^[a-z]\d{3}c\d{3}_\d{6}_[0-9a-z]{4}\.mxf$"#, options: .regularExpression) != nil
    }

    /// An `.ari`/`.arx` file is one frame; a take is a folder of thousands. Only the first
    /// frame file of a folder is asked for, so one take is one art-cmd run.
    func canHandle(_ url: URL) -> Bool {
        guard Self.isARRIClip(url) else { return false }
        guard ["ari", "arx"].contains(url.pathExtension.lowercased()) else { return true }
        let dir = url.deletingLastPathComponent()
        let first = ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? [])
            .filter { !$0.hasPrefix(".") && ["ari", "arx"].contains(($0 as NSString).pathExtension.lowercased()) }
            .min()
        return first == url.lastPathComponent
    }

    func still(_ url: URL, at fraction: Double, session: RawToolSession) -> CGImage? {
        guard fraction <= 0 else { return nil }
        let dir = session.newOutputFolder()
        let args = ["process", "--input", url.path, "--start", "0", "--duration", "1",
                    "--target-colorspace", "Rec.709/D65/BT.1886",
                    "--output", dir.appendingPathComponent("%07d.tif").path]
        // A small width first; art-cmd refuses one below what the clip renders to, then the full frame.
        if session.run(tool, args + ["--output-width", "\(RawToolSession.maxEdge)"]) == 0,
           let img = session.image(in: dir) { return img }
        guard session.run(tool, args) == 0 else { return nil }
        return session.image(in: dir)
    }
}

// MARK: - Blackmagic RAW: FilmCan's braw-still helper (FilmCan/Tools/braw-still)

/// `braw-still still <clip> --fraction F --max N --out <file>` writes a JPEG of that frame.
/// The user builds it against Blackmagic's free SDK (`Tools/braw-still/build.sh`).
struct BRAWStillProvider: RawStillProvider {
    let tool: URL
    var format: RawStillFormat { .braw }

    func canHandle(_ url: URL) -> Bool { url.pathExtension.lowercased() == "braw" }

    func still(_ url: URL, at fraction: Double, session: RawToolSession) -> CGImage? {
        let dir = session.newOutputFolder()
        let args = ["still", url.path, "--fraction", String(format: "%.3f", min(1, max(0, fraction))),
                    "--max", "\(RawToolSession.maxEdge)", "--out", dir.appendingPathComponent("still.jpg").path]
        guard session.run(tool, args) == 0 else { return nil }
        return session.image(in: dir)
    }
}

// MARK: - Entry point

enum RawStills {
    /// First frame, middle, last frame.
    static let fractions: [Double] = [0, 0.5, 1]
    /// Every tool run for one clip together.
    static let defaultTimeout: TimeInterval = 90

    struct Outcome {
        var images: [CGImage] = []
        /// The clip is RAW and the tool for its format is not installed.
        var missing: RawStillFormat?
    }

    /// A regular file, not a link, under the roll folder through real folders only, whose
    /// real path stays inside the roll folder.
    static func isSafeClip(_ url: URL, rollFolder: URL) -> Bool {
        let rollPath = rollFolder.standardizedFileURL.path
        let clipPath = url.standardizedFileURL.path
        guard clipPath.hasPrefix(rollPath + "/") else { return false }
        var st = stat()
        guard lstat(clipPath, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG else { return false }
        var dir = rollPath
        for part in clipPath.dropFirst(rollPath.count + 1).split(separator: "/").dropLast() {
            dir += "/" + part
            guard lstat(dir, &st) == 0, (st.st_mode & S_IFMT) == S_IFDIR else { return false }
        }
        let realRoot = rollFolder.resolvingSymlinksInPath().path + "/"
        return url.resolvingSymlinksInPath().path.hasPrefix(realRoot)
    }

    /// Blocking: runs the tools one after the other. Not RAW, not the clip a tool is asked
    /// about (a later R3D segment, a later .ari frame) or refused: no images, no hint.
    static func stills(clip: URL, rollFolder: URL, tools: RawStillTools,
                       timeout: TimeInterval = defaultTimeout) -> Outcome {
        guard let format = RawStillFormat.of(clip) else { return Outcome() }
        guard let provider = tools.provider(for: format) else { return Outcome(missing: format) }
        guard provider.canHandle(clip) else { return Outcome() }
        guard isSafeClip(clip, rollFolder: rollFolder) else {
            DebugLog.warn("Report stills: \(clip.lastPathComponent) refused (a link, or outside its roll folder)")
            return Outcome()
        }
        let session = RawToolSession(timeout: timeout)
        var images: [CGImage] = []
        for f in fractions where !session.expired {
            if let img = provider.still(clip, at: f, session: session) { images.append(img) }
        }
        if images.isEmpty { DebugLog.warn("Report stills: no still for \(clip.lastPathComponent)") }
        return Outcome(images: images)
    }

    /// One RAW tool at a time across the whole app: a REDline render takes the whole machine.
    private static let queue = DispatchQueue(label: "com.filmcan.report.raw-stills")

    /// `stills` off the Swift concurrency pool, one clip at a time.
    static func stillsInBackground(clip: URL, rollFolder: URL, tools: RawStillTools,
                                   timeout: TimeInterval) async -> Outcome {
        await withCheckedContinuation { cont in
            queue.async { cont.resume(returning: stills(clip: clip, rollFolder: rollFolder, tools: tools, timeout: timeout)) }
        }
    }
}
