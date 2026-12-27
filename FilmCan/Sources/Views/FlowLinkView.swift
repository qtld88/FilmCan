import SwiftUI

struct FlowLinkView: View {
    struct FlowNode: Identifiable {
        let id: String
        let name: String
        let sizeBytes: Int64
        let totalBytes: Int64?
        let availableBytes: Int64?
        /// Destination only: bytes of this job already verified on the drive (a stopped
        /// run, or the Catalog). Only the rest has to fit.
        var heldBytes: Int64 = 0
        /// Destination only: places on this drive that each get the job.
        var copies: Int64 = 1
    }
    
    let sources: [FlowNode]
    let destinations: [FlowNode]
    let totalBytes: Int64
    let destinationStoredDrives: Set<String>
    let sourceCenters: [String: CGFloat]
    let destinationCenters: [String: CGFloat]
    
    private let maxThickness: CGFloat = 18
    private let minThickness: CGFloat = 2
    private let horizontalInset: CGFloat = 4
    private let verticalPadding: CGFloat = 12
    private let barWidth: CGFloat = 8
    private static let maxBarHeight: CGFloat = 86
    private static let minBarHeight: CGFloat = 12
    static let minBarSpacing: CGFloat = 6
    private let barGap: CGFloat = 6

    /// Pointer over the bars or ribbons, in the view's space: shows the colour key at once.
    @State private var hoverPoint: CGPoint?
    @State private var showsKey = false
    @State private var keyDelay: Task<Void, Never>?
    private static let keyDelayNanoseconds: UInt64 = 300_000_000
    
    init(
        sources: [FlowNode],
        destinations: [FlowNode],
        totalBytes: Int64,
        destinationStoredDrives: Set<String> = [],
        sourceCenters: [String: CGFloat] = [:],
        destinationCenters: [String: CGFloat] = [:]
    ) {
        self.sources = sources
        self.destinations = destinations
        self.totalBytes = totalBytes
        self.destinationStoredDrives = destinationStoredDrives
        self.sourceCenters = sourceCenters
        self.destinationCenters = destinationCenters
    }

    var body: some View {
        GeometryReader { geo in
            let layout = makeLayout(size: geo.size)
            ZStack {
                Canvas { context, size in
                    drawFlow(context: context, size: size, layout: layout)
                }
                .allowsHitTesting(false)
                capacityBarsAnchor(layout: layout)
                    .allowsHitTesting(false)
                legendHoverTarget(layout: layout)
                if showsKey, let point = hoverPoint {
                    // Zero-size anchor at the pointer; the key hangs below it, centred.
                    Color.clear
                        .frame(width: 1, height: 1)
                        .overlay(alignment: .top) {
                            FlowColorKey(title: hoveredBar(at: point, layout: layout)?.driveName,
                                         bytes: hoveredBar(at: point, layout: layout)?.bytes)
                                .fixedSize()
                                .offset(y: 18)
                        }
                        .position(point)
                        .allowsHitTesting(false)
                }
            }
            .coordinateSpace(name: Self.hoverSpace)
        }
    }

    private static let hoverSpace = "FlowLinkHover"

    /// The bar the key describes: left half of the diagram → nearest card bar,
    /// right half → nearest drive bar (ribbons included), by height.
    private func hoveredBar(at point: CGPoint, layout: FlowLayout) -> DiskBarInfo? {
        let midX = (layout.startX + layout.endX) / 2
        let bars = point.x < midX ? layout.sourceBarList : layout.destinationBarList
        return bars.map(\.1).min { abs($0.rect.midY - point.y) < abs($1.rect.midY - point.y) }
    }

    /// One target over the bars and the ribbons between them. A custom key instead of
    /// `.help`: the system tooltip waits about a second, this one shows at once.
    @ViewBuilder
    private func legendHoverTarget(layout: FlowLayout) -> some View {
        if let rect = capacityBarsRect(layout: layout)?.insetBy(dx: -6, dy: -6) {
            // Not Color.clear: a fully clear view gets no hover area on macOS.
            Rectangle()
                .fill(Color.black.opacity(0.001))
                .frame(width: rect.width, height: rect.height)
                .contentShape(Rectangle())
                .onContinuousHover(coordinateSpace: .named(Self.hoverSpace)) { phase in
                    switch phase {
                    case .active(let point):
                        hoverPoint = point
                        if !showsKey, keyDelay == nil {
                            keyDelay = Task { @MainActor in
                                try? await Task.sleep(nanoseconds: Self.keyDelayNanoseconds)
                                guard !Task.isCancelled else { return }
                                showsKey = true
                                keyDelay = nil
                            }
                        }
                    case .ended:
                        keyDelay?.cancel()
                        keyDelay = nil
                        showsKey = false
                        hoverPoint = nil
                    }
                }
                .accessibilityElement()
                .accessibilityLabel(FlowColorKey.accessibilityText)
                .position(x: rect.midX, y: rect.midY)
        }
    }
    
