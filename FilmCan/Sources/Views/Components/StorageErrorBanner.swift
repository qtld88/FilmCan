import SwiftUI

/// Surfaces `ConfigurationStorage`'s persistence failures. Nothing else reads them, so
/// without this strip a quarantined file silently blocks every later `save()` and the
/// user keeps editing settings that are no longer written to disk.
struct StorageErrorBanner: View {
    let loadError: String?
    let saveError: String?
    /// False when the unreadable file was set aside by an earlier launch: saving works again.
    var savingIsBlocked = true
    /// Files read from an earlier save, or a list that could not be saved.
    var notices: [String] = []
    @State private var dismissed: [String] = []

    /// A load failure blocks `save()` for the rest of the session; a save failure may
    /// clear itself on the next successful write.
    private var isBlocking: Bool { loadError != nil }

    private var headline: String {
        isBlocking
            ? (savingIsBlocked ? "FilmCan has stopped saving your settings"
                               : "Some of your settings were lost")
            : saveError != nil ? "Your last change could not be saved" : "A FilmCan file needs your attention"
    }

    private var details: [String] {
        ([loadError, saveError].compactMap { $0 } + notices.filter { !dismissed.contains($0) })
            .flatMap { $0.components(separatedBy: "\n") }
            .filter { !$0.isEmpty }
    }

    private var tint: Color {
        isBlocking ? FilmCanTheme.brandRed : FilmCanTheme.brandOrange
    }

    var body: some View {
        if !details.isEmpty {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundColor(tint)
                    .font(.system(size: 12, weight: .semibold))
                VStack(alignment: .leading, spacing: 2) {
                    Text(headline.loc)
                        .font(FCType.bodyStrong)
                        .foregroundColor(FilmCanTheme.textPrimary)
                    ForEach(Array(details.enumerated()), id: \.offset) { _, detail in
                        Text(detail.loc)
                            .font(FCType.meta)
                            .foregroundColor(FilmCanTheme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
                if loadError == nil, saveError == nil {
                    Button("OK") { dismissed += notices }
                        .controlSize(.small)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(tint.opacity(0.18))
            .background(FilmCanTheme.sidebar)
            .overlay(alignment: .bottom) {
                Divider()
                    .background(FilmCanTheme.cardStroke)
            }
        }
    }
}
