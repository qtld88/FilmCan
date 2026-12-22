import Foundation

/// First-level labels of the settings, in one place so a test can hold them to the
/// rule: a label says what happens, in plain words, never the mechanism.
enum SettingsWording {
    static let movieSettings = L("Movie settings")
    static let ifFileExists = L("If a file already exists")
    static let checksumListFormat = L("Checksum list format")
    static let folderLayout = L("Folder layout")
    static let renameFiles = L("Rename files")
    static let customDateInNames = L("Custom date in names")
    static let startFrom = L("Start from")
    static let episode = L("Episode / Project")
    static let shootDay = L("Shoot day")

    static func verification(_ mode: VerifyMode) -> String {
        switch mode {
        case .paranoid: return L("Paranoid (re-reads card and drives)")
        case .fast: return L("Fast check (re-reads drives)")
        case .off: return L("Off")
        }
    }

    /// Words a first-level label must not contain.
    static let avoidedTerms = ["bearer", "token", "hash", "policy", "template"]

    static var firstLevelLabels: [String] {
        [movieSettings, ifFileExists, checksumListFormat, folderLayout, renameFiles, customDateInNames,
         startFrom, episode, shootDay]
            + MovieSettingsSections.order.map(MovieSettingsSections.title)
            + VerifyMode.allCases.map(verification)
            + SettingsPage.allCases.map(\.title)
    }
}

/// Pages of the Settings window, listed in its sidebar.
enum SettingsPage: String, CaseIterable, Identifiable {
    case general, appearance, notifications, recognition, hotkeys, about

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: return L("General")
        case .appearance: return L("Appearance")
        case .notifications: return L("Notifications")
        case .recognition: return L("Recognition")
        case .hotkeys: return L("Shortcuts")
        case .about: return L("About")
        }
    }

    var icon: String {
        switch self {
        case .general: return "gearshape"
        case .appearance: return "paintpalette"
        case .notifications: return "bell"
        case .recognition: return "sdcard"
        case .hotkeys: return "keyboard"
        case .about: return "info.circle"
        }
    }

    /// The page to show for a stored value. Pages merged in December 2026 open the page
    /// that took them over; an unknown value opens the first page.
    static func page(for stored: String) -> SettingsPage {
        switch stored {
        case "push": return .notifications
        case "history", "drives": return .general
        default: return SettingsPage(rawValue: stored) ?? .general
        }
    }
}

/// Which side panel may be open next to the main screen: one at a time.
enum MovieSettingsPanel {
    /// The panel shows only while no other side pane (history, catalog) is open.
    static func isShown(wantsOpen: Bool, otherPaneOpen: Bool) -> Bool {
        wantsOpen && !otherPaneOpen
    }

    /// The settings rows need this much to show their switch or menu unclipped.
    static let minimumWidth: CGFloat = 480

    /// The editor cards need this much next to the panel.
    static let minimumEditorColumn: CGFloat = 520

    /// Below this editor width there is no room for the cards next to the panel:
    /// the panel then takes the whole editor. At 840 the cards kept ~310 pt and the
    /// panel overlapped them in a 900 px window (QA 2026-12-10 G7).
    static let sideBySideEditorWidth: CGFloat = 48 + minimumWidth + minimumEditorColumn

    static func isSideBySide(editorWidth: CGFloat) -> Bool {
        editorWidth >= sideBySideEditorWidth
    }

    /// Width given to the panel inside an editor of `editorWidth`.
    static func width(editorWidth: CGFloat) -> CGFloat {
        guard isSideBySide(editorWidth: editorWidth) else { return editorWidth }
        return min(540, max(minimumWidth, editorWidth * 0.42))
    }
}

/// The movie settings panel stacks its groups one under the other, each one folding
/// open or closed on its title (as in Lightroom). Which groups are open is remembered
/// as a comma-separated list of group keys.
enum MovieSettingsSections {
    /// Keys in the order the groups are stacked.
    static let order = ["basic", "source", "destinations", "logs"]

    /// Title of a group. The keys are older than the titles and stay as they are: they
    /// are what an install remembers.
    static func title(_ key: String) -> String {
        switch key {
        case "basic": return L("Copy & Verify")
        case "source": return L("Source")
        case "destinations": return L("Destinations")
        case "logs": return L("Logs & Reports")
        default: return key
        }
    }

    /// What a fresh install shows: the first group open.
    static let defaultStored = "basic"

    /// Horizontal inset of a group's content inside the panel, on each side.
    static let contentInset: CGFloat = 16

    static func openKeys(from stored: String) -> Set<String> {
        Set(stored.split(separator: ",").map(String.init).filter(order.contains))
    }

    static func isOpen(_ key: String, stored: String) -> Bool {
        openKeys(from: stored).contains(key)
    }

    /// Flips one group and returns the new stored value, keys kept in stacking order.
    static func toggling(_ key: String, in stored: String) -> String {
        var keys = openKeys(from: stored)
        if keys.contains(key) { keys.remove(key) } else if order.contains(key) { keys.insert(key) }
        return order.filter(keys.contains).joined(separator: ",")
    }

    /// Opens one group (a preset change shows its result), leaving the others as they are.
    static func opening(_ key: String, in stored: String) -> String {
        isOpen(key, stored: stored) ? stored : toggling(key, in: stored)
    }

    /// The width a group's rows may use: the panel minus the content inset on both sides.
    static func contentWidth(panelWidth: CGFloat) -> CGFloat {
        max(0, panelWidth - contentInset * 2)
    }
}
