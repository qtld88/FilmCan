import SwiftUI

struct InlineFanOutProgress: View {
    let progress: DestProgress
    let showPill: Bool
    /// True when the run has more than one destination — used to explain that a
    /// resuming destination copies the rest in step with the others.
    var multiDestination: Bool = false

    private var copyFraction: Double {
        guard progress.bytesTotal > 0 else { return 0 }
        return Double(progress.bytesCompleted) / Double(progress.bytesTotal)
    }

    private var verifyFraction: Double {
        guard progress.verifyBytesTotal > 0 else { return 0 }
        return Double(progress.verifyBytesCompleted) / Double(progress.verifyBytesTotal)
    }

    /// Headline percent over copy AND verify work, so it keeps climbing through a
    /// long verify tail instead of sitting at 99% (a 43 GB file reads ~50% when its
    /// copy ends). Capped at 99% until the destination reports complete.
    static func percent(for progress: DestProgress) -> Int {
        if case .complete = progress.status { return 100 }
        let total = progress.bytesTotal + progress.verifyBytesTotal
        guard total > 0 else { return 0 }
        let done = progress.bytesCompleted + min(progress.verifyBytesCompleted, progress.verifyBytesTotal)
        let pct = Double(done) / Double(total) * 100
        return min(99, Int(pct.rounded(.towardZero)))
    }

    /// Percent label text. Blank during preparing (no bytes counted yet — a "0%"
    /// would read as stalled).
    private var percentText: String {
        if case .preparing = progress.status { return "—" }
        return "\(Self.percent(for: progress))%"
    }

    /// Copy for this dest is done but verification is still running (no copy to
    /// show alongside — e.g. the final file's verify pass).
    private var isVerifyOnly: Bool { progress.isVerifyOnly }

    // MARK: Formatting (stable: integer units, fixed-width pills)

    /// Whole GB (decimal, matching Finder); whole MB when the total is under 1 GB.
    private static func wholeGB(_ bytes: Int64) -> Int {
        Int((Double(max(bytes, 0)) / 1_000_000_000).rounded(.towardZero))
    }

    /// Once the copy is done the pill counts verified GB, so the verify tail
    /// visibly ticks forward every GB instead of sitting at "43 / 43 GB".
    static func bytesText(for progress: DestProgress) -> String {
        let done = progress.isVerifyOnly ? progress.verifyBytesCompleted : progress.bytesCompleted
        if progress.bytesTotal < 1_000_000_000 {
            let mb = { (b: Int64) in Int((Double(max(b, 0)) / 1_000_000).rounded(.towardZero)) }
            return "\(mb(done)) / \(mb(progress.bytesTotal)) MB"
        }
        return "\(wholeGB(done)) / \(wholeGB(progress.bytesTotal)) GB"
    }

    private var speedText: String {
        let s = progress.speedBytesPerSecond
        guard s > 0 else { return "—" }
        let mb = s / 1_000_000
        if mb < 1 { return String(format: "%.0f KB/s", s / 1_000) }
        if mb < 1000 { return String(format: "%.0f MB/s", mb) }
        return String(format: "%.1f GB/s", s / 1_000_000_000)
    }

    /// ETA straight from the engine, which already smooths it (sustained-rate
    /// EMA) and only changes the value every ~5s. No per-second countdown — a
    /// ticking clock would change the digits every second, which the engine
    /// throttle is specifically there to avoid.
    private var etaText: String {
        Self.etaLabel(eta: progress.estimatedTimeRemaining, status: progress.status)
    }

    /// Pure ETA label. While actively copying with no estimate yet (first seconds),
    /// shows "Estimating…" rather than a dash so the user knows a value is coming.
    static func etaLabel(eta: TimeInterval?, status: DestStatus) -> String {
        guard let eta, eta > 0 else {
            if case .active = status { return L("Estimating…") }
            return "—"
        }
        let secs = Int(eta.rounded())
        if secs < 60 { return LF("%@s left", String(describing: secs)) }
        if secs < 3600 { return String(format: L("%dm left"), (secs + 30) / 60) }
        return String(format: L("%dh %02dm left"), secs / 3600, (secs % 3600) / 60)
    }

    /// This destination already has every file (nothing to copy this run).
    private var isFullyUpToDate: Bool { Self.isFullyUpToDate(progress) }

    private static func isFullyUpToDate(_ progress: DestProgress) -> Bool {
        progress.filesSkipped > 0 && progress.filesTotal > 0
            && progress.filesSkipped >= progress.filesTotal
    }

