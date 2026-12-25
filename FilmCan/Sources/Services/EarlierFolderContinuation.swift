import Foundation

/// A copy stopped in the evening and started again after midnight belongs in the folder
/// it was started in. Decides whether a run takes the date of that earlier copy.
enum EarlierFolderContinuation {

    static let maxAge: TimeInterval = 24 * 3600

    /// Folders are relative to their destination, and everything is keyed by destination.
    enum Outcome: Equatable {
        case none
        /// The run places its folders as of this date: one card at least was left
        /// unfinished there, and every other one is there in full.
        case continueAt(Date, folders: [String: [String]])
        /// Some cards only were left unfinished: the run keeps today's date and says so.
        case mention([String: [String]])
    }

    private struct Started {
        let source: String
        let destination: String
        let folder: String
        let date: Date
        /// False: this card is there in full.
        let unfinished: Bool
    }

    private struct Candidate {
        let copy: CatalogCopy
        let destination: String
        let dates: [Date]
        let keys: [String]
    }

    /// `placement`: where this run would put each source; its date is replaced by `now`.
    /// `clipKeys` is only asked for a card a recent copy could belong to. Blocking: call
    /// off the main thread.
    static func decide(sources: [String], destinations: [String], rolls: [CatalogRoll],
                       placement: DestinationSpaceCheck.RunPlacement, now: Date,
                       clipKeys: (String) -> [String] = { CardFingerprint.keys(forSource: $0) }) -> Outcome {
        guard let preset = placement.preset, preset.useFolderTemplate, !preset.useCustomDate,
              !(preset.useRenameTemplate
                  && !preset.renameTemplate.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty),
              !placement.copyFolderContents
        else { return .none }

        let recent = rolls.compactMap { roll -> (keys: [String], copies: [Candidate])? in
            guard let keys = roll.clipKeys, !keys.isEmpty else { return nil }
            let copies = roll.copies.compactMap { copy -> Candidate? in
                guard now.timeIntervalSince(copy.date) < maxAge, copy.date <= now,
                      let destination = destinations.first(where: { copy.rollFolderPath.hasPrefix($0 + "/") })
                else { return nil }
                // A copy already continued once keeps the folder of the day it started.
                return Candidate(copy: copy, destination: destination,
                                 dates: [copy.date, roll.firstBackedUp], keys: keys)
            }
            return copies.isEmpty ? nil : (keys, copies)
        }
        guard !recent.isEmpty else { return .none }

        var today = placement
        today.date = now
        var started: [Started] = []
        for source in sources {
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: source, isDirectory: &isDirectory),
                  isDirectory.boolValue else { continue }
            let cardKeys = clipKeys(source)
            let cardRolls = recent.filter {
                CardFingerprint.matchingClipCount($0.keys, cardKeys) == Set($0.keys).count
            }
            let candidates = cardRolls.flatMap(\.copies).sorted { $0.copy.date > $1.copy.date }
            guard !candidates.isEmpty else { continue }
            let todays = Dictionary(uniqueKeysWithValues: Set(destinations).map {
                ($0, folder(of: source, on: $0, among: destinations, sources: sources, placement: today))
            })
            guard !todays.values.contains(where: { FileManager.default.fileExists(atPath: $0) }) else { continue }
            var earlier = placement
            for (candidate, date) in candidates.flatMap({ c in c.dates.map { (c, $0) } }) {
                let destination = candidate.destination
                earlier.date = date
                let folder = folder(of: source, on: destination, among: destinations, sources: sources, placement: earlier)
                guard standardized(folder) == standardized(candidate.copy.rollFolderPath),
                      standardized(folder) != standardized(todays[destination] ?? "")
                else { continue }
                let lacks = lacksAFile(of: source, in: folder, preset: preset)
                // Clips shot since a copy that was finished belong to the new day.
                if lacks, candidate.copy.verified || holdsClips(candidate.keys, folder: folder) { continue }
                started.append(Started(source: source, destination: destination, folder: folder, date: date,
                                       unfinished: lacks))
                break
            }
        }
        guard started.contains(where: \.unfinished), let latest = started.map(\.date).max() else { return .none }

        var continued = placement
        continued.date = latest
        // One date serves the whole run: it must give every card its own folder back.
        let together = started.count == sources.count && started.allSatisfy {
            Calendar.current.isDate($0.date, inSameDayAs: latest)
                && standardized(folder(of: $0.source, on: $0.destination, among: destinations, sources: sources, placement: continued))
                    == standardized($0.folder)
        }
        if together {
            var folders: [String: [String]] = [:]
            for destination in destinations {
                folders[destination] = sources.map {
                    relative(folder(of: $0, on: destination, among: destinations, sources: sources, placement: continued), to: destination)
                }
            }
            return .continueAt(latest, folders: folders)
        }
        var lines: [String: [String]] = [:]
        for card in started where card.unfinished {
            let new = folder(of: card.source, on: card.destination, among: destinations, sources: sources, placement: today)
            lines[card.destination, default: []].append(LF(
                "%@ was copied only in part in %@. This run starts again in %@.",
                (card.source as NSString).lastPathComponent,
                relative(card.folder, to: card.destination), relative(new, to: card.destination)))
        }
        return .mention(lines)
    }

    /// The roll folder a run of `placement` gives `source` on `destination`, under the
    /// name the engine would use there ("A001-2" when A001 is another card's).
    private static func folder(of source: String, on destination: String, among destinations: [String],
                               sources: [String],
                               placement: DestinationSpaceCheck.RunPlacement) -> String {
        let name = FanOutCopier.recognizedRollNames(
            sources: sources, destinations: destinations, placement: placement)[source]
            ?? (source as NSString).lastPathComponent
        return FanOutCopier.resolveRollFolder(
            destRoot: destination, rootName: name, rootPath: source, isDirectoryRoot: true,
            preset: placement.preset, copyFolderContents: placement.copyFolderContents,
            date: placement.date, metadata: placement.metadata,
            mediaKind: placement.mediaKinds[source] ?? .camera,
            rollNameIsAssigned: placement.rollNames[source] != nil)
    }

    private static func lacksAFile(of source: String, in folder: String, preset: OrganizationPreset) -> Bool {
        FileEnumerator.walk(sources: [source], preset: preset).entries.contains { file in
            let path = (folder as NSString).appendingPathComponent(file.relativePath)
            let size = (try? FileManager.default.attributesOfItem(atPath: path)[.size]) as? Int64
            return size != file.logicalSize
        }
    }

    /// Whether every clip the card held at that copy is there, by name and size.
    private static func holdsClips(_ keys: [String], folder: String) -> Bool {
        func withoutDate(_ key: String) -> String { String(key[..<(key.lastIndex(of: "|") ?? key.endIndex)]) }
        return Set(keys.map(withoutDate)).isSubset(of: CardFingerprint.keys(forSource: folder).map(withoutDate))
    }

    private static func standardized(_ path: String) -> String { (path as NSString).standardizingPath }

    private static func relative(_ folder: String, to destination: String) -> String {
        folder.hasPrefix(destination + "/") ? String(folder.dropFirst(destination.count + 1)) : folder
    }
}
