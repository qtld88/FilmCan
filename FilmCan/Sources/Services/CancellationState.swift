import Foundation

/// Thread-safe stop flags polled cooperatively by the fan-out engine. Cancel
/// only — the fan-out engine has no pause support, so pause is tracked on
/// `CustomCopierService` for the UI and never plumbed here.
/// `isCancelled` (Stop) stops copying and lets the verify lane drain;
/// `isAbandoned` (Stop Now) also drops verification at once.
final class CancellationState: @unchecked Sendable {
    private let lock = NSLock()
    private var isCancelled = false
    private var isAbandoned = false

    func update(isCancelled: Bool) {
        lock.lock()
        self.isCancelled = isCancelled
        if !isCancelled { isAbandoned = false }
        lock.unlock()
    }

    func abandonVerification() {
        lock.lock()
        isCancelled = true
        isAbandoned = true
        lock.unlock()
    }

    func isCancelledNow() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return isCancelled
    }

    func isAbandonedNow() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return isAbandoned
    }
}
