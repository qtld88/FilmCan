import SwiftUI
import UniformTypeIdentifiers
import AppKit

struct SettingsView: View {
    @AppStorage("notifyOnComplete") private var notifyOnComplete: Bool = true
    @AppStorage("notifyOnError") private var notifyOnError: Bool = true
    @AppStorage("ntfyEnabled") private var ntfyEnabled: Bool = false
    @AppStorage("ntfyURL") private var ntfyURL: String = ""
    @AppStorage("ntfyTitleTemplate") private var ntfyTitleTemplate: String = NotificationSettings.defaultTitleTemplate
    @AppStorage("ntfyMessageTemplate") private var ntfyMessageTemplate: String = NotificationSettings.defaultMessageTemplate
    @AppStorage("webhookEnabled") private var webhookEnabled: Bool = false
    @AppStorage("webhookURL") private var webhookURL: String = ""
    @AppStorage("webhookIncludeFullPaths") private var webhookIncludeFullPaths: Bool = false
    @State private var ntfyBearerToken: String = ""
    @State private var webhookHeaders: String = ""
    @State private var secretProblems: [String: String] = [:]
    @AppStorage("historyRetentionLimit") private var historyRetentionLimit: Int = 200
    @AppStorage("disableSpotlightIndexing") private var disableSpotlightIndexing: Bool = true
    @AppStorage("appearanceAccentHex") private var appearanceAccentHex: String = AppearanceDefaults.accentHex
    @AppStorage("appearanceAccentMode") private var appearanceAccentMode: String = AppearanceDefaults.accentMode
    @AppStorage("appearanceSuccessHex") private var appearanceSuccessHex: String = AppearanceDefaults.successHex
    @AppStorage("appearanceBackgroundHex") private var appearanceBackgroundHex: String = AppearanceDefaults.backgroundHex
    @AppStorage("appearanceSidebarHex") private var appearanceSidebarHex: String = AppearanceDefaults.sidebarHex
    @AppStorage("appearancePanelHex") private var appearancePanelHex: String = AppearanceDefaults.panelHex
    @AppStorage("appearanceTextHex") private var appearanceTextHex: String = AppearanceDefaults.textHex

    @AppStorage("settingsPage") private var settingsPageRaw: String = SettingsPage.general.rawValue

    private var selectedPage: Binding<SettingsPage?> {
        Binding(get: { SettingsPage.page(for: settingsPageRaw) },
                set: { if let page = $0 { settingsPageRaw = page.rawValue } })
    }

    /// One page per kind of app-wide setting; the sidebar replaces the former top tabs.
    @ViewBuilder
    private func pageContent(_ page: SettingsPage) -> some View {
        switch page {
        case .general:
                GeneralSettingsView(
                    historyRetentionLimit: $historyRetentionLimit,
                    disableSpotlightIndexing: $disableSpotlightIndexing
                )
        case .appearance:
                AppearanceSettingsView(
                    accentHex: $appearanceAccentHex,
                    accentMode: $appearanceAccentMode,
                    successHex: $appearanceSuccessHex,
                    backgroundHex: $appearanceBackgroundHex,
                    sidebarHex: $appearanceSidebarHex,
                    panelHex: $appearancePanelHex,
                    textHex: $appearanceTextHex
                )
        case .notifications:
                NotificationsSettingsView(
                    notifyOnComplete: $notifyOnComplete,
                    notifyOnError: $notifyOnError,
                    ntfyEnabled: $ntfyEnabled,
                    ntfyURL: $ntfyURL,
                    ntfyBearerToken: $ntfyBearerToken,
                    ntfyTitleTemplate: $ntfyTitleTemplate,
                    ntfyMessageTemplate: $ntfyMessageTemplate,
                    webhookEnabled: $webhookEnabled,
                    webhookURL: $webhookURL,
                    webhookHeaders: $webhookHeaders,
                    webhookIncludeFullPaths: $webhookIncludeFullPaths,
                    secretProblems: secretProblems
                )
        case .recognition:
                RecognitionSettingsView()
        case .hotkeys:
                HotkeysSettingsView()
        case .about:
                AboutView()
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            List(selection: selectedPage) {
                ForEach(SettingsPage.allCases) { page in
                    Label(page.title.loc, systemImage: page.icon).tag(page)
                }
            }
            .listStyle(.sidebar)
            .frame(width: 180)
            Divider()
            pageContent(SettingsPage.page(for: settingsPageRaw))
                .formStyle(.grouped)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .frame(minWidth: 740, idealWidth: 740, minHeight: 660, idealHeight: 660)
        .navigationTitle(SettingsPage.page(for: settingsPageRaw).title)
        .modifier(SettingsWindowSizer())
        .onAppear {
            ntfyBearerToken = loadSecret("ntfyBearerToken")
            webhookHeaders = loadSecret("webhookHeaders")
        }
        .onChange(of: ntfyBearerToken) { newValue in
            secretProblems["ntfyBearerToken"] = SecretField.save(newValue, for: "ntfyBearerToken")
            NotificationSecrets.shared.forget(NotificationSecrets.ntfyToken)
        }
        .onChange(of: webhookHeaders) { newValue in
            secretProblems["webhookHeaders"] = SecretField.save(newValue, for: "webhookHeaders")
            NotificationSecrets.shared.forget(NotificationSecrets.webhookHeaders)
        }
    }

    private func loadSecret(_ account: String) -> String {
        let loaded = SecretField.load(account)
        secretProblems[account] = loaded.problem
        return loaded.text
    }
}

/// Loads and saves one secret field, and says what the keychain refused.
enum SecretField {
    static func load(_ account: String, store: SecretStore = KeychainStore()) -> (text: String, problem: String?) {
        switch store.read(account) {
        case .value(let text): return (text, nil)
        case .empty: return ("", nil)
        case .refused:
            return ("", L("macOS refused to give back the value saved here, so nothing is sent with it. Enter it again."))
        }
    }

