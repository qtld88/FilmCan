import Foundation

/// Per-shoot metadata feeding the Netflix folder tokens ({episode}/{day}/{unit}/{cameraFormat}).
struct ShootMetadata: Equatable, Codable {
    var episode: String = ""
    var day: String = ""
    var unit: String = ""
    var cameraFormat: String = ""
    /// The film's name, for the `{movie}` token.
    var movie: String = ""
    static let empty = ShootMetadata()
}

extension ShootMetadata {
    /// The run's tokens, from the run's own copy of the config (shoot day already advanced).
    init(config: BackupConfiguration) {
        self.init(episode: config.episode, day: config.day, unit: config.unit,
                  cameraFormat: config.cameraFormat, movie: config.name)
    }
}

/// Dates in folder and file names: the same calendar and digits whatever the Mac's region.
enum NameDate {
    static func formatter(_ format: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = format
        return formatter
    }
}

enum OrganizationTemplate {
    struct ResolvedDestination {
        let folderPath: String
        let renamedItem: String
    }

    static func resolve(
        preset: OrganizationPreset,
        sourcePath: String,
        destinationRoot: String,
        counter: Int,
        date: Date,
        metadata: ShootMetadata = .empty,
        mediaKind: SourceMediaKind = .camera
    ) -> ResolvedDestination {
        let effectiveDate = preset.useCustomDate ? preset.customDate : date
        let sourceName = (sourcePath as NSString).lastPathComponent
        let sourceParent = ((sourcePath as NSString).deletingLastPathComponent as NSString).lastPathComponent
        let sourceDriveName = volumeName(for: sourcePath)
        let destinationDriveName = volumeName(for: destinationRoot)
        let destinationName = (destinationRoot as NSString).lastPathComponent
        let fileModifiedDate = fileDateString(for: sourcePath, attribute: .modificationDate)
        let fileCreatedDate = fileDateString(for: sourcePath, attribute: .creationDate)

        let tokenValues = baseTokenValues(
            sourceName: sourceName,
            sourceParent: sourceParent,
            sourceDriveName: sourceDriveName,
            destinationDriveName: destinationDriveName,
            destinationName: destinationName,
            counter: counter,
            date: effectiveDate,
            fileModifiedDate: fileModifiedDate,
            fileCreatedDate: fileCreatedDate,
            metadata: metadata
        )

        // Sound sources use the preset's sound template when set; otherwise they
        // fall back to the camera folder template.
        let rawTemplate = (mediaKind == .sound && !preset.soundFolderTemplate.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            ? preset.soundFolderTemplate
            : preset.folderTemplate
        let folderTemplate = rawTemplate.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedFolder = (!preset.useFolderTemplate || folderTemplate.isEmpty)
            ? ""
            : keepingFoldersWrittenBefore(substituteTokens(folderTemplate, values: tokenValues),
                                          under: destinationRoot, typed: [metadata.episode, metadata.day])

        let renameTemplate = preset.renameTemplate.trimmingCharacters(in: .whitespacesAndNewlines)
        let renameOnly = preset.renameOnlyPatterns
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let shouldRename = renameOnly.isEmpty
            || renameOnly.contains { matches(sourceName, pattern: $0) }
        let resolvedName = (!preset.useRenameTemplate || renameTemplate.isEmpty || !shouldRename)
            ? sourceName
            : keepingNameWrittenBefore(
                renamed(template: renameTemplate, sourcePath: sourcePath, tokenValues: tokenValues),
                under: (destinationRoot as NSString).appendingPathComponent(resolvedFolder))

        return ResolvedDestination(folderPath: resolvedFolder, renamedItem: resolvedName)
    }

    static func resolveFolder(
        preset: OrganizationPreset,
        sourceName: String,
        destinationName: String,
        sourceParent: String = "",
        sourceDriveName: String = "",
        destinationDriveName: String = "",
        counter: Int,
        date: Date
    ) -> String {
        let effectiveDate = preset.useCustomDate ? preset.customDate : date
        let tokenValues = baseTokenValues(
            sourceName: sourceName,
            sourceParent: sourceParent,
            sourceDriveName: sourceDriveName,
            destinationDriveName: destinationDriveName,
            destinationName: destinationName,
            counter: counter,
            date: effectiveDate,
            fileModifiedDate: "",
            fileCreatedDate: ""
        )
        let folderTemplate = preset.folderTemplate.trimmingCharacters(in: .whitespacesAndNewlines)
        if !preset.useFolderTemplate || folderTemplate.isEmpty { return "" }
        return applyTokens(folderTemplate, values: tokenValues, allowPathSeparators: true)
    }

    static func resolveRename(
        template: String,
        sourcePath: String,
        tokenValues: [String: String]
    ) -> String {
        let raw = renamed(template: template, sourcePath: sourcePath, tokenValues: tokenValues)
        return sanitizeTemplate(raw, allowPathSeparators: false)
    }

    private static func renamed(template: String, sourcePath: String, tokenValues: [String: String]) -> String {
        let fileName = (sourcePath as NSString).lastPathComponent
        let ext = (fileName as NSString).pathExtension
        let baseName = ext.isEmpty ? fileName : (fileName as NSString).deletingPathExtension

        var values = tokenValues
        values["{filename}"] = baseName
        values["{ext}"] = ext.isEmpty ? "" : ".\(ext)"

        return substituteTokens(template, values: values)
    }

    // MARK: Folders written before names kept their accents

    /// The folder path as a run writes it now, except where the drive already holds the
    /// folder under the name older versions gave it ("Am_lie" for "Amélie"): that one goes
    /// on being used, so a movie never ends up with two folders. Same for the project and
    /// day as Quick Copy used to write them ("Docu_Truc" for "Docu Truc").
    private static func keepingFoldersWrittenBefore(_ raw: String, under root: String, typed: [String]) -> String {
        var path = ""
        for part in raw.replacingOccurrences(of: "\\", with: "/").split(separator: "/") {
            guard let name = folderNameAsWritten(String(part)) else { continue }
            var quickCopy = String(part)
            for value in typed where !value.isEmpty {
                quickCopy = quickCopy.replacingOccurrences(of: value, with: QuickCopyFormModel.sanitizeName(value))
            }
            let old = [String(part), quickCopy].map { sanitizePathComponent($0, asciiOnly: true).map(collapseUnderscores) }
            let parent = (root as NSString).appendingPathComponent(path)
            path = (path as NSString).appendingPathComponent(nameInUse(name, old: old, under: parent))
        }
        return path
    }

    private static func keepingNameWrittenBefore(_ raw: String, under parent: String) -> String {
        let raw = raw.replacingOccurrences(of: "\\", with: "/")
        return nameInUse(sanitizeTemplate(raw, allowPathSeparators: false),
                         old: [sanitizePathComponent(raw, asciiOnly: true)], under: parent)
    }

    /// Same rule for an assigned roll name, already cleaned.
    static func rollNameInUse(_ name: String, under parent: String) -> String {
        nameInUse(name, old: [sanitizePathComponent(name, asciiOnly: true).map(collapseUnderscores)], under: parent)
    }

    private static func nameInUse(_ name: String, old: [String?], under parent: String) -> String {
        let older = old.compactMap { $0 }.filter { !$0.isEmpty && $0 != name }
        guard !older.isEmpty else { return name }
        let exists = { FileManager.default.fileExists(atPath: (parent as NSString).appendingPathComponent($0)) }
        return exists(name) ? name : older.first(where: exists) ?? name
    }

    private static func baseTokenValues(
        sourceName: String,
        sourceParent: String,
        sourceDriveName: String,
        destinationDriveName: String,
        destinationName: String,
        counter: Int,
        date: Date,
        fileModifiedDate: String,
        fileCreatedDate: String,
        metadata: ShootMetadata = .empty
    ) -> [String: String] {
        let dateFormatter = NameDate.formatter("yyyyMMdd")
        let timeFormatter = NameDate.formatter("HHmmss")
        let dateTimeFormatter = NameDate.formatter("yyyyMMdd-HHmmss")

        let counterStr = String(format: "%03d", counter)

        return [
            "{source}": sourceName,
            "{sourceParent}": sourceParent,
            "{driveName}": sourceDriveName,
            "{sourceDriveName}": sourceDriveName,
            "{destinationDriveName}": destinationDriveName,
            "{destination}": destinationName,
            "{date}": dateFormatter.string(from: date),
            "{time}": timeFormatter.string(from: date),
            "{datetime}": dateTimeFormatter.string(from: date),
            "{counter}": counterStr,
            "{filemodifieddate}": fileModifiedDate,
            "{filecreationdate}": fileCreatedDate,
            "{episode}": metadata.episode,
            "{day}": metadata.day,
            "{unit}": metadata.unit,
            "{cameraFormat}": metadata.cameraFormat,
            "{movie}": movieFolderName(metadata.movie)
        ]
    }

    /// A film name as one folder name: a "/" or ":" in the name must not open a subfolder.
    static func movieFolderName(_ name: String) -> String {
        var out = name.trimmingCharacters(in: .whitespacesAndNewlines)
        for separator in ["/", "\\", ":"] {
            out = out.replacingOccurrences(of: separator, with: "-")
        }
        return out
    }

    private static func fileDateString(for path: String, attribute: FileAttributeKey) -> String {
        let fm = FileManager.default
        let attrs = try? fm.attributesOfItem(atPath: path)
        let date = attrs?[attribute] as? Date
        let formatter = NameDate.formatter("yyyyMMdd")
        return date.map { formatter.string(from: $0) } ?? formatter.string(from: Date())
    }

    private static func matches(_ name: String, pattern: String) -> Bool {
        let trimmed = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if trimmed.contains("*") {
            let escaped = NSRegularExpression.escapedPattern(for: trimmed)
            let regex = "^" + escaped.replacingOccurrences(of: "\\*", with: ".*") + "$"
            return name.range(of: regex, options: [.regularExpression, .caseInsensitive]) != nil
        }
        return name.compare(trimmed, options: [.caseInsensitive]) == .orderedSame
    }

    private static func applyTokens(_ template: String, values: [String: String], allowPathSeparators: Bool) -> String {
        sanitizeTemplate(substituteTokens(template, values: values), allowPathSeparators: allowPathSeparators)
    }

    /// Name parts a folder name can use, then a file name.
    static let folderTokens = Set(baseTokenValues(
        sourceName: "", sourceParent: "", sourceDriveName: "", destinationDriveName: "", destinationName: "",
        counter: 0, date: Date(), fileModifiedDate: "", fileCreatedDate: "").keys)
    static let fileTokens = folderTokens.union(["{filename}", "{ext}"])
    /// Logs know nothing of the shoot.
    static let logTokens = fileTokens.subtracting(["{episode}", "{day}", "{unit}", "{cameraFormat}", "{movie}"])

    static func unknownTokensMessage(in template: String, known: Set<String>) -> String? {
        let unknown = unknownTokens(in: template, known: known)
        return unknown.isEmpty ? nil : LF("Not a name part: %@. It would be written as plain text. Use the parts below.",
                                          unknown.joined(separator: listSeparator))
    }

    /// What looks like a name part but is none ("{Day}", "{date"): it would stay in the name
    /// as plain letters. In order, each once.
    static func unknownTokens(in template: String, known: Set<String> = fileTokens) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: #"\{[^{}/]*\}?"#) else { return [] }
        var found: [String] = []
        for match in regex.matches(in: template, range: NSRange(template.startIndex..., in: template)) {
            guard let range = Range(match.range, in: template) else { continue }
            let token = String(template[range])
            if !known.contains(token), !found.contains(token) { found.append(token) }
        }
        return found
    }

