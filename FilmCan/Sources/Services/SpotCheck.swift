import Foundation

// The spot check is ported from AlphaReplica (GPL-3.0, like FilmCan):
// `CopyEngine.spotPlan` / `spotWindow` in Sources/ReplicaEngine/CopyEngine.swift.

/// One piece of a source file hashed while it was copied, read again after the copy.
struct SpotWindow: Sendable, Equatable {
    let offset: Int64
    let length: Int
    /// xxh128 (hex) of the bytes as first read.
    let hash: String
}

/// Fast mode reads a few 1 MiB pieces of every source file a second time: a failing
/// card can return wrong data without an error, and only a second read shows it.
enum SpotCheck {
    static let window = 1 << 20

    /// Same path and size give the same windows, so a resumed run checks the same ones.
    static func seed(name: String, size: Int64) -> String { "\(name)|\(size)" }

    /// Every piece of a file this small is read again: Fast then reads it in full twice.
    static func readsAll(size: Int64) -> Bool { size <= 2 * Int64(window) }

    /// Window offsets of a `size`-byte file: the first window (headers) always, one
    /// more, and one more per 512 MiB, at most 64; picked from `seed`. Sorted.
    static func plan(size: Int64, seed: String, window: Int = window) -> [Int64] {
        guard size > 0, window > 0 else { return [] }
        let w = UInt64(window)
        let count = (UInt64(size) + w - 1) / w
        let want = min(count, min(64, 2 + UInt64(size) / (512 << 20)))
        var rng = UInt64(14_695_981_039_346_656_037)
        for b in seed.utf8 { rng = (rng ^ UInt64(b)) &* 1_099_511_628_211 }
        if rng == 0 { rng = 1 }   // xorshift never leaves 0
        var picked: Set<UInt64> = [0]
        while UInt64(picked.count) < want {
            rng ^= rng << 13; rng ^= rng >> 7; rng ^= rng << 17
            picked.insert(rng % count)
        }
        return picked.map { Int64($0 * w) }.sorted()
    }

    static func length(of offset: Int64, size: Int64, window: Int = window) -> Int {
        Int(max(0, min(Int64(window), size - offset)))
    }

    static func hash(_ bytes: Data) -> Data? {
        guard let h = XXH128StreamingHasher() else { return nil }
        h.update(data: bytes)
        return h.finalize()
    }
}

/// Hashes the planned windows out of the chunks the copy already reads (no extra
/// read). Chunks must arrive in order; a window may span two chunks.
final class SpotSampler {
    private let plan: [Int64]
    private let size: Int64
    private let window: Int
    private var next = 0
    private var current: XXH128StreamingHasher?
    private(set) var windows: [SpotWindow] = []

    init(plan: [Int64], size: Int64, window: Int = SpotCheck.window) {
        self.plan = plan
        self.size = size
        self.window = window
    }

    func feed(offset: Int64, chunk: Data) {
        let end = offset + Int64(chunk.count)
        while next < plan.count {
            let start = plan[next]
            let len = Int64(SpotCheck.length(of: start, size: size, window: window))
            if start >= end { return }
            let from = max(start, offset), to = min(start + len, end)
            if to > from {
                if current == nil { current = XXH128StreamingHasher() }
                let base = chunk.startIndex
                current?.update(data: chunk[(base + Int(from - offset))..<(base + Int(to - offset))])
            }
            guard start + len <= end else { return }
            if let h = current?.finalize() {
                windows.append(SpotWindow(offset: start, length: Int(len), hash: h.hexString))
            }
            current = nil
            next += 1
        }
    }
}

/// Which card or folder sits at a source path.
struct SourceRootIdentity: Sendable, Equatable {
    let device: Int64
    /// Directory roots only, else 0.
    let inode: UInt64
    let volumeUUID: String?

    static func of(root: String) -> SourceRootIdentity? {
        var st = stat()
        guard stat(root, &st) == 0 else { return nil }
        return SourceRootIdentity(
            device: Int64(st.st_dev),
            inode: st.st_mode & S_IFMT == S_IFDIR ? UInt64(st.st_ino) : 0,
            volumeUUID: FanOutCopier.sourceVolumeUUID(root))
    }

    func isReplaced(by now: SourceRootIdentity) -> Bool {
        if let volumeUUID, let other = now.volumeUUID, volumeUUID != other { return true }
        if inode != now.inode { return true }
        return (volumeUUID == nil || now.volumeUUID == nil) && device != now.device
    }
}

/// Size and modification time of a source file, to tell a file that changed while it
/// was copied (not the card's fault) from a card that returns different data.
struct SourceFileStamp: Sendable, Equatable {
    let size: Int64
    let mtimeNanos: Int64

    static func of(fd: Int32) -> SourceFileStamp? {
        var st = stat()
        guard fstat(fd, &st) == 0 else { return nil }
        return SourceFileStamp(st)
    }

    /// Whole seconds, rounded down: the unit the checksum lists record.
    var mtimeSeconds: Int64 {
        let s = mtimeNanos / 1_000_000_000
        return mtimeNanos < s * 1_000_000_000 ? s - 1 : s
    }

    static func of(path: String) -> SourceFileStamp? {
        var st = stat()
        guard stat(path, &st) == 0 else { return nil }
        return SourceFileStamp(st)
    }

    private init(_ st: stat) {
        size = Int64(st.st_size)
        mtimeNanos = Int64(st.st_mtimespec.tv_sec) * 1_000_000_000 + Int64(st.st_mtimespec.tv_nsec)
    }
}
