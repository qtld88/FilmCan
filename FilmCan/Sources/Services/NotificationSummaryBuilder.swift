import Foundation

enum NotificationSummaryBuilder {

    struct DestinationNotificationSummary {
        let title: String
        let body: String
        let messageTitle: String
        let messageBody: String
        let fields: [String: String]
        let allSuccess: Bool
        /// A success with something to look at on the card.
        let needsAttention: Bool
        let wasPaused: Bool
    }

    static func quotedNames(_ plain: [String]) -> String {
        let names = plain.map { LF("\"%@\"", String(describing: $0)) }
        if names.isEmpty { return L("No items") }
        if names.count == 1 { return names[0] }
        if names.count == 2 { return LF("%@ and %@", String(describing: names[0]), String(describing: names[1])) }
        let head = names.prefix(3).joined(separator: listSeparator)
        let remaining = names.count - 3
        if remaining > 0 {
            return LF("%@, and %@ others", String(describing: head), String(describing: remaining))
        }
        return head
    }

    static func durationString(durations: [TimeInterval]) -> String? {
        guard !durations.isEmpty else { return nil }
        let total = durations.reduce(0, +)
        let hours = Int(total) / 3600
        let minutes = (Int(total) % 3600) / 60
        let seconds = Int(total) % 60
        if hours > 0 { return String(format: L("%dh %dm %ds"), hours, minutes, seconds) }
        if minutes > 0 { return String(format: L("%dm %ds"), minutes, seconds) }
        return String(format: L("%ds"), seconds)
    }

    static func applyTemplate(_ template: String, replacements: [String: String]) -> String {
        OrganizationTemplate.substituteTokens(template, values: replacements)
    }

    /// "Rushes on SSD_A": two drives often hold a folder of the same name, so the drive
    /// is always said. A drive picked as a whole, or a folder outside /Volumes, is its name.
    /// `others`: the places named in the same message; two that would read the same also get
    /// the folder above ("Day 1/Camera on SSD_A").
    static func placeName(_ path: String, among others: [String] = []) -> String {
        let own = place(path)
        let twins = others.map(place).filter { $0.parts != own.parts }
        for depth in 1...max(own.parts.count, 1) {
            let name = own.name(depth)
            if !twins.contains(where: { $0.name(depth) == name }) { return name }
        }
        return own.name(1)
    }

    private struct Place {
        let parts: [String]
        let drive: String?
        func name(_ depth: Int) -> String {
            let folder = parts.suffix(depth).joined(separator: "/")
            return drive.map { LF("%@ on %@", folder, $0) } ?? folder
        }
    }

    private static func place(_ path: String) -> Place {
        let parts = (path as NSString).standardizingPath.split(separator: "/").map(String.init)
        guard parts.count > 2, parts[0] == "Volumes" else { return Place(parts: parts, drive: nil) }
        return Place(parts: Array(parts.dropFirst(2)), drive: parts[1])
    }

    /// Names of the cards, with their drive when two of them share a folder name.
    static func sourceNames(_ sources: [String]) -> [String] {
        let short = sources.map { ($0 as NSString).lastPathComponent }
        return zip(sources, short).map { path, name in
            short.filter { $0 == name }.count > 1 ? placeName(path, among: sources) : name
        }
    }

    static func joinedNames(_ names: [String]) -> String {
        if names.count <= 2 { return names.joined(separator: L(" and ")) }
        if names.count == 3 { return LF("%@, %@ and %@", names[0], names[1], names[2]) }
        return names.prefix(3).joined(separator: listSeparator) + LF(" and %@ more", String(describing: names.count - 3))
    }

    /// Replaces each absolute path in a sentence by its last component. Engine errors
    /// carry the whole path; a message leaves the Mac, so it names the file only.
    /// Chinese puts a full-width sign, or nothing, before the path.
    static func withoutFolders(_ text: String) -> String {
        text.replacingOccurrences(
            of: #"(^|[\s"“”‘(：（「『【《，。、；]|(?<=\p{Han})(?=/(?:Volumes|Users)/))/(?:[^/\n"]*[^/\n"\s]/)+([^/\s"])"#,
            with: "$1$2", options: .regularExpression)
    }

