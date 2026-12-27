import Foundation

/// An item of a card a run cannot copy: the card would not give it, or it is a symbolic
/// link, which FilmCan does not follow inside a folder. Both go through one question, one
/// list (`RunPlan.ignoredUnreadable`) and the same refusal to seal; a link's entry carries
/// a mark, so that no text calls it unreadable.
enum LeftOutItem {
    static let linkMark = " (link, not followed)"

    static func link(_ path: String) -> String { path + linkMark }
    static func isLink(_ item: String) -> Bool { item.hasSuffix(linkMark) }
    static func path(_ item: String) -> String { isLink(item) ? String(item.dropLast(linkMark.count)) : item }

    private static func split(_ items: [String]) -> (unreadable: Int, links: Int) {
        let links = items.filter(isLink).count
        return (items.count - links, links)
    }

    private static func links(_ n: Int) -> String { LFPlural(n, "%lld link", "%lld links") }

    /// "2 unreadable items and 1 link"
    static func count(_ items: [String]) -> String {
        let n = split(items)
        return [n.unreadable > 0 ? LFPlural(n.unreadable, "%lld unreadable item", "%lld unreadable items") : nil,
                n.links > 0 ? links(n.links) : nil].compactMap { $0 }.joined(separator: L(" and "))
    }

    /// What the user reads before choosing to go on without them.
    static func question(_ items: [String]) -> String {
        let n = split(items)
        if n.links == 0 { return LF("%@ item(s) could not be read and will be skipped:", String(describing: n.unreadable)) }
        if n.unreadable == 0 {
            return LFPlural(n.links, "%lld link to another place will not be copied:",
                            "%lld links to another place will not be copied:")
        }
        return LFPlural(n.unreadable,
                        "%lld item could not be read, %@ to another place will not be copied. They will be skipped:",
                        "%lld items could not be read, %@ to another place will not be copied. They will be skipped:",
                        links(n.links))
    }

    /// Said once the run went on without them.
    static func note(_ items: [String]) -> String {
        let n = split(items)
        if n.links == 0 {
            return LFPlural(n.unreadable, "%lld item could not be read and was not copied.",
                            "%lld items could not be read and were not copied.")
        }
        if n.unreadable == 0 { return LFPlural(n.links, "%lld link was not copied.", "%lld links were not copied.") }
        return LFPlural(n.unreadable, "%lld item could not be read and %@: not copied.",
                        "%lld items could not be read and %@: not copied.", links(n.links))
    }
}