    /// Single-pass `{token}` substitution: scans the template once and replaces each
    /// recognized token WITHOUT re-scanning the substituted text. Makes the result
    /// order-independent (the previous dictionary-iteration replace was not) and
    /// prevents a value that contains another token literal (e.g. a file named
    /// "{date}") from being re-expanded.
    static func substituteTokens(_ template: String, values: [String: String]) -> String {
        guard template.contains("{") else { return template }
        var out = ""
        out.reserveCapacity(template.count)
        var i = template.startIndex
        while i < template.endIndex {
            if template[i] == "{", let close = template[i...].firstIndex(of: "}") {
                let token = String(template[i...close])
                if let value = values[token] {
                    out += value
                    i = template.index(after: close)
                    continue
                }
            }
            out.append(template[i])
            i = template.index(after: i)
        }
        return out
    }

    private static func sanitizeTemplate(_ value: String, allowPathSeparators: Bool) -> String {
        let normalized = value.replacingOccurrences(of: "\\", with: "/")
        if allowPathSeparators {
            let components = normalized
                .split(separator: "/", omittingEmptySubsequences: true)
                .compactMap { sanitizePathComponent(String($0)) }
                .map { collapseUnderscores($0) }
                .filter { !$0.isEmpty }
            return components.joined(separator: "/")
        }
        return sanitizePathComponent(normalized) ?? "Unnamed"
    }

