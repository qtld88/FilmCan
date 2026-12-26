import SwiftUI

/// Destinations › Naming: what the folder and file names are made of (shoot metadata,
/// roll numbers, shoot day, date). Observes the movie on its own, so its updates do not
/// rebuild the folder editor above it.
struct NamingOptionsSection: View {
    @ObservedObject var viewModel: BackupEditorViewModel
    @ObservedObject var model: OrganizationEditorModel
    let availableWidth: CGFloat

    @State private var showResetAlert = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            OptionsSectionTitle("Naming")
            metadataFields
            rollNumberRows
            dayAdvanceRow
            customDateRows
        }
    }

    // MARK: Naming fields

    private func shows(_ token: String) -> Bool {
        model.isNetflixPresetSelected || model.activeTemplatesContain(token)
    }

    @ViewBuilder
    private var metadataFields: some View {
        if shows("{episode}") {
            textRow("film", SettingsWording.episode, placeholder: "EP103", text: $viewModel.episode)
        }
        if shows("{day}") || viewModel.dayAutoAdvance {
            OptionsControlRow(icon: "sun.max", title: SettingsWording.shootDay, availableWidth: availableWidth) {
                ShootDayField(viewModel: viewModel).frame(width: fieldWidth)
            }
        }
        if shows("{unit}") {
            textRow("person.2", "Unit", placeholder: "MU", text: $viewModel.unit)
        }
        if shows("{cameraFormat}") {
            textRow("camera", "Camera format", placeholder: "ARRI (optional)", text: $viewModel.cameraFormat)
        }
    }

    private var fieldWidth: CGFloat {
        optionsResolvedMenuWidth(
            OptionsLayout.menuWidth + 60,
            textWidth: optionsResolvedTextWidth(OptionsLayout.basicTextWidth, availableWidth: availableWidth),
            availableWidth: availableWidth)
    }

    private func textRow(_ icon: String, _ title: String, placeholder: String, text: Binding<String>) -> some View {
        OptionsControlRow(icon: icon, title: title, availableWidth: availableWidth) {
            TextField(placeholder.loc, text: text)
                .textFieldStyle(.roundedBorder)
                .frame(width: fieldWidth)
                .accessibilityLabel(title.loc)
        }
    }

    // MARK: Roll numbers

    private func prefixBinding(_ keyPath: WritableKeyPath<RollNumbering, String>) -> Binding<String> {
        Binding(
            get: { viewModel.rollNumbering[keyPath: keyPath] },
            set: { newValue in
                let letters = String(newValue.filter { $0.isLetter }.prefix(2)).uppercased()
                guard !letters.isEmpty else { return }
                viewModel.rollNumbering[keyPath: keyPath] = letters
            }
        )
    }

    @ViewBuilder
    private var rollNumberRows: some View {
        OptionsToggleRow(
            icon: "number",
            title: "Number rolls automatically",
            isOn: $viewModel.rollNumbering.enabled,
            info: InfoPopoverContent(
                title: "Number rolls automatically",
                description: "Roll folders use these names instead of the card name. Rename files does not apply to roll folders.",
                pros: ["No more \"Untitled\" cards", "The same card always gets the same roll name"],
                cons: ["A reformatted card is a new roll"]
            ),
            availableWidth: availableWidth
        )

        if viewModel.rollNumbering.enabled {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 14) {
                    prefixField("Camera prefix", placeholder: "A", keyPath: \.cameraPrefix)
                    OptionsNumberField(title: "Camera start", value: $viewModel.rollNumbering.cameraStart, range: 1...9999)
                }
                HStack(spacing: 14) {
                    prefixField("Sound prefix", placeholder: "S", keyPath: \.soundPrefix)
                    OptionsNumberField(title: "Sound start", value: $viewModel.rollNumbering.soundStart, range: 1...9999)
                }
                Stepper(LF("Digits: %@", String(describing: viewModel.rollNumbering.digits)),
                        value: $viewModel.rollNumbering.digits, in: 2...4)
                Toggle("Keep the camera's own reel name (ARRI, RED)", isOn: $viewModel.rollNumbering.keepCameraReelNames)
                Text(viewModel.nextRollSummary)
                    .font(FCType.meta)
                    .foregroundColor(FilmCanTheme.textSecondary)
                Button("Reset Numbering\u{2026}") { showResetAlert = true }
                    .buttonStyle(.bordered)
            }
            .font(FCType.body)
            .optionsIndented()
            .alert("Reset numbering?", isPresented: $showResetAlert) {
                Button("Reset", role: .destructive) { viewModel.resetRollNumbering() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Cards seen before will be numbered again from the start values. Backups already made keep their folder names.")
            }
        }
    }

    private func prefixField(_ title: String, placeholder: String,
                             keyPath: WritableKeyPath<RollNumbering, String>) -> some View {
        HStack(spacing: 6) {
            Text(title.loc)
                .foregroundColor(FilmCanTheme.textSecondary)
                .frame(width: 84, alignment: .leading)
            TextField(placeholder, text: prefixBinding(keyPath))
                .textFieldStyle(.roundedBorder)
                .frame(width: 44)
                .accessibilityLabel(title.loc)
        }
    }

    // MARK: Day and date

    private var dayAdvanceRow: some View {
        OptionsToggleRow(
            icon: "calendar",
            title: "Advance the shoot day automatically",
            isOn: $viewModel.dayAutoAdvance,
            info: InfoPopoverContent(
                title: "Advance the shoot day automatically",
                description: "The shoot day goes up by one (Day01 \u{2192} Day02) after 12 hours without a copy, or after 8 hours when the date has changed since the day's first copy. A night shoot stays on its day past midnight. A card already copied keeps its day. The first backup of the movie uses the day as you typed it."
            ),
            availableWidth: availableWidth
        )
    }

    @ViewBuilder
    private var customDateRows: some View {
        if let preset = model.editingOrganizationPresetBinding {
            OptionsToggleRow(
                icon: "calendar.badge.clock",
                title: SettingsWording.customDateInNames,
                isOn: preset.useCustomDate,
                info: InfoPopoverContent(
                    title: SettingsWording.customDateInNames,
                    description: "Use a specific date for {date}, {time}, and {datetime}.",
                    pros: [
                        "Keeps folder names aligned with shoot day",
                        "Helps re-ingests match previous structure"
                    ],
                    cons: ["Easy to forget to turn off"]
                ),
                availableWidth: availableWidth
            )
            if preset.useCustomDate.wrappedValue {
                DatePicker("Date", selection: preset.customDate, displayedComponents: [.date, .hourAndMinute])
                    .datePickerStyle(.field)
                    .optionsIndented()
            }
        }
    }
}

/// The movie's shoot day, always the one shown at the top of the movie. Saved as it is
/// typed: a click on Run Now does not take the focus out of a field.
private struct ShootDayField: View {
    @ObservedObject var viewModel: BackupEditorViewModel
    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField("Day01", text: $draft)
            .textFieldStyle(.roundedBorder)
            .focused($focused)
            .accessibilityLabel(SettingsWording.shootDay)
            .onAppear { draft = viewModel.effectiveShootDay() }
            .onChange(of: draft) { if focused { viewModel.setShootDay($0) } }
            .onChange(of: focused) { if !$0 { draft = viewModel.effectiveShootDay() } }
            // The stepper at the top of the movie changes the same day. The field keeps the
            // focus after Return, so a day that differs from what is typed is shown anyway.
            .onChange(of: viewModel.effectiveShootDay()) {
                if !focused || $0 != draft.trimmingCharacters(in: .whitespaces) { draft = $0 }
            }
    }
}
