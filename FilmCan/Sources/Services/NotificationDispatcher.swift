import Foundation

enum NotificationDispatcher {

    static func sendSource(
        sources: [String],
        config: BackupConfiguration,
        results: [TransferResult],
        settings: NotificationSettings,
        summaryFor: (TransferResult, _ fullPaths: Bool) async -> NotificationSummaryBuilder.DestinationNotificationSummary
    ) async {
        if config.webhookTemplateFormatVersion >= 2 {
            sendAggregated(sources: sources, config: config, results: results, settings: settings)
            return
        }
        for result in results {
            let summary = await summaryFor(result, false)
            guard !summary.wasPaused else { continue }

            if summary.needsAttention ? settings.notifyOnComplete || settings.notifyOnError
                : summary.allSuccess ? settings.notifyOnComplete : settings.notifyOnError {
                NotificationService.shared.notify(title: summary.title, body: summary.body)
            }
            if settings.sendsNtfy {
                sendNtfy(title: summary.messageTitle, message: summary.messageBody, settings)
            }
            if settings.sendsWebhook {
                let sent = settings.webhookIncludeFullPaths ? await summaryFor(result, true) : summary
                sendWebhook(["title": sent.messageTitle, "message": sent.messageBody,
                             "fields": webhookFields(sent.fields)],
                            settings)
            }
        }
    }

    /// The copy is suspended on a question. Every active channel says so: with "One
    /// destination at a time" it can come hours after Run, with nobody at the Mac.
    static func sendWaiting(movie: String, question: String, settings: NotificationSettings) {
        let title = LF("FilmCan is waiting for your answer: %@", String(describing: movie))
        let message = question + "\n" + L("The copy goes on once you answer on the Mac.")
        if settings.notifyOnComplete || settings.notifyOnError {
            NotificationService.shared.notify(title: title, body: message)
        }
        if settings.sendsNtfy { sendNtfy(title: title, message: message, settings) }
        if settings.sendsWebhook {
            sendWebhook(["title": title, "message": message,
                         "fields": webhookFields([L("{movie}"): movie, L("{backupStatus}"): L("Waiting for an answer."),
                                                  "{backupDetails}": question])], settings)
        }
    }

    /// Each value under its plain key ("movie"), as documented, and under the older
    /// "{movie}" that existing receivers may read.
    static func webhookFields(_ fields: [String: String]) -> [String: String] {
        fields.merging(fields.map { ($0.key.trimmingCharacters(in: CharacterSet(charactersIn: "{}")), $0.value) }) { a, _ in a }
    }

    /// v2: one aggregated event per backup-run covering ALL destinations.
    static func sendAggregated(
        sources: [String],
        config: BackupConfiguration,
        results: [TransferResult],
        settings: NotificationSettings
    ) {
        guard !results.isEmpty else { return }
        let wasPaused = results.contains { $0.wasPaused }
        if wasPaused { return }

        let anyFailed = results.contains { !$0.success }
        let allSuccess = !anyFailed
        let sourceName = NotificationSummaryBuilder.joinedNames(NotificationSummaryBuilder.sourceNames(sources))
        let totalBytes = results.reduce(Int64(0)) { $0 + $1.bytesTransferred }
        let bytesText = FilmCanFormatters.bytes(totalBytes, style: .decimal)
        let message = aggregatedMessage(sources: sources, config: config, results: results)
        let destSummary = message.destSummary
        let title = message.title
        let body = message.body

        if allSuccess && (settings.notifyOnComplete || message.needsAttention && settings.notifyOnError) {
            NotificationService.shared.notify(title: title, body: body)
        } else if !allSuccess && settings.notifyOnError {
            NotificationService.shared.notify(title: title, body: body)
        }
        if settings.sendsNtfy {
            sendNtfy(
                title: title,
                message: body,
                settings,
                fields: [
                    "Source": sourceName,
                    "Config": config.name,
                    "DestinationsSummary": destSummary,
                    "AnyFailed": anyFailed ? "true" : "false",
                    "AllSucceeded": allSuccess ? "true" : "false",
                    "TotalBytes": bytesText,
                    "DestinationCount": "\(results.count)"
                ]
            )
        }
        if settings.sendsWebhook {
            sendWebhook(
                [
                    "title": title,
                    "message": body,
                    "templateFormatVersion": 2,
                    "source": sourceName,
                    "config": config.name,
                    "destinationCount": results.count,
                    "anyFailed": anyFailed,
                    "allSucceeded": allSuccess,
                    "totalBytes": totalBytes,
                    "sourceHealth": message.verdict,
                    "cardHealth": message.cardHealth ?? "",
                    "destinations": results.map { r in
                        [
                            "name": NotificationSummaryBuilder.placeName(r.destination, among: results.map(\.destination)),
                            "path": WebhookService.maskedField(path: r.destination, includeFull: settings.webhookIncludeFullPaths),
                            "success": r.success,
                            "bytesTransferred": r.bytesTransferred,
                            "filesTransferred": r.filesTransferred,
                            "errorMessage": settings.webhookIncludeFullPaths ? r.errorMessage ?? ""
                                : NotificationSummaryBuilder.withoutFolders(r.errorMessage ?? ""),
                            "wasVerified": r.wasVerified,
                            "verifyMode": r.destinationResults.first?.verifyMode.rawValue ?? ""
                        ] as [String: Any]
                    }
                ],
                settings
            )
        }
    }

