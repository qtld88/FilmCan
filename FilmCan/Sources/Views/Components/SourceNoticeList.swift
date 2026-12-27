import SwiftUI

/// What the run says of its cards ("Failing card", "Check card", "Card disconnected").
struct SourceNoticeList: View {
    let notices: [SourceHealthNotice]
    /// False on the card's own row, which already names it.
    var namesCard = true

    var body: some View {
        ForEach(notices.sorted { ($0.level, $0.card) < ($1.level, $1.card) }, id: \.line) { notice in
            Label(namesCard ? notice.line : LF("%@: %@", notice.title, notice.sentence),
                  systemImage: notice.level == .failing ? "exclamationmark.octagon.fill" : "exclamationmark.triangle.fill")
                .font(FCType.meta)
                .foregroundColor(notice.level == .failing ? FilmCanTheme.dangerText : FilmCanTheme.brandOrange)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
