import SwiftUI

struct NetflixValidationInfo: Identifiable {
    let id = UUID()
    let issues: [NetflixNameValidator.Issue]
}

/// Non-blocking pre-flight warning for Netflix-prohibited roll names. Lets the user
/// auto-fix (corrected names at the destination only), run anyway, or cancel.
struct NetflixValidationSheet: View {
    let info: NetflixValidationInfo
    let onAutoFix: () -> Void
    let onRunAnyway: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Netflix naming issues")
                .font(.headline)
            Text("Netflix Ingest requires roll names without certain characters, and each roll must be unique.")
                .font(.caption)
                .foregroundColor(.secondary)
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(info.issues.enumerated()), id: \.offset) { _, issue in
                    switch issue {
                    case .prohibitedChars(let name, let chars):
                        Text(LF("• “%@” contains prohibited characters: %@", String(describing: name), String(describing: chars)))
                            .font(.callout)
                    case .duplicateRoll(let name):
                        Text(LF("• Duplicate roll name: “%@”", String(describing: name)))
                            .font(.callout)
                    }
                }
            }
            Text("Auto-fix changes only the folder names at the destination (prohibited characters become “_”, duplicates get a number). Nothing is renamed on your cards.")
                .font(.caption)
                .foregroundColor(.secondary)
            HStack {
                Button("Cancel", role: .cancel, action: onCancel)
                Spacer()
                Button("Run Anyway", action: onRunAnyway)
                Button("Auto-fix & run", action: onAutoFix)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(minWidth: 440)
    }
}