    /// What a successful copy does not prove. Always said, whatever the template.
    static func reserves(result: TransferResult, ignoredUnreadable: Int, ignoredLinks: Int = 0) -> [String] {
        var lines: [String] = []
        if result.success {
            if result.destinationResults.first?.verifyMode == .off {
                lines.append(L("The files were not checked after the copy (Verification is Off)."))
            }
            if ignoredUnreadable > 0 {
                lines.append(LFPlural(ignoredUnreadable, "%lld unreadable item was left out of this backup.",
                                      "%lld unreadable items were left out of this backup."))
            }
            if ignoredLinks > 0 {
                lines.append(LFPlural(ignoredLinks, "%lld link was left out of this backup.",
                                      "%lld links were left out of this backup."))
            }
        }
        if let warning = result.warningMessage, !warning.isEmpty { lines.append(warning) }
        return lines
    }

    /// A lock screen shows the title and cuts the text: the title says there is more to read.
    static func doneStatus(checkCard: Bool, warnings: Bool) -> String {
        checkCard ? L("Done, check the card.") : warnings ? L("Done, with warnings.") : L("Done.")
    }

    /// Build the per-destination summary from already-resolved totals.
    static func destinationSummary(
        sources: [String],
        config: BackupConfiguration,
        result: TransferResult,
        totalFiles: Int,
        totalBytes: Int64,
        ignoredUnreadable: Int = 0,
        ignoredLinks: Int = 0,
        settings: NotificationSettings,
        fullPaths: Bool = false
    ) -> DestinationNotificationSummary {
        let wasPaused = result.wasPaused
        let message = (result.errorMessage ?? "").lowercased()
        let isCancelled = message.contains("cancelled") || message.contains(L("cancelled").lowercased())
        let allSuccess = result.success && !isCancelled
        let sourceName = joinedNames(sourceNames(sources))
        let destinationName = placeName(result.destination, among: config.destinationPaths)
        let bytesText = FilmCanFormatters.bytes(totalBytes, style: .decimal)
        let durationText = Self.durationString(durations: result.duration.map { [$0] } ?? []) ?? L("0s")
        func outgoing(_ text: String) -> String { fullPaths ? text : withoutFolders(text) }
        let reserves = Self.reserves(result: result, ignoredUnreadable: ignoredUnreadable, ignoredLinks: ignoredLinks).map(outgoing)

        let cardHealth = SourceHealthNotice.messageLine(for: result.sourceHealth)
        let alert = result.alertMessage.flatMap { $0.isEmpty ? nil : outgoing($0) }

        let backupAction: String
        let backupStatus: String
        let backupDetails: String
        // Replaces "has been {backupAction} to {destination}" (the default text, and the
        // one saved in the settings of many users): it only reads well for a success.
        var outcome: (text: String, time: String)?
        if isCancelled {
            backupAction = L("stopped")
            backupStatus = L("Cancelled by user.")
            backupDetails = L("The copy was stopped before the end. Run it again to finish.")
            outcome = ("was not fully backed up to {destination}", " (stopped after {duration})")
        } else if !result.success {
            backupAction = L("failed to back up")
            backupStatus = L("Failed.")
            backupDetails = outgoing(result.errorMessage ?? L("Backup failed."))
            outcome = ("could not be backed up to {destination}", " (failed after {duration})")
        } else {
            backupStatus = doneStatus(checkCard: cardHealth != nil || alert != nil, warnings: !reserves.isEmpty)
            if result.isAlreadyAtDestination {
                backupAction = L("already in place")
                outcome = ("was already in place at {destination}", "")
            } else {
                backupAction = L("backed up")
            }
            if !reserves.isEmpty {
                backupDetails = reserves.joined(separator: "\n")
            } else if result.isAlreadyAtDestination {
                backupDetails = L("Nothing to copy: every file was already there.")
            } else {
                backupDetails = result.wasVerified ? L("Every copied file was read back and checked.") : L("No problem was reported.")
            }
        }

        // Always said, whatever the template: a card that did not read cleanly, a card
        // history that disagrees, and what this copy does not prove.
        let always = [cardHealth, alert].compactMap { $0 } + reserves

        let title = LF("%@'s backup for %@: %@", sourceName, config.name, backupStatus)
        // This message is about one drive: naming the others next to its status would say
        // that they succeeded (or failed) too.
        let words: [String: String] = [
            "{movie}": config.name,
            "{source}": sourceName,
            "{destination}": destinationName,
            "{sources}": quotedNames(sourceNames(sources)),
            "{destinations}": quotedNames([destinationName]),
            "{backupAction}": backupAction,
            "{bytes}": bytesText,
            "{files}": "\(totalFiles)",
            "{duration}": durationText,
            "{backupStatus}": backupStatus,
            "{backupDetails}": backupDetails,
            "{cardHealth}": cardHealth ?? ""
        ]
        func filled(_ template: String) -> String {
            var template = template
            if let outcome {
                // The default text in the app's language, and the English one that a user may have saved.
                for text in [L, { $0 }] as [(String) -> String] {
                    template = template
                        .replacingOccurrences(of: text("has been {backupAction} to {destination} in {duration}"),
                                              with: text(outcome.text + outcome.time))
                        .replacingOccurrences(of: text("has been {backupAction} to {destination}"), with: text(outcome.text))
                }
            }
            if totalFiles == 1 { template = template.replacingOccurrences(of: "{files} files", with: "{files} file") }
            return Self.applyTemplate(template, replacements: words)
        }
        func complete(_ text: String) -> String {
            always.reduce(text) { $0.contains($1) ? $0 : $0 + "\n" + $1 }
        }

        let body = complete(filled(LF("{bytes} (%@) from {source} has been {backupAction} to {destination} in {duration}.", UIStrings.files(totalFiles))))
        let template = settings.ntfyMessageTemplate.trimmingCharacters(in: .whitespacesAndNewlines)
        let titleTemplate = settings.ntfyTitleTemplate.trimmingCharacters(in: .whitespacesAndNewlines)

        // The webhook's separate fields: every drive of the run stays listed there.
        var fields = words
        fields["{destinations}"] = quotedNames(config.destinationPaths.map { placeName($0, among: config.destinationPaths) })
        if fullPaths {
            fields["{source}"] = sources.first ?? ""
            fields["{destination}"] = result.destination
            fields["{sources}"] = quotedNames(sources)
            fields["{destinations}"] = quotedNames(config.destinationPaths)
        }

        var messageTitle = titleTemplate.isEmpty ? title : filled(titleTemplate)
        var messageBody = template.isEmpty ? body : complete(filled(template))
        // A custom text that says nothing of the outcome would announce a success.
        if !allSuccess {
            // With and without the time: a translation of one need not contain the other.
            let wording = outcome.map { o in
                [o.text, o.text + o.time].flatMap { [L($0), $0] }.map { applyTemplate($0, replacements: words) }
            } ?? []
            let told = ([backupStatus, backupDetails] + wording).filter { !$0.isEmpty }
            // A phone shows the first line.
            if !told.contains(where: messageBody.contains) {
                messageBody = backupStatus + " " + backupDetails + "\n" + messageBody
            }
            if !told.contains(where: messageTitle.contains) {
                messageTitle = backupStatus.trimmingCharacters(in: CharacterSet(charactersIn: ".。"))
                    + labelSeparator + messageTitle
            }
        }

        return DestinationNotificationSummary(
            title: title,
            body: body,
            messageTitle: messageTitle,
            messageBody: messageBody,
            fields: fields,
            allSuccess: allSuccess,
            needsAttention: allSuccess && (cardHealth != nil || alert != nil),
            wasPaused: wasPaused
        )
    }
}
