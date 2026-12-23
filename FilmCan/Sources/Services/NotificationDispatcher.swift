import Foundation

enum NotificationDispatcher {

    static func sendSource(
        source: String,
        config: BackupConfiguration,
        results: [TransferResult],
        settings: NotificationSettings,
        summaryFor: (TransferResult) async -> NotificationSummaryBuilder.DestinationNotificationSummary
    ) async {
        if config.webhookTemplateFormatVersion >= 2 {
            sendAggregated(source: source, config: config, results: results, settings: settings)
            return
        }
        for result in results {
            let summary = await summaryFor(result)
            guard !summary.wasPaused else { continue }

            if summary.allSuccess && settings.notifyOnComplete {
                NotificationService.shared.notify(
                    title: summary.title,
                    body: summary.body
                )
            } else if !summary.allSuccess && settings.notifyOnError {
                NotificationService.shared.notify(
                    title: summary.title,
                    body: summary.body
                )
            }

            if settings.ntfyEnabled, !settings.ntfyURL.isEmpty {
                sendNtfy(summary, settings)
            }
            if settings.webhookEnabled, !settings.webhookURL.isEmpty {
                sendWebhook(summary, settings)
            }
        }
    }

    /// v2: one aggregated event per backup-run covering ALL destinations.
    static func sendAggregated(
        source: String,
        config: BackupConfiguration,
        results: [TransferResult],
        settings: NotificationSettings
    ) {
        guard !results.isEmpty else { return }
        let wasPaused = results.contains { $0.wasPaused }
        if wasPaused { return }

        let anyFailed = results.contains { !$0.success }
        let allSuccess = !anyFailed
        let sourceName = (source as NSString).lastPathComponent
        let totalBytes = results.reduce(Int64(0)) { $0 + $1.bytesTransferred }
        let bytesText = FilmCanFormatters.bytes(totalBytes, style: .decimal)
        let message = aggregatedMessage(source: source, config: config, results: results)
        let destSummary = message.destSummary
        let title = message.title
        let body = message.body

        if allSuccess && settings.notifyOnComplete {
            NotificationService.shared.notify(title: title, body: body)
        } else if !allSuccess && settings.notifyOnError {
            NotificationService.shared.notify(title: title, body: body)
        }
        if settings.ntfyEnabled, !settings.ntfyURL.isEmpty {
            let ntfyToken = settings.ntfySendsToken ? KeychainStore().get("ntfyBearerToken") : nil
            WebhookService.sendNtfy(
                urlString: settings.ntfyURL,
                bearerToken: ntfyToken,
                title: title,
                message: body,
                fields: [
                    "Source": sourceName,
                    "Config": config.name,
                    "DestinationsSummary": destSummary,
                    "AnyFailed": anyFailed ? "true" : "false",
                    "AllSucceeded": allSuccess ? "true" : "false",
                    "TotalBytes": bytesText,
                    "DestinationCount": "\(results.count)"
                ],
                completion: { DeliveryLog.record($0, on: .ntfy) }
            )
        }
        if settings.webhookEnabled, !settings.webhookURL.isEmpty {
            let webhookHeadersText = KeychainStore().get("webhookHeaders") ?? ""
            WebhookService.sendJSON(
                urlString: settings.webhookURL,
                headers: WebhookService.parseHeaders(from: webhookHeadersText),
                payload: [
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
                            "name": (r.destination as NSString).lastPathComponent,
                            "path": WebhookService.maskedField(path: r.destination, includeFull: settings.webhookIncludeFullPaths),
                            "success": r.success,
                            "bytesTransferred": r.bytesTransferred,
                            "filesTransferred": r.filesTransferred,
                            "errorMessage": r.errorMessage ?? "",
                            "wasVerified": r.wasVerified,
                            "verifyMode": r.destinationResults.first?.verifyMode.rawValue ?? ""
                        ] as [String: Any]
                    }
                ],
                completion: { DeliveryLog.record($0, on: .webhook) }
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
    }

    /// Title and body of the v2 event. Card names only, never their paths.
    static func aggregatedMessage(source: String, config: BackupConfiguration,
                                  results: [TransferResult]) -> AggregatedMessage {
        let anyFailed = results.contains { !$0.success }
        let sourceName = (source as NSString).lastPathComponent
        let totalBytes = results.reduce(Int64(0)) { $0 + $1.bytesTransferred }
        let bytesText = FilmCanFormatters.bytes(totalBytes, style: .decimal)
        let destSummary = results.map { r in
            let mark = r.success ? "✓" : "✗"
            let name = (r.destination as NSString).lastPathComponent
            return "\(name) \(mark)"
        }.joined(separator: ", ")
        let status = anyFailed ? "Done with failures" : "Done"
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
        return AggregatedMessage(title: "\(sourceName) → \(config.name): \(status)", body: body,
                                 destSummary: destSummary,
                                 verdict: SourceHealthNotice.label(for: health), cardHealth: cardHealth)
    }

    private static func weight(_ h: SourceHealth) -> Int {
        switch h.verdict {
        case .unreliable: return 3
        case .suspect: return 2
        case .good: return h.disconnected ? 1 : 0
        }
    }

    static func sendNtfy(
        _ summary: NotificationSummaryBuilder.DestinationNotificationSummary,
        _ settings: NotificationSettings
    ) {
        let ntfyToken = settings.ntfySendsToken ? KeychainStore().get("ntfyBearerToken") : nil
        WebhookService.sendNtfy(
            urlString: settings.ntfyURL,
            bearerToken: ntfyToken,
            title: summary.messageTitle,
            message: summary.messageBody,
            fields: [:],
            completion: { DeliveryLog.record($0, on: .ntfy) }
        )
    }

    static func sendWebhook(
        _ summary: NotificationSummaryBuilder.DestinationNotificationSummary,
        _ settings: NotificationSettings
    ) {
        let webhookHeadersText = KeychainStore().get("webhookHeaders") ?? ""
        WebhookService.sendJSON(
            urlString: settings.webhookURL,
            headers: WebhookService.parseHeaders(from: webhookHeadersText),
            payload: [
                "title": summary.messageTitle,
                "message": summary.messageBody,
                "fields": summary.fields
            ],
            completion: { DeliveryLog.record($0, on: .webhook) }
        )
    }
}