    private func nodePositions(count: Int, height: CGFloat) -> [CGFloat] {
        guard count > 0 else { return [] }
        if count == 1 { return [height / 2] }
        let usable = max(height - verticalPadding * 2, 1)
        let step = usable / CGFloat(count - 1)
        return (0..<count).map { verticalPadding + CGFloat($0) * step }
    }
    
    private func sourceRatios() -> [String: Double] {
        let total = totalBytes > 0 ? totalBytes : sources.map { $0.sizeBytes }.reduce(0, +)
        guard total > 0 else {
            let fallback = 1.0 / Double(max(sources.count, 1))
            return Dictionary(uniqueKeysWithValues: sources.map { ($0.id, fallback) })
        }
        return Dictionary(uniqueKeysWithValues: sources.map { source in
            return (source.id, Double(source.sizeBytes) / Double(total))
        })
    }
    
    /// A drive that is not connected has no bar: nothing goes there.
    static func drawsRibbon(to destination: FlowNode) -> Bool { (destination.totalBytes ?? 0) > 0 }

    private func destinationTotalThicknesses() -> [String: CGFloat] {
        return Dictionary(uniqueKeysWithValues: destinations.map { destination in
            let total = max(totalBytes, 1)
            let available = destination.availableBytes ?? 0
            let ratio: Double
            if available > 0 {
                ratio = min(1.0, Double(total) / Double(available))
            } else {
                ratio = totalBytes > 0 ? 1.0 : 0.2
            }
            return (destination.id, clamp(CGFloat(ratio) * maxThickness, minThickness, maxThickness))
        })
    }
    
    /// A ribbon from the vertical span [startTop, startBottom] at `startX` to
    /// [endTop, endBottom] at `endX`.
    private func flowBand(startX: CGFloat, startTop startTopY: CGFloat, startBottom startBottomY: CGFloat,
                          endX: CGFloat, endTop endTopY: CGFloat, endBottom endBottomY: CGFloat) -> Path {
        let startTop = CGPoint(x: startX, y: startTopY)
        let startBottom = CGPoint(x: startX, y: startBottomY)
        let endTop = CGPoint(x: endX, y: endTopY)
        let endBottom = CGPoint(x: endX, y: endBottomY)
        let dx = max(endX - startX, 1)
        let controlOffset = max(dx * 0.5, 8)
        let c1 = CGPoint(x: startX + controlOffset, y: startTop.y)
        let c2 = CGPoint(x: endX - controlOffset, y: endTop.y)
        let c3 = CGPoint(x: endX - controlOffset, y: endBottom.y)
        let c4 = CGPoint(x: startX + controlOffset, y: startBottom.y)
        
        var path = Path()
        path.move(to: startTop)
        path.addCurve(to: endTop, control1: c1, control2: c2)
        path.addLine(to: endBottom)
        path.addCurve(to: startBottom, control1: c3, control2: c4)
        path.closeSubpath()
        return path
    }
    
    private func clamp(_ value: CGFloat, _ minValue: CGFloat, _ maxValue: CGFloat) -> CGFloat {
        min(max(value, minValue), maxValue)
    }

    private func stackedBackupCenters(info: DiskBarInfo, count: Int) -> [CGFloat] {
        guard count > 0 else { return [] }
        let backupHeight = max(info.copyHeight, 0)
        if backupHeight <= 0 {
            return Array(repeating: info.backupCenterY, count: count)
        }
        let startY = info.rect.minY + info.freeHeight
        if count == 1 {
            return [startY + backupHeight / 2]
        }
        let slice = backupHeight / CGFloat(count)
        return (0..<count).map { index in
            startY + slice * (CGFloat(index) + 0.5)
        }
    }

