import SwiftUI

/// Takes the place of Run Now while the movie copies.
struct StopRunButton: View {
    let isStopping: Bool
    let severalDestinations: Bool
    let onStop: () -> Void

    /// A double-click on Run Now lands on this button: it answers only after a moment.
    static let armingDelay: Duration = .milliseconds(1500)
    @State private var isArmed = false

    private var title: String {
        if isStopping { return "Stopping\u{2026}" }
        return severalDestinations ? "Stop Backups" : "Stop Backup"
    }

    var body: some View {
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
                Text(isStopping ? "Finishing properly" : "Backup in progress")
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
