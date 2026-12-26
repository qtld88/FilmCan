import SwiftUI

/// Destination capacity split into free / this backup / already used, shared by the
/// main window and Quick Copy so both draw the same bar with the same colours.
struct DriveCapacityInfo {
    let ratioToAvailable: Double?
    let hasTotal: Bool
    let usedRatio: Double
    /// Bytes of this job already verified on the drive (part of what the drive uses).
    let heldRatio: Double
    let backupRatio: Double
    let freeRatio: Double
    let usedPercent: Int
    let heldPercent: Int
    let backupPercent: Int
    let freePercent: Int
    let usedOtherBytes: Int64
    let heldBytes: Int64
    /// Part of `neededBytes` that fits, as drawn.
    let toCopyBytes: Int64
    /// What the run has to write there, also when it does not fit.
    let neededBytes: Int64
    let freeAfterBytes: Int64
    let usedColor: Color
    let freeColor: Color
    let heldColor: Color
    let backupSegmentColor: Color

    /// `requiredBytes`: what this run still has to write there. `heldBytes`: what the
    /// drive already holds of the job (a stopped run, a card the Catalog shows there).
    /// `treatBackupAsUsed`: the whole job is already there, `requiredBytes` included.
    init(requiredBytes: Int64, available: Int64?, total: Int64?,
         treatBackupAsUsed: Bool = false, heldBytes: Int64 = 0) {
        let totalBytes = total ?? 0
        let hasTotal = totalBytes > 0 && available != nil
        let availableBytes = available ?? 0
        let usedBytes = max(totalBytes - availableBytes, 0)
        let held = min(treatBackupAsUsed ? requiredBytes : max(heldBytes, 0), usedBytes)
        let stillNeeded = treatBackupAsUsed ? 0 : max(requiredBytes, 0)
        let toCopy = min(stillNeeded, max(availableBytes, 0))
        let usedOther = max(usedBytes - held, 0)
        let freeAfter = max(totalBytes - usedBytes - toCopy, 0)
        let ratioToAvailable = available.map { availableBytes -> Double in
            if stillNeeded <= 0 { return 0.0 }
            if availableBytes <= 0 { return Double.infinity }
            return Double(stillNeeded) / Double(availableBytes)
        }
        func ratio(_ v: Int64) -> Double { hasTotal ? Double(v) / Double(totalBytes) : 0 }
        self.ratioToAvailable = ratioToAvailable
        self.hasTotal = hasTotal
        usedRatio = ratio(usedOther)
        heldRatio = ratio(held)
        backupRatio = ratio(toCopy)
        freeRatio = ratio(freeAfter)
        usedPercent = Int(round(usedRatio * 100))
        heldPercent = Int(round(heldRatio * 100))
        backupPercent = Int(round(backupRatio * 100))
        freePercent = max(0, 100 - usedPercent - heldPercent - backupPercent)
        usedOtherBytes = usedOther
        self.heldBytes = held
        toCopyBytes = toCopy
        neededBytes = stillNeeded
        freeAfterBytes = freeAfter
        usedColor = FCCapacity.used
        freeColor = FCCapacity.free
        heldColor = FCCapacity.alreadyThere
        backupSegmentColor = FCCapacity.toCopyColor(
            ratioToAvailable: ratioToAvailable,
            backupFraction: backupRatio,
            alreadyStored: false
        )
    }

    var notEnoughSpace: Bool { ratioToAvailable.map { $0 > 1.0 } == true }
}

struct DriveCapacityBar: View {
    let info: DriveCapacityInfo
    let requiredBytes: Int64

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Rectangle()
                    .fill(FCCapacity.track)
                if info.hasTotal {
                    HStack(spacing: 0) {
                        // Same order as the main window's vertical bar read bottom to top.
                        Rectangle()
                            .fill(info.usedColor)
                            .frame(width: geo.size.width * info.usedRatio)
                        StripedFill(color: info.heldColor)
                            .frame(width: geo.size.width * info.heldRatio)
                        Rectangle()
                            .fill(info.backupSegmentColor)
                            .frame(width: geo.size.width * info.backupRatio)
                        Rectangle()
                            .fill(info.freeColor)
                            .frame(width: geo.size.width * info.freeRatio)
                    }
                    .animation(.easeInOut(duration: 0.5), value: requiredBytes)
                } else {
                    Rectangle()
                        .fill(info.backupSegmentColor)
                        .frame(width: geo.size.width * min(1.0, info.ratioToAvailable ?? 0))
                        .animation(.easeInOut(duration: 0.5), value: requiredBytes)
                }
            }
            .cornerRadius(4)
        }
        .frame(height: 12)
        .accessibilityElement()
        .accessibilityLabel("Drive space")
        .accessibilityValue(info.hasTotal
            ? LF("%@ percent used, %@ percent already there, %@ percent to copy, %@ percent free after", String(describing: info.usedPercent), String(describing: info.heldPercent), String(describing: info.backupPercent), String(describing: info.freePercent))
            : L("Capacity unknown"))
    }
}

/// Bytes of this job already on the drive: stripes (see `FCCapacity`).
struct StripedFill: View {
    let color: Color

    var body: some View {
        Canvas { context, size in
            FCCapacity.fillStripes(CGRect(origin: .zero, size: size), color: color, in: context)
        }
    }
}

/// Legend dot for "already there": a striped swatch, matching the bar.
struct StripedDot: View {
    let color: Color

    var body: some View {
        StripedFill(color: color).clipShape(Circle())
    }
}
