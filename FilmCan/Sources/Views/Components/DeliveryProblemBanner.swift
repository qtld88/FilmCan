import SwiftUI

/// Phone or webhook messages that do not arrive, said where the copy is watched.
struct DeliveryProblemBanner: View {
    @AppStorage(DeliveryLog.key(.ntfy)) private var ntfyFailure = ""
    @AppStorage(DeliveryLog.key(.webhook)) private var webhookFailure = ""
    @AppStorage("ntfyEnabled") private var ntfyEnabled = false
    @AppStorage("ntfyURL") private var ntfyURL = ""
    @AppStorage(PhonePush.DefaultsKey.topic) private var topic = ""
    @AppStorage(PhonePush.DefaultsKey.useCustomServer) private var useCustomServer = false
    @AppStorage("webhookEnabled") private var webhookEnabled = false
    @AppStorage("webhookURL") private var webhookURL = ""
    /// The text closed with OK; another problem shows again.
    @AppStorage("deliveryProblemSeen") private var seen = ""

    var body: some View {
        // The stored values above only make the view follow them.
        let _ = (ntfyFailure, webhookFailure, ntfyEnabled, ntfyURL, topic, useCustomServer, webhookEnabled, webhookURL)
        let text = DeliveryLog.problems().joined(separator: "\n")
        if !text.isEmpty, text != seen {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "bell.slash.fill")
                    .foregroundColor(FilmCanTheme.brandOrange)
                    .font(.system(size: 12, weight: .semibold))
                VStack(alignment: .leading, spacing: 2) {
                    Text(text)
                        .font(FCType.metaStrong)
                        .foregroundColor(FilmCanTheme.textPrimary)
                    Text("See FilmCan › Settings › Notifications.")
                        .font(FCType.meta)
                        .foregroundColor(FilmCanTheme.textSecondary)
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button("OK") { seen = text }
                    .controlSize(.small)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(FilmCanTheme.brandOrange.opacity(0.18))
            .background(FilmCanTheme.sidebar)
        }
    }
}