    /// Collapse separator artifacts left by empty tokens (e.g. an empty {episode}
    /// in "{date}_{episode}_{day}" → "20260616__Day01"): squeeze runs of "_" to one
    /// and trim leading/trailing "_" from each folder-path component.
    private static func collapseUnderscores(_ value: String) -> String {
        var out = ""
        var prevUnderscore = false
        for ch in value {
            if ch == "_" {
                if prevUnderscore { continue }
                prevUnderscore = true
            } else {
                prevUnderscore = false
            }
            out.append(ch)
        }
        return out.trimmingCharacters(in: CharacterSet(charactersIn: "_"))
    }

    /// One folder name as a run writes it (same steps as a folder layout's components);
    /// nil when the run would drop it. Lets an editor refuse a name it could not show
    /// faithfully.
    static func folderNameAsWritten(_ name: String) -> String? {
        guard let clean = sanitizePathComponent(name) else { return nil }
        let collapsed = collapseUnderscores(clean)
        return collapsed.isEmpty ? nil : collapsed
    }

    /// A roll name typed by the user or assigned by numbering, as one folder name:
    /// `folderNameAsWritten`, then no leading dot (a ".foo" roll folder would be
    /// hidden in Finder). Nil when nothing usable is left (e.g. "..").
    static func rollNameAsWritten(_ name: String) -> String? {
        guard let clean = folderNameAsWritten(name) else { return nil }
        let visible = String(clean.drop(while: { $0 == "." }))
        return visible.isEmpty ? nil : visible
    }

    private static let asciiNameCharacters = CharacterSet(
        charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_. ()")
    private static let nameCharacters = asciiNameCharacters.union(.alphanumerics)

    /// Letters of any language are kept, in one spelling (composed) on every drive.
    /// `asciiOnly`: the names older versions wrote.
    private static func sanitizePathComponent(_ name: String, asciiOnly: Bool = false) -> String? {
        if name == "." || name == ".." { return nil }
        let allowed = asciiOnly ? asciiNameCharacters : nameCharacters
        let source = asciiOnly ? name : name.precomposedStringWithCanonicalMapping
        var result = String.UnicodeScalarView()
        for scalar in source.unicodeScalars { result.append(allowed.contains(scalar) ? scalar : "_") }
        let trimmed = String(result).trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func volumeName(for path: String) -> String {
        let url = URL(fileURLWithPath: path)
        if let values = try? url.resourceValues(forKeys: [.volumeNameKey]),
           let name = values.volumeName, !name.isEmpty {
            return name
        }
        let rootName = FileManager.default.displayName(atPath: "/")
        return rootName.isEmpty ? "Drive" : rootName
    }
}