    static func save(_ text: String, for account: String, store: SecretStore = KeychainStore()) -> String? {
        store.set(text, for: account) ? nil
            : L("macOS refused to save this in the keychain. Backups will be announced without it.")
    }
}

private struct SettingsWindowSizer: ViewModifier {
    @State private var didApply = false

    func body(content: Content) -> some View {
        content
            .onAppear {
                applyWindowSize()
            }
    }

    private func applyWindowSize() {
        guard !didApply else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            guard let window = NSApp.keyWindow ?? NSApp.windows.first(where: { $0.isVisible }) else { return }
            let newSize = NSSize(width: 740, height: 660)
            let frame = window.frame
            let newOrigin = NSPoint(
                x: frame.midX - newSize.width / 2,
                y: frame.midY - newSize.height / 2
            )
            window.setFrame(NSRect(origin: newOrigin, size: newSize), display: true)
            didApply = true
        }
    }
}

struct AppearanceSettingsView: View {
    @Binding var accentHex: String
    @Binding var accentMode: String
    @Binding var successHex: String
    @Binding var backgroundHex: String
    @Binding var sidebarHex: String
    @Binding var panelHex: String
    @Binding var textHex: String
    @State private var lastAccentMode: String = ""

    var body: some View {
        Form {
            Section("Accent") {
                Picker("Color scheme", selection: $accentMode) {
                    Text("Kodak").tag("kodak")
                    Text("Fuji").tag("fuji")
                    Text("Sony").tag("sony")
                    Text("RED").tag("red")
                    Text("ARRI").tag("arri")
                    Text("System").tag("system")
                    Text("Custom").tag("custom")
                }
                .pickerStyle(.menu)
                colorRow(
                    title: "Accent color",
                    binding: $accentHex,
                    defaultHex: accentDefaultHex(for: accentMode),
                    isDisabled: accentMode == "system"
                )
                colorRow(
                    title: "Verified progress",
                    binding: $successHex,
                    defaultHex: AppearanceDefaults.successHex
                )
            }
            Section("Window") {
                colorRow(
                    title: "Main background",
                    binding: $backgroundHex,
                    defaultHex: AppearanceDefaults.backgroundHex
                )
                colorRow(
                    title: "Tab bar and side pane",
                    binding: $sidebarHex,
                    defaultHex: AppearanceDefaults.sidebarHex
                )
                colorRow(
                    title: "Cards",
                    binding: $panelHex,
                    defaultHex: AppearanceDefaults.panelHex
                )
                colorRow(
                    title: "Text",
                    binding: $textHex,
                    defaultHex: AppearanceDefaults.textHex
                )
            }
        }
        .onAppear {
            if accentHex.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                accentHex = accentDefaultHex(for: accentMode)
            }
            lastAccentMode = accentMode
        }
        .onChange(of: accentMode) { newValue in
            applyPresetIfNeeded(previousMode: lastAccentMode, newMode: newValue)
            lastAccentMode = newValue
        }
    }

    private func colorBinding(_ hex: Binding<String>, fallback: String) -> Binding<Color> {
        Binding(
            get: {
                let value = hex.wrappedValue.isEmpty ? fallback : hex.wrappedValue
                return Color(hexString: value)
            },
            set: { newColor in
                hex.wrappedValue = newColor.toHexString() ?? fallback
            }
        )
    }

    private func colorRow(
        title: String,
        binding: Binding<String>,
        defaultHex: String,
        isDisabled: Bool = false
    ) -> some View {
        let showReset = shouldShowReset(binding.wrappedValue, defaultHex: defaultHex)
        return HStack {
            Text(title.loc)
            Spacer()
            if showReset && !isDisabled {
                Button("Reset") { binding.wrappedValue = defaultHex }
                    .controlSize(.small)
                    .help("Back to the default color")
            }
            // The dark backgrounds are nearly the color of the page: the code and the
            // outline make the current value readable.
            Text((binding.wrappedValue.isEmpty ? defaultHex : binding.wrappedValue).uppercased())
                .font(.system(.caption, design: .monospaced))
                .foregroundColor(.secondary)
            ColorPicker(title.loc, selection: colorBinding(binding, fallback: defaultHex), supportsOpacity: false)
                .labelsHidden()
                .disabled(isDisabled)
                .overlay(
                    Capsule()
                        .strokeBorder(Color.white.opacity(0.45), lineWidth: 1)
                        .allowsHitTesting(false)
                )
        }
    }

    private func accentDefaultHex(for mode: String) -> String {
        switch mode {
        case "fuji":
            return AppearanceDefaults.accentFuji
        case "sony":
            return AppearanceDefaults.accentSony
        case "red":
            return AppearanceDefaults.accentRed
        case "arri":
            return AppearanceDefaults.accentArri
        default:
            return AppearanceDefaults.accentKodak
        }
    }

    private func shouldShowReset(_ current: String, defaultHex: String) -> Bool {
        let lhs = current.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let rhs = defaultHex.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !lhs.isEmpty else { return false }
        return lhs != rhs
    }

    private func applyPresetIfNeeded(previousMode: String, newMode: String) {
        guard previousMode != newMode else { return }
        switch newMode {
        case "kodak", "fuji", "sony", "red", "arri":
            accentHex = accentDefaultHex(for: newMode)
        default:
            break
        }
    }
}