    private struct DiskBarInfo {
        let rect: CGRect
        let usedHeight: CGFloat
        /// Part of this job already on the drive: striped, between used and to copy.
        let heldHeight: CGFloat
        /// Part still to copy: solid in `backupColor`.
        let backupHeight: CGFloat
        let freeHeight: CGFloat
        let usedColor: Color
        let heldColor: Color
        let backupColor: Color
        let freeColor: Color
        let backupCenterY: CGFloat
        let usedPercent: Int
        let backupPercent: Int
        let freePercent: Int
        let backupOfUsedPercent: Int?
        let driveName: String
        /// Byte counts behind the segments, for the hover key.
        var bytes = FlowColorKey.Bytes()

        /// Where the ribbons attach: already there + to copy.
        var copyHeight: CGFloat { heldHeight + backupHeight }
        /// Share of the ribbon end that is already there.
        var heldFraction: CGFloat { copyHeight > 0 ? heldHeight / copyHeight : 0 }
    }

    /// Share of the job already on every destination: the card side shows only that
    /// much as copied (a part missing on one drive is still to copy from the card).
    private var sourceHeldFraction: CGFloat {
        guard totalBytes > 0, !destinations.isEmpty else { return 0 }
        let fractions = destinations.map { node -> Double in
            if destinationStoredDrives.contains(node.id) { return 1 }
            return min(1, Double(max(node.heldBytes, 0)) / Double(totalBytes * max(node.copies, 1)))
        }
        return CGFloat(fractions.min() ?? 0)
    }

    private func diskBarInfoForSource(node: FlowNode, centerY: CGFloat, x: CGFloat, height: CGFloat,
                                         barHeight: CGFloat) -> DiskBarInfo? {
        guard let total = node.totalBytes, total > 0 else { return nil }
        let available = node.availableBytes ?? 0
        let usedBytes = max(total - available, 0)
        let copyBytes = min(node.sizeBytes, usedBytes)
        let otherUsed = max(usedBytes - copyBytes, 0)
        let freeBytes = max(total - usedBytes, 0)

        let heldBytes = Int64((Double(copyBytes) * Double(sourceHeldFraction)).rounded())
        let usedRatio = CGFloat(Double(otherUsed) / Double(total))
        let heldRatio = CGFloat(Double(heldBytes) / Double(total))
        let backupRatio = CGFloat(Double(copyBytes - heldBytes) / Double(total))
        let freeRatio = CGFloat(Double(freeBytes) / Double(total))
        let backupOfUsedPercent: Int?
        if usedBytes > 0 {
            backupOfUsedPercent = Int(round(Double(copyBytes) / Double(usedBytes) * 100))
        } else {
            backupOfUsedPercent = nil
        }
        var info = makeDiskBarInfo(
            centerY: centerY,
            x: x,
            height: height,
            barHeight: barHeight,
            usedRatio: usedRatio,
            heldRatio: heldRatio,
            backupRatio: backupRatio,
            freeRatio: freeRatio,
            backupColor: FilmCanTheme.brandGreen,
            backupOfUsedPercent: backupOfUsedPercent,
            driveName: node.name
        )
        info.bytes = FlowColorKey.Bytes(used: otherUsed, held: heldBytes,
                                        toCopy: copyBytes - heldBytes, free: freeBytes)
        return info
    }

