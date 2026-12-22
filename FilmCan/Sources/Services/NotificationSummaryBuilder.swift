import Foundation

enum NotificationSummaryBuilder {

    struct DestinationNotificationSummary {
        let title: String
        let body: String
        let messageTitle: String
        let messageBody: String
        let fields: [String: String]
        let allSuccess: Bool
        let wasPaused: Bool
    }

    static func formatQuotedList(_ paths: [String]) -> String {
        let names = paths.map { LF("\"%@\"", String(describing: ($0 as NSString).lastPathComponent)) }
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

    /// Build the per-destination summary from already-resolved totals.
    static func destinationSummary(
        source: String,
        config: BackupConfiguration,
        result: TransferResult,
        totalFiles: Int,
        totalBytes: Int64,
        settings: NotificationSettings
    ) -> DestinationNotificationSummary {
        let wasPaused = result.wasPaused
        let message = (result.errorMessage ?? "").lowercased()
        let isCancelled = message.contains("cancelled") || message.contains(L("cancelled").lowercased())
        let allSuccess = result.success && !isCancelled
        let sourceName = (source as NSString).lastPathComponent
        let destinationName = (result.destination as NSString).lastPathComponent
        let bytesText = FilmCanFormatters.bytes(totalBytes, style: .decimal)
        let durationText = Self.durationString(durations: result.duration.map { [$0] } ?? []) ?? L("0s")

        let backupAction: String
        if !result.success || isCancelled {
            backupAction = L("failed to back up")
        } else if result.isAlreadyAtDestination {
            backupAction = L("already in place")
        } else {
            backupAction = L("backed up")
        }

        let backupStatus: String
        let backupDetails: String
        if result.success && !isCancelled {
            backupStatus = L("Done.")
            backupDetails = L("No backup failed.")
        } else if isCancelled {
            backupStatus = L("Cancelled by user.")
            backupDetails = L("1 destination(s) failed. 1 cancelled by user.")
        } else {
            backupStatus = L("Failed.")
            backupDetails = result.errorMessage ?? L("Backup failed.")
        }

        let title = LF("%@'s backup for %@: %@", String(describing: sourceName), String(describing: config.name), String(describing: backupStatus))
        let body = LF("%@ (%@ files) from %@ has been %@ to %@ in %@.", String(describing: bytesText), String(describing: totalFiles), String(describing: sourceName), String(describing: backupAction), String(describing: destinationName), String(describing: durationText))

        let sourcesText = Self.formatQuotedList([source])
        let destinationsText = Self.formatQuotedList(config.destinationPaths)
        let template = settings.ntfyMessageTemplate.trimmingCharacters(in: .whitespacesAndNewlines)
        let titleTemplate = settings.ntfyTitleTemplate.trimmingCharacters(in: .whitespacesAndNewlines)
        let replacements: [String: String] = [
            "{movie}": config.name,
            "{source}": sourceName,
            "{destination}": destinationName,
            "{sources}": sourcesText,
            "{destinations}": destinationsText,
            "{backupAction}": backupAction,
            "{bytes}": bytesText,
            "{files}": "\(totalFiles)",
            "{duration}": durationText,
            "{backupStatus}": backupStatus,
            "{backupDetails}": backupDetails
        ]

        let messageTitle = titleTemplate.isEmpty
            ? title
            : Self.applyTemplate(titleTemplate, replacements: replacements)

        let messageBody = template.isEmpty
            ? body
            : Self.applyTemplate(template, replacements: replacements)

        return DestinationNotificationSummary(
            title: title,
            body: body,
            messageTitle: messageTitle,
            messageBody: messageBody,
            fields: replacements,
            allSuccess: allSuccess,
            wasPaused: wasPaused
        )
    }
}