struct NotificationsSettingsView: View {
    @Binding var notifyOnComplete: Bool
    @Binding var notifyOnError: Bool
    @Binding var ntfyEnabled: Bool
    @Binding var ntfyURL: String
    @Binding var ntfyBearerToken: String
    @Binding var ntfyTitleTemplate: String
    @Binding var ntfyMessageTemplate: String
    @Binding var webhookEnabled: Bool
    @Binding var webhookURL: String
    @Binding var webhookHeaders: String
    @Binding var webhookIncludeFullPaths: Bool
    /// What the keychain refused, by account.
    let secretProblems: [String: String]

    @State private var bannersBlocked = false
    @State private var ntfyTesting = false
    @State private var ntfyTestResult: NtfyOutcome?
    @State private var webhookTesting = false
    @State private var webhookTestResult: NtfyOutcome?
    @AppStorage(DeliveryLog.key(.webhook)) private var webhookFailure: String = ""
    @AppStorage(DeliveryLog.key(.ntfy)) private var ntfyFailure: String = ""
    @AppStorage(DeliveryLog.unansweredKey(.webhook)) private var webhookUnanswered: String = ""
    @AppStorage(PhonePush.DefaultsKey.topic) private var phoneTopic: String = ""
    /// Own server / own topic instead of the QR code. Loaded in `onAppear` because an
    /// absent preference has a meaning (`PhonePush.mode`).
    @State private var useCustomServer = false
    @State private var advancedOpen = false

    private var ntfyTarget: PhonePush.Target? {
        PhonePush.target(
            mode: useCustomServer ? .custom : .simple, topic: phoneTopic, customURL: ntfyURL)
    }

    private var missingAddress: [DeliveryLog.Channel: String] {
        DeliveryLog.missingAddress(ntfyEnabled: ntfyEnabled, ntfyURL: ntfyTarget?.url ?? "",
                                   webhookEnabled: webhookEnabled, webhookURL: webhookURL)
    }

    private func isBadAddress(_ url: String) -> Bool {
        !url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !WebhookService.isAllowedURL(url)
    }

    private var useCustomServerBinding: Binding<Bool> {
        Binding(
            get: { useCustomServer },
            set: { newValue in
                useCustomServer = newValue
                UserDefaults.standard.set(newValue, forKey: PhonePush.DefaultsKey.useCustomServer)
                ntfyTestResult = nil
                if !newValue, ntfyEnabled { PhonePush.ensureTopic() }
            })
    }

