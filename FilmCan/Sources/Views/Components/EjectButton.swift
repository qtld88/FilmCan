import SwiftUI

/// Eject icon for one source/destination row. Hidden for paths on the boot disk
/// and on a network share, disabled while a copy uses the drive.
struct EjectButton: View {
    let path: String
    /// Every listed source: FilmCan warns before ejecting one it hasn't sealed as backed
    /// up. Empty for a destination.
    var cards: [String] = []
    /// Drives each of those cards should be backed up on.
    var requiring: [String] = []
    var onEjected: () -> Void = {}
    var onError: (String) -> Void

    @ObservedObject private var volumesInUse = VolumesInUse.shared
    @State private var isEjecting = false

    var body: some View {
        if VolumesInUse.volumeRoot(for: path) != nil, !VolumesInUse.isNetworkShare(path) {
            let writingReport = volumesInUse.isOnlyWritingReport(path: path)
            let busy = !writingReport && volumesInUse.blocksEject(path: path)
            Button {
                isEjecting = true
                Task { @MainActor in
                    let outcome = await VolumeEjectFlow.eject(path: path, cards: cards, requiring: requiring)
                    isEjecting = false
                    switch outcome {
                    case .ejected: onEjected()
                    case .cancelled: break
                    case .failed(let message): onError(message)
                    }
                }
            } label: {
                Image(systemName: "eject")
            }
            .buttonStyle(.plain)
            .foregroundColor(FilmCanTheme.textSecondary)
            .disabled(busy || isEjecting)
            .opacity(busy ? 0.35 : 1)
            .help(busy ? "Can't eject while a copy is using this drive"
                  : writingReport ? "FilmCan is writing the report of this backup. Click to end it now and eject the drive" : "Eject drive")
            .accessibilityLabel("Eject drive")
        }
    }
}
