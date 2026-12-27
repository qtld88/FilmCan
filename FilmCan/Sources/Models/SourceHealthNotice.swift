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
        case .failing: return L("Failing card")
        case .worn: return L("Check card")
        case .disconnected: return L("Card disconnected")
        }
    }

    /// One per source that was not good, most serious first.
    static func notices(for health: [String: SourceHealth]) -> [SourceHealthNotice] {
        health.compactMap { root, h in notice(card: (root as NSString).lastPathComponent, h) }
            .sorted { ($0.level, $0.card) < ($1.level, $1.card) }
    }

    /// The most serious notice of each source, over every drive of the run.
    static func bySource(_ results: [TransferResult]) -> [String: SourceHealthNotice] {
        results.flatMap(\.sourceHealth).reduce(into: [:]) { found, item in
            guard let new = notice(card: (item.key as NSString).lastPathComponent, item.value) else { return }
            if let known = found[item.key], known.level < new.level { return }
            found[item.key] = new
        }
    }

    /// "Failing card A001: …"
    var line: String { LF("%@ %@: %@", title, card, sentence) }

    /// One line for a notification. Nil when every card was good.
    static func messageLine(for health: [String: SourceHealth]) -> String? {
        let lines = notices(for: health).map(\.line)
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
        func add(_ n: Int, _ fact: String) { if n > 0 { facts.append(fact) } }
        add(h.filesReadDifferently, LFPlural(h.filesReadDifferently, "%lld file gave different data when read twice",
                                             "%lld files gave different data when read twice"))
        add(h.spotMismatches, LFPlural(h.spotMismatches, "%lld piece gave different data when read twice",
                                       "%lld pieces gave different data when read twice"))
        add(h.failedReads, LFPlural(h.failedReads, "%lld read failed every try", "%lld reads failed every try"))
        add(h.retriedReads, LFPlural(h.retriedReads, "%lld read worked only after a retry",
                                     "%lld reads worked only after a retry"))
        add(h.slowReads, LFPlural(h.slowReads, "%lld read took more than %@ seconds",
                                  "%lld reads took more than %@ seconds",
                                  String(describing: Int(SourceReadPolicy.defaultSlowReadSeconds))))

        var sentence = facts.isEmpty ? "" : facts.joined(separator: clauseSeparator) + sentenceSeparator
        switch level {
        case .failing:
            sentence += L("Do not format this card. Copy it again, with another card reader if you can.")
        case .worn:
            sentence += L("Every read worked in the end. The card or the card reader may be the cause. Try another reader to find out.")
        case .disconnected:
            sentence += L("The card was disconnected during the copy. Reconnect it and run the backup again.")
        }
        if level != .disconnected, h.disconnected {
            sentence += L(" It was also disconnected during the copy.")
        }
        return SourceHealthNotice(card: card, level: level, files: h.files, moreFiles: h.moreFiles,
                                  sentence: sentence)
    }
}