    /// Exercises the real ntfy path with what is currently in the fields, so a bad
    /// token or topic surfaces here instead of silently failing after a backup.
    private func sendNtfyTest() {
        guard let target = ntfyTarget else { return }
        ntfyTesting = true
        ntfyTestResult = nil
        WebhookService.sendNtfy(
            urlString: target.url,
            bearerToken: target.sendsToken ? ntfyBearerToken : nil,
            title: L("FilmCan test"),
            message: L("If you can read this, FilmCan can reach your phone."),
            fields: [:],
            retries: false
        ) { outcome in
            DispatchQueue.main.async {
                ntfyTesting = false
                ntfyTestResult = outcome
                if outcome.isSuccess { ntfyFailure = "" }
            }
        }
    }

    /// Same request as after a backup, with what is in the fields now.
    private func sendWebhookTest() {
        webhookTesting = true
        webhookTestResult = nil
        WebhookService.sendJSON(
            urlString: webhookURL,
            headers: WebhookService.parseHeaders(from: webhookHeaders),
            payload: ["title": L("FilmCan test"), "message": L("If you can read this, FilmCan can reach this address."),
                      "fields": [String: String]()],
            retries: false
        ) { outcome in
            DispatchQueue.main.async {
                webhookTesting = false
                webhookTestResult = outcome
                if outcome.isSuccess { webhookFailure = "" }
            }
        }
    }

    private func testResult(_ outcome: NtfyOutcome, _ text: String) -> some View {
        Label(text, systemImage: outcome.isSuccess ? "checkmark.circle.fill" : "xmark.octagon.fill")
            .font(FCType.meta)
            .foregroundColor(outcome.isSuccess ? .green : .red)
            .fixedSize(horizontal: false, vertical: true)
    }

