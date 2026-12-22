import Foundation

/// Localized text for strings that reach the UI through a variable: model
/// labels, status lines, help popovers and notifications. Static SwiftUI labels
/// are localized by SwiftUI itself; this helper covers the rest.
func L(_ key: String) -> String {
    NSLocalizedString(key, comment: "")
}

/// Localized format string. The key is the English format (with %lld/%@
/// specifiers) and its translation lives in Localizable.strings.
func LF(_ format: String, _ args: CVarArg...) -> String {
    String(format: NSLocalizedString(format, comment: ""), arguments: args)
}

/// Localized count string. English selects the matching singular or plural
/// key; the localized table can map both keys to the same Chinese form.
func LFPlural(_ count: Int, _ singularKey: String, _ pluralKey: String, _ args: CVarArg...) -> String {
    let key = count == 1 ? singularKey : pluralKey
    return String(format: NSLocalizedString(key, comment: ""), arguments: [count as CVarArg] + args)
}

/// True when the app is being displayed in a Chinese localization. The app
/// itself chooses the localization (not the general system locale).
var isChineseLocalization: Bool {
    Bundle.main.preferredLocalizations.first?.hasPrefix("zh") == true
}

/// Display date format: keep the English UI's existing format, and use
/// yyyy/MM/dd for Chinese.
func localizedDateFormat(english: String, chinese: String) -> String {
    isChineseLocalization ? chinese : english
}

// MARK: - Joining punctuation

// English punctuation stays in the source; each Chinese form lives in
// Localizable.strings. These are used when a sentence or list is assembled
// from several localized fragments rather than stored as one string.

var sentenceSeparator: String {
    isChineseLocalization ? L("sentence_separator") : ". "
}

var clauseSeparator: String {
    isChineseLocalization ? L("clause_separator") : ", "
}

var listSeparator: String {
    isChineseLocalization ? L("list_separator") : ", "
}

var labelSeparator: String {
    isChineseLocalization ? L("label_separator") : ": "
}

extension String {
    /// Localized form of a runtime UI string. Do not use this for file names,
    /// paths, or names the user typed themselves; localize only the UI phrase
    /// that surrounds them.
    var loc: String { NSLocalizedString(self, comment: "") }
}
