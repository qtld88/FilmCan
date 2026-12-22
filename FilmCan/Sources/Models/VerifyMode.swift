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
            return L("Re-reads source from disk after copy and verifies all destinations bit-for-bit. Catches in-memory corruption. Recommended.")
        case .fast:
            return L("Re-reads each destination from disk and verifies it against the checksum taken during the copy. Skips the source re-read Paranoid does, so ~twice as fast — but does not catch in-memory source corruption.")
        case .off:
            return L("No verification. Fastest, but a write error or corruption won't be detected.")
        }
    }
}
