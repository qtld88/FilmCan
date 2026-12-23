import SwiftUI

struct DriveAnchorData {
    var sources: [String: Anchor<CGRect>] = [:]
    var destinations: [String: Anchor<CGRect>] = [:]
    var flowFrame: Anchor<CGRect>? = nil
    /// Drives whose Save To card says "already there": the diagram says the same.
    var storedDrives: Set<String> = []

    init(
        sources: [String: Anchor<CGRect>] = [:],
        destinations: [String: Anchor<CGRect>] = [:],
        flowFrame: Anchor<CGRect>? = nil,
        storedDrives: Set<String> = []
    ) {
        self.sources = sources
        self.destinations = destinations
        self.flowFrame = flowFrame
        self.storedDrives = storedDrives
    }
}

struct DriveAnchorPreferenceKey: PreferenceKey {
    static var defaultValue = DriveAnchorData()

    static func reduce(value: inout DriveAnchorData, nextValue: () -> DriveAnchorData) {
        let next = nextValue()
        value.sources.merge(next.sources) { _, new in new }
        value.destinations.merge(next.destinations) { _, new in new }
        value.storedDrives.formUnion(next.storedDrives)
        if let flowFrame = next.flowFrame {
            value.flowFrame = flowFrame
        }
    }
}
