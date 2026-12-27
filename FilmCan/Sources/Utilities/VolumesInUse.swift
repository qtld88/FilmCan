import Foundation
import Combine
import DiskArbitration
import AppKit

/// Volumes a running copy reads or writes. Refcounted per volume root (`/Volumes/X`).
/// Lock-protected, not main-actor: the DiskArbitration approval callback reads it
/// synchronously on its own queue.
final class VolumesInUse: ObservableObject, @unchecked Sendable {
    static let shared = VolumesInUse()

    private let lock = NSLock()
    private var counts: [String: Int] = [:]
    private var leases: [UUID: [String]] = [:]
    /// Per lease, the other volumes of the same disks: ejecting one takes them all.
    private var neighbours: [UUID: Set<String>] = [:]
    /// Leases of a report: no copy runs there any more.
    private var reports: Set<UUID> = []

    /// `/Volumes/X` for any path on a mounted external/network volume; nil for the boot disk.
    static func volumeRoot(for path: String) -> String? {
        let components = URL(fileURLWithPath: path).standardizedFileURL.pathComponents
        guard components.count >= 3, components[1] == "Volumes" else { return nil }
        return "/Volumes/\(components[2])"
    }

    /// A network share has no disk to eject. Reads the mount table kept in memory: a share
    /// that stopped answering cannot block this.
    static func isNetworkShare(_ path: String, mounts: () -> [(root: String, isLocal: Bool)] = mountTable) -> Bool {
        guard let root = volumeRoot(for: path) else { return false }
        return mounts().contains { $0.root == root && !$0.isLocal }
    }

    static func mountTable() -> [(root: String, isLocal: Bool)] {
        let count = getfsstat(nil, 0, MNT_NOWAIT)
        guard count > 0 else { return [] }
        var table = Array<statfs>(repeating: statfs(), count: Int(count))
        let read = getfsstat(&table, Int32(MemoryLayout<statfs>.stride * table.count), MNT_NOWAIT)
        return table.prefix(max(0, Int(read))).map { entry in
            let root = withUnsafePointer(to: entry.f_mntonname) {
                $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXPATHLEN)) { String(cString: $0) }
            }
            return (root, entry.f_flags & UInt32(MNT_LOCAL) != 0)
        }
    }

    func acquire(paths: [String], forReport: Bool = false) -> UUID {
        let roots = Array(Set(paths.compactMap(Self.volumeRoot(for:))))
        let token = UUID()
        lock.lock()
        leases[token] = roots
        if forReport { reports.insert(token) }
        for root in roots { counts[root, default: 0] += 1 }
        lock.unlock()
        notifyChange()
        if !roots.isEmpty {
            DispatchQueue.global(qos: .utility).async { [weak self] in
                let others = Set(roots.flatMap { DriveEjector.volumesOnSameDisk(as: $0) }).subtracting(roots)
                guard let self, !others.isEmpty else { return }
                self.lock.withLock { if self.leases[token] != nil { self.neighbours[token] = others } }
                self.notifyChange()
            }
        }
        return token
    }

    func release(_ token: UUID) {
        lock.lock()
        let roots = leases.removeValue(forKey: token) ?? []
        neighbours[token] = nil
        reports.remove(token)
        for root in roots {
            let left = (counts[root] ?? 1) - 1
            counts[root] = left > 0 ? left : nil
        }
        lock.unlock()
        notifyChange()
    }

    func isBusy(path: String) -> Bool {
        guard let root = Self.volumeRoot(for: path) else { return false }
        lock.lock(); defer { lock.unlock() }
        return counts[root] != nil
    }

    /// Busy itself, or on the same disk as a busy volume.
    func blocksEject(path: String) -> Bool {
        guard let root = Self.volumeRoot(for: path) else { return false }
        lock.lock(); defer { lock.unlock() }
        return counts[root] != nil || neighbours.values.contains { $0.contains(root) }
    }

    /// Held, and only by a report that is still being written.
    func isOnlyWritingReport(path: String) -> Bool {
        guard let root = Self.volumeRoot(for: path) else { return false }
        lock.lock(); defer { lock.unlock() }
        let holders = leases.filter { $0.value.contains(root) || neighbours[$0.key]?.contains(root) == true }.map(\.key)
        return !holders.isEmpty && reports.isSuperset(of: holders)
    }

    var busyRoots: [String] {
        lock.lock(); defer { lock.unlock() }
        return Array(counts.keys)
    }

    private func notifyChange() {
        DispatchQueue.main.async { self.objectWillChange.send() }
    }
}