    private func diskBarInfoForDestination(node: FlowNode, centerY: CGFloat, x: CGFloat, height: CGFloat,
                                         barHeight: CGFloat) -> DiskBarInfo? {
        guard let total = node.totalBytes, total > 0 else { return nil }
        let available = node.availableBytes ?? 0
        let usedBytes = max(total - available, 0)
        let requiredBytes = max(totalBytes, 0) * max(node.copies, 1)
        // Whole job stored there, or the part a stopped run / the Catalog proves.
        let isStored = destinationStoredDrives.contains(node.id)
        let heldBytes = min(isStored ? requiredBytes : min(max(node.heldBytes, 0), requiredBytes), usedBytes)
        let stillNeeded = isStored ? 0 : max(requiredBytes - max(node.heldBytes, 0), 0)
        let toCopyBytes = min(stillNeeded, max(available, 0))
        let usedOtherBytes = max(usedBytes - heldBytes, 0)
        let freeBytes = max(total - usedBytes - toCopyBytes, 0)

        let usedRatio = CGFloat(Double(usedOtherBytes) / Double(total))
        let heldRatio = CGFloat(Double(heldBytes) / Double(total))
        let backupRatio = CGFloat(Double(toCopyBytes) / Double(total))
        let freeRatio = CGFloat(Double(freeBytes) / Double(total))

        let ratioToAvailable: Double?
        if stillNeeded <= 0 {
            ratioToAvailable = 0
        } else if available > 0 {
            ratioToAvailable = Double(stillNeeded) / Double(available)
        } else {
            ratioToAvailable = Double.infinity
        }
        let backupColor = FCCapacity.toCopyColor(
            ratioToAvailable: ratioToAvailable,
            backupFraction: Double(backupRatio),
            alreadyStored: false
        )

        var info = makeDiskBarInfo(
            centerY: centerY,
            x: x,
            height: height,
            barHeight: barHeight,
            usedRatio: usedRatio,
            heldRatio: heldRatio,
            backupRatio: backupRatio,
            freeRatio: freeRatio,
            backupColor: backupColor,
            backupOfUsedPercent: nil,
            driveName: node.name
        )
        info.bytes = FlowColorKey.Bytes(used: usedOtherBytes, held: heldBytes,
                                        toCopy: stillNeeded, free: freeBytes)
        return info
    }

    private func makeDiskBarInfo(
        centerY: CGFloat,
        x: CGFloat,
        height: CGFloat,
        barHeight: CGFloat,
        usedRatio: CGFloat,
        heldRatio: CGFloat,
        backupRatio: CGFloat,
        freeRatio: CGFloat,
        backupColor: Color,
        backupOfUsedPercent: Int?,
        driveName: String
    ) -> DiskBarInfo {
        let rect = Self.barRect(centerY: centerY, height: barHeight, width: barWidth, containerHeight: height, x: x)
        let totalHeight = rect.height
        var usedHeight = totalHeight * usedRatio
        let heldHeight = totalHeight * heldRatio
        var backupHeight = totalHeight * backupRatio
        var freeHeight = max(0, totalHeight - usedHeight - heldHeight - backupHeight)
        let minBackupHeight: CGFloat = 2
        if backupRatio > 0, backupHeight > 0, backupHeight < minBackupHeight {
            let delta = minBackupHeight - backupHeight
            backupHeight = minBackupHeight
            if freeHeight >= delta {
                freeHeight -= delta
            } else {
                let remaining = delta - freeHeight
                freeHeight = 0
                usedHeight = max(0, usedHeight - remaining)
            }
        }
        let usedColor = FCCapacity.used
        let freeColor = FCCapacity.free
        let backupCenterY = rect.minY + freeHeight + (backupHeight + heldHeight) / 2
        let usedPercent = Int(round(usedRatio * 100))
        let backupPercent = Int(round((backupRatio + heldRatio) * 100))
        let freePercent = max(0, 100 - usedPercent - backupPercent)
        return DiskBarInfo(
            rect: rect,
            usedHeight: usedHeight,
            heldHeight: heldHeight,
            backupHeight: backupHeight,
            freeHeight: freeHeight,
            usedColor: usedColor,
            heldColor: FCCapacity.alreadyThere,
            backupColor: backupColor,
            freeColor: freeColor,
            backupCenterY: backupCenterY,
            usedPercent: usedPercent,
            backupPercent: backupPercent,
            freePercent: freePercent,
            backupOfUsedPercent: backupOfUsedPercent,
            driveName: driveName
        )
    }

    /// Height shared by the bars of one side: shorter than the maximum when two cards are
    /// too close, so a bar never covers the end of its neighbour, where the ribbons start.
    static func barHeight(centers: [CGFloat], containerHeight: CGFloat) -> CGFloat {
        let sorted = centers.sorted()
        var height = maxBarHeight
        while height > minBarHeight {
            let bars = sorted.map { barRect(centerY: $0, height: height, width: 0, containerHeight: containerHeight, x: 0) }
            if zip(bars, bars.dropFirst()).allSatisfy({ $1.minY - $0.maxY >= minBarSpacing }) { return height }
            height -= 1
        }
        return minBarHeight
    }

