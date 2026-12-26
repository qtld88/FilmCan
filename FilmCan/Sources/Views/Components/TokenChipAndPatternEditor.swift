import SwiftUI

/// Text fields sharing one row of name parts. A part goes in with a click (at the
/// cursor, or at the end of the last field used) or by dragging it onto a field.
struct TokenFields: View {
    struct Field {
        var title: String?
        let placeholder: String
        let text: Binding<String>
        /// What the text gives for this movie now, or what is missing to know it.
        var preview: String?
        /// Every name part this text can use, those without a chip included.
        var known: Set<String> = OrganizationTemplate.folderTokens
    }

    let fields: [Field]
    let tokens: [(token: String, description: String)]

    @FocusState private var focused: Int?
    @State private var lastUsed = 0
    @State private var dropTarget: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(fields.indices, id: \.self) { index in
                fieldView(index)
            }
            TokenFlowLayout(spacing: 6) {
                ForEach(tokens, id: \.token) { entry in
                    Button { insert(entry.token) } label: { TokenChip(text: entry.token) }
                        .buttonStyle(.plain)
                        .help(LF("%@ Click to insert, or drag it onto the field.", entry.description.loc))
                        .accessibilityLabel(LF("Insert %@", String(describing: entry.token)))
                        .accessibilityHint(entry.description.loc)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onChange(of: focused) { if let index = $0 { lastUsed = index } }
    }

    @ViewBuilder
    private func fieldView(_ index: Int) -> some View {
        let field = fields[index]
        VStack(alignment: .leading, spacing: 3) {
            if let title = field.title {
                Text(title.loc)
                    .font(FCType.meta)
                    .foregroundColor(FilmCanTheme.textSecondary)
            }
            TextField(field.placeholder.loc, text: field.text)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12, design: .monospaced))
                .focused($focused, equals: index)
                .accessibilityLabel(field.title?.loc ?? L("Name"))
                .onDrop(of: [.text], isTargeted: Binding(
                    get: { dropTarget == index },
                    set: { dropTarget = $0 ? index : (dropTarget == index ? nil : dropTarget) }
                )) { providers in drop(providers, into: index) }
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(dropTarget == index ? Color.accentColor : Color.clear, lineWidth: 1)
                )
            if let unknown = OrganizationTemplate.unknownTokensMessage(in: field.text.wrappedValue, known: field.known) {
                Label(unknown, systemImage: "exclamationmark.triangle")
                    .font(FCType.meta)
                    .foregroundColor(FilmCanTheme.brandYellow)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let preview = field.preview {
                Text(preview)
                    .font(FCType.meta)
                    .foregroundColor(FilmCanTheme.textSecondary)
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .help(preview)
            }
        }
    }

    private func insert(_ token: String) {
        // A field being edited takes the part at its cursor.
        if focused != nil, let editor = NSApp.keyWindow?.firstResponder as? NSTextView {
            editor.insertText(token, replacementRange: editor.selectedRange())
        } else if fields.indices.contains(lastUsed) {
            fields[lastUsed].text.wrappedValue += token
        }
    }

    private func drop(_ providers: [NSItemProvider], into index: Int) -> Bool {
        guard let provider = providers.first(where: { $0.canLoadObject(ofClass: NSString.self) }) else { return false }
        _ = provider.loadObject(ofClass: NSString.self) { object, _ in
            guard let token = object as? String else { return }
            DispatchQueue.main.async {
                guard fields.indices.contains(index) else { return }
                fields[index].text.wrappedValue += token
                lastUsed = index
            }
        }
        return true
    }
}

struct TokenChip: View {
    let text: String

    var body: some View {
        Text(text.loc)
            .font(.caption)
            .textSelection(.disabled)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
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

struct PatternEditor: View {
    let title: String
    let placeholder: String
    @Binding var patterns: [String]
    var showsTitle: Bool = true
    /// Set for rules that act at once: what is typed waits here for Apply or Return.
    var draft: Binding<String?>? = nil
    @State private var editorText: String = ""
    @State private var lineBreaks = 0
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if showsTitle {
                Text(title.loc)
                    .font(.subheadline)
            }
            ZStack(alignment: .topLeading) {
                TextEditor(text: $editorText)
                .font(.system(.body, design: .monospaced))
                .darkEditor()
                .frame(minHeight: 56)
                .focused($isFocused)
                .onChange(of: editorText) { newValue in
                    let newPatterns = splitPatterns(newValue)
                    guard let draft else {
                        if newPatterns != patterns { patterns = newPatterns }
                        return
                    }
                    let lines = newValue.filter(\.isNewline).count
                    let typedReturn = isFocused && lines > lineBreaks
                    lineBreaks = lines
                    draft.wrappedValue = newPatterns == patterns ? nil : newValue
                    if typedReturn { apply() }
                }

                if editorText.isEmpty {
                    Text(placeholder.loc)
                        .font(.system(.body, design: .monospaced))
                        .foregroundColor(Color(nsColor: .tertiaryLabelColor))
                        .padding(.top, 8)
                        .padding(.leading, 6)
                        .allowsHitTesting(false)
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(Color(nsColor: .separatorColor))
            )
            HStack(spacing: 8) {
                Text("One pattern per line")
                    .font(.caption)
                    .foregroundColor(.secondary)
                if draft?.wrappedValue != nil {
                    Spacer()
                    Text("Not applied yet")
                        .font(.caption)
                        .foregroundColor(FilmCanTheme.brandYellow)
                    Button("Apply", action: apply)
                        .controlSize(.small)
                        .help("Adds the drives that match. The Return key does the same.")
                }
            }
        }
        .onAppear {
            editorText = draft?.wrappedValue ?? patterns.joined(separator: "\n")
            lineBreaks = editorText.filter(\.isNewline).count
        }
        .onChange(of: patterns) { newValue in
            guard !isFocused, draft?.wrappedValue == nil else { return }
            let joined = newValue.joined(separator: "\n")
            if editorText != joined {
                editorText = joined
            }
        }
    }

    private func apply() {
        let typed = splitPatterns(editorText)
        draft?.wrappedValue = nil
        if typed != patterns { patterns = typed }
    }

    private func splitPatterns(_ text: String) -> [String] {
        text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }
}

extension View {
    /// The text view under a TextEditor paints the system's own background: white when the
    /// Mac forces the light look, under the app's near-white text. Ours shows instead.
    func darkEditor() -> some View {
        scrollContentBackground(.hidden).foregroundColor(FilmCanTheme.textPrimary)
    }
}