/// Refuses Finder (and any other app's) unmount of a volume a copy is using.
/// Finder's Force Eject is not covered.
enum FinderEjectGuard {
    static let busyMessage = L("FilmCan is copying to or from this drive. Stop the copy first.")
    static let reportMessage = L("The copy is finished, but FilmCan is still writing its report from this drive. To eject now, use the eject button in FilmCan.")

    /// Why `path` cannot be ejected.
    static func reason(for path: String) -> String {
        VolumesInUse.shared.isOnlyWritingReport(path: path) ? reportMessage : busyMessage
    }

    private static var session: DASession?
    private static let queue = DispatchQueue(label: "com.filmcan.app.eject-guard")

    static func start() {
        guard session == nil, let newSession = DASessionCreate(kCFAllocatorDefault) else { return }
        DARegisterDiskUnmountApprovalCallback(newSession, nil, approval, nil)
        DASessionSetDispatchQueue(newSession, queue)
        session = newSession
    }

    private static let approval: DADiskUnmountApprovalCallback = { disk, _ in
        guard let root = busyRoot(of: disk) else { return nil }
        let dissenter = DADissenterCreate(kCFAllocatorDefault, DAReturn(kDAReturnBusy), reason(for: root) as CFString)
        return Unmanaged.passRetained(dissenter)
    }

    /// The volume that keeps `disk` from being ejected; one being copied comes before a report.
    private static func busyRoot(of disk: DADisk) -> String? {
        let busy = VolumesInUse.shared.busyRoots
        guard !busy.isEmpty else { return nil }
        let description = DADiskCopyDescription(disk) as? [CFString: Any]
        if let url = description?[kDADiskDescriptionVolumePathKey] as? URL {
            return VolumesInUse.shared.isBusy(path: url.path) ? url.path : nil
        }
        // Whole-disk unmount (no volume path): busy if any busy volume lives on it.
        guard let session, let bsdName = bsdName(disk) else { return nil }
        let onDisk = busy.filter { root in
            guard let volumeDisk = DADiskCreateFromVolumePath(
                      kCFAllocatorDefault, session, URL(fileURLWithPath: root) as CFURL),
                  let whole = DADiskCopyWholeDisk(volumeDisk) else { return false }
            return self.bsdName(whole) == bsdName || self.bsdName(volumeDisk) == bsdName
        }
        return onDisk.first { !VolumesInUse.shared.isOnlyWritingReport(path: $0) } ?? onDisk.first
    }

    private static func bsdName(_ disk: DADisk) -> String? {
        DADiskGetBSDName(disk).map { String(cString: $0) }
    }
}

/// The app-side eject: refuses while a copy uses the drive, warns on an unsealed
/// card (sources), then unmounts and ejects the whole device.
@MainActor
enum VolumeEjectFlow {
    enum Outcome {
        case ejected, cancelled
        case failed(String)
    }

    /// The cards on `roots` that are not sealed as backed up, in the order given.
    static func unsealedCards(among cards: [String], on roots: [String], requiring: [String] = [],
                              volumeRoot: (String) -> String? = { VolumesInUse.volumeRoot(for: $0) }) async -> [String] {
        await unsealedStates(among: cards, on: roots, requiring: requiring, volumeRoot: volumeRoot).map(\.card)
    }

    private static func unsealedStates(
        among cards: [String], on roots: [String], requiring: [String],
        volumeRoot: (String) -> String? = { VolumesInUse.volumeRoot(for: $0) }
    ) async -> [(card: String, state: SealState)] {
        var unsealed: [(card: String, state: SealState)] = []
        for card in cards where volumeRoot(card).map(roots.contains) ?? false {
            let state = await CardSealService.evaluate(source: URL(fileURLWithPath: card),
                                                       requiring: requiring)
            if state != .sealed { unsealed.append((card, state)) }
        }
        return unsealed
    }

