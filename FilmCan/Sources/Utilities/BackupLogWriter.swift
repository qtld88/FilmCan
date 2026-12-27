import Foundation

enum BackupLogWriter {

    static func resolvedLogFilePath(
        logEnabled: Bool,
        logLocation: BackupConfiguration.LogLocation,
        customLogPath: String,
        logFileNameTemplate: String,
        configName: String,
        destination: String,
        sources: [String],
        customDate: Date?
    ) -> (path: String?, warning: String?) {
        guard logEnabled else { return (nil, nil) }
        let effectiveDate = customDate ?? Date()
        func logName(_ counter: Int) -> String {
            LogFileNamer.makeFileName(
                template: logFileNameTemplate, configName: configName, destination: destination,
                sources: sources, date: effectiveDate, counter: counter)
        }

        let preferredPath = freeLogPath { counter in
            var base = destination
            if logLocation == .custom && !customLogPath.isEmpty {
                let resolved = LogFolderNamer.resolveFolderPath(
                    template: customLogPath, destination: destination, sources: sources,
                    date: effectiveDate, counter: counter)
                base = resolved.isEmpty ? customLogPath : resolved
            }
            return (base as NSString).appendingPathComponent(logName(counter))
        }
        if Self.ensureWritableLogPath(preferredPath) {
            return (preferredPath, nil)
        }

        let fallbackDir = Self.appSupportLogDirectory()
        let fallbackPath = freeLogPath { (fallbackDir as NSString).appendingPathComponent(logName($0)) }
        if Self.ensureWritableLogPath(fallbackPath) {
            return (
                fallbackPath,
                L("Log file could not be created at the destination. Using the app log folder instead.")
            )
        }

        return (nil, L("Log file could not be created. Continuing without a log file."))
    }

