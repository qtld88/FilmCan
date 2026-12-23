import Foundation

/// Guesses whether a source is camera media or production sound. A correction saved on
/// the Recognition page wins, then the card detector that writes the "Sound recorder
/// card" label, so label and switch agree. A folder neither knows is Sound when strictly
/// more than half of its (visible, bounded-scan) files have an audio extension; a single
/// file is classified by its own extension.
enum MediaKindGuesser {
    static let audioExtensions: Set<String> = ["wav", "bwf", "aif", "aiff", "mp3", "m4a", "flac"]

    /// Files examined per folder — keeps the guess instant on a full card.
    static let scanLimit = 2000

    static func guess(path: String, fileManager: FileManager = .default) -> SourceMediaKind {
        var isDir: ObjCBool = false
        guard fileManager.fileExists(atPath: path, isDirectory: &isDir) else { return .camera }
        if !isDir.boolValue { return isAudio(path) ? .sound : .camera }
        switch savedRole(path) {
        case .sound: return .sound
        case .camera: return .camera
        default: break
        }
        if let card = CameraCardDetector.detect(rootPath: path) { return card.brand.isSound ? .sound : .camera }

        guard let enumerator = fileManager.enumerator(
            at: URL(fileURLWithPath: path).resolvingSymlinksInPath(),
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else { return .camera }

        var total = 0
        var audio = 0
        for case let url as URL in enumerator {
            guard (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true else { continue }
            total += 1
            if isAudio(url.path) { audio += 1 }
            if total >= scanLimit { break }
        }
        return total > 0 && audio * 2 > total ? .sound : .camera
    }

    /// The correction is stored per drive: it speaks for the card, not for a folder on it.
    private static func savedRole(_ path: String) -> CardRole? {
        guard FilmDriveDetector.volumeRoot(path)?.standardizedFileURL.path == URL(fileURLWithPath: path).standardizedFileURL.path
        else { return nil }
        return FanOutCopier.sourceVolumeUUID(path).flatMap { CardRoleOverrides.role(forVolumeUUID: $0) }
    }

    private static func isAudio(_ path: String) -> Bool {
        audioExtensions.contains((path as NSString).pathExtension.lowercased())
    }
}
