import Foundation

/// Plain snapshot of the user's notification preferences, built from the
/// VM's @AppStorage at call time so notification logic is testable without
/// the property wrapper.
struct NotificationSettings {
    var notifyOnComplete: Bool
    var notifyOnError: Bool
    var ntfyEnabled: Bool
    var ntfyURL: String
    var ntfyTitleTemplate: String
    var ntfyMessageTemplate: String
    var webhookEnabled: Bool
    var webhookURL: String
    var webhookIncludeFullPaths: Bool
    /// False for a generated phone topic: the keychain token is for the user's own server only.
    var ntfySendsToken: Bool = true

    var sendsNtfy: Bool { ntfyEnabled && !ntfyURL.isEmpty }
    var sendsWebhook: Bool { webhookEnabled && !webhookURL.isEmpty }

    static let defaultTitleTemplate = L("{source}'s backup to {destination} for {movie} : {backupStatus}")
    static let defaultMessageTemplate = L("{bytes} ({files} files) from {source} has been {backupAction} to {destination} in {duration}.\n{backupDetails}")
}
