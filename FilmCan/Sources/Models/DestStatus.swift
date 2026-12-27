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
    /// macOS refused the file (folder or file permissions, locked file): the sentence.
    case notAllowed(String)
    case full
    case verify
    case userCancel
    case sourceUnavailable
    /// A different file with the same name was already at the destination (Skip policy).
    case conflict
    /// The destination's drive is gone (unplugged or ejected mid-run).
    case driveDisconnected(String)
    /// One clip failed because of the card or the clip itself, not this drive: the sentence.
    case clipFailed(String)
    /// The copies are good, the checksum list could not be written: what stopped it.
    case listNotWritten(String)
    /// The run was refused before anything was copied: the whole sentence, advice included.
    case notStarted(String)

    var displayMessage: String {
        switch self {
        case .timeout: return L("Destination stopped responding")
        case .ioError(let msg), .notAllowed(let msg): return LF("I/O error: %@", String(describing: msg))
        case .full: return L("Destination is full")
        case .verify: return L("Verification mismatch")
        case .userCancel: return L("Cancelled by user")
        case .sourceUnavailable: return L("Source unavailable")
        case .conflict: return L("A different file with the same name is already there")
        case .driveDisconnected(let name): return LF("Drive \"%@\" was disconnected", String(describing: name))
        case .notStarted(let message), .clipFailed(let message): return message
        case .listNotWritten(let why): return LF("The checksum list could not be written: %@", why)
        }
    }

    /// What to do next, shown under the failure on a drive card.
    var nextStep: String? {
        switch self {
        case .timeout, .ioError, .listNotWritten: return L("Check that the card and the drive are connected, then run again.")
        case .notAllowed: return L("FilmCan is not allowed to write there. In the Finder, select the folder and choose File › Get Info, check Locked and Sharing & Permissions, then run again.")
        case .full: return L("Free some space or pick another drive, then run again.")
        case .verify: return L("Run again to copy the files that did not match.")
        case .driveDisconnected: return L("Reconnect the drive, then run again.")
        case .sourceUnavailable: return L("Reconnect the card, then run again.")
        case .conflict, .userCancel, .notStarted, .clipFailed: return nil
        }
    }
}
