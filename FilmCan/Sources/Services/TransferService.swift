import Foundation

@MainActor
protocol TransferService: AnyObject {
    var progress: TransferProgress { get }
    func resetProgress()
    func cancel()
    /// Stop Now: after `cancel()`, drop the verification still running or queued.
    func abandonVerification()
    func pause()
}