    static func barRect(centerY: CGFloat, height: CGFloat, width: CGFloat, containerHeight: CGFloat, x: CGFloat) -> CGRect {
        let h = min(height, containerHeight)
        var top = centerY - h / 2
        if top < 0 { top = 0 }
        var bottom = top + h
        if bottom > containerHeight {
            bottom = containerHeight
            top = max(0, bottom - h)
        }
        return CGRect(x: x, y: top, width: width, height: bottom - top)
    }

    private func drawDiskBar(info: DiskBarInfo, context: GraphicsContext) {
        let rect = info.rect
        let corner: CGFloat = 4
        context.drawLayer { layer in
            layer.clip(to: Path(roundedRect: rect, cornerRadius: corner))
            layer.fill(Path(rect), with: .color(FCCapacity.track))
            var cursor = rect.minY
            if info.freeHeight > 0 {
                let freeRect = CGRect(x: rect.minX, y: cursor, width: rect.width, height: info.freeHeight)
                layer.fill(Path(freeRect), with: .color(info.freeColor))
                cursor += info.freeHeight
            }
            if info.backupHeight > 0 {
                let backupRect = CGRect(x: rect.minX, y: cursor, width: rect.width, height: info.backupHeight)
                layer.fill(Path(backupRect), with: .color(info.backupColor))
                cursor += info.backupHeight
            }
            if info.heldHeight > 0 {
                let heldRect = CGRect(x: rect.minX, y: cursor, width: rect.width, height: info.heldHeight)
                FCCapacity.fillStripes(heldRect, color: info.heldColor, in: layer)
                cursor += info.heldHeight
            }
            if info.usedHeight > 0 {
                let usedRect = CGRect(x: rect.minX, y: cursor, width: rect.width, height: info.usedHeight)
                layer.fill(Path(usedRect), with: .color(info.usedColor))
            }
        }
    }

    private struct FlowLayout {
        let startX: CGFloat
        let endX: CGFloat
        let sourcePositions: [CGFloat]
        let destinationPositions: [CGFloat]
        let ratios: [String: Double]
        let destTotalThicknesses: [String: CGFloat]
        let sourceBars: [String: DiskBarInfo]
        let destinationBars: [String: DiskBarInfo]
        let sourceBarList: [(String, DiskBarInfo)]
        let destinationBarList: [(String, DiskBarInfo)]
        let sourceCount: Int
        let destinationCount: Int
    }

    private func makeLayout(size: CGSize) -> FlowLayout {
        let leftBarX = horizontalInset
        let rightBarX = max(horizontalInset, size.width - horizontalInset - barWidth)
        let startX = leftBarX + barWidth + barGap
        let endX = max(startX + 1, rightBarX - barGap)
        let sourcePositions = nodePositions(count: sources.count, height: size.height)
        let destinationPositions = nodePositions(count: destinations.count, height: size.height)
        let ratios = sourceRatios()
        let destTotalThicknesses = destinationTotalThicknesses()
        let destinationCount = max(destinations.count, 1)
        let sourceCount = max(sources.count, 1)

        var sourceBars: [String: DiskBarInfo] = [:]
        var sourceBarList: [(String, DiskBarInfo)] = []
        let sourceBarCenters = sources.enumerated().map { index, source in
            sourceCenters[source.id] ?? sourcePositions[safe: index] ?? size.height / 2
        }
        let sourceBarHeight = Self.barHeight(centers: sourceBarCenters, containerHeight: size.height)
        for (source, center) in zip(sources, sourceBarCenters) {
            if let info = diskBarInfoForSource(node: source, centerY: center, x: leftBarX, height: size.height,
                                                   barHeight: sourceBarHeight) {
                sourceBars[source.id] = info
                sourceBarList.append((source.id, info))
            }
        }

        var destinationBars: [String: DiskBarInfo] = [:]
        var destinationBarList: [(String, DiskBarInfo)] = []
        let destinationBarCenters = destinations.enumerated().map { index, destination in
            destinationCenters[destination.id] ?? destinationPositions[safe: index] ?? size.height / 2
        }
        let destinationBarHeight = Self.barHeight(centers: destinationBarCenters, containerHeight: size.height)
        for (destination, center) in zip(destinations, destinationBarCenters) {
            if let info = diskBarInfoForDestination(node: destination, centerY: center, x: rightBarX, height: size.height,
                                                   barHeight: destinationBarHeight) {
                destinationBars[destination.id] = info
                destinationBarList.append((destination.id, info))
            }
        }

        return FlowLayout(
            startX: startX,
            endX: endX,
            sourcePositions: sourcePositions,
            destinationPositions: destinationPositions,
            ratios: ratios,
            destTotalThicknesses: destTotalThicknesses,
            sourceBars: sourceBars,
            destinationBars: destinationBars,
            sourceBarList: sourceBarList,
            destinationBarList: destinationBarList,
            sourceCount: sourceCount,
            destinationCount: destinationCount
        )
    }

