import SwiftUI

/// Copy & Verify: how files are copied, checked, and what happens to files already there.
struct BasicOptionsView: View {
    @ObservedObject var viewModel: BackupEditorViewModel
    let availableWidth: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Copy-engine picker removed: rsync retired, FilmCan is the only engine.
            // "Automatic parallel copy" toggle removed: destination parallelism is
            // now controlled by the Copy mode picker below.

            let verificationInfo = InfoPopoverContent(
                title: "Verification",
                description: "How thoroughly FilmCan confirms each file landed correctly.",
                options: [
                    .init(SettingsWording.verification(.paranoid),
                          good: ["Re-reads the card and every drive from disk, and compares",
                                 "Also catches corruption in memory during the copy"],
                          bad: ["Slower: the card is read a second time"]),
                    .init(SettingsWording.verification(.fast),
                          good: ["Re-reads every file on the drives and compares it with the copy",
                                 "Catches a bad write, even one the drive reported as OK",
                                 "About twice as fast as Paranoid"],
                          bad: ["Re-reads samples of the card, not all of it: an error outside the samples can go unseen"]),
                    .init("Off",
                          good: ["Fastest: nothing is read back"],
                          bad: ["A write error or corruption goes undetected",
                                "The checksum list is written, but nothing proves the drives match it"])
                ],
                notes: ["Paranoid is recommended for safety-critical backups."]
            )

