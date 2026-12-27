import SwiftUI

struct RetryRepairSheet: View {
    enum RepairChoice {
        case fromSource
        case fromSibling
    }

    /// Where the missing files are read from.
    enum Origin: Hashable {
        case source
        case drive(String)

        /// The card when it is there, else the fastest drive.
        static func preferred(sourceAvailable: Bool, drives: [DestResult]) -> Origin? {
            sourceAvailable ? .source : drives.first.map { .drive($0.destinationPath) }
        }
    }

    let failedDest: DestResult
    /// Drives connected now that hold the whole backup, fastest first.
    let siblings: [DestResult]
    let sourceAvailable: Bool
    let onPick: (Origin) -> Void
    let onCancel: () -> Void

    @State private var selection: Origin?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: "arrow.triangle.2.circlepath.circle.fill")
                    .foregroundColor(.orange)
                    .font(.title2)
                Text("Retry failed destination").font(.title2)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(failedDest.displayName).font(.headline)
                if let reason = failedDest.failureReason {
                    Text(reason.displayMessage.loc)
                        .font(.caption)
                        .foregroundColor(.red)
                }
            }
            .padding(8)
            .background(Color(NSColor.controlBackgroundColor))
            .cornerRadius(6)

            Divider()

            if sourceAvailable || !siblings.isEmpty {
                Text("Copy the missing files from:")
                    .font(.callout)
                Picker("", selection: $selection) {
                    if sourceAvailable {
                        Text("The card").tag(Origin?.some(.source))
                    }
                    ForEach(siblings, id: \.destinationPath) { drive in
                        Text(DestinationSpaceCheck.driveName(for: drive.destinationPath, liveVolumeName: { _ in nil })
                             + " (" + (drive.destinationPath as NSString).lastPathComponent + ")")
                            .tag(Origin?.some(.drive(drive.destinationPath)))
                    }
                }
                .pickerStyle(.radioGroup)
                .labelsHidden()
            } else {
                Label("Connect the card, or another drive that holds this backup, then try again.", systemImage: "info.circle.fill")
                    .font(.callout)
            }

            HStack {
                Button("Cancel") { onCancel() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button("Retry") { if let selection { onPick(selection) } }
                    .keyboardShortcut(.defaultAction)
                    .disabled(selection == nil)
            }
        }
        .padding(20)
        .frame(minWidth: 460, minHeight: 240)
        .onAppear { selection = .preferred(sourceAvailable: sourceAvailable, drives: siblings) }
    }
}
