import Foundation

/// What the report, history and notifications say about a card that did not read
/// cleanly. Nothing for a good card.
struct SourceHealthNotice: Equatable {
    enum Level: Int, Comparable {
        case failing, disconnected, worn
        static func < (a: Level, b: Level) -> Bool { a.rawValue < b.rawValue }
    }

    var card: String
    var level: Level
    var files: [String]
    var moreFiles: Bool
    var sentence: String

    var title: String {
        switch level {
        case .failing: return "Failing card"
        case .worn: return "Worn card"
        case .disconnected: return "Card disconnected"
        }
    }

    /// One per source that was not good, most serious first.
    static func notices(for health: [String: SourceHealth]) -> [SourceHealthNotice] {
        health.compactMap { root, h in notice(card: (root as NSString).lastPathComponent, h) }
            .sorted { ($0.level, $0.card) < ($1.level, $1.card) }
    }

    /// One line for a notification: "Failing card A001: …". Nil when every card was good.
    static func messageLine(for health: [String: SourceHealth]) -> String? {
        let lines = notices(for: health).map { "\($0.title) \($0.card): \($0.sentence)" }
        return lines.isEmpty ? nil : lines.joined(separator: " ")
    }

    static func worstVerdict(_ health: [String: SourceHealth]) -> SourceHealth.Verdict {
        let verdicts = health.values.map(\.verdict)
        if verdicts.contains(.unreliable) { return .unreliable }
        if verdicts.contains(.suspect) { return .suspect }
        return .good
    }

    /// Machine label for payloads: good, suspect, unreliable, or disconnected when the
    /// only trouble was a pulled card (never "good" next to a disconnect).
    static func label(for health: [String: SourceHealth]) -> String {
        let worst = worstVerdict(health)
        if worst == .good, health.values.contains(where: \.disconnected) { return "disconnected" }
        return worst.rawValue
    }

    private static func notice(card: String, _ h: SourceHealth) -> SourceHealthNotice? {
        let level: Level
        switch h.verdict {
        case .unreliable: level = .failing
        case .suspect: level = .worn
        case .good:
            guard h.disconnected else { return nil }
            level = .disconnected
        }
        var facts: [String] = []
        func add(_ n: Int, _ one: String, _ many: String, _ rest: String) {
            if n > 0 { facts.append("\(n) \(n == 1 ? one : many) \(rest)") }
        }
        add(h.filesReadDifferently, "file", "files", "gave different data when read twice")
        add(h.spotMismatches, "piece", "pieces", "gave different data when read twice")
        add(h.failedReads, "read", "reads", "failed every try")
        add(h.retriedReads, "read", "reads", "worked only after a retry")
        add(h.slowReads, "read", "reads",
            "took more than \(Int(SourceReadPolicy.defaultSlowReadSeconds)) seconds")

        var sentence = facts.isEmpty ? "" : facts.joined(separator: ", ") + ". "
        switch level {
        case .failing:
            sentence += "Do not format this card. Copy it again, with another card reader if you can."
        case .worn:
            sentence += "Every read worked in the end. Stop using this card when you can."
        case .disconnected:
            sentence += "The card was disconnected during the copy. Reconnect it and run the backup again."
        }
        if level != .disconnected, h.disconnected {
            sentence += " It was also disconnected during the copy."
        }
        return SourceHealthNotice(card: card, level: level, files: h.files, moreFiles: h.moreFiles,
                                  sentence: sentence)
    }
}
