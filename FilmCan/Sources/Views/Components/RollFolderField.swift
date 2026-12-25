import SwiftUI

/// Editable roll folder name of a generic-named card (Untitled -> Untitled_01).
/// Commits after a pause in typing, on Return, when focus leaves and on Run; an empty
/// value means "keep the card's own name" and waits for Return or focus leaving.
struct RollFolderField: View {
    let value: String
    let onCommit: (String) -> Void
    @State private var draft: String = ""
    @State private var id = UUID()
    @State private var committed = 0
    @State private var committedWhileTyping = false
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 6) {
            Text("Roll folder")
                .font(FCType.meta)
                .foregroundColor(FilmCanTheme.textSecondary)
            TextField("Card name", text: $draft)
                .textFieldStyle(.roundedBorder)
                .font(FCType.meta)
                .frame(maxWidth: 160)
                .focused($focused)
                .onSubmit { commitNow(evenUnchanged: true) }
                .onChange(of: draft) { newDraft in
                    if focused, RollNameDrafts.shouldClear(newDraft, committedWhileTyping: committedWhileTyping) {
                        RollNameDrafts.cancel(id)
                        committedWhileTyping = false
                        onCommit("")
                        return
                    }
                    guard focused, RollNameDrafts.shouldCommit(newDraft, value: value) else {
                        RollNameDrafts.cancel(id)
                        return
                    }
                    RollNameDrafts.schedule(id) {
                        committedWhileTyping = true
                        onCommit(newDraft)
                    }
                }
                .onChange(of: focused) { isFocused in
                    if !isFocused { commitNow(evenUnchanged: false) }
                }
        }
        .onAppear { draft = value }
        .onDisappear { RollNameDrafts.flush(id) }
        .onChange(of: value) { newValue in
            if !focused { draft = newValue }
        }
        // The name as it was cleaned, once the field is left.
        .onChange(of: committed) { _ in
            if !focused { draft = value }
        }
    }

    /// Return also confirms a name left as it is.
    private func commitNow(evenUnchanged: Bool) {
        RollNameDrafts.cancel(id)
        committedWhileTyping = false
        if evenUnchanged || draft != value { onCommit(draft) }
        committed += 1
    }
}

/// Roll names still being typed. A click on Run does not take focus from a text field,
/// so Run takes them from here.
@MainActor
enum RollNameDrafts {
    private static var pending: [UUID: () -> Void] = [:]
    private static var timers: [UUID: Task<Void, Never>] = [:]

    /// A pause in typing had committed part of a name that is now erased: back to the
    /// card's own name, as an empty field and Return do.
    nonisolated static func shouldClear(_ draft: String, committedWhileTyping: Bool) -> Bool {
        committedWhileTyping && draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    nonisolated static func shouldCommit(_ draft: String, value: String) -> Bool {
        let typed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        return !typed.isEmpty && typed != value
    }

    /// Runs `commit` after 250 ms without another one for this field, or at the next flush.
    static func schedule(_ id: UUID, commit: @escaping () -> Void) {
        cancel(id)
        pending[id] = commit
        timers[id] = Task {
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard !Task.isCancelled else { return }
            flush(id)
        }
    }

    static func cancel(_ id: UUID) {
        timers.removeValue(forKey: id)?.cancel()
        pending[id] = nil
    }

    /// Commits now what one field, or every field, still holds.
    static func flush(_ id: UUID? = nil) {
        for key in id.map({ [$0] }) ?? Array(pending.keys) {
            let commit = pending[key]
            cancel(key)
            commit?()
        }
    }
}