    var body: some View {
        Form {
            Section {
                Toggle("Show a banner when a backup completes", isOn: $notifyOnComplete)
                    .tint(FilmCanTheme.toggleTint)
                Toggle("Show a banner when a backup fails", isOn: $notifyOnError)
                    .tint(FilmCanTheme.toggleTint)
                Button("Send a Test") {
                    NotificationService.shared.notify(
                        title: L("FilmCan Test"),
                        body: L("If you can read this, banners are working.")
                    )
                    refreshBannersBlocked()
                }
                if bannersBlocked {
                    warning(L("macOS blocks FilmCan's banners. Allow them in System Settings › Notifications › FilmCan."))
                    Button("Open System Settings") { NSWorkspace.shared.open(NotificationService.systemSettingsURL) }
                }
            } header: {
                Text("This Mac")
            } footer: {
                footnote("These two switches are for banners on this Mac. The phone and the webhook below always get both.")
            }

            Section("Phone") {
                Toggle("Send notifications to my phone", isOn: $ntfyEnabled)
                    .tint(FilmCanTheme.toggleTint)
                    .onChange(of: ntfyEnabled) { enabled in
                        if enabled {
                            NotificationService.shared.ensureAuthorized()
                            if !useCustomServer { PhonePush.ensureTopic() }
                        }
                    }
                if ntfyEnabled, !useCustomServer, PhonePush.isValidTopic(phoneTopic) {
                    PhonePushQRBlock(topic: phoneTopic) {
                        PhonePush.renewTopic()
                        ntfyTestResult = nil
                    }
                } else if ntfyEnabled, !useCustomServer {
                    // The switch was already on but nothing was set up (older preferences):
                    // a channel is only ever created by a click, never by opening this page.
                    Button("Create my QR code") { PhonePush.ensureTopic() }
                }
                HStack(spacing: 10) {
                    Button(ntfyTesting ? L("Sending…") : L("Send a Test")) { sendNtfyTest() }
                        .disabled(!ntfyEnabled || ntfyTesting || ntfyTarget == nil)
                    if let outcome = ntfyTestResult { testResult(outcome, outcome.userMessage) }
                }
                if let missing = missingAddress[.ntfy] { warning(missing) }
                else if ntfyEnabled, !ntfyFailure.isEmpty { warning(ntfyFailure) }
                Text(useCustomServer
                     ? L("FilmCan sends a message to your own ntfy address (see Own ntfy server) when a backup finishes or fails.")
                     : L("FilmCan sends a message to your phone when a backup finishes or fails. No account needed: it uses the free ntfy app and a private channel name that only this Mac and your phone know."))
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Section {
              DisclosureGroup("Own ntfy server", isExpanded: $advancedOpen) {
                Toggle("Use my own ntfy server or topic", isOn: useCustomServerBinding)
                    .tint(FilmCanTheme.toggleTint)
                TextField("Topic URL", text: $ntfyURL)
                    .textFieldStyle(.roundedBorder)
                    .disabled(!ntfyEnabled || !useCustomServer)
                if ntfyEnabled, useCustomServer, isBadAddress(ntfyURL) { warning(WebhookService.addressRule) }
                SecureField("Bearer token", text: $ntfyBearerToken)
                    .textFieldStyle(.roundedBorder)
                    .disabled(!ntfyEnabled || !useCustomServer)

                secretProblem("ntfyBearerToken")
                // The field is secure, so a bad paste is invisible. Say so.
                if useCustomServer, !WebhookService.looksLikeNtfyToken(ntfyBearerToken) {
                    Label(
                        L("This does not look like an ntfy access token. They start with tk_ and contain no spaces."),
                        systemImage: "exclamationmark.triangle.fill"
                    )
                    .font(FCType.meta)
                    .foregroundColor(.orange)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("To use your own topic or a self-hosted server:")
                    Text("• Create a free account at https://ntfy.sh (or self-hosted version).")
                    Text("• Click “Subscribe to topic”.")
                    Text("• Choose a unique topic name (avoid common names so others can’t read your notifications if you're on the free plan).")
                    Text("• Paste the topic URL here.")
                    Text("(Bearer tokens are available on the paid plan or self-hosted version.)")
                }
                .font(.caption)
                .foregroundColor(.secondary)
              }
            }

            Section {
                Toggle("Send webhook notifications", isOn: $webhookEnabled)
                    .tint(FilmCanTheme.toggleTint)
                TextField("Webhook URL", text: $webhookURL, prompt: Text("https://example.com/hook"))
                    .textFieldStyle(.roundedBorder)
                    .disabled(!webhookEnabled)
                    .onChange(of: webhookURL) { _ in webhookTestResult = nil }
                if webhookEnabled, isBadAddress(webhookURL) { warning(WebhookService.addressRule) }
                if let missing = missingAddress[.webhook] { warning(missing) }
                VStack(alignment: .leading, spacing: 6) {
                    Text("Custom headers")
                    Text("One per line, for example: Authorization: Bearer <token>")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    TextEditor(text: $webhookHeaders)
                        .font(FCType.body)
                        .darkEditor()
                        .frame(minHeight: 60)
                        .padding(6)
                        .background(Color(nsColor: .textBackgroundColor))
                        .cornerRadius(6)
                        .overlay(
                            RoundedRectangle(cornerRadius: 6)
                                .stroke(Color(nsColor: .separatorColor), lineWidth: 1)
                        )
                        .disabled(!webhookEnabled)
                    if let line = WebhookService.ignoredHeaderLines(in: webhookHeaders).first {
                        warning(LF("Line %@ is not sent: a header is written Name: value.", "\(line)"))
                    }
                    secretProblem("webhookHeaders")
                }
                Toggle(isOn: $webhookIncludeFullPaths) {
                    Text("Include full file paths")
                    Text("Off: file names only.")
                }
                .tint(FilmCanTheme.toggleTint)
                .disabled(!webhookEnabled)
                HStack(spacing: 10) {
                    Button(webhookTesting ? L("Sending…") : L("Send a Test")) { sendWebhookTest() }
                        .disabled(!webhookEnabled || webhookTesting || !WebhookService.isAllowedURL(webhookURL))
                    if let outcome = webhookTestResult { testResult(outcome, outcome.webhookMessage) }
                }
                if webhookEnabled, !webhookFailure.isEmpty { warning(webhookFailure) }
                if webhookEnabled, !webhookUnanswered.isEmpty { warning(webhookUnanswered) }
            } header: {
                Text("Webhook")
            } footer: {
                footnote("For your own server or automation tool: FilmCan sends it a JSON message when a backup finishes or fails.")
            }

            Section {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Title")
                        .font(FCType.body)
                        .foregroundColor(FilmCanTheme.textPrimary)
                    TextEditor(text: $ntfyTitleTemplate)
                        .font(FCType.body)
                        .darkEditor()
                        .frame(minHeight: 44)
                        .padding(6)
                        .background(Color(nsColor: .textBackgroundColor))
                        .cornerRadius(6)
                        .overlay(
                            RoundedRectangle(cornerRadius: 6)
                                .stroke(Color(nsColor: .separatorColor), lineWidth: 1)
                        )
                        .disabled(!ntfyEnabled && !webhookEnabled)
                        .onDrop(of: [.text], isTargeted: nil) { providers in
                            handleTokenDrop(providers: providers, into: $ntfyTitleTemplate)
                        }
                    Text("Text")
                        .font(FCType.body)
                        .foregroundColor(FilmCanTheme.textPrimary)
                    TextEditor(text: $ntfyMessageTemplate)
                        .font(FCType.body)
                        .darkEditor()
                        .frame(minHeight: 80)
                        .padding(6)
                        .background(Color(nsColor: .textBackgroundColor))
                        .cornerRadius(6)
                        .overlay(
                            RoundedRectangle(cornerRadius: 6)
                                .stroke(Color(nsColor: .separatorColor), lineWidth: 1)
                        )
                        .disabled(!ntfyEnabled && !webhookEnabled)
                        .onDrop(of: [.text], isTargeted: nil) { providers in
                            handleTokenDrop(providers: providers, into: $ntfyMessageTemplate)
                        }
                    TokenFlowLayout(spacing: 4) {
                        ForEach(tokenList, id: \.token) { entry in
                            NotificationTokenChip(text: entry.token)
                                .help(entry.description.loc)
                        }
                    }
                }
            } header: {
                Text("Message")
            } footer: {
                footnote("Used by the phone and by the webhook. Drag a tag into a field to insert it.")
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshBannersBlocked()
        }
        .onAppear {
            refreshBannersBlocked()
            useCustomServer = PhonePush.mode() == .custom
            advancedOpen = useCustomServer
        }
    }

    private func refreshBannersBlocked() {
        Task { bannersBlocked = await NotificationService.shared.isBlockedByMacOS() }
    }

    @ViewBuilder
    private func secretProblem(_ account: String) -> some View {
        if let problem = secretProblems[account] { warning(problem) }
    }

    private func warning(_ text: String) -> some View {
        Label(text.loc, systemImage: "exclamationmark.triangle.fill")
            .font(FCType.meta)
            .foregroundColor(.orange)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func footnote(_ text: String) -> some View {
        Text(text.loc)
            .font(.caption)
            .foregroundColor(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var tokenList: [(token: String, description: String)] {
        [
            ("{movie}", "Movie name."),
            ("{source}", "Card names."),
            ("{destination}", "The drive this message is about."),
            ("{sources}", "Card names, in quotes."),
            ("{destinations}", "The drive this message is about, in quotes."),
            ("{backupAction}", "backed up / failed to back up / stopped / already in place."),
            ("{bytes}", "Size of the backup."),
            ("{files}", "Number of files in the backup."),
            ("{duration}", "Total backup time."),
            ("{backupStatus}", "Status line."),
            ("{backupDetails}", "Details line."),
            ("{cardHealth}", "What is wrong with the card. Empty when it read well.")
        ]
    }

    private func handleTokenDrop(
        providers: [NSItemProvider],
        into binding: Binding<String>
    ) -> Bool {
        for provider in providers {
            if provider.canLoadObject(ofClass: NSString.self) {
                _ = provider.loadObject(ofClass: NSString.self) { object, _ in
                    guard let token = object as? String else { return }
                    DispatchQueue.main.async {
                        binding.wrappedValue += token
                    }
                }
                return true
            }
        }
        return false
    }
}

private struct NotificationTokenChip: View {
    let text: String

    var body: some View {
        Text(text.loc)
            .font(.caption)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .textSelection(.disabled)
            .padding(.vertical, 4)
            .padding(.horizontal, 8)
            .background(Color(nsColor: .textBackgroundColor))
            .cornerRadius(6)
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(Color(nsColor: .separatorColor), lineWidth: 1)
            )
            .onDrag {
                NSItemProvider(object: text as NSString)
            }
    }
}

struct GeneralSettingsView: View {
    @Binding var historyRetentionLimit: Int
    @Binding var disableSpotlightIndexing: Bool
    @ObservedObject private var storage = ConfigurationStorage.shared
    @State private var showHistoryExport = false
    @State private var showHistoryImport = false
    @State private var showHistoryExportPicker = false
    @State private var showHistoryImportPicker = false
    @State private var historyExportDocument = JSONExportDocument(data: Data())
    @State private var historyExportSelection = Set<UUID>()
    @State private var historyImportSelection = Set<UUID>()
    @State private var historyImportData: Data? = nil
    @State private var historyImportConfigurations: [BackupConfiguration] = []
    @State private var importErrorMessage: String? = nil

    private static let retentionRange = 10...1000

    /// The field accepts any number; what is stored stays inside the range.
    private var retentionBinding: Binding<Int> {
        Binding(
            get: { historyRetentionLimit },
            set: { historyRetentionLimit = min(max($0, Self.retentionRange.lowerBound), Self.retentionRange.upperBound) })
    }

    var body: some View {
        let leaving = storage.historyEntriesOver(limit: historyRetentionLimit)
        return Form {
            Section("History") {
                HStack(spacing: 6) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Backups to keep in History, per movie")
                        if leaving > 0 {
                            Text(LFPlural(leaving,
                                          "The next backup removes the %lld oldest entry over this limit.",
                                          "The next backup removes the %lld oldest entries over this limit."))
                                .font(FCType.meta)
                                .foregroundColor(.orange)
                        }
                    }
                    Spacer()
                    TextField("Backups to keep", value: retentionBinding, format: .number)
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 64)
                    Stepper("Backups to keep", value: retentionBinding, in: Self.retentionRange, step: 10)
                        .labelsHidden()
                }
            }

            Section("Backup drives") {
                Toggle(isOn: $disableSpotlightIndexing) {
                    Text("Disable Spotlight indexing on backup drives")
                    Text("At the start of a backup, FilmCan leaves a `.metadata_never_index` file on each external card and drive, so macOS does not index them during the copy. The file stays there. Your internal disk is never touched.")
                }
                .tint(FilmCanTheme.toggleTint)
            }

            ReportArchiveSettingsSection()

            Section("Import and export") {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("All movies and their history")
                        Text("Roll numbers go with them. The Catalog and the PDF reports do not.")
                            .font(FCType.meta)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    Button("Export…") {
                        let movies = storage.configurations
                        guard !movies.isEmpty else {
                            importErrorMessage = L("No movies available to export.")
                            return
                        }
                        historyExportSelection = Set(movies.map(\.id))
                        showHistoryExportPicker = true
                    }
                    Button("Import…") {
                        showHistoryImport = true
                    }
                }
            }
        }
        .fileExporter(
            isPresented: $showHistoryExport,
            document: historyExportDocument,
            contentType: .json,
            defaultFilename: "filmcan-movies-history"
        ) { result in
            if case .failure(let error) = result {
                importErrorMessage = LF("Failed to export movies and history: %@", String(describing: error.localizedDescription))
            }
        }
        .fileImporter(
            isPresented: $showHistoryImport,
            allowedContentTypes: [.json]
        ) { result in
            switch result {
            case .success(let url):
                do {
                    let data = try Data(contentsOf: url)
                    let configs = try storage.decodeMoviesHistoryConfigurations(from: data)
                    guard !configs.isEmpty else {
                        importErrorMessage = L("No movies found in the import file.")
                        return
                    }
                    historyImportData = data
                    historyImportConfigurations = configs
                    historyImportSelection = Set(configs.map(\.id))
                        .subtracting(storage.moviesAlreadyHere(among: configs))
                    showHistoryImportPicker = true
                } catch {
                    importErrorMessage = LF("Failed to import movies and history: %@", String(describing: error.localizedDescription))
                }
            case .failure(let error):
                importErrorMessage = LF("Failed to import movies and history: %@", String(describing: error.localizedDescription))
            }
        }
        .sheet(isPresented: $showHistoryExportPicker) {
            MovieSelectionSheet(
                title: "Select movies to export",
                movies: storage.configurations,
                selection: $historyExportSelection,
                primaryActionTitle: "Export selected"
            ) {
                do {
                    historyExportDocument = JSONExportDocument(
                        data: try storage.exportMoviesHistoryData(for: historyExportSelection)
                    )
                    showHistoryExport = true
                    showHistoryExportPicker = false
                } catch {
                    importErrorMessage = LF("Failed to export movies and history: %@", String(describing: error.localizedDescription))
                }
            } onCancel: {
                showHistoryExportPicker = false
            }
        }
        .sheet(isPresented: $showHistoryImportPicker) {
            MovieSelectionSheet(
                title: "Select movies to import",
                movies: historyImportConfigurations,
                alreadyHere: storage.moviesAlreadyHere(among: historyImportConfigurations),
                selection: $historyImportSelection,
                primaryActionTitle: "Import selected"
            ) {
                guard let data = historyImportData else {
                    showHistoryImportPicker = false
                    return
                }
                do {
                    try storage.importMoviesHistory(
                        from: data,
                        retentionLimit: historyRetentionLimit,
                        selectedConfigIds: historyImportSelection
                    )
                    historyImportData = nil
                    historyImportConfigurations = []
                    showHistoryImportPicker = false
                } catch {
                    importErrorMessage = LF("Failed to import movies and history: %@", String(describing: error.localizedDescription))
                }
            } onCancel: {
                historyImportData = nil
                historyImportConfigurations = []
                showHistoryImportPicker = false
            }
        }
        .alert("Import/Export Error", isPresented: Binding(
            get: { importErrorMessage != nil },
            set: { if !$0 { importErrorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(importErrorMessage ?? "")
        }
    }
}

private struct MovieSelectionSheet: View {
    let title: String
    let movies: [BackupConfiguration]
    var alreadyHere: Set<UUID> = []
    @Binding var selection: Set<UUID>
    let primaryActionTitle: String
    let onPrimary: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title.loc)
                .font(.headline)

            HStack(spacing: 8) {
                Button("Select all") {
                    selection = Set(movies.map(\.id))
                }
                Button("Select none") {
                    selection = []
                }
                Spacer()
            }

            List {
                ForEach(movies) { movie in
                    Toggle(isOn: binding(for: movie.id)) {
                        Text(movieDisplayName(movie))
                        if alreadyHere.contains(movie.id) {
                            Text("Already here. Importing it replaces its settings, cards and drives.")
                                .font(FCType.meta)
                                .foregroundColor(.secondary)
                        }
                    }
                }
            }

            HStack {
                Spacer()
                Button("Cancel") { onCancel() }
                Button(primaryActionTitle.loc) { onPrimary() }
                    .disabled(selection.isEmpty)
            }
        }
        .padding()
        .frame(width: 420, height: 480)
    }

    private func binding(for id: UUID) -> Binding<Bool> {
        Binding(
            get: { selection.contains(id) },
            set: { isSelected in
                if isSelected {
                    selection.insert(id)
                } else {
                    selection.remove(id)
                }
            }
        )
    }

    private func movieDisplayName(_ movie: BackupConfiguration) -> String {
        let name = movie.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? "Untitled Movie" : name
    }
}

