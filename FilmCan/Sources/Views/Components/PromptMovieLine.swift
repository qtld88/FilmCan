import SwiftUI

/// Which movie, and which cards, a question asked during a copy is about: another movie's
/// tab may be on screen.
struct PromptMovieLine: View {
    let movie: String?
    var cards: [String] = []

    var body: some View {
        if let text = Self.text(movie: movie, cards: cards) {
            Label(text, systemImage: "film")
                .font(FCType.metaStrong)
                .foregroundColor(FilmCanTheme.textSecondary)
        }
    }

    static func text(movie: String?, cards: [String]) -> String? {
        let parts = [movie.flatMap { $0.isEmpty ? nil : $0 }, cards.isEmpty ? nil : cards.joined(separator: listSeparator)]
            .compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// The names of the sources these items are on.
    static func cards(holding items: [String], among sources: [String]) -> [String] {
        sources.filter { source in items.contains { LeftOutItem.path($0) == source || LeftOutItem.path($0).hasPrefix(source + "/") } }
            .map { ($0 as NSString).lastPathComponent }
    }
}
