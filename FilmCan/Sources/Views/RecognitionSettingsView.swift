import SwiftUI
import AppKit

/// Settings › Recognition: what FilmCan has remembered about cards, with "Forget", then
/// how cards are recognised and the families it knows. Reads `RecognitionGuide` / `RecognitionMemory`.
struct RecognitionSettingsView: View {
    @ObservedObject private var storage = ConfigurationStorage.shared
    @State private var corrections: [RecognitionMemory.Correction] = []
    @State private var movieRolls: [RecognitionMemory.MovieRolls] = []

    var body: some View {
        Form {
            Section("Your corrections") {
                if corrections.isEmpty {
                    Text("None yet. Right-click a card in Copy From to say what it is.")
                        .foregroundColor(.secondary)
                }
                if !corrections.isEmpty {
                    Text(RecognitionGuide.forgetCorrectionHelp.loc)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                ForEach(corrections) { item in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title)
                            Text(detail(for: item)).font(.caption).foregroundColor(.secondary)
                        }
                        .help(LF("Volume ID: %@", String(describing: item.volumeUUID)))
                        Spacer()
                        Button("Forget") {
                            CardRoleOverrides.set(nil, forVolumeUUID: item.volumeUUID)
                            reload()
                        }
                    }
                }
            }

            Section("Roll names it remembers") {
                if movieRolls.isEmpty {
                    Text("None yet. A card gets a roll name when roll numbering is on for the movie, or when its own name is generic (Untitled).")
                        .foregroundColor(.secondary)
                } else {
                    Text(RecognitionGuide.forgetRollHelp.loc)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                ForEach(movieRolls) { movie in
                    DisclosureGroup {
                        ForEach(movie.rolls) { roll in
                            HStack {
                                Text(roll.rollName).font(.system(.body, design: .monospaced))
                                Text(detail(for: roll)).font(.caption).foregroundColor(.secondary)
                                Spacer()
                                if roll.isGenericName {
                                    Text("Change it under the card, in the movie")
                                        .font(.caption).foregroundColor(.secondary)
                                } else { Button("Forget") {
                                    RollNumberingStore.shared.forgetAssignment(
                                        cardKey: roll.cardKey, rollName: roll.rollName, configId: roll.configId)
                                    reload()
                                } }
                            }
                        }
                    } label: {
                        HStack {
                            Text(movie.title)
                            Spacer()
                            Text(summary(for: movie)).font(.caption).foregroundColor(.secondary)
                        }
                    }
                }
            }

            // Reading matter, not settings: at the bottom, closed until asked for.
            Section("Good to know") {
                DisclosureGroup("How FilmCan recognizes a card") {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(RecognitionGuide.signals, id: \.self) { sentence in
                            Text(sentence).fixedSize(horizontal: false, vertical: true)
                        }
                        Text(RecognitionGuide.whereToSwitch)
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                DisclosureGroup("Cards it knows") {
                    ForEach(RecognitionGuide.families) { family in
                        HStack(alignment: .firstTextBaseline) {
                            Image(systemName: family.isSound ? "waveform" : "video")
                                .frame(width: 20)
                                .foregroundColor(.secondary)
                            Text(family.name).frame(width: 130, alignment: .leading)
                            Text(family.recognisedBy)
                                .foregroundColor(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
        }
        .onAppear(perform: reload)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in reload() }
    }

    private func reload() {
        var mounted: [String: String] = [:]
        // Every mounted volume, the startup disk included: a correction can be about a folder on it.
        let volumes = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: [.volumeUUIDStringKey, .volumeNameKey],
            options: [.skipHiddenVolumes]) ?? []
        for volume in volumes {
            let values = try? volume.resourceValues(forKeys: [.volumeUUIDStringKey, .volumeNameKey])
            if let uuid = values?.volumeUUIDString {
                mounted[uuid] = values?.volumeName ?? volume.lastPathComponent
            }
        }
        corrections = RecognitionMemory.corrections(
            overrides: CardRoleOverrides.all(), details: CardRoleOverrides.details(), mountedNames: mounted,
            catalogNames: RecognitionMemory.driveNames(in: MediaCatalogStore.shared.rolls))
        movieRolls = RecognitionMemory.rolls(
            states: RollNumberingStore.shared.allStates,
            movies: storage.configurations.map { (id: $0.id, name: $0.name) },
            genericNames: Dictionary(uniqueKeysWithValues: storage.configurations.map {
                ($0.id.uuidString, $0.genericRollNames)
            }),
            mountedNames: mounted)
    }

    private func detail(for item: RecognitionMemory.Correction) -> String {
        var parts = [item.roleLabel]
        if let date = item.date { parts.append(LF("corrected %@", Self.dateFormatter.string(from: date))) }
        if !item.isConnected { parts.append(L("not connected")) }
        return parts.joined(separator: " · ")
    }

    private func detail(for roll: RecognitionMemory.Roll) -> String {
        var parts: [String] = []
        if let name = roll.driveName { parts.append(name) }
        if !roll.folder.isEmpty { parts.append(roll.folder) }
        return parts.joined(separator: " › ")
    }

    private func summary(for movie: RecognitionMemory.MovieRolls) -> String {
        let count = movie.rolls.count == 1 ? L("1 card") : LF("%@ cards", String(describing: movie.rolls.count))
        guard let lastRun = movie.lastRun else { return count }
        return LF("%@ · last backup %@", count, Self.dateFormatter.string(from: lastRun))
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter
    }()
}