struct HotkeysSettingsView: View {
    var body: some View {
        Form {
            Section("Shortcuts") {
                HotkeyRow(title: "New Movie…", shortcut: "⌘N")
                HotkeyRow(title: "New Window", shortcut: "⌥⌘N")
                HotkeyRow(title: "New Quick Copy Window", shortcut: "⇧⌘N")
                HotkeyRow(title: "Run Now", shortcut: "⌘B")
                HotkeyRow(title: "Add Source…", shortcut: "⇧⌘O")
                HotkeyRow(title: "Add Destination…", shortcut: "⌥⌘O")
                HotkeyRow(title: "Refresh Drives", shortcut: "⌘R")
                HotkeyRow(title: "Movie Settings", shortcut: "⇧⌘M")
                HotkeyRow(title: "History", shortcut: "⌘Y")
                HotkeyRow(title: "Catalog", shortcut: "⇧⌘K")
                HotkeyRow(title: "Show Previous Movie", shortcut: "⇧⌘[")
                HotkeyRow(title: "Show Next Movie", shortcut: "⇧⌘]")
            }
        }
    }
}

struct HotkeyRow: View {
    let title: String
    let shortcut: String

    var body: some View {
        HStack {
            Text(title.loc)
            Spacer()
            Text(shortcut.loc)
                .font(.system(.body, design: .monospaced))
                .foregroundColor(FilmCanTheme.textSecondary)
        }
    }
}