    static func unsealedMessage(_ unsealed: [String], listed: Int,
                                leftOut: [String: Int] = [:],
                                elsewhere: [String: (on: String, missing: String)] = [:]) -> (title: String, text: String) {
        let names = unsealed.map { "“\(($0 as NSString).lastPathComponent)”" }.joined(separator: listSeparator)
        let filtered = unsealed.compactMap { card -> String? in
            guard let count = leftOut[card] else { return nil }
            return LFPlural(count, "The filters left %lld file of “%@” out of the backup.",
                            "The filters left %lld files of “%@” out of the backup.",
                            (card as NSString).lastPathComponent)
        }
        let apart = unsealed.compactMap { card -> String? in
            guard let drives = elsewhere[card] else { return nil }
            return LF("%@ is backed up on %@, not on %@.",
                      (card as NSString).lastPathComponent, drives.on, drives.missing)
        }
        func said(_ text: String) -> String { (apart + filtered + [text]).joined(separator: " ") }
        guard listed > 1 else {
            return (L("This card isn't backed up and verified"),
                    said(LF("FilmCan hasn't verified a complete backup of %@, or its contents changed since the last backup. Eject anyway?", String(describing: names))))
        }
        return (L("Not everything on this drive is backed up and verified"),
                said(LF("FilmCan hasn't verified a complete backup of %@, or the contents changed since the last backup. Eject anyway?", String(describing: names))))
    }

    /// A sheet, not a modal loop: the copies that run meanwhile keep going.
    private static func confirm(_ title: String, _ text: String, button: String) async -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = text
        alert.addButton(withTitle: button)
        alert.addButton(withTitle: L("Cancel"))
        guard let window = NSApp.keyWindow ?? NSApp.mainWindow ?? MainWindowTarget.frontmost else {
            return alert.runModal() == .alertFirstButtonReturn
        }
        return await alert.beginSheetModal(for: window) == .alertFirstButtonReturn
    }

    /// `cards`: every source listed next to this one. Ejecting takes the whole disk, so
    /// each of them on it must be backed up.
    static func eject(path: String, cards: [String] = [],
                      requiring: [String] = []) async -> Outcome {
        guard let root = VolumesInUse.volumeRoot(for: path) else {
            return .failed(L("This isn't on an ejectable volume."))
        }
        let others = await Task.detached { DriveEjector.volumesOnSameDisk(as: root) }.value.filter { $0 != root }
        let roots = [root] + others
        func held() -> [String] { roots.filter(VolumesInUse.shared.isBusy(path:)) }
        if !held().isEmpty {
            guard held().allSatisfy(VolumesInUse.shared.isOnlyWritingReport(path:)) else {
                return .failed(FinderEjectGuard.busyMessage)
            }
            guard await confirm(L("The report of this backup is still being written"),
                                L("The copy itself is finished. Eject now: FilmCan ends the report without its remaining pictures, which takes a few seconds."),
                                button: L("Eject")) else { return .cancelled }
            ReportJobs.shared.finishWithoutPictures(on: roots)
            for _ in 0..<150 where !held().isEmpty { try? await Task.sleep(nanoseconds: 200_000_000) }
            guard held().isEmpty else { return .failed(FinderEjectGuard.reason(for: held().first ?? root)) }
        }
        let onDisk = cards.filter { VolumesInUse.volumeRoot(for: $0).map(roots.contains) ?? false }
        let unsealed = await unsealedStates(among: onDisk, on: roots, requiring: requiring)
        if !unsealed.isEmpty {
            var leftOut: [String: Int] = [:]
            for case let (card, .partial(count)) in unsealed { leftOut[card] = count }
            let states = unsealed
            let elsewhere = await Task.detached {
                var out: [String: (on: String, missing: String)] = [:]
                for case let (card, .elsewhere(on, missing)) in states {
                    out[card] = CardSealService.driveLists(on: on, missing: missing)
                }
                return out
            }.value
            let message = unsealedMessage(unsealed.map(\.card), listed: onDisk.count, leftOut: leftOut,
                                          elsewhere: elsewhere)
            guard await confirm(message.title, message.text, button: L("Eject Anyway")) else { return .cancelled }
        }
        if !others.isEmpty {
            let names = others.map { "“\(($0 as NSString).lastPathComponent)”" }.joined(separator: listSeparator)
            guard await confirm(L("Eject the whole disk?"),
                                LF("“%@” shares its disk with %@. They are ejected together.", String(describing: (root as NSString).lastPathComponent), String(describing: names)),
                                button: L("Eject All")) else { return .cancelled }
        }
        // A copy may have started while a question was on screen.
        if let busy = held().first { return .failed(FinderEjectGuard.reason(for: busy)) }
        switch await DriveEjector.eject(volumeURL: URL(fileURLWithPath: root)) {
        case .success:
            return .ejected
        case .failure(let error):
            DebugLog.warn("Eject failed for \(root): \(error)")
            return .failed(error.errorDescription ?? L("The drive couldn't be ejected."))
        }
    }
}
