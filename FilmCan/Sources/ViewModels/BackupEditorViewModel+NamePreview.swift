import Foundation

/// The real names the movie's naming settings give, with its first card and drive.
extension BackupEditorViewModel {
    static let previewNeedsDrives = L("Add a card and a drive to see the real name.")

    private func resolvedPreview(for source: String) -> OrganizationTemplate.ResolvedDestination? {
        guard let preset = runPreset, let destination = destinations.first else { return nil }
        return OrganizationTemplate.resolve(
            preset: preset, sourcePath: source, destinationRoot: destination, counter: 0, date: previewFolderDate,
            metadata: ShootMetadata(config: previewConfig), mediaKind: mediaKind(for: source))
    }

    /// Folder a card (or a sound card) lands in. Nil for sound when no sound card is
    /// listed: the cards' line already says what is missing.
    func folderPreview(_ kind: SourceMediaKind) -> String? {
        let source = sourcePaths.first { mediaKind(for: $0) == kind }
        guard let source, let destination = destinations.first, let resolved = resolvedPreview(for: source) else {
            return kind == .camera ? Self.previewNeedsDrives : nil
        }
        return LF("Goes to %@", Self.shown((destination as NSString).appendingPathComponent(resolved.folderPath)))
    }

    func renamePreview() -> String {
        if rollNumbering.enabled { return L("Not used for cards: their rolls are numbered automatically.") }
        if let source = sourcePaths.first, !copyFolderContents, let given = rollNameOverride(for: source) {
            return LF("%@ becomes %@", (source as NSString).lastPathComponent, given)
        }
        guard let source = sourcePaths.first, let resolved = resolvedPreview(for: source) else {
            return Self.previewNeedsDrives
        }
        let name = (source as NSString).lastPathComponent
        return resolved.renamedItem == name ? LF("%@ keeps its name", String(describing: name)) : LF("%@ becomes %@", String(describing: name), String(describing: resolved.renamedItem))
    }

    func logPreview() -> String {
        guard !sourcePaths.isEmpty, let destination = destinations.first else { return Self.previewNeedsDrives }
        return Self.shown(BackupLogWriter.plannedLogPath(
            config: previewConfig, destination: destination, sources: sourcePaths, preset: runPreset, folderDate: previewFolderDate))
    }

    /// A path as the user knows it: from the drive's name down.
    static func shown(_ path: String) -> String {
        path.hasPrefix("/Volumes/") ? String(path.dropFirst("/Volumes/".count)) : (path as NSString).abbreviatingWithTildeInPath
    }
}