            HStack(spacing: OptionsLayout.spacing) {
                Image(systemName: "checkmark.seal")
                    .font(.title3)
                    .foregroundColor(FilmCanTheme.textSecondary)
                    .frame(width: OptionsLayout.iconWidth)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text("Verification")
                            .font(FCType.itemTitle)
                            .foregroundColor(FilmCanTheme.textPrimary)
                        InfoPopoverButton(content: verificationInfo)
                    }
                }
                .frame(width: optionsResolvedTextWidth(OptionsLayout.basicTextWidth, availableWidth: availableWidth), alignment: .leading)
                Menu {
                    ForEach(VerifyMode.allCases) { mode in
                        Button(action: { viewModel.verificationMode = mode }) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(SettingsWording.verification(mode))
                                Text(mode.description.loc)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text(viewModel.verificationMode.displayName)
                            .lineLimit(1)
                        Image(systemName: "chevron.down").font(.caption)
                    }
                    .padding(.vertical, 6)
                    .padding(.horizontal, 10)
                    .background(FilmCanTheme.card)
                    .cornerRadius(6)
                    .frame(width: optionsResolvedMenuWidth(OptionsLayout.menuWidth + 60, textWidth: optionsResolvedTextWidth(OptionsLayout.basicTextWidth, availableWidth: availableWidth), availableWidth: availableWidth), alignment: .leading)
                }
                .buttonStyle(.plain)
            }

            let copyModeInfo = InfoPopoverContent(
                title: "Copy mode",
                description: "How FilmCan writes to multiple destinations.",
                options: [
                    .init("Automatic",
                          good: [DestinationCopyMode.automatic.description,
                                 "Sensible default — no need to think about it"]),
                    .init("All destinations at once (parallel)",
                          good: ["Reads the source once, writes everywhere together",
                                 "Fastest with multiple SSDs"],
                          bad: ["More bandwidth and disk activity",
                                "Can thrash if destinations share one drive/bus"]),
                    .init("One destination at a time (sequential)",
                          good: ["Gentler on shared buses and hard drives"],
                          bad: ["Re-reads the source for each destination",
                                "Slower total time with multiple destinations"])
                ],
                notes: ["With one destination this setting has no effect."]
            )

            HStack(spacing: OptionsLayout.spacing) {
                Image(systemName: "square.stack.3d.down.right")
                    .font(.title3)
                    .foregroundColor(FilmCanTheme.textSecondary)
                    .frame(width: OptionsLayout.iconWidth)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text("Copy mode")
                            .font(FCType.itemTitle)
                            .foregroundColor(FilmCanTheme.textPrimary)
                        InfoPopoverButton(content: copyModeInfo)
                    }
                }
                .frame(width: optionsResolvedTextWidth(OptionsLayout.basicTextWidth, availableWidth: availableWidth), alignment: .leading)
                Menu {
                    ForEach(DestinationCopyMode.allCases) { mode in
                        Button(action: { viewModel.destinationCopyMode = mode }) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(mode.displayName.loc)
                                Text(mode.description.loc)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text(viewModel.destinationCopyMode.displayName.loc)
                        Image(systemName: "chevron.down")
                            .font(.caption)
                    }
                    .padding(.vertical, 6)
                    .padding(.horizontal, 10)
                    .background(FilmCanTheme.card)
                    .cornerRadius(6)
                    .frame(width: optionsResolvedMenuWidth(OptionsLayout.menuWidth + 100, textWidth: optionsResolvedTextWidth(OptionsLayout.basicTextWidth, availableWidth: availableWidth), availableWidth: availableWidth), alignment: .leading)
                }
                .buttonStyle(.plain)
            }

            OptionsSectionTitle("When files already exist")

            HStack(spacing: OptionsLayout.spacing) {
                Image(systemName: "doc.on.doc")
                    .font(.title3)
                    .foregroundColor(FilmCanTheme.textSecondary)
                    .frame(width: OptionsLayout.iconWidth)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(SettingsWording.ifFileExists)
                            .font(FCType.itemTitle)
                            .foregroundColor(FilmCanTheme.textPrimary)
                        InfoPopoverButton(
                            content: InfoPopoverContent(
                                title: SettingsWording.ifFileExists,
                                description: "What FilmCan does with a file or folder that already exists at the destination.",
                                options: [
                                    .init("Skip",
                                          good: ["Keeps existing destination files untouched"],
                                          bad: ["An out-of-date file at the destination stays out of date"]),
                                    .init("Overwrite",
                                          good: ["Destination ends up matching the source"],
                                          bad: ["Can destroy a destination-only version of the file"]),
                                    .init(OrganizationPreset.DuplicatePolicy.increment.displayName,
                                          good: ["Preserves both versions (adds a counter suffix)"],
                                          bad: ["Can create many duplicates over time"]),
                                    .init(OrganizationPreset.DuplicatePolicy.ask.displayName,
                                          good: ["You decide per file"],
                                          bad: ["Interrupts unattended runs"])
                                ]
                            )
                        )
                    }
                }
                .frame(width: optionsResolvedTextWidth(OptionsLayout.basicTextWidth, availableWidth: availableWidth), alignment: .leading)
                Menu {
                    ForEach(OrganizationPreset.DuplicatePolicy.choices) { policy in
                        Button(policy.displayName) { viewModel.duplicatePolicy = policy }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text(viewModel.duplicatePolicy.displayName)
                        Image(systemName: "chevron.down")
                            .font(.caption)
                    }
                    .padding(.vertical, 6)
                    .padding(.horizontal, 10)
                    .background(FilmCanTheme.card)
                    .cornerRadius(6)
                    .frame(width: optionsResolvedMenuWidth(OptionsLayout.menuWidth + 100, textWidth: optionsResolvedTextWidth(OptionsLayout.basicTextWidth, availableWidth: availableWidth), availableWidth: availableWidth), alignment: .leading)
                }
                .buttonStyle(.plain)
            }

            if viewModel.duplicatePolicy == .increment {
                HStack(spacing: OptionsLayout.spacing) {
                    Color.clear
                        .frame(width: OptionsLayout.iconWidth, height: 1)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text("Counter style")
                                .font(FCType.itemTitle)
                                .foregroundColor(FilmCanTheme.textPrimary)
                            InfoPopoverButton(
                                content: InfoPopoverContent(
                                    title: "Counter style",
                                    description: "Defines the suffix format when using Add counter. Example: `_001` produces file_001, file_002, etc.",
                                    pros: [
                                        "Keeps duplicates organized and predictable",
                                        "Supports zero-padded counters"
                                    ],
                                    cons: [
                                        "Only used when Add counter is selected",
                                        "Inconsistent styles can clutter naming"
                                    ]
                                )
                            )
                        }
                    }
                    .frame(width: optionsResolvedTextWidth(OptionsLayout.basicTextWidth, availableWidth: availableWidth), alignment: .leading)
                    TextField("_001", text: $viewModel.duplicateCounterTemplate)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(.body, design: .monospaced))
                        .frame(width: optionsResolvedMenuWidth(OptionsLayout.menuWidth, textWidth: optionsResolvedTextWidth(OptionsLayout.basicTextWidth, availableWidth: availableWidth), availableWidth: availableWidth), alignment: .leading)
                }
            }

            OptionsToggleRow(
                icon: "checkmark.shield",
                title: "Re-verify on resume",
                subtitle: "Re-reads the card and the copies already on the drives before skipping them",
                isOn: $viewModel.reVerifyExistingOnResume,
                info: InfoPopoverContent(
                    title: "Re-verify existing files on resume",
                    description: "When resuming a backup, read each file already backed up again, on the card and on every drive, and compare both with the checksum list. A damaged copy is copied again.",
                    options: [
                        .init("Off (trust size and date)",
                              good: ["Fast resume: only a file whose date changed is read again on the card"],
                              bad: ["Won't see a copy damaged on a drive"]),
                        .init("On (re-read card and copies)",
                              good: ["Finds a file replaced on the card, and a copy damaged on a drive"],
                              bad: ["Slower: reads every file already backed up, on the card and on each drive"])
                    ],
                    notes: ["Use it when you doubt the card or a drive."]
                ),
                availableWidth: availableWidth
            )

            OptionsToggleRow(
                icon: "arrow.triangle.2.circlepath",
                title: "Force re-copy",
                subtitle: "Copies every file again, even those already backed up. A file another app put there is kept.",
                isOn: $viewModel.forceRecopy,
                info: InfoPopoverContent(
                    title: "Force re-copy",
                    description: "Whether a re-run copies files that are already backed up.",
                    options: [
                        .init("Off (resume skip)",
                              good: ["On each destination, skips the files in its checksum list and still present",
                                     "Fast re-runs — only new/changed files are copied"],
                              bad: ["A file deleted from a destination is re-copied (presence is checked)"]),
                        .init("On (force re-copy)",
                              good: ["Re-copies every file FilmCan had backed up"],
                              bad: ["Slower — ignores the checksum list entirely",
                                    "A file another app put there still follows “If a file already exists”"])
                    ],
                    notes: ["With a {date} folder template, resuming on a different day re-copies into that day's folder (earlier files aren't matched)."]
                ),
                availableWidth: availableWidth
            )
        }
    }
}