struct AboutView: View {
    @Environment(\.openURL) private var openURL

    private var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
    }

    private var buildNumber: String? {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
    }

    var body: some View {
        VStack(spacing: 16) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: 72, height: 72)

            Text("FilmCan")
                .font(.title)

            Text(buildNumber.map { LF("Version %@ (%@)", String(describing: appVersion), String(describing: $0)) } ?? LF("Version %@", String(describing: appVersion)))
                .font(.caption)
                .foregroundColor(.secondary)

            Text("A simple, reliable backup utility for camera cards")
                .font(.body)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)

            VStack(spacing: 12) {
                Text("Support FilmCan")
                    .font(.headline)

                Text("If FilmCan saves you time, please consider a donation.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)

                VStack(alignment: .center, spacing: 6) {
                    Text("Wire transfer (EU):")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Text("Name: Quentin Devillers")
                        .font(.caption)
                    Text("IBAN: DE35100110012624820251")
                        .font(.system(.caption, design: .monospaced))
                    Text("BIC: NTSBDEB1XXX")
                        .font(.system(.caption, design: .monospaced))
                    Text("Communication: FilmCan tips")
                        .font(.caption)
                }
                .frame(maxWidth: 360, alignment: .center)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(Color(nsColor: .textBackgroundColor))
                .cornerRadius(8)

                VStack(spacing: 8) {
                    HStack(spacing: 8) {
                        donationButton(title: "Liberapay", url: "https://liberapay.com/FilmCan")
                        donationButton(title: "PayPal", url: "https://www.paypal.com/donate/?hosted_button_id=W5LXAQ8ENHUQN")
                        donationButton(title: "Buy Me a Coffee", url: "https://buymeacoffee.com/filmcan")
                    }
                    HStack(spacing: 8) {
                        donationButton(title: "Ko-fi", url: "https://ko-fi.com/filmcan")
                        donationButton(title: "Tipeee", url: "https://en.tipeee.com/filmcan")
                        donationButton(title: "GitHub Sponsors", url: "https://github.com/sponsors/qtld88")
                    }
                }
                .frame(maxWidth: 520)
            }
            .padding(.top, 30)

            Spacer()
        }
        .padding()
        .padding(.top, 30)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func donationButton(title: String, url: String) -> some View {
        Button(title.loc) {
            guard let target = URL(string: url) else { return }
            openURL(target)
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
    }
}
