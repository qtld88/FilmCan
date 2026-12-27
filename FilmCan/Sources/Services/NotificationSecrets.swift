import Foundation

/// The ntfy token and the webhook headers, for the messages of a run.
///
/// After an update macOS asks before it gives a keychain item back, and the read waits for
/// the answer. So a run reads them when it starts, while the user is still there, and
/// never from the thread that ends the run (audit NOT-06).
final class NotificationSecrets {
    static let shared = NotificationSecrets()
    static let ntfyToken = "ntfyBearerToken"
    static let webhookHeaders = "webhookHeaders"

    private let store: SecretStore
    private let lock = NSLock()
    private var known: [String: String] = [:]

    init(store: SecretStore = KeychainStore()) { self.store = store }

    /// Blocks while macOS asks. Call it off the main thread.
    func value(_ account: String) -> String? {
        if let value = lock.withLock({ known[account] }) { return value }
        guard case .value(let value) = store.read(account) else { return nil }
        lock.withLock { known[account] = value }
        return value
    }

    /// The user just typed a new one in Settings.
    func forget(_ account: String) { lock.withLock { known[account] = nil } }

    /// Reads ahead what this run's messages will need, and nothing when they need nothing.
    func prepare(for settings: NotificationSettings) {
        var needed: [String] = []
        if settings.sendsNtfy, settings.ntfySendsToken { needed.append(Self.ntfyToken) }
        if settings.sendsWebhook { needed.append(Self.webhookHeaders) }
        guard !needed.isEmpty else { return }
        DispatchQueue.global(qos: .utility).async { needed.forEach { _ = self.value($0) } }
    }
}

/// Messages handed over but not answered yet, so FilmCan can wait for them before it quits.
enum PendingMessages {
    private static let group = DispatchGroup()
    private static let lock = NSLock()
    private static var waiting: [DeliveryLog.Channel: Int] = [:]

    static func begin(_ channel: DeliveryLog.Channel) {
        lock.withLock { waiting[channel, default: 0] += 1 }
        group.enter()
    }

    static func end(_ channel: DeliveryLog.Channel) {
        lock.withLock { waiting[channel, default: 0] -= 1 }
        group.leave()
    }

    /// The channels with a message still on its way.
    static var channels: [DeliveryLog.Channel] {
        lock.withLock { DeliveryLog.Channel.allCases.filter { (waiting[$0] ?? 0) > 0 } }
    }

    /// Before FilmCan quits: a few seconds for the messages, then those still here are noted as
    /// not delivered. False when there is nothing to wait for.
    static func leaveBeforeQuitting(timeout: TimeInterval = 5, defaults: UserDefaults = .standard,
                                    _ done: @escaping () -> Void) -> Bool {
        guard !channels.isEmpty else { return false }
        whenSent(timeout: timeout) {
            channels.forEach { DeliveryLog.recordLeftBehind(on: $0, defaults: defaults) }
            done()
        }
        return true
    }

    /// Calls back on the main queue once every message left, or after `timeout`.
    static func whenSent(timeout: TimeInterval, _ done: @escaping () -> Void) {
        DispatchQueue.global(qos: .utility).async {
            _ = group.wait(timeout: .now() + timeout)
            DispatchQueue.main.async(execute: done)
        }
    }
}
