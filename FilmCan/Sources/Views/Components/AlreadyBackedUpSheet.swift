import SwiftUI

/// Shown when the user runs a backup whose data is already present at every
/// destination. Instead of adding a history card, FilmCan offers the same
/// integrity check as History's "Check data".
struct AlreadyBackedUpInfo: Identifiable {
    let id = UUID()
    let sources: [String]
    let destinations: [String]
    let fileCount: Int
    /// The date the original backup run started — needed to resolve dated folder
    /// templates to the same roll folder the engine wrote.
    let date: Date
    /// What the run used to place each roll, so "Verify data" looks where the engine
    /// wrote: assigned roll names (numbering, generic cards), preset, shoot tokens,
    /// Camera/Sound tags, content copy.
    var rollNames: [String: String] = [:]
    var preset: OrganizationPreset? = nil
    var metadata: ShootMetadata = .empty
    var mediaKinds: [String: SourceMediaKind] = [:]
    var copyFolderContents: Bool = false
    /// Destination → source → the roll folder the engine used there. A card whose name was
    /// taken by another one sits in "A001-2", which the names above do not say.
    var rollFolders: [String: [String: String]] = [:]
    /// What the run still has to say (a checksum list that could not be written, a worn card).
    var warnings: [String] = []
    /// Clips the card would not give, left out with the user's consent ("A001/C003.MOV").
    var leftOut: [String] = []
    /// The movie of the run: a drive found wrong by "Verify data" loses its mark there.
    var configId: UUID? = nil
    var movie: String? = nil

    /// Every reserve, the clips left out first and by name.
    var reserves: [String] {
        guard !leftOut.isEmpty else { return warnings }
        let names = leftOut.prefix(5).joined(separator: listSeparator)
            + (leftOut.count > 5 ? LF(", and %@ more", "\(leftOut.count - 5)") : "")
        return [LeftOutItem.note(leftOut) + " " + names] + warnings
    }
}

/// Result of "Verify data".
struct BackedUpCheck: Equatable {
    var total = 0
    var missing = 0
    var mismatched = 0
    /// Listed only with another tool's checksum type: not compared, not in `total`.
    var otherAlgorithm = 0
    /// Files that could not be read (see `HashListVerifier.Report`).
    var unread = 0
    /// "A001 on SSD_B": rolls without a readable checksum list, so not checked.
    var unchecked: [String] = []
    /// Like `HistoryDataCheck`'s.
    var mismatchedNames: [String] = []
    var missingNames: [String] = []
    var notNoted = false
    /// Destinations holding a different or missing file.
    var failedDestinations: Set<String> = []

    var allMatch: Bool { total > 0 && missing == 0 && mismatched == 0 && unread == 0 && unchecked.isEmpty }
}

struct AlreadyBackedUpSheet: View {
    let info: AlreadyBackedUpInfo
    let onVerify: (AlreadyBackedUpInfo) async -> BackedUpCheck
    let onDone: () -> Void

    @State private var verifying = false
    @State private var result: BackedUpCheck?

    private var destNames: String { Self.destinationNames(info.destinations) }

    /// Drive names ("SSD_A, SSD_B"), not the last folder of each path, which read as
    /// a list of movie folders (QA #20). Two destinations on one drive add the folder.
    static func destinationNames(_ paths: [String]) -> String {
        let drives = paths.map { path in
            DriveUtilities.volumeRootPath(for: path).map { ($0 as NSString).lastPathComponent }
                ?? (path as NSString).lastPathComponent
        }
        return zip(paths, drives).map { path, drive in
            let folder = (path as NSString).lastPathComponent
            let shared = drives.filter { $0 == drive }.count > 1
            return shared && folder != drive ? "\(drive)/\(folder)" : drive
        }.joined(separator: listSeparator)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            PromptMovieLine(movie: info.movie, cards: info.sources.map { ($0 as NSString).lastPathComponent })
            HStack(spacing: 8) {
                let doubted = result.map { !$0.allMatch } ?? false
                let incomplete = !info.leftOut.isEmpty
                Image(systemName: doubted || incomplete ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                    .foregroundColor(doubted ? FilmCanTheme.brandRed : incomplete ? FilmCanTheme.brandOrange : FilmCanTheme.brandGreen)
                    .font(.title2)
                Text(incomplete ? "Already backed up, except what could not be read" : "Already backed up")
                    .font(.headline)
            }

            Text(!info.leftOut.isEmpty
                 ? LF("%@ already present at %@. Nothing was copied.", UIStrings.files(info.fileCount), destNames)
                 : LFPlural(info.fileCount,
                          "All %lld file are already present at %@. Nothing was copied.",
                          "All %lld files are already present at %@. Nothing was copied.",
                          String(describing: destNames)))
                .font(.callout)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            ForEach(info.reserves, id: \.self) { warning in
                Label(warning, systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundColor(FilmCanTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let r = result {
                let ok = r.allMatch
                HStack(spacing: 8) {
                    Image(systemName: ok ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                        .foregroundColor(ok ? FilmCanTheme.brandGreen : FilmCanTheme.brandRed)
                    if ok {
                        Text(LFPlural(r.total, "Verified %lld file — all match.", "Verified %lld files — all match."))
                    } else if r.total == 0, r.otherAlgorithm + r.unread > 0 {
                        Text("Nothing could be checked.")
                            .foregroundColor(FilmCanTheme.brandRed)
                    } else if r.total == 0 {
                        Text("No checksum list found for this backup — nothing could be checked.")
                            .foregroundColor(FilmCanTheme.brandRed)
                    } else {
                        Text(LF("%@ checked · %@ missing · %@ mismatched.", String(describing: r.total), String(describing: r.missing), String(describing: r.mismatched)))
                            .foregroundColor(FilmCanTheme.brandRed)
                    }
                }
                .font(.callout)
                ForEach(HashListVerifier.damageLines(different: r.mismatchedNames, missing: r.missingNames,
                                                     notNoted: r.notNoted), id: \.self) { line in
                    Text(line)
                        .font(.callout)
                        .foregroundColor(FilmCanTheme.brandRed)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if r.unread > 0 {
                    Text(LF("%@ could not be read, so not checked. Is %@ still connected?", UIStrings.files(r.unread), String(describing: destNames)))
                        .font(.callout)
                        .foregroundColor(FilmCanTheme.brandRed)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if r.otherAlgorithm > 0 {
                    Text(LFPlural(r.otherAlgorithm,
                                  "%lld file not checked: another tool listed it with a checksum type FilmCan does not compute.",
                                  "%lld files not checked: another tool listed them with a checksum type FilmCan does not compute."))
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if r.total > 0, !r.unchecked.isEmpty {
                    Text(LF("Not checked, no checksum list: %@.", r.unchecked.joined(separator: listSeparator)))
                        .font(.callout)
                        .foregroundColor(FilmCanTheme.brandRed)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            HStack {
                Button {
                    Task {
                        verifying = true
                        result = await onVerify(info)
                        verifying = false
                    }
                } label: {
                    if verifying {
                        HStack(spacing: 6) { ProgressView().controlSize(.small); Text("Verifying…") }
                    } else {
                        Text(result == nil ? L("Verify data") : L("Verify again"))
                    }
                }
                .disabled(verifying)

                Spacer()
                Button("Done", action: onDone)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 380)
    }
}
