import Foundation
import ImageIO
import Darwin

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
        case .r3d: return L("R3D stills: install REDCINE-X PRO (free from RED, includes REDline)")
        case .arriraw: return L("ARRIRAW stills: install ARRI Reference Tool CMD (art-cmd, free from ARRI)")
        case .braw: return L("BRAW stills: build FilmCan's braw-still helper with the free Blackmagic RAW SDK")
        }
    }

    /// The line when the tool stopped answering (`RawToolBreaker`).
    var notAnsweringHint: String {
        let (label, tool) = { () -> (String, String) in
            switch self {
            case .r3d: return ("R3D", "REDline")
            case .arriraw: return ("ARRIRAW", "art-cmd")
            case .braw: return ("BRAW", "braw-still")
            }
        }()
        return LF("%@ stills: %@ did not answer for %@ clips in a row; the other %@ clips have no still.", String(describing: label), String(describing: tool), String(describing: RawToolBreaker.limit), String(describing: label))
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
        AppFolders.applicationSupport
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
    /// The report no longer wants this clip's stills.
    private let isCancelled: () -> Bool
    private var outputCount = 0
    /// A run of this clip went past the deadline and was killed.
    private(set) var timedOut = false
    /// What the last run printed (stdout and stderr).
    private(set) var lastOutput = ""
    /// REDline's frame count for this clip, once asked: nil not asked, .some(nil) unknown.
    var frameCount: Int??

    init(timeout: TimeInterval, isCancelled: @escaping () -> Bool = { false }) {
        self.isCancelled = isCancelled
        deadline = Date().addingTimeInterval(timeout)
        workFolder = RawStills.workFolderBase.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: cwd, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: workFolder) }

    var expired: Bool { Date() >= deadline || isCancelled() }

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

    /// At most this much of what a tool prints is kept; the rest is read and dropped.
    static let maxOutputBytes = 1 << 20

    /// Runs `tool` with `args` (no shell) in its own process group, at background priority.
    /// Returns the exit status, nil when it could not start or ran past the clip's deadline:
    /// then the whole group (the tool and anything it started) is killed.
    func run(_ tool: URL, _ args: [String]) -> Int32? {
        guard !expired else { return nil }
        lastOutput = ""
        var fds: [Int32] = [0, 0]
        guard pipe(&fds) == 0 else { return nil }
        let readEnd = fds[0], writeEnd = fds[1]

        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        posix_spawn_file_actions_addopen(&actions, 0, "/dev/null", O_RDONLY, 0)
        posix_spawn_file_actions_adddup2(&actions, writeEnd, 1)
        posix_spawn_file_actions_adddup2(&actions, writeEnd, 2)
        posix_spawn_file_actions_addchdir_np(&actions, cwd.path)
        var attr: posix_spawnattr_t?
        posix_spawnattr_init(&attr)
        defer { posix_spawnattr_destroy(&attr) }
        // Its own group, so a timeout kills what it started too; no other descriptor leaks in.
        posix_spawnattr_setflags(&attr, Int16(POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_CLOEXEC_DEFAULT))
        posix_spawnattr_setpgroup(&attr, 0)
        posix_spawnattr_set_qos_class_np(&attr, QOS_CLASS_BACKGROUND)

        let argv: [UnsafeMutablePointer<CChar>?] = ([tool.path] + args).map { strdup($0) } + [nil]
        defer { argv.forEach { free($0) } }
        var pid: pid_t = 0
        let rc = posix_spawn(&pid, tool.path, &actions, &attr, argv, environ)
        close(writeEnd)
        guard rc == 0 else {
            close(readEnd)
            DebugLog.warn("Report stills: \(tool.lastPathComponent) did not start: \(String(cString: strerror(rc)))")
            return nil
        }

        let captured = OutputBuffer()
        let readerDone = DispatchSemaphore(value: 0)
        DispatchQueue.global(qos: .utility).async {
            var buffer = [UInt8](repeating: 0, count: 64 * 1024)
            while true {
                let n = read(readEnd, &buffer, buffer.count)
                if n < 0 && errno == EINTR { continue }
                if n <= 0 { break }
                captured.append(buffer, count: n, cap: Self.maxOutputBytes)
            }
            close(readEnd)
            readerDone.signal()
        }
        let exited = DispatchSemaphore(value: 0)
        let status = OutputBuffer()
        DispatchQueue.global(qos: .utility).async {
            var s: Int32 = 0
            while waitpid(pid, &s, 0) == -1 && errno == EINTR {}
            status.status = s
            exited.signal()
        }

        var hasExited = false
        while !hasExited, !expired {
            hasExited = exited.wait(timeout: .now() + min(0.25, max(0, deadline.timeIntervalSinceNow))) == .success
        }
        if !hasExited {
            timedOut = !isCancelled()
            kill(-pid, SIGTERM)
            if exited.wait(timeout: .now() + 2) == .timedOut {
                kill(-pid, SIGKILL)
                _ = exited.wait(timeout: .now() + 2)
            }
            kill(-pid, SIGKILL)
            _ = readerDone.wait(timeout: .now() + 2)
            DebugLog.warn("Report stills: \(tool.lastPathComponent) \(timedOut ? "timed out and was" : "was") stopped")
            return nil
        }
        // Whatever the tool left running in its group.
        kill(-pid, SIGKILL)
        if readerDone.wait(timeout: .now() + 2) == .success {
            lastOutput = captured.text
        }
        let s = status.status
        let code: Int32 = (s & 0x7f) == 0 ? (s >> 8) & 0xff : 128 + (s & 0x7f)
        if code != 0 {
            let last = lastOutput.split(whereSeparator: \.isNewline).last.map(String.init) ?? L("no message")
            DebugLog.warn("Report stills: \(tool.lastPathComponent) failed (\(code)): \(last.prefix(300))")
        }
        return code
    }

    /// Shared between the reader thread and the caller, behind a lock.
    private final class OutputBuffer: @unchecked Sendable {
        private let lock = NSLock()
        private var data = Data()
        private var _status: Int32 = 0
        var status: Int32 {
            get { lock.lock(); defer { lock.unlock() }; return _status }
            set { lock.lock(); _status = newValue; lock.unlock() }
        }
        func append(_ bytes: [UInt8], count: Int, cap: Int) {
            lock.lock(); defer { lock.unlock() }
            let room = cap - data.count
            if room > 0 { data.append(contentsOf: bytes.prefix(min(count, room))) }
        }
        var text: String {
            lock.lock(); defer { lock.unlock() }
            return String(decoding: data, as: UTF8.self)
        }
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

/// Stops asking a tool that keeps hanging: after `limit` clips in a row whose tool timed out,
/// the other clips of that format in this report get no still. Any image resets the count.
/// Used only on `RawStills`' serial queue.
final class RawToolBreaker: @unchecked Sendable {
    static let limit = 2
    private var consecutive: [RawStillFormat: Int] = [:]

    /// `timedOut: true` for a clip whose tool was killed; `false` for a clip that got an image.
    func record(_ format: RawStillFormat, timedOut: Bool) {
        consecutive[format] = timedOut ? (consecutive[format] ?? 0) + 1 : 0
    }

    func isTripped(_ format: RawStillFormat) -> Bool { (consecutive[format] ?? 0) >= Self.limit }
}

enum RawStills {
    /// First frame, middle, last frame.
    static let fractions: [Double] = [0, 0.5, 1]
    /// Every tool run for one clip together.
    static let defaultTimeout: TimeInterval = 90

    struct Outcome {
        var images: [CGImage] = []
        /// The clip is RAW and the tool for its format is not installed.
        var missing: RawStillFormat?
        /// A tool run for this clip was killed at the deadline.
        var timedOut = false
        /// The tool for this format stopped answering in this report (`RawToolBreaker`).
        var tripped: RawStillFormat?
    }

    /// The folder every clip's temporary work folder goes in.
    static var workFolderBase: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("FilmCan-raw-stills", isDirectory: true)
    }

    /// Work folders left by an earlier FilmCan that quit or crashed mid-report.
    static func removeStaleWorkFolders(in base: URL = workFolderBase, olderThan age: TimeInterval = 86_400) {
        let fm = FileManager.default
        let entries = (try? fm.contentsOfDirectory(at: base, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        for u in entries {
            let date = (try? u.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            if Date().timeIntervalSince(date) > age { try? fm.removeItem(at: u) }
        }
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
                       timeout: TimeInterval = defaultTimeout, breaker: RawToolBreaker? = nil,
                       isCancelled: @escaping () -> Bool = { false }) -> Outcome {
        guard !isCancelled(), let format = RawStillFormat.of(clip) else { return Outcome() }
        guard let provider = tools.provider(for: format) else { return Outcome(missing: format) }
        guard provider.canHandle(clip) else { return Outcome() }
        if let breaker, breaker.isTripped(format) { return Outcome(tripped: format) }
        guard isSafeClip(clip, rollFolder: rollFolder) else {
            DebugLog.warn("Report stills: \(clip.lastPathComponent) refused (a link, or outside its roll folder)")
            return Outcome()
        }
        let session = RawToolSession(timeout: timeout, isCancelled: isCancelled)
        var images: [CGImage] = []
        for f in fractions where !session.expired {
            if let img = provider.still(clip, at: f, session: session) { images.append(img) }
        }
        if images.isEmpty { DebugLog.warn("Report stills: no still for \(clip.lastPathComponent)") }
        if session.timedOut || !images.isEmpty { breaker?.record(format, timedOut: session.timedOut && images.isEmpty) }
        return Outcome(images: images, timedOut: session.timedOut,
                       tripped: breaker?.isTripped(format) == true ? format : nil)
    }

    /// One RAW tool at a time across the whole app: a REDline render takes the whole machine.
    private static let queue = DispatchQueue(label: "com.filmcan.report.raw-stills")

    private final class Stop: @unchecked Sendable {
        private let lock = NSLock()
        private var stopped = false
        var isSet: Bool { lock.withLock { stopped } }
        func set() { lock.withLock { stopped = true } }
    }

    /// `stills` off the Swift concurrency pool, one clip at a time.
    /// The breaker is checked inside the queue's closure: clips queued before it tripped are
    /// skipped too.
    static func stillsInBackground(clip: URL, rollFolder: URL, tools: RawStillTools,
                                   timeout: TimeInterval, breaker: RawToolBreaker) async -> Outcome {
        let stop = Stop()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { cont in
                queue.async {
                    cont.resume(returning: stills(clip: clip, rollFolder: rollFolder, tools: tools,
                                                  timeout: timeout, breaker: breaker, isCancelled: { stop.isSet }))
                }
            }
        } onCancel: {
            stop.set()
        }
    }
}
