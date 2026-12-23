import Foundation

enum VerifyMode: String, Codable, CaseIterable, Identifiable {
    case paranoid
    case fast
    case off

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .paranoid: return L("Paranoid")
        case .fast: return L("Fast check")
        case .off: return L("Off")
        }
    }

    var description: String {
        switch self {
        case .paranoid:
            return L("Re-reads source from disk after copy and verifies all destinations bit-for-bit. Catches in-memory corruption.")
        case .fast:
            return L("Re-reads each destination from disk and verifies it against the checksum taken during the copy, then re-reads samples of the card. Faster than Paranoid, which re-reads the whole card, but an error outside the samples can go unseen.")
        case .off:
            return L("No verification. Fastest, but a write error or corruption won't be detected.")
        }
    }
}
