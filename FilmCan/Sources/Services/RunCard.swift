import Foundation

/// Tells whether what is mounted now is the card a run copied. A path or a volume UUID
/// proves nothing: only the planned files do. Blocking: call off the main thread.
enum RunCard {

    /// Every planned file of `source` is there with its size and date. Extra files do not matter.
    static func isMounted(_ plan: RunPlan, source: String) -> Bool {
        let planned = plan.files(inRoot: source)
        guard !planned.isEmpty else { return false }
        var found: [(then: PlannedSourceFile, size: Int64, modified: Int64)] = []
        for file in planned {
            guard let values = try? URL(fileURLWithPath: file.sourcePath)
                    .resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]),
                  let size = values.fileSize, let date = values.contentModificationDate
            else { return false }
            found.append((file, Int64(size), Int64(date.timeIntervalSince1970)))
        }
        return unchanged(found)
    }

    /// Every file of `original` was in `repair`, with the same size and date.
    static func covers(original: RunPlan, repair: RunPlan?) -> Bool {
        guard let repair else { return false }
        let copied = Dictionary(repair.files.map { ($0.sourcePath, $0) }, uniquingKeysWith: { a, _ in a })
        // One clock shift per card, as in `isMounted`.
        return Dictionary(grouping: original.files, by: \.rootPath).values.allSatisfy { card in
            var found: [(then: PlannedSourceFile, size: Int64, modified: Int64)] = []
            for file in card {
                guard let now = copied[file.sourcePath] else { return false }
                found.append((file, now.size, now.modified))
            }
            return unchanged(found)
        }
    }

    /// Same sizes, and dates equal or all shifted by the card's one clock shift
    /// (same rule as `CardSealService.evaluate`).
    private static func unchanged(_ files: [(then: PlannedSourceFile, size: Int64, modified: Int64)]) -> Bool {
        let shift = CardFingerprint.cardClockShift(files.compactMap { f in
            f.then.size == f.size ? (f.then.modified, f.modified) : nil
        })
        return files.allSatisfy { f in
            f.then.size == f.size && (f.modified == f.then.modified || f.modified - f.then.modified == shift)
        }
    }
}
