import SwiftUI

/// Shared layout constants for Options UI components.
enum OptionsLayout {
    static let iconWidth: CGFloat = 32
    static let spacing: CGFloat = 20
    static let toggleWidth: CGFloat = 60
    static let menuWidth: CGFloat = 140
    static let menuMinWidth: CGFloat = 120
    static let textWidth: CGFloat = 320
    static let basicTextWidth: CGFloat = 268
}

/// Resolves the effective text width for an options row, accounting for available space
/// and reserved room for icon, toggle, and spacing.
func optionsResolvedTextWidth(_ base: CGFloat, availableWidth: CGFloat) -> CGFloat {
    guard availableWidth > 0 else { return base }
    let minWidth: CGFloat = 180
    // Leave room for the narrowest menu, not just a switch: a row with a menu must fit
    // too (the movie settings panel is narrow enough for that to matter).
    let reserved = OptionsLayout.iconWidth + max(OptionsLayout.toggleWidth, OptionsLayout.menuMinWidth)
        + OptionsLayout.spacing * 2 + 24
    let maxForText = max(minWidth, availableWidth - reserved)
    return min(base, maxForText)
}

/// Resolves the effective menu width for an options row, accounting for available space,
/// the resolved text width, and reserved room for icon and spacing.
func optionsResolvedMenuWidth(_ base: CGFloat, textWidth: CGFloat, availableWidth: CGFloat) -> CGFloat {
    guard availableWidth > 0 else { return base }
    let minWidth = OptionsLayout.menuMinWidth
    let reserved = OptionsLayout.iconWidth + OptionsLayout.spacing * 2 + textWidth + 16
    let maxForMenu = max(minWidth, availableWidth - reserved)
    return min(base, maxForMenu)
}

/// One settings row: icon, title with its help, then the control. Every group of the
/// movie settings uses it, so the controls line up in one column.
struct OptionsControlRow<Control: View>: View {
    let icon: String
    let title: String
    var subtitle: String = ""
    var info: InfoPopoverContent?
    let availableWidth: CGFloat
    @ViewBuilder let control: () -> Control

    var body: some View {
        HStack(spacing: OptionsLayout.spacing) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundColor(FilmCanTheme.textSecondary)
                .frame(width: OptionsLayout.iconWidth)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(title.loc)
                        .font(FCType.itemTitle)
                        .foregroundColor(FilmCanTheme.textPrimary)
                    if let info { InfoPopoverButton(content: info) }
                }
                if !subtitle.isEmpty {
                    Text(subtitle.loc)
                        .font(FCType.meta)
                        .foregroundColor(FilmCanTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(width: optionsResolvedTextWidth(OptionsLayout.basicTextWidth, availableWidth: availableWidth),
                   alignment: .leading)
            control()
        }
    }
}

/// A settings row whose control is a checkbox (or a switch).
struct OptionsToggleRow: View {
    let icon: String
    let title: String
    var subtitle: String = ""
    @Binding var isOn: Bool
    var isSwitch = false
    var info: InfoPopoverContent?
    let availableWidth: CGFloat

    var body: some View {
        OptionsControlRow(icon: icon, title: title, subtitle: subtitle, info: info, availableWidth: availableWidth) {
            Group {
                if isSwitch {
                    Toggle(title.loc, isOn: $isOn).toggleStyle(.switch)
                } else {
                    Toggle(title.loc, isOn: $isOn).toggleStyle(.checkbox)
                }
            }
            .labelsHidden()
            .controlSize(.small)
            .scaleEffect(0.8)
            .tint(FilmCanTheme.toggleTint)
            .frame(width: OptionsLayout.toggleWidth, alignment: .leading)
        }
    }
}

/// Title of a set of rows inside a group.
struct OptionsSectionTitle: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text.loc)
            .font(FCType.metaStrong)
            .foregroundColor(FilmCanTheme.textTertiary)
            .padding(.top, 6)
            .accessibilityAddTraits(.isHeader)
    }
}

extension View {
    /// Lines a detail up under the title of the row it belongs to.
    func optionsIndented() -> some View {
        padding(.leading, OptionsLayout.iconWidth + OptionsLayout.spacing)
    }
}

/// The face of a menu in a settings row.
struct OptionsMenuLabel: View {
    let text: String
    var width: CGFloat = OptionsLayout.menuWidth + 60
    let availableWidth: CGFloat

    var body: some View {
        HStack(spacing: 6) {
            Text(text.loc).lineLimit(1)
            Image(systemName: "chevron.down").font(.caption)
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 10)
        .background(FilmCanTheme.card)
        .cornerRadius(6)
        .frame(width: optionsResolvedMenuWidth(
            width,
            textWidth: optionsResolvedTextWidth(OptionsLayout.basicTextWidth, availableWidth: availableWidth),
            availableWidth: availableWidth), alignment: .leading)
    }
}

/// A whole number that can be typed as well as stepped.
struct OptionsNumberField: View {
    let title: String
    @Binding var value: Int
    let range: ClosedRange<Int>

    private var clamped: Binding<Int> {
        Binding(get: { value }, set: { value = min(range.upperBound, max(range.lowerBound, $0)) })
    }

    var body: some View {
        HStack(spacing: 6) {
            Text(title.loc).foregroundColor(FilmCanTheme.textSecondary).frame(width: 84, alignment: .leading)
            TextField(title.loc, value: clamped, format: .number.grouping(.never))
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.trailing)
                .labelsHidden()
                .frame(width: 52)
            Stepper(title.loc, value: clamped, in: range).labelsHidden()
        }
        .fixedSize()
    }
}
