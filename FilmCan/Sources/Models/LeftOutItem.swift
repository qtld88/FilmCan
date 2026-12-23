import Foundation

/// An item of a card a run cannot copy: the card would not give it, or it is a symbolic
/// link, which FilmCan does not follow inside a folder. Both go through one question, one
/// list (`RunPlan.ignoredUnreadable`) and the same refusal to seal; a link's entry carries
/// a mark, so that no text calls it unreadable.
enum LeftOutItem {
    static let linkMark = " (link, not followed)"

    static func link(_ path: String) -> String { path + linkMark }
    static func isLink(_ item: String) -> Bool { item.hasSuffix(linkMark) }

    private static func split(_ items: [String]) -> (unreadable: Int, links: Int) {
        let links = items.filter(isLink).count
        return (items.count - links, links)
    }

    private static func plural(_ n: Int, _ word: String) -> String { "\(n) \(word)\(n == 1 ? "" : "s")" }

    /// "2 unreadable items and 1 link"
    static func count(_ items: [String]) -> String {
        let n = split(items)
        return [n.unreadable > 0 ? plural(n.unreadable, "unreadable item") : nil,
                n.links > 0 ? plural(n.links, "link") : nil].compactMap { $0 }.joined(separator: " and ")
    }

    /// What the user reads before choosing to go on without them.
    static func question(_ items: [String]) -> String {
        let n = split(items)
        if n.links == 0 { return "\(n.unreadable) item(s) could not be read and will be skipped:" }
        let links = "\(plural(n.links, "link")) to another place will not be copied"
        return n.unreadable == 0 ? links + ":"
            : "\(plural(n.unreadable, "item")) could not be read, \(links). They will be skipped:"
    }

    /// Said once the run went on without them.
    static func note(_ items: [String]) -> String {
        let n = split(items)
        if n.links == 0 {
            return "\(plural(n.unreadable, "item")) could not be read and \(n.unreadable == 1 ? "was" : "were") not copied."
        }
        if n.unreadable == 0 { return "\(plural(n.links, "link")) \(n.links == 1 ? "was" : "were") not copied." }
        return "\(plural(n.unreadable, "item")) could not be read and \(plural(n.links, "link")): not copied."
    }
}