    struct AggregatedMessage {
        var title: String
        var body: String
        var destSummary: String
        /// Worst card state of the run (`SourceHealthNotice.label`), and the sentence
        /// saying so (nil when good).
        var verdict: String
        var cardHealth: String?
        /// A success with something to look at on the card.
        var needsAttention: Bool
    }

    /// Title and body of the v2 event. Card names only, never their paths.
    static func aggregatedMessage(sources: [String], config: BackupConfiguration,
                                  results: [TransferResult]) -> AggregatedMessage {
        let anyFailed = results.contains { !$0.success }
        let sourceName = NotificationSummaryBuilder.joinedNames(NotificationSummaryBuilder.sourceNames(sources))
        let totalBytes = results.reduce(Int64(0)) { $0 + $1.bytesTransferred }
        let bytesText = FilmCanFormatters.bytes(totalBytes, style: .decimal)
        let destSummary = results.map { r in
            let mark = r.success ? "✓" : "✗"
            let name = NotificationSummaryBuilder.placeName(r.destination, among: results.map(\.destination))
            return "\(name) \(mark)"
        }.joined(separator: listSeparator)
        // Every result of one pass carries the same health; merge across passes.
        var health: [String: SourceHealth] = [:]
        for r in results {
            for (root, h) in r.sourceHealth where (health[root].map { Self.weight($0) } ?? -1) < Self.weight(h) {
                health[root] = h
            }
        }
        let cardHealth = SourceHealthNotice.messageLine(for: health)
        var body = "\(destSummary) — \(bytesText)"
        if let cardHealth { body += "\n" + cardHealth }
        // A card history that disagrees, once per distinct sentence.
        var alerts: [String] = []
        for a in results.compactMap(\.alertMessage) where !a.isEmpty && !alerts.contains(a) { alerts.append(a) }
        if !alerts.isEmpty { body += "\n" + alerts.joined(separator: " ") }
        var reserves: [String] = []
        for line in results.flatMap({ NotificationSummaryBuilder.reserves(result: $0, ignoredUnreadable: 0) })
            .map(NotificationSummaryBuilder.withoutFolders) where !reserves.contains(line) { reserves.append(line) }
        if !reserves.isEmpty { body += "\n" + reserves.joined(separator: "\n") }
        let needsAttention = !anyFailed && (cardHealth != nil || !alerts.isEmpty)
        let status = anyFailed ? L("Done with failures")
            : needsAttention || !reserves.isEmpty
            ? NotificationSummaryBuilder.doneStatus(checkCard: needsAttention, warnings: true) : L("Done")
        return AggregatedMessage(title: LF("%@ → %@: %@", sourceName, config.name, status), body: body,
                                 destSummary: destSummary,
                                 verdict: SourceHealthNotice.label(for: health), cardHealth: cardHealth,
                                 needsAttention: needsAttention)
    }

    private static func weight(_ h: SourceHealth) -> Int {
        switch h.verdict {
        case .unreliable: return 3
        case .suspect: return 2
        case .good: return h.disconnected ? 1 : 0
        }
    }

    // Both return at once: the keychain read can wait for the user's answer (NOT-06).

    static func sendNtfy(title: String, message: String, _ settings: NotificationSettings,
                         fields: [String: String] = [:], secrets: NotificationSecrets = .shared) {
        PendingMessages.begin(.ntfy)
        DispatchQueue.global(qos: .utility).async {
            WebhookService.sendNtfy(
                urlString: settings.ntfyURL,
                bearerToken: settings.ntfySendsToken ? secrets.value(NotificationSecrets.ntfyToken) : nil,
                title: title, message: message, fields: fields
            ) {
                DeliveryLog.record($0, on: .ntfy)
                PendingMessages.end(.ntfy)
            }
        }
    }

    static func sendWebhook(_ payload: [String: Any], _ settings: NotificationSettings,
                            secrets: NotificationSecrets = .shared) {
        PendingMessages.begin(.webhook)
        DispatchQueue.global(qos: .utility).async {
            WebhookService.sendJSON(
                urlString: settings.webhookURL,
                headers: WebhookService.parseHeaders(from: secrets.value(NotificationSecrets.webhookHeaders) ?? ""),
                payload: payload
            ) {
                DeliveryLog.record($0, on: .webhook)
                PendingMessages.end(.webhook)
            }
        }
    }
}
