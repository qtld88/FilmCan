import Foundation

/// On-card record of a verified backup. Serialized to `<source>/.filmcan/seal.json`.
/// Self-contained: stores the filter patterns used so evaluation needs no live preset.
struct CardSeal: Codable {
    /// 2: entries carry the modification time. Version-1 seals read as "not sealed".
    static let currentSchemaVersion = 2

    let schemaVersion: Int
    let volumeUUID: String
    let sealDate: Date
    let appVersion: String
    let entries: [Entry]
    let includePatterns: [String]
    let excludePatterns: [String]
    let copyOnlyPatterns: [String]
    let destinationsVerified: [String]
    /// Volume UUID of each verified destination, where it was known.
    var destinationVolumes: [String: String]? = nil
    let mhlRef: String?

    struct Entry: Codable {
        let relPath: String
        let size: Int64
        /// Whole seconds since 1970.
        let modified: Int64
    }
}

/// Current seal status of a source, read by every surface (badge, eject guard).
enum SealState: Equatable {
    /// No marker, unreadable, foreign volume, or unknown schema.
    case none
    /// Card contents match the marker exactly.
    case sealed
    /// Card matches the marker, but the seal's own filters leave `leftOut` of its files out.
    case partial(leftOut: Int)
    /// Card matches the marker, but a drive asked for is not among the verified ones.
    case elsewhere(on: [String], missing: [String])
    /// Card changed since the seal. Lists are relative paths.
    case broken(added: [String], missing: [String], modified: [String])

    /// The seal is about what the card holds now, whether it covers all of it or not.
    var describesCard: Bool {
        switch self {
        case .sealed, .partial, .elsewhere: return true
        case .none, .broken: return false
        }
    }

    /// What the source card shows. The seal on the card is about an earlier backup: while
    /// a copy of this card runs, it would read as the result of that copy.
    func shown(whileCopying isCopying: Bool) -> SealState {
        isCopying ? .none : self
    }
}
