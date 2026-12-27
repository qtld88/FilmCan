import SwiftUI

struct DestResultRow: View {
    let result: DestResult
    var onRetry: (() -> Void)? = nil

    private var stopped: Bool { !result.success && result.failureReason == .userCancel }
    private var undoneColor: Color { stopped ? FilmCanTheme.brandOrange : .red }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: result.success ? "checkmark.circle.fill" : stopped ? "stop.circle.fill" : "xmark.circle.fill")
                .foregroundColor(result.success ? .green : undoneColor)
                .font(.title3)

            VStack(alignment: .leading, spacing: 2) {
                Text(result.displayName)
                    .font(.subheadline).bold()
                HStack(spacing: 8) {
                    Text(ByteCountFormatter.string(fromByteCount: result.bytesTransferred, countStyle: .file))
                    Text("•")
                    Text(UIStrings.files(result.filesWritten))
                    if result.filesAlreadyThere > 0 {
                        Text("•")
                        Text(LF("%@ already there", String(describing: result.filesAlreadyThere)))
                            .foregroundColor(.secondary)
                    }
                    if result.filesFailedAfterCopy > 0 {
                        Text("•")
                        Text(LF("%@ failed", String(describing: result.filesFailedAfterCopy)))
                            .foregroundColor(.red)
                    }
                }
                .font(.caption)
                .foregroundColor(.secondary)

                if !result.success, let reason = result.failureReason {
                    Text(reason.displayMessage.loc)
                        .font(.caption)
                        .foregroundColor(undoneColor)
                }

                if let mhl = result.mhlPath {
                    Text(LF("Checksum list: %@", String(describing: mhl)))
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 2) {
                Text(result.verifyMode.displayName.loc)
                    .font(.caption2)
                    .foregroundColor(.secondary)
                Text(String(format: "%.1fs", result.durationSec))
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }

            if !result.success, let onRetry {
                Button("Retry…", action: onRetry)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
        }
        .padding(8)
        .background(Color(.controlBackgroundColor).opacity(0.5))
        .cornerRadius(8)
    }
}