    @ViewBuilder
    private func capacityBarsAnchor(layout: FlowLayout) -> some View {
        if let rect = capacityBarsRect(layout: layout) {
            Color.clear
                .frame(width: rect.width + 6, height: rect.height + 6)
                .position(x: rect.midX, y: rect.midY)
                .tourAnchor("capacityBars")
        } else {
            EmptyView()
        }
    }

    private func capacityBarsRect(layout: FlowLayout) -> CGRect? {
        let rects = (layout.sourceBarList.map { $0.1.rect }) + (layout.destinationBarList.map { $0.1.rect })
        guard let first = rects.first else { return nil }
        var minX = first.minX
        var maxX = first.maxX
        var minY = first.minY
        var maxY = first.maxY
        for rect in rects.dropFirst() {
            minX = min(minX, rect.minX)
            maxX = max(maxX, rect.maxX)
            minY = min(minY, rect.minY)
            maxY = max(maxY, rect.maxY)
        }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    private func drawFlow(context: GraphicsContext, size: CGSize, layout: FlowLayout) {
        for (_, info) in layout.sourceBarList {
            drawDiskBar(info: info, context: context)
        }
        for (_, info) in layout.destinationBarList {
            drawDiskBar(info: info, context: context)
        }

        var destinationStackedCenters: [String: [CGFloat]] = [:]
        for destination in destinations {
            if let info = layout.destinationBars[destination.id] {
                destinationStackedCenters[destination.id] = stackedBackupCenters(
                    info: info,
                    count: max(sources.count, 1)
                )
            }
        }

        let orderedSourceIds: [String] = sources.enumerated().map { index, source in
            let fallbackStart = sourceCenters[source.id]
                ?? layout.sourcePositions[safe: index]
                ?? size.height / 2
            let startY = layout.sourceBars[source.id]?.backupCenterY ?? fallbackStart
            return (source.id, startY)
        }
        .sorted { $0.1 < $1.1 }
        .map { $0.0 }
        let sourceRanks = Dictionary(uniqueKeysWithValues: orderedSourceIds.enumerated().map { ($0.element, $0.offset) })

        for (sIndex, source) in sources.enumerated() {
            let sourceRatio = layout.ratios[source.id] ?? (1.0 / Double(max(sources.count, 1)))
            let fallbackThickness = clamp(CGFloat(sourceRatio) * maxThickness, minThickness, maxThickness)
            let sourceThickness = layout.sourceBars[source.id]
                .map { max(minThickness, $0.copyHeight) }
                ?? fallbackThickness
            let sourceHeld = layout.sourceBars[source.id]?.heldFraction ?? sourceHeldFraction
            let fallbackStart = sourceCenters[source.id] ?? layout.sourcePositions[safe: sIndex] ?? size.height / 2
            let startY = layout.sourceBars[source.id]?.backupCenterY ?? fallbackStart

            for (dIndex, destination) in destinations.enumerated() where Self.drawsRibbon(to: destination) {
                let destTotal = layout.destTotalThicknesses[destination.id] ?? maxThickness * 0.2
                let fallbackDestThickness = clamp(destTotal * CGFloat(sourceRatio), minThickness, maxThickness)
                // No maxThickness cap here: the ribbon end must line up with the
                // destination bar's green "backup" block. Capping it would make the
                // ribbon end visibly thinner than the bar segment it connects to.
                let destThickness = layout.destinationBars[destination.id]
                    .map { info in
                        let slice = info.copyHeight / CGFloat(max(sources.count, 1))
                        return max(slice, minThickness)
                    }
                    ?? fallbackDestThickness
                let fallbackEnd = destinationCenters[destination.id] ?? layout.destinationPositions[safe: dIndex] ?? size.height / 2
                let rank = sourceRanks[source.id] ?? sIndex
                let stackedEnd = destinationStackedCenters[destination.id]?[safe: rank]
                let endY = stackedEnd ?? layout.destinationBars[destination.id]?.backupCenterY ?? fallbackEnd

                // Two bands, both ends split the same way as the bars they meet:
                // to copy (solid, verdict colour) above, already there (striped) below.
                let destHeld = layout.destinationBars[destination.id]?.heldFraction ?? 0
                let sTop = startY - sourceThickness / 2
                let sBottom = startY + sourceThickness / 2
                let sSplit = sBottom - sourceThickness * sourceHeld
                let eTop = endY - destThickness / 2
                let eBottom = endY + destThickness / 2
                let eSplit = eBottom - destThickness * destHeld

                let color = layout.destinationBars[destination.id]?.backupColor ?? Color.accentColor
                if sSplit - sTop > 0.1 || eSplit - eTop > 0.1 {
                    let band = flowBand(startX: layout.startX, startTop: sTop, startBottom: sSplit,
                                        endX: layout.endX, endTop: eTop, endBottom: eSplit)
                    context.fill(band, with: .color(color))
                }
                if sBottom - sSplit > 0.1 || eBottom - eSplit > 0.1 {
                    let band = flowBand(startX: layout.startX, startTop: sSplit, startBottom: sBottom,
                                        endX: layout.endX, endTop: eSplit, endBottom: eBottom)
                    context.drawLayer { layer in
                        layer.clip(to: band)
                        FCCapacity.fillStripes(clippedTo: band.boundingRect, color: FCCapacity.alreadyThere, layer: layer)
                    }
                }
            }
        }
    }

}

private extension Array {
    subscript(safe index: Int) -> Element? {
        guard index >= 0, index < count else { return nil }
        return self[index]
    }
}

/// Colour key of the flow bars and ribbons, with the hovered bar's bytes in front.
struct FlowColorKey: View {
    struct Bytes {
        var used: Int64 = 0
        var held: Int64 = 0
        var toCopy: Int64 = 0
        var free: Int64 = 0
    }