    /// Resume indication. A fully-up-to-date destination has nothing to copy;
    /// otherwise some files are skipped and the rest are copying.
    static func skipText(for progress: DestProgress, multiDestination: Bool) -> String {
        let n = progress.filesSkipped
        if isFullyUpToDate(progress) {
            return LFPlural(n,
                            "Already backed up — %lld file here, nothing to copy",
                            "Already backed up — %lld files here, nothing to copy")
        }
        switch progress.status {
        case .complete, .failed:
            return LFPlural(n, "%lld file already here before this run", "%lld files already here before this run")
        case .pending, .preparing, .active: break
        }
        // While this destination is still waiting for its first needed file (no
        // current file yet), explain why; once it's actively copying, drop the note.
        let waiting = progress.currentFile.isEmpty
        if multiDestination && waiting {
            return LFPlural(n,
                            "Resuming — %lld file already here, copying the rest in step with the other destinations (the source is read once)",
                            "Resuming — %lld files already here, copying the rest in step with the other destinations (the source is read once)")
        }
        return LFPlural(n,
                        "Resuming — %lld file already here, copying the rest",
                        "Resuming — %lld files already here, copying the rest")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                FanOutProgressBar(copyFraction: copyFraction,
                                  verifyFraction: verifyFraction,
                                  status: progress.status)
                    .frame(maxWidth: .infinity)
                Text(percentText.loc)
                    .font(FCType.figure)
                    .foregroundColor(FilmCanTheme.textPrimary)
                    .monospacedDigit()
                    .frame(width: 44, alignment: .trailing)
                trailingBadge
            }
            if case .active = progress.status {
                pillsRow
                if isVerifyOnly {
                    HStack(spacing: 4) {
                        Image(systemName: "checkmark.shield")
                            .font(FCType.metaStrong)
                            .foregroundColor(FilmCanTheme.successText)
                        Text("Verifying…")
                            .font(FCType.metaStrong)
                            .foregroundColor(FilmCanTheme.textTertiary)
                    }
                }
            }
            if case .failed(let reason) = progress.status, reason != .userCancel {
                VStack(alignment: .leading, spacing: 2) {
                    if let nextStep = reason.nextStep {
                        Text(nextStep)
                            .font(FCType.metaStrong)
                            .foregroundColor(FilmCanTheme.textPrimary)
                    }
                    Text(reason.displayMessage)
                        .font(FCType.meta)
                        .foregroundColor(FilmCanTheme.textSecondary)
                        .textSelection(.enabled)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            if progress.filesSkipped > 0 {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.uturn.forward")
                        .font(FCType.metaStrong)
                        .foregroundColor(FilmCanTheme.textTertiary)
                    Text(Self.skipText(for: progress, multiDestination: multiDestination))
                        .font(FCType.metaStrong)
                        .foregroundColor(FilmCanTheme.textTertiary)
                }
            }
        }
    }

    /// Three fixed-width data pills below the bar. Widths are fixed so the row
    /// never reflows as digits change. Values come straight from the engine,
    /// which throttles speed/ETA changes to ~once every 5s.
    private var pillsRow: some View {
        HStack(spacing: 8) {
            pill(icon: isVerifyOnly ? "checkmark.shield" : "externaldrive",
                 text: Self.bytesText(for: progress), width: 104)
            pill(icon: "speedometer", text: speedText, width: 84)
            pill(icon: "clock", text: etaText, width: 96)
        }
    }

    private func pill(icon: String, text: String, width: CGFloat) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(FCType.metaStrong)
                .foregroundColor(FilmCanTheme.textTertiary)
            Text(text.loc)
                .font(FCType.metaStrong)
                .foregroundColor(FilmCanTheme.textSecondary)
                .monospacedDigit()
                .lineLimit(1)
        }
        .frame(width: width, alignment: .leading)
    }

    @ViewBuilder
    private var trailingBadge: some View {
        switch progress.status {
        case .complete:
            if isFullyUpToDate {
                badge(icon: "checkmark.circle", text: "Up to date", color: FilmCanTheme.successText)
            } else {
                badge(icon: "checkmark.circle.fill", text: "Complete", color: FilmCanTheme.successText)
            }
        case .pending:
            Text("Waiting…")
                .font(FCType.metaStrong)
                .foregroundColor(FilmCanTheme.textTertiary)
        case .preparing:
            HStack(spacing: 4) {
                ProgressView().progressViewStyle(.circular).controlSize(.mini)
                Text("Preparing…")
                    .font(FCType.metaStrong)
                    .foregroundColor(FilmCanTheme.textSecondary)
            }
        case .failed(let reason):
            let shown = Self.failureBadge(reason)
            badge(icon: shown.icon, text: shown.text, color: shown.color)
        case .active:
            EmptyView()
        }
    }

    static func failureBadge(_ reason: DestFailureReason) -> (icon: String, text: String, color: Color) {
        reason == .userCancel
            ? ("stop.circle.fill", "Stopped", FilmCanTheme.brandOrange)
            : ("exclamationmark.triangle.fill", "Failed", FilmCanTheme.dangerText)
    }

    private func badge(icon: String, text: String, color: Color) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon).font(FCType.metaStrong).foregroundColor(color)
            Text(text.loc).font(FCType.metaStrong).foregroundColor(color).lineLimit(1)
        }
    }
}
