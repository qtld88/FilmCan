import SwiftUI
import Combine

@MainActor
final class OrganizationEditorModel: ObservableObject {
    private let viewModel: BackupEditorViewModel

    init(viewModel: BackupEditorViewModel) {
        self.viewModel = viewModel
    }

    var episode: String {
        get { viewModel.episode }
        set { objectWillChange.send(); viewModel.episode = newValue }
    }
    var unit: String {
        get { viewModel.unit }
        set { objectWillChange.send(); viewModel.unit = newValue }
    }
    var cameraFormat: String {
        get { viewModel.cameraFormat }
        set { objectWillChange.send(); viewModel.cameraFormat = newValue }
    }
    var copyFolderContents: Bool {
        get { viewModel.copyFolderContents }
        set { objectWillChange.send(); viewModel.copyFolderContents = newValue }
    }
    var selectedOrganizationPresetId: UUID? {
        get { viewModel.selectedOrganizationPresetId }
        set { objectWillChange.send(); viewModel.selectedOrganizationPresetId = newValue }
    }
    var organizationPresets: [OrganizationPreset] { viewModel.organizationPresets }

    var selectedOrganizationPresetName: String? {
        guard let id = selectedOrganizationPresetId else { return nil }
        return organizationPresets.first(where: { $0.id == id })?.name
    }

    var isNetflixPresetSelected: Bool {
        selectedOrganizationPresetName == OrganizationPreset.netflixIngestName
    }

    /// True when the active preset's enabled templates contain `token`, so the
    /// matching shoot-metadata field is worth showing (mirrors Quick Copy).
    func activeTemplatesContain(_ token: String) -> Bool {
        guard let p = editingOrganizationPresetBinding?.wrappedValue else { return false }
        if p.useFolderTemplate, p.folderTemplate.contains(token) || p.soundFolderTemplate.contains(token) {
            return true
        }
        return p.useRenameTemplate && p.renameTemplate.contains(token)
    }

    // MARK: Folder layout as a tree

    /// What the visual editor shows: the film's layout as a tree, or the reason the
    /// text field stays the only editor. Nothing is written by reading it.
    var folderTreeState: FolderLayoutSource.TreeState {
        guard let preset = editingOrganizationPresetBinding?.wrappedValue else { return .notShowable }
        let layout = layoutTexts
        return FolderLayoutSource.treeState(
            useFolderTemplate: preset.useFolderTemplate, camera: layout.camera, sound: layout.sound,
            hasSettingsSetAside: viewModel.parkedOwnCopy != nil)
    }

    var folderStructure: FolderStructure? { folderTreeState.structure }

    /// Writes the tree back to the same strings the engine reads.
    func setFolderStructure(_ structure: FolderStructure) {
        // Never over a layout the tree is not showing (switched off, set aside, not showable).
        guard folderTreeState.structure != nil else { return }
        writeLayout(camera: structure.cameraTemplate, sound: structure.soundTemplate,
                    isOn: !structure.cameraTemplate.isEmpty)
    }

    /// The two texts the run reads, whichever fields hold them.
    private var layoutTexts: (camera: String, sound: String) {
        guard let preset = editingOrganizationPresetBinding?.wrappedValue else { return ("", "") }
        return FolderLayoutSource.templates(
            preset: preset, isNetflix: isNetflixPresetSelected,
            cameraOverride: viewModel.cameraFolderTemplate, soundOverride: viewModel.soundFolderTemplate)
    }

    var cardsFolderText: String {
        get { layoutTexts.camera }
        set { writeLayout(camera: newValue, sound: layoutTexts.sound, isOn: nil) }
    }

    /// Empty: sound goes with the cards.
    var soundFolderText: String {
        get { layoutTexts.sound }
        set { writeLayout(camera: layoutTexts.camera, sound: newValue, isOn: nil) }
    }

    /// `isOn` nil leaves the Folder layout checkbox as it is.
    private func writeLayout(camera: String, sound: String, isOn: Bool?) {
        objectWillChange.send()
        // A separate sound folder needs the film's own settings record.
        viewModel.ensureOwnSettingsCopy()
        guard let binding = editingOrganizationPresetBinding else { return }
        var preset = binding.wrappedValue
        preset.folderTemplate = camera
        preset.soundFolderTemplate = sound
        if let isOn { preset.useFolderTemplate = isOn }
        binding.wrappedValue = preset
        // Align the film's working copy at once, so its next save cannot write the
        // previous layout back.
        viewModel.syncFromSelectedPresetIfNeeded()
        if isNetflixPresetSelected {
            // The Netflix preset reads the film's two editable fields first.
            viewModel.cameraFolderTemplate = camera
            viewModel.soundFolderTemplate = sound
        }
    }

    // MARK: Start from