    var title: String? = nil
    var bytes: Bytes? = nil

    static let accessibilityText = L("Grey: used by other files. Striped green: already on the drive. Solid: to copy, green fits, orange tight, red not enough space. Dark: free.")

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let title {
                Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(.primary)
            }
            row(label: "Used by other files", amount: bytes?.used) { solid(FCCapacity.used) }
            row(label: "Already on the drive", amount: bytes?.held) { striped(FCCapacity.alreadyThere) }
            row(label: "To copy", amount: bytes?.toCopy, detail: "green fits · orange tight · red too big") {
                HStack(spacing: 2) {
                    solid(FilmCanTheme.brandGreen)
                    solid(FilmCanTheme.brandOrange)
                    solid(FilmCanTheme.brandRed)
                }
            }
            row(label: "Free", amount: bytes?.free) {
                solid(FCCapacity.free)
                    .overlay(RoundedRectangle(cornerRadius: 2).stroke(Color.white.opacity(0.25), lineWidth: 1))
            }
        }
        .font(.system(size: 11))
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color(nsColor: .windowBackgroundColor).opacity(0.97))
                .shadow(color: .black.opacity(0.35), radius: 6, y: 2)
        )
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.white.opacity(0.12), lineWidth: 1))
    }

    private func row<S: View>(label: String, amount: Int64? = nil, detail: String? = nil,
                              @ViewBuilder swatch: () -> S) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            swatch()
                .frame(width: 40, alignment: .leading)
                .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
            VStack(alignment: .leading, spacing: 1) {
                if let amount {
                    (Text(FilmCanFormatters.bytes(amount)).fontWeight(.semibold) + Text(" " + label.lowercased()))
                        .foregroundStyle(.primary)
                } else {
                    Text(label.loc).foregroundStyle(.primary)
                }
                if let detail {
                    Text(detail.loc).font(.system(size: 10)).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func solid(_ color: Color) -> some View {
        RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 12, height: 12)
    }

    private func striped(_ color: Color) -> some View {
        Canvas { context, size in
            FCCapacity.fillStripes(CGRect(origin: .zero, size: size), color: color, in: context)
        }
        .frame(width: 12, height: 12)
        .clipShape(RoundedRectangle(cornerRadius: 2))
    }
}
