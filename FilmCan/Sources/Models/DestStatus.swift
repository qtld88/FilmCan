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
    /// The destination's drive is gone (unplugged or ejected mid-run).
    case driveDisconnected(String)
    /// The run was refused before anything was copied: the whole sentence, advice included.
    case notStarted(String)

    var displayMessage: String {
        switch self {
        case .timeout: return "Destination stopped responding"
        case .ioError(let msg): return "I/O error: \(msg)"
        case .full: return "Destination is full"
        case .verify: return "Verification mismatch"
        case .userCancel: return "Cancelled by user"
        case .sourceUnavailable: return "Source unavailable"
        case .conflict: return "A different file with the same name is already there"
        case .driveDisconnected(let name): return "Drive \"\(name)\" was disconnected"
        case .notStarted(let message): return message
        }
    }

    /// What to do next, shown under the failure on a drive card.
    var nextStep: String? {
        switch self {
        case .timeout, .ioError: return "Check that the card and the drive are connected, then run again."
        case .full: return "Free some space or pick another drive, then run again."
        case .verify: return "Run again to copy the files that did not match."
        case .driveDisconnected: return "Reconnect the drive, then run again."
        case .sourceUnavailable: return "Reconnect the card, then run again."
        case .conflict, .userCancel, .notStarted: return nil
        }
    }
}
