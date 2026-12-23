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
}

struct AlreadyBackedUpSheet: View {
    let info: AlreadyBackedUpInfo
    let onVerify: (AlreadyBackedUpInfo) async -> (total: Int, missing: Int, mismatched: Int)
    let onDone: () -> Void

    @State private var verifying = false
    @State private var result: (total: Int, missing: Int, mismatched: Int)?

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
        }.joined(separator: ", ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundColor(FilmCanTheme.brandGreen)
                    .font(.title2)
                Text("Already backed up")
                    .font(.headline)
            }

            Text("All \(info.fileCount) file\(info.fileCount == 1 ? "" : "s") are already present at \(destNames). Nothing was copied.")
                .font(.callout)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if let r = result {
                let ok = r.total > 0 && r.missing == 0 && r.mismatched == 0
                HStack(spacing: 8) {
                    Image(systemName: ok ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                        .foregroundColor(ok ? FilmCanTheme.brandGreen : FilmCanTheme.brandRed)
                    if ok {
                        Text("Verified \(r.total) file\(r.total == 1 ? "" : "s") — all match.")
                    } else if r.total == 0 {
                        Text("No checksum list found for this backup — nothing could be checked.")
                            .foregroundColor(FilmCanTheme.brandRed)
                    } else {
                        Text("\(r.total) checked · \(r.missing) missing · \(r.mismatched) mismatched.")
                            .foregroundColor(FilmCanTheme.brandRed)
                    }
                }
                .font(.callout)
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
                        Text(result == nil ? "Verify data" : "Verify again")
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
