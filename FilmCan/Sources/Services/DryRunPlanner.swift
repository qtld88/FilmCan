import Foundation

actor DryRunPlanner {
    func plan(sourcePaths: [String], destinations: [DestWriter.Config], preset: OrganizationPreset? = nil) async throws -> DryRunReport {
        guard !sourcePaths.isEmpty else {
            return DryRunReport(
                sourceName: L("(empty)"), destinations: [], timestamp: Date(),
                totalBytes: 0, totalFiles: 0,
                memoryPeakBytes: 0, ringCapBytesPerDest: 0, chunkBytes: 0,
                blockingErrors: [L("No source paths provided")], warnings: [])
        }

        let fm = FileManager.default
        var totalBytes: Int64 = 0
        var totalFiles = 0
        var warnings: [String] = []
        var blockingErrors: [String] = []

        for sourcePath in sourcePaths {
            guard fm.fileExists(atPath: sourcePath) else {
                blockingErrors.append(LF("Source not found: %@", String(describing: sourcePath)))
                continue
            }
        }

        let enumResult = await FileEnumerator.enumerateFiles(sources: sourcePaths, preset: preset)
        let entries = enumResult.entries
        for path in enumResult.unreadable {
            warnings.append(LF(LeftOutItem.isLink(path) ? "Not copied: %@" : "Could not read: %@", path))
        }
        totalBytes = entries.reduce(Int64(0)) { $0 + $1.allocatedSize }
        totalFiles = entries.count
        let plannedRelPaths = entries.map { $0.relativePath }

        guard !destinations.isEmpty else {
            return DryRunReport(
                sourceName: sourcePaths.first ?? "", destinations: [], timestamp: Date(),
                totalBytes: totalBytes, totalFiles: totalFiles,
                plannedRelPaths: plannedRelPaths,
                memoryPeakBytes: 0, ringCapBytesPerDest: 0, chunkBytes: 0,
                blockingErrors: blockingErrors + [L("No destinations configured")], warnings: warnings)
        }

        let physRam = ProcessInfo.processInfo.physicalMemory
        let ringCap = Constants.ringCapBytesPerDest(physRamBytes: physRam)

        let destInfos = destinations.map { DriveSpeedClassifier.info(for: $0.destPath) }
        let slowest = DriveSpeedClassifier.slowestDestClass(destInfos)
        let chunkSz = Constants.chunkBytes(forSlowestDest: slowest)
        let memoryPeak = UInt64(ringCap) + UInt64(chunkSz) * 4 + 1024 * 1024

        var destReports: [DryRunReport.DestReport] = []

        for dest in destinations {
            let info = DriveSpeedClassifier.info(for: dest.destPath)
            let speed = DriveSpeedClassifier.expectedSpeedMBps(info)
            let fsync = DriveSpeedClassifier.requiresFullFsync(info)
            let cls = DriveSpeedClassifier.slowestDestClass([info])

            let classLabel: String
            switch cls {
            case .nvmeLocal: classLabel = "NVMe"
            case .ssdLocal: classLabel = "SSD"
            case .hdd: classLabel = "HDD"
            case .exfat: classLabel = "exFAT"
            case .network: classLabel = L("Network")
            case .unknown: classLabel = L("Unknown")
            }

            let freeBytes = DriveUtilities.liveAvailableBytes(for: dest.destPath) ?? 0

            if freeBytes == 0 {
                blockingErrors.append(LF("Destination unreachable or not mounted: %@", String(describing: dest.displayName)))
            } else {
                let required = Int64(Double(totalBytes) * Constants.freeSpaceHeadroomMultiplier)
                if freeBytes < required {
                    blockingErrors.append(LF("%@: only %@ free, needs %@", String(describing: dest.displayName), String(describing: ByteCountFormatter.string(fromByteCount: freeBytes, countStyle: .file)), String(describing: ByteCountFormatter.string(fromByteCount: required, countStyle: .file))))
                }
            }

            if info.isExFAT {
                warnings.append(LF("%@: exFAT volume — F_FULLFSYNC will be used. Data loss risk on unsafe eject.", String(describing: dest.displayName)))
            }

            let chunkSzDest = Constants.chunkBytes(forSlowestDest: cls)
            let txSec = speed > 0 ? Double(totalBytes) / (speed * 1_000_000) : 0
            let verifySec = dest.verifyMode == .paranoid ? txSec * 1.5 : 0

            let greenImplication: String
            if fsync {
                greenImplication = L("F_FULLFSYNC enabled — prevents metadata loss on unsafe eject")
            } else {
                greenImplication = ""
            }

            destReports.append(DryRunReport.DestReport(
                displayName: dest.displayName,
                destPath: dest.destPath,
                estimatedSpeedMBps: speed,
                estimatedTransferSec: txSec,
                estimatedVerifySec: verifySec,
                chunkSize: chunkSzDest,
                requiresFullFsync: fsync,
                classLabel: classLabel,
                greenImplication: greenImplication
            ))
        }

        return DryRunReport(
            sourceName: sourcePaths.first ?? "",
            destinations: destReports,
            timestamp: Date(),
            totalBytes: totalBytes,
            totalFiles: totalFiles,
            plannedRelPaths: plannedRelPaths,
            memoryPeakBytes: memoryPeak,
            ringCapBytesPerDest: ringCap,
            chunkBytes: chunkSz,
            blockingErrors: blockingErrors,
            warnings: warnings
        )
    }
}