    /// The first path no log uses yet, so a log never replaces another one: `{counter}`
    /// counts up; without it, "name 2.log", "name 3.log".
    static func freeLogPath(_ path: (_ counter: Int) -> String,
                            taken: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }) -> String {
        let first = path(1)
        guard taken(first) else { return first }
        if path(2) == first { return BackupReportWriter.freePath(first, taken: taken) }
        return (2...9999).lazy.map(path).first { !taken($0) }
            ?? BackupReportWriter.freePath(first, taken: taken)
    }

    /// Write a per-destination log for the fan-out engine. The single-transfer path
    /// (`runSingleTransfer`) writes its own log; the fan-out path did not, so logs
    /// never got created for the (only) FilmCan Engine. Mirrors that behavior:
    /// resolve the log path (same-as-destination or custom folder template) and
    /// write it, recording the path / any warning back onto each result.
    /// `writeFanOutLogs` run off the main thread (log files can sit on a slow drive).
    /// Returns the results with their log paths and warnings filled in.
    /// `startedAt`, `folderDate`: when the copy began and the date of its folders. A copy
    /// that ends after midnight keeps its log and report with the day it belongs to.
    static func writeFanOutLogsOffMain(
        config: BackupConfiguration,
        sources: [String],
        results: [TransferResult],
        preset: OrganizationPreset?,
        notCopied: [String] = [],
        startedAt: Date = Date(),
        folderDate: Date? = nil
    ) async -> [TransferResult] {
        await Task.detached(priority: .utility) {
            var written = results
            BackupLogWriter.writeFanOutLogs(config: config, sources: sources, results: &written, preset: preset,
                                            notCopied: notCopied, startedAt: startedAt, folderDate: folderDate)
            return written
        }.value
    }

    static func writeFanOutLogs(
        config: BackupConfiguration,
        sources: [String],
        results: inout [TransferResult],
        preset: OrganizationPreset?,
        notCopied: [String] = [],
        startedAt: Date = Date(),
        folderDate: Date? = nil
    ) {
        guard config.logEnabled else { return }
        let customDate = preset?.useCustomDate == true ? preset?.customDate : nil
        for index in results.indices {
            if results[index].destinationResults.first?.failureReason == .timeout { continue }
            let destination = results[index].destination
            // The Netflix preset must put the report in the shoot-day Reports/ folder
            // at THIS destination — a relative "Reports" custom path can't anchor there,
            // so resolve it explicitly. Other configs use the normal log resolver.
            var resolution: (path: String?, warning: String?)
            if let preset, preset.name == OrganizationPreset.netflixIngestName,
               let nfPath = Self.netflixReportLogPath(destination: destination, config: config,
                                                      preset: preset, sources: sources, date: customDate ?? startedAt,
                                                      folderDate: customDate ?? folderDate) {
                resolution = (nfPath, nil)
            } else {
                resolution = Self.resolvedLogFilePath(
                    logEnabled: true,
                    logLocation: config.logLocation,
                    customLogPath: config.customLogPath,
                    logFileNameTemplate: config.logFileNameTemplate,
                    configName: config.name,
                    destination: destination,
                    sources: sources,
                    customDate: customDate ?? startedAt
                )
            }
            guard let logFile = resolution.path else {
                results[index].logFilePath = nil
                if let warning = resolution.warning {
                    results[index].warningMessage = Self.mergeWarning(results[index].warningMessage, warning)
                }
                continue
            }
            // The transferred-items list is the engine's truthful per-run list
            // (set in explodeFanOutResult). It is deliberately NOT derived from the
            // hash list, which is cumulative and would also list carried-forward /
            // skipped files that weren't copied this run.
            if let writeWarning = Self.writeCustomLog(
                result: results[index],
                logFile: logFile,
                sources: sources,
                destination: destination,
                notCopied: notCopied
            ) {
                results[index].logFilePath = nil
                results[index].warningMessage = Self.mergeWarning(results[index].warningMessage, writeWarning)
            } else {
                results[index].logFilePath = logFile
                if let warning = resolution.warning {
                    results[index].warningMessage = Self.mergeWarning(results[index].warningMessage, warning)
                }
            }
        }
    }

    static func mergeWarning(_ existing: String?, _ new: String) -> String {
        guard let existing, !existing.isEmpty else { return new }
        return existing.contains(new) ? existing : "\(existing)\n\(new)"
    }

    /// `existing` without what a repair has settled since.
    static func withoutWarnings(_ answered: [String], in existing: String?) -> String? {
        guard let existing else { return nil }
        let left = answered.filter { !$0.isEmpty }.reduce(existing) {
            $0.replacingOccurrences(of: $1 + " ", with: "").replacingOccurrences(of: $1, with: "")
        }.trimmingCharacters(in: .whitespacesAndNewlines)
        return left.isEmpty ? nil : left
    }

    /// Where this destination's log goes (or would go with the log on), WITHOUT
    /// creating anything: the Netflix `Reports/` folder, the custom log folder, or the
    /// destination. The PDF report sits next to it even when the log is off.
    static func plannedLogPath(config: BackupConfiguration, destination: String,
                               sources: [String], preset: OrganizationPreset?,
                               date: Date = Date(), folderDate: Date? = nil) -> String {
        let customDate = preset?.useCustomDate == true ? preset?.customDate : nil
        let date = customDate ?? date
        if let preset, preset.name == OrganizationPreset.netflixIngestName,
           let nf = netflixReportLogPathCandidate(destination: destination, config: config, preset: preset,
                                                  sources: sources, date: date, folderDate: customDate ?? folderDate) {
            return nf
        }
        let logName = LogFileNamer.makeFileName(
            template: config.logFileNameTemplate, configName: config.name,
            destination: destination, sources: sources, date: date)
        var base = destination
        if config.logLocation == .custom && !config.customLogPath.isEmpty {
            let resolved = LogFolderNamer.resolveFolderPath(
                template: config.customLogPath, destination: destination, sources: sources, date: date)
            base = resolved.isEmpty ? config.customLogPath : resolved
        }
        return (base as NSString).appendingPathComponent(logName)
    }

    /// `<destination>/<shoot-day-root>/Reports/<logname>` for the Netflix preset, where
    /// the shoot-day root is the first folder component of the resolved Netflix template.
    /// Creates nothing.
    static func netflixReportLogPathCandidate(destination: String, config: BackupConfiguration,
                                              preset: OrganizationPreset, sources: [String],
                                              date: Date, folderDate: Date?, counter: Int = 1) -> String? {
        let meta = ShootMetadata(episode: config.episode, day: config.day,
                                 unit: config.unit, cameraFormat: config.cameraFormat,
                                 movie: config.name)
        let resolved = OrganizationTemplate.resolve(
            preset: preset, sourcePath: sources.first ?? "", destinationRoot: destination,
            counter: 0, date: folderDate ?? date, metadata: meta)
        guard let shootDay = resolved.folderPath.split(separator: "/").first.map(String.init),
              !shootDay.isEmpty else { return nil }
        let reportsDir = (destination as NSString)
            .appendingPathComponent(shootDay)
            .appending("/Reports")
        let logName = LogFileNamer.makeFileName(
            template: config.logFileNameTemplate, configName: config.name,
            destination: destination, sources: sources, date: date, counter: counter)
        return (reportsDir as NSString).appendingPathComponent(logName)
    }

    /// Same place as `netflixReportLogPathCandidate`, created and checked writable.
    static func netflixReportLogPath(destination: String, config: BackupConfiguration,
                                     preset: OrganizationPreset, sources: [String],
                                     date: Date, folderDate: Date?) -> String? {
        guard let path = netflixReportLogPathCandidate(
            destination: destination, config: config, preset: preset,
            sources: sources, date: date, folderDate: folderDate) else { return nil }
        let free = freeLogPath { counter in
            netflixReportLogPathCandidate(destination: destination, config: config, preset: preset,
                                          sources: sources, date: date, folderDate: folderDate, counter: counter) ?? path
        }
        return Self.ensureWritableLogPath(free) ? free : nil
    }

    /// The Mac's own time, like the log's name and the PDF.
    private static func localTime(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter.string(from: date)
    }

    /// `notCopied`: unreadable items the user chose to go on without.
    static func writeCustomLog(
        result: TransferResult,
        logFile: String,
        sources: [String],
        destination: String,
        notCopied: [String] = []
    ) -> String? {
        let start = result.startTime
        let end = result.endTime ?? Date()
        let duration = FilmCanFormatters.durationCompact(end.timeIntervalSince(start))
        let leftOut = notCopied.isEmpty ? "" : ", but \(LeftOutItem.count(notCopied)) left out"
        let status = (result.success ? "SUCCESS" : "FAILED") + leftOut
        let bytes = FilmCanFormatters.bytes(result.bytesTransferred, style: .file)
        let totalBytes = FilmCanFormatters.bytes(result.totalBytes, style: .file)
        let filesTransferred = result.filesTransferred
        let filesSkipped = result.filesSkipped
        let sourcesList = sources.map { "- \($0)" }.joined(separator: "\n")
        let transferredList = result.transferredPaths.isEmpty
            ? "  (none)"
            : result.transferredPaths.map { "  \($0)" }.joined(separator: "\n")

        var lines: [String] = []
        lines.append("FilmCan Copy Log")
        lines.append("Backup: \(result.configurationName)")
        lines.append("Engine: FilmCan Engine")
        lines.append("Status: \(status)")
        let dest = result.destinationResults.first
        if let mode = dest?.verifyMode { lines.append("Verification: \(verificationName(mode))") }
        if let message = result.errorMessage, !message.isEmpty {
            lines.append("Error: \(message)")
        }
        if let alert = result.alertMessage, !alert.isEmpty {
            lines.append("Alert: \(alert)")
        }
        if let warning = result.warningMessage, !warning.isEmpty {
            lines.append("Warning: \(warning)")
        }
        if let health = SourceHealthNotice.messageLine(for: result.sourceHealth) {
            lines.append("Card health: \(health)")
        }
        lines.append("Start: \(localTime(start))")
        lines.append("End: \(localTime(end))")
        lines.append("Duration: \(duration)")
        lines.append("Destination: \(destination)")
        lines.append("Sources:\n\(sourcesList)")
        lines.append("Bytes: \(bytes) of \(totalBytes)")
        lines.append("Files: \(filesTransferred) transferred, \(filesSkipped) skipped")
        lines.append("")
        if !notCopied.isEmpty {
            lines.append("Not copied, could not be read:")
            lines.append(notCopied.sorted().map { "  \($0)" }.joined(separator: "\n"))
            lines.append("")
        }
        if let proved = dest?.provedLaterFiles, !proved.isEmpty {
            lines.append("Copied by an earlier backup without a check, checked by this one:")
            lines.append(proved.map { "  \($0)" }.joined(separator: "\n"))
            lines.append("")
        }
        lines.append("Transferred items:")
        lines.append(transferredList)
        lines.append("")

        if !result.errors.isEmpty {
            lines.append("Verification issues:")
            lines.append(result.errors.map { "  \($0)" }.joined(separator: "\n"))
            lines.append("")
        }

        let content = lines.joined(separator: "\n")
        do {
            try content.write(toFile: logFile, atomically: true, encoding: .utf8)
            return nil
        } catch {
            return LF("Log file could not be written at %@. Backup completed without a log file.", String(describing: logFile))
        }
    }

    /// The log is in English whatever the app's language.
    private static func verificationName(_ mode: VerifyMode) -> String {
        switch mode {
        case .paranoid: return "Paranoid"
        case .fast: return "Fast check"
        case .off: return "Off, the copies were not checked"
        }
    }

    /// Adds to the log of a failed copy that Retry completed it. Best effort: the drive may be gone.
    static func noteRepair(logFile: String, files: Int, verifyMode: VerifyMode, at date: Date = Date()) {
        guard let handle = FileHandle(forWritingAtPath: logFile) else { return }
        defer { try? handle.close() }
        let text = "\nCompleted with Retry: \(localTime(date))\nStatus: SUCCESS\n"
            + "Verification: \(verificationName(verifyMode))\nFiles on this drive: \(files)\n"
        do {
            try handle.seekToEnd()
            try handle.write(contentsOf: Data(text.utf8))
        } catch {
            DebugLog.warn("Log not completed after the repair: \(error.localizedDescription)")
        }
    }

    static func appSupportLogDirectory() -> String {
        let fm = FileManager.default
        let dir = AppFolders.applicationSupport.appendingPathComponent("FilmCan/logs", isDirectory: true)
        if !fm.fileExists(atPath: dir.path) {
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir.path
    }

    static func ensureWritableLogPath(_ path: String) -> Bool {
        let dir = (path as NSString).deletingLastPathComponent
        let fm = FileManager.default
        if !fm.fileExists(atPath: dir) {
            do {
                try fm.createDirectory(atPath: dir, withIntermediateDirectories: true)
            } catch {
                return false
            }
        }

        if !fm.fileExists(atPath: path) {
            let created = fm.createFile(atPath: path, contents: nil)
            if !created { return false }
        }

        if !fm.isWritableFile(atPath: path) {
            return false
        }

        if let handle = FileHandle(forWritingAtPath: path) {
            try? handle.close()
            return true
        }
        return false
    }
}