    /// Name shown in the "Start from" menu. Netflix Ingest is more than its folders
    /// (name checks, checksum list, reports), so other movies using the same folders
    /// read "Custom" and a Netflix movie keeps its name once its folders are edited.
    var startFromTitle: String {
        let structure = folderTreeState.structure
        if isNetflixPresetSelected {
            let model = FolderStructure.startingPoints.first { $0.id == FolderStructure.netflixStartingPointId }
            return structure == model?.structure ? "Netflix Ingest" : "Netflix Ingest (edited)"
        }
        return FolderStructure.startingPoints.first {
            $0.id != FolderStructure.netflixStartingPointId && $0.structure == structure
        }?.title ?? "Custom"
    }

    var canStartFrom: Bool { folderTreeState != .setAside }

    /// Netflix Ingest replaces far more than folders, so it always asks.
    func startingAsksFirst(_ point: FolderStructure.StartingPoint) -> Bool {
        point.id == FolderStructure.netflixStartingPointId || isNetflixPresetSelected
            || folderTreeState.structure != FolderStructure()
    }

    func start(from point: FolderStructure.StartingPoint) {
        guard canStartFrom else { return }
        objectWillChange.send()
        if point.id == FolderStructure.netflixStartingPointId {
            viewModel.applyNetflixIngestPreset()
            return
        }
        viewModel.leaveNetflixIngest()
        writeLayout(camera: point.structure.cameraTemplate, sound: point.structure.soundTemplate,
                    isOn: !point.structure.cameraTemplate.isEmpty)
    }

    func binding<Value>(_ keyPath: ReferenceWritableKeyPath<OrganizationEditorModel, Value>) -> Binding<Value> {
        Binding(get: { self[keyPath: keyPath] }, set: { self[keyPath: keyPath] = $0 })
    }

    var editingOrganizationPresetBinding: Binding<OrganizationPreset>? {
        if let binding = selectedPresetBinding { return binding }
        return Binding(
            get: { self.viewModel.localOrganizationPreset },
            set: { self.objectWillChange.send(); self.viewModel.localOrganizationPreset = $0 })
    }

    private var selectedPresetBinding: Binding<OrganizationPreset>? {
        guard let id = viewModel.selectedOrganizationPresetId,
              let current = viewModel.organizationPresets.first(where: { $0.id == id }) else { return nil }
        // Looked up by id on every read and write: the list is shared by every movie,
        // so a position can move under an open editor.
        return Binding(
            get: { self.viewModel.organizationPresets.first(where: { $0.id == id }) ?? current },
            set: { newValue in
                self.objectWillChange.send()
                var presets = self.viewModel.organizationPresets
                if let index = presets.firstIndex(where: { $0.id == id }) {
                    presets[index] = newValue
                    self.viewModel.organizationPresets = presets
                }
            })
    }

    var tokenList: [(token: String, description: String)] {
        [
            ("{source}", "Original source name (file or folder)."),
            ("{sourceParent}", "Parent folder name of the source."),
            ("{sourceDriveName}", "Name of the drive containing the source."),
            ("{destinationDriveName}", "Name of the drive containing the destination."),
            ("{destination}", "Destination folder name."),
            ("{date}", "Today's date (YYYYMMDD)."),
            ("{movie}", "This movie's name."),
            ("{episode}", "Project / episode, from Shoot metadata."),
            ("{day}", "Shoot day, from Shoot metadata."),
            ("{unit}", "Unit, from Shoot metadata."),
            ("{cameraFormat}", "Camera format, from Shoot metadata."),
            ("{time}", "Current time (HHmmss)."),
            ("{datetime}", "Date and time (YYYYMMDD-HHmmss)."),
            ("{counter}", "Incrementing counter (001, 002, 003…)."),
            ("{filename}", "Source filename without extension."),
            ("{ext}", "File extension (includes the dot)."),
            ("{filecreationdate}", "File creation date (YYYYMMDD)."),
            ("{filemodifieddate}", "File modified date (YYYYMMDD).")
        ]
    }

    var defaultExcludePatterns: [String] { DefaultExcludes.patterns }

    func hasCustomFilterPatterns(_ preset: OrganizationPreset) -> Bool {
        SourceFilterMatching.hasCustomFilterPatterns(
            include: preset.includePatterns,
            exclude: preset.excludePatterns,
            copyOnly: preset.copyOnlyPatterns)
    }

    func excludePatternsBinding(_ presetBinding: Binding<OrganizationPreset>) -> Binding<[String]> {
        Binding(
            get: {
                let existing = presetBinding.excludePatterns.wrappedValue
                return existing.isEmpty ? self.defaultExcludePatterns : existing
            },
            set: { presetBinding.excludePatterns.wrappedValue = $0 })
    }

    func handleTokenDrop(providers: [NSItemProvider], into binding: Binding<String>) -> Bool {
        for provider in providers where provider.canLoadObject(ofClass: NSString.self) {
            _ = provider.loadObject(ofClass: NSString.self) { object, _ in
                guard let token = object as? String else { return }
                DispatchQueue.main.async { binding.wrappedValue += token }
            }
            return true
        }
        return false
    }
}
