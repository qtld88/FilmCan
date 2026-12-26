import Foundation

/// Which folders exist, from memory: a view drawn many times a second must not ask the disk,
/// and a share that stopped answering would freeze the window.
@MainActor
final class PathPresence: ObservableObject {
    enum Kind: Sendable { case missing, file, folder }

    static let shared = PathPresence()

    @Published private(set) var known: [String: Kind] = [:]
    private var asked: Set<String> = []
    private var reading = false
    private var again = false
    private let look: @Sendable (String) -> Kind
    private var observer: NSObjectProtocol?

    init(center: NotificationCenter = .default, look: @escaping @Sendable (String) -> Kind = PathPresence.onDisk) {
        self.look = look
        observer = center.addObserver(forName: .filmCanDriveListChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    /// nil until the disk has answered once.
    func kind(_ path: String) -> Kind? {
        if asked.insert(path).inserted { DispatchQueue.main.async { self.refresh() } }
        return known[path]
    }

    /// A folder not looked at yet counts as there: nothing is announced as new too early.
    func exists(_ path: String) -> Bool { kind(path) != .missing }

    /// Reads every path asked for since the last refresh again.
    func refresh() {
        // One read at a time: behind a silent drive, more would only pile up.
        guard !reading else { again = true; return }
        guard !asked.isEmpty else { return }
        reading = true
        again = false
        let paths = asked, look = look
        DispatchQueue.global(qos: .userInitiated).async {
            let fresh = Dictionary(uniqueKeysWithValues: paths.map { ($0, look($0)) })
            DispatchQueue.main.async { self.finish(fresh) }
        }
    }

    private func finish(_ fresh: [String: Kind]) {
        reading = false
        if fresh != known.filter({ fresh[$0.key] != nil }) { known.merge(fresh) { $1 } }
        if again || asked.contains(where: { known[$0] == nil }) { refresh() }
    }

    nonisolated static func onDisk(_ path: String) -> Kind {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) else { return .missing }
        return isDirectory.boolValue ? .folder : .file
    }
}
