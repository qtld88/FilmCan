import Foundation

/// What a movie's cards tell the previews, read off the main thread: a run finds the same.
struct CardFacts: Equatable {
    /// Shoot day of cards all copied before: they keep it.
    var knownDay: String?
    /// Source -> the roll name it had: another card is there now.
    var renamed: [String: String] = [:]
    /// Camera/Sound as the run sorts them, sound rules included.
    var kinds: [String: SourceMediaKind] = [:]

    struct Movie {
        let config: BackupConfiguration
        /// Name to file under, when `config` is a Quick Copy's.
        let id: UUID
        let name: String
        let assignments: [String: String]
    }

    static func read(_ movie: Movie, sources: [String], clips: [String: [String]],
                     rolls: [CatalogRoll]) -> CardFacts {
        var facts = CardFacts()
        facts.kinds = FilmDriveDetector.runMediaKinds(film: movie.config, sources: sources)
        guard !rolls.isEmpty else { return facts }
        let folders = sources.filter(isDirectory)
        if movie.config.dayAutoAdvance, folders.count == sources.count {
            facts.knownDay = ShootDayCounter.dayAlreadyCopied(
                cards: folders.map { clips[$0] ?? [] }, movie: movie.id, named: movie.name, rolls: rolls)
        }
        let names = movie.config.rollNumbering.enabled ? movie.assignments : movie.config.genericRollNames
        guard !names.isEmpty else { return facts }
        for path in folders {
            guard let name = names[RollNumberer.cardKey(forPath: path)],
                  RollNumberer.isAnotherCard(clips: clips[path] ?? [], rollName: name, movie: movie.id,
                                             named: movie.name, rolls: rolls) else { continue }
            facts.renamed[path] = name
        }
        return facts
    }

    private static func isDirectory(_ path: String) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue
    }
}
