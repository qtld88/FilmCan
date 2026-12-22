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

    private var destNames: String {
        info.destinations.map { ($0 as NSString).lastPathComponent }.joined(separator: listSeparator)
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

            Text(LFPlural(info.fileCount,
                          "All %lld file are already present at %@. Nothing was copied.",
                          "All %lld files are already present at %@. Nothing was copied.",
                          String(describing: destNames)))
                .font(.callout)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if let r = result {
                let ok = r.total > 0 && r.missing == 0 && r.mismatched == 0
                HStack(spacing: 8) {
                    Image(systemName: ok ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                        .foregroundColor(ok ? FilmCanTheme.brandGreen : FilmCanTheme.brandRed)
                    if ok {
                        Text(LFPlural(r.total,
                                      "Verified %lld file — all match.",
                                      "Verified %lld files — all match."))
                    } else if r.total == 0 {
                        Text(L("No hash list found for this backup — nothing could be checked."))
                            .foregroundColor(FilmCanTheme.brandRed)
                    } else {
                        Text(LF("%@ checked · %@ missing · %@ mismatched.", String(describing: r.total), String(describing: r.missing), String(describing: r.mismatched)))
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
