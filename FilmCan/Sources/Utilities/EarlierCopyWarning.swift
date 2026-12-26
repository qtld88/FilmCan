import Foundation

/// Text of the pre-run warning "this card was already copied under another name".
/// Pure, so it can be tested without a catalog on disk.
enum EarlierCopyWarning {

    struct Card {
        /// Roll folder name this run will use.
        let plannedName: String
        let earlier: [CatalogEarlierCopy]
    }

    /// Nil when no card was copied before under a different roll name. The same name
    /// is the normal case (second drive, resume) and is not warned about.
    static func message(for cards: [Card], formatDate: (Date) -> String) -> String? {
        var lines: [String] = []
        for card in cards {
            // One line per earlier roll name: each run that copied it keeps its own
            // catalog record, and QA 2026-12-10 #4 saw the same roll listed twice.
            var order: [String] = []
            var merged: [String: (drives: [String], latest: Date, matching: Int, total: Int)] = [:]
            for hit in card.earlier where hit.roll.rollName != card.plannedName {
                let name = hit.roll.rollName
                let latest = hit.roll.copies.map(\.date).max() ?? hit.roll.firstBackedUp
                let drives = hit.roll.copies.map {
                    $0.isComplete ? $0.destVolumeName : LF("%@, some files missing", $0.destVolumeName)
                }
                if let m = merged[name] {
                    merged[name] = (m.drives + drives, max(m.latest, latest),
                                    max(m.matching, hit.matchingClips), max(m.total, hit.cardClips))
                } else {
                    order.append(name)
                    merged[name] = (drives, latest, hit.matchingClips, hit.cardClips)
                }
            }
            for name in order {
                guard let m = merged[name] else { continue }
                let clips = m.matching >= m.total
                    ? "“\(card.plannedName)”"
                    : LF("%@ of %@ clips of “%@”", String(describing: m.matching), String(describing: m.total), String(describing: card.plannedName))
                lines.append(LF("%@ already copied as “%@” on ", String(describing: clips), String(describing: name))
                             + LF("%@ (%@).", String(describing: orderedUnique(m.drives).joined(separator: listSeparator)), String(describing: formatDate(m.latest))))
            }
        }
        guard !lines.isEmpty else { return nil }
        return lines.joined(separator: "\n")
            + L("\n\nThe folders on your drives will have different names for the same card.")
    }

    private static func orderedUnique(_ values: [String]) -> [String] {
        var seen = Set<String>()
        return values.filter { seen.insert($0).inserted }
    }
}
