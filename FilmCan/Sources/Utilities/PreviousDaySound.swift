import Foundation

/// Sound recorded before midnight sits in yesterday's folder, which "today's folder only"
/// leaves out.
enum PreviousDaySound {
    /// Yesterday's folders on the recorders whose folder of today is copied, unless the
    /// movie lists them already or a finished copy holds all their takes. Blocking.
    static func folders(sources: [String], listed: [String], rolls: [CatalogRoll], today: Date = Date(),
                        calendar: Calendar = .current,
                        root: (String) -> String? = { DriveUtilities.volumeRootPath(for: $0) }) -> [String] {
        guard let yesterday = calendar.date(byAdding: .day, value: -1, to: today) else { return [] }
        let (now, before) = (DayFolderResolver.todayKey(today, calendar: calendar),
                             DayFolderResolver.todayKey(yesterday, calendar: calendar))
        func day(_ path: String) -> Int? { DayFolderResolver.dayKey((path as NSString).lastPathComponent) }
        let recorders = Set(sources.filter { day($0) == now }.compactMap(root))
        return recorders.sorted().flatMap { recorder in
            DayFolderResolver.findDayFolders(in: recorder, today: yesterday)
        }.filter { folder in
            guard day(folder) == before, !listed.contains(folder) else { return false }
            let keys = CardFingerprint.keys(forSource: folder)
            return !keys.isEmpty && !isCopied(keys, rolls)
        }
    }

    private static func isCopied(_ keys: [String], _ rolls: [CatalogRoll]) -> Bool {
        MediaCatalog.earlierCopies(ofClipKeys: keys, mediaKind: .sound, in: rolls).contains {
            $0.matchingClips >= $0.cardClips && $0.roll.copies.contains { $0.isComplete && ($0.finished ?? $0.verified) }
        }
    }
}
