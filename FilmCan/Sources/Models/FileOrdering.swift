import Foundation

enum FileOrdering: String, Codable, CaseIterable, Identifiable {
    case defaultOrder = "defaultOrder"
    case smallFirst = "smallFirst"
    case largeFirst = "largeFirst"
    case creationDate = "creationDate"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .defaultOrder: return L("Default order")
        case .smallFirst: return L("Small files first")
        case .largeFirst: return L("Large files first")
        case .creationDate: return L("Creation date (oldest first)")
        }
    }
}
