import SwiftUI

/// Takes the place of Run Now while the movie copies.
struct StopRunButton: View {
    let isStopping: Bool
    let severalDestinations: Bool
    /// Files copied but not read back yet: Stop checks them before it ends.
    var pendingVerifyFiles: Int = 0
    let onStop: () -> Void
    /// Leaves those files unchecked and ends at once.
    var onStopNow: () -> Void = {}

    /// A double-click on Run Now lands on this button: it answers only after a moment.
    static let armingDelay: Duration = .milliseconds(1500)
    @State private var isArmed = false

    private var title: String {
        if isStopping { return L("Stopping\u{2026}") }
        return severalDestinations ? L("Stop Backups") : L("Stop Backup")
    }

    private var subtitle: String {
        guard isStopping else { return L("Backup in progress") }
        guard pendingVerifyFiles > 0 else { return L("Finishing properly") }
        return DestinationListView.stoppingMessage(pendingVerifyFiles: pendingVerifyFiles, destinationCount: 1)
    }

    var body: some View {
        HStack(spacing: 8) {
            if isStopping, pendingVerifyFiles > 0 {
                Button("Stop Now", action: onStopNow)
                    .buttonStyle(.bordered)
                    .tint(FilmCanTheme.dangerText)
                    .help("Stop checking. Files not yet checked stay on the drive but are left out of the checksum list; the next backup checks them.")
            }
            stopButton
        }
    }

    private var stopButton: some View {
        Button(action: { if isArmed { onStop() } }) {
            VStack(spacing: 1) {
                HStack(spacing: 6) {
                    if isStopping {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "stop.fill").font(.system(size: 10))
                    }
                    Text(title)
                }
                Text(subtitle)
                    .font(FilmCanFont.body(10))
                    .foregroundColor(FilmCanTheme.textSecondary)
            }
            .font(FilmCanFont.label(13))
            .foregroundColor(FilmCanTheme.dangerText)
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 8).fill(FilmCanTheme.card))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(FilmCanTheme.dangerText, lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .disabled(isStopping)
        .help("Stops cleanly. The next Run Now goes on from where it stopped.")
        .accessibilityLabel(title)
        .task {
            try? await Task.sleep(for: Self.armingDelay)
            isArmed = true
        }
    }
}
