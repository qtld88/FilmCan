import Foundation

enum GenericRollNameScanner {
    /// Folder names already present in the roll parent of `source` on each destination.
    static func existingNames(source: String, destinations: [String],
                              preset: OrganizationPreset?, date: Date,
                              metadata: ShootMetadata, mediaKind: SourceMediaKind,
                              fileManager: FileManager = .default) -> [String] {
        rollParents(source: source, destinations: destinations, preset: preset, date: date,
                    metadata: metadata, mediaKind: mediaKind)
            .flatMap { (try? fileManager.contentsOfDirectory(atPath: $0)) ?? [] }
    }

    /// The roll that already holds this very card (same volume, same folder) on one of the
    /// destinations; the most recent one when there are several.
    static func ownName(source: String, volumeUUID: String?, names: [String], destinations: [String],
                        preset: OrganizationPreset?, date: Date,
                        metadata: ShootMetadata, mediaKind: SourceMediaKind,
                        identity: (String) -> RollIdentity? = { RollIdentityStore.read(rollFolder: $0) }) -> String? {
        guard let volumeUUID, !volumeUUID.isEmpty else { return nil }
        let path = (source as NSString).standardizingPath
        var found: (name: String, seen: Date)?
        for parent in rollParents(source: source, destinations: destinations, preset: preset, date: date,
                                  metadata: metadata, mediaKind: mediaKind) {
            for name in Set(names) {
                guard let recorded = identity((parent as NSString).appendingPathComponent(name)),
                      RollIdentityResolver.recommend(recorded: recorded, currentUUID: volumeUUID,
                                                     currentPath: path) == .resumeSameCard,
                      recorded.lastSeen > found?.seen ?? .distantPast else { continue }
                found = (name, recorded.lastSeen)
            }
        }
        return found?.name
    }

    private static func rollParents(source: String, destinations: [String], preset: OrganizationPreset?,
                                    date: Date, metadata: ShootMetadata, mediaKind: SourceMediaKind) -> [String] {
        let base = GenericCardName.baseName((source as NSString).lastPathComponent)
        return destinations.map { destination in
            let roll = FanOutCopier.resolveRollFolder(
                destRoot: destination, rootName: base, rootPath: source,
                isDirectoryRoot: true, preset: preset, copyFolderContents: false,
                date: date, metadata: metadata, mediaKind: mediaKind,
                rollNameIsAssigned: true)
            return (roll as NSString).deletingLastPathComponent
        }
    }
}
