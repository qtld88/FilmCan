import Foundation

enum DestStatus: Equatable {
    case pending
    /// Run started, engine is enumerating sources / scanning resume state — no
    /// bytes are moving yet. Shown so the card isn't a dead 0% bar during the
    /// pre-flight gap (which can be >10s on slow disks).
    case preparing
    case active
    case complete
    case failed(DestFailureReason)
}

enum DestFailureReason: Equatable {
    case timeout
    case ioError(String)
    case full
    case verify
    case userCancel
    case sourceUnavailable
    /// A different file with the same name was already at the destination (Skip policy).
    case conflict

    var displayMessage: String {
        switch self {
        case .timeout: return L("Destination stopped responding")
        case .ioError(let msg): return LF("I/O error: %@", String(describing: msg))
        case .full: return L("Destination is full")
        case .verify: return L("Verification mismatch")
        case .userCancel: return L("Cancelled by user")
        case .sourceUnavailable: return L("Source unavailable")
        case .conflict: return L("A different file with the same name is already there")
        }
    }

    /// What to do next, shown under the failure on a drive card.
    var nextStep: String? {
        switch self {
        case .timeout, .ioError: return "Check that the card and the drive are connected, then run again."
        case .full: return "Free some space or pick another drive, then run again."
        case .verify: return "Run again to copy the files that did not match."
        case .sourceUnavailable: return "Reconnect the card, then run again."
        case .conflict, .userCancel: return nil
        }
    }
}
