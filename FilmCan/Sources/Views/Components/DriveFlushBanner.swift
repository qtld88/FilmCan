import SwiftUI

struct DriveFlushBanner: View {
    /// Mounted only while the run goes on: a drive whose files are all copied still gets
    /// its checksum list, log and report.
    let activeDests: [DestProgress]

    static func affected(_ rows: [DestProgress]) -> [DestProgress] {
        rows.filter { row in
            guard row.requiresFullFsync else { return false }
            switch row.status {
            case .pending, .active, .complete: return true
            case .preparing, .failed: return false
            }
        }
    }

    /// The drives, each once: two destination folders often have the same name. From the
    /// path alone, because this redraws at every progress update.
    static func names(_ rows: [DestProgress]) -> [String] {
        DestinationSpaceCheck.driveNames(affected(rows).map(\.id), liveVolumeName: { _ in nil })
    }

    private var affectedNames: String {
        Self.names(activeDests).joined(separator: listSeparator)
    }

    var body: some View {
        if !Self.affected(activeDests).isEmpty {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundColor(.orange)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Keep this drive connected until the backup ends")
                        .font(.callout)
                        .fontWeight(.semibold)
                    Text(affectedNames)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Spacer()
            }
            .padding(10)
            .background(Color.orange.opacity(0.18))
            .cornerRadius(6)
        }
    }
}
