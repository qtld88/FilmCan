# FilmCan — Agent Instructions

## What This Is

macOS SwiftUI app for automated camera card backup. Single copy engine: the **FilmCan Engine** (`CustomCopierService`, the fan-out copier) — Swift-only. The rsync engine (code + UI) was removed in 1.2.x; `RsyncOptions`/`CopyEngine` models replaced by `EngineOptions`/`DefaultExcludes` in 1.3.x. Note: the build still bundles the rsync binary **only** because its libs ship `libxxhash.0.dylib`, which `XXHash.swift` dlopen's for xxh128 verification (`Resources/rsync/lib/<arch>/`). Dropping the rsync binary requires vendoring just libxxhash first (tracked in technical-debt). macOS 13+, Swift 5.9, Xcode 15+.

## Quick Start

```
open FilmCan/FilmCan.xcodeproj   # XcodeGen-generated — do not edit the .xcodeproj directly
```

After editing `project.yml`: `xcodegen generate` then reopen.

## Project Structure

```
FilmCan/Sources/
├── App/             # FilmCanApp.swift (@main entry), MainView, SettingsView
├── Views/           # All SwiftUI views (tabs: Backup, History, Settings, About)
├── ViewModels/      # ObservableObjects, especially TaskState
├── Services/        # CustomCopierService, NotificationService, WebhookService, etc.
├── Models/          # DriveInfo, TaskResult, Preset, HistoryEntry, etc.
├── Utilities/       # Logger, HashListGenerator, DiskArbitration helpers
├── QuickCopy/       # Finder Services / Dock-drop copy window (see "Quick Copy" below)
└── Resources/       # Assets, entitlements
```

Local data lives in `~/Application Support`.

`FilmCan/build/` (DerivedData) and `FilmCan/dist/` (staged .app, DMG) are local build artifacts — exclude them from searches.

## Key Commands

| Action | Command |
|--------|---------|
| Build/Run | Open `.xcodeproj` → Cmd+R |
| Regenerate project | `xcodegen generate` (run in `FilmCan/`) |
| Release build | `FilmCan/scripts/package_release.sh` (universal binary + customized DMG) |
| Run tests | Xcode Cmd+U (`FilmCanTests` target). No shared scheme is committed — `xcodebuild test` only works after Xcode auto-generates one |
| QA checklist | `docs/smoke-qa-checklist.md`: tiers A (release + failure scenarios), B (screenshots), C (run when listed files changed), D (optional); status per row. `docs/qa.md` is superseded |

## Architecture Notes

- **Single copy engine**: `CustomCopierService` (the FilmCan Engine — Swift-only, no external deps), driving the `FanOutCopier` actor. Stop is clean and a re-run resumes from the on-disk manifest; duplicate detection supported. `pause()` only sets flags — the fan-out engine never reads them, so there is no real Pause (Quick Copy deliberately has Stop only). The rsync engine (`RsyncService`) was fully removed in 1.2.x — nothing shells out to rsync at runtime. **Build-time**, Homebrew rsync ≥ 3.4.0 is still required: the "Embed rsync" phase in `project.yml` harvests the binary + dylibs (incl. `libxxhash.0.dylib`) into `Resources/rsync/`.
- **Fan-out engine**: `FanOutCopier` (Swift actor) handles N-sources → M-destinations in one pass. One `BoundedChannel<Chunk>` per destination; source is read once and broadcast. Paranoid verify re-reads both source and dest from disk with `F_NOCACHE`. See `docs/architecture.md`.
- **Eject guard**: `TransferViewModel.startTransfer` (every run: main, concurrent worker, Quick Copy) leases its source + destination volumes in `VolumesInUse` until the run ends. `FinderEjectGuard` (DiskArbitration unmount-approval callback, started at launch) dissents any unmount of a leased volume, so Finder/diskutil eject fails; Force Eject is not covered. In-app eject goes through `VolumeEjectFlow` (busy check, unsealed-card warning, `DriveEjector`); `EjectButton` is the per-card icon.
- **Several main windows**: File › New Window opens another `WindowGroup(id: "main")` window. Menu hotkeys and window-wide broadcasts (Refresh Drives, quick-tour notifications) are NotificationCenter broadcasts, so receivers must guard `MainWindowTarget.shouldHandle(in: hostWindow)` (only the frontmost main window acts). File › New Quick Copy Window → `QuickCopyCoordinator.openEmpty()`.
- **Entry point**: `FilmCanApp.swift` — creates `MainView` window and `SettingsView`. No storyboards.
- **No CI, no linter, no formatter, no pre-commit hooks** — bare Xcode project.
- **Automated tests**: `FilmCan/Tests/` (98 files, ~830 test functions, real temp-dir disk I/O, no mocks) — `FanOutCopierIntegrationTests` (progress monotonicity, per-dest resume, sound routing, cancel/partial), `FanOutCopierSafetyTests` (cancel/unwritable), `ASCMHLWriter/Reader/Chain/Conformance` (validated against the reference `ascmhl` CLI), `C4HashTests`, `OrganizationTemplateTokenTests`, the Quick Copy suites (`QuickCopyFormModelTests`, `QuickCopyIntegrationTests`, `MediaKindGuesserTests`, `QuickCopyServiceProviderTests`, `OrganizationPresetDecodingTests`), plus Catalog, card seal, phone push, report and roll-numbering suites.
- **State pattern**: `@StateObject` in views, `@Published` in ObservableObjects. `TransferViewModel` is the single source of truth for backup runs.

## Fan-Out Engine — Key Details

- `FanOutCopier` is a Swift **actor**; all mutable state (`completedFilesByDest`, `verifiedFilesByDest`, `verifiedBytesByDest`) is actor-isolated.
- `DestWriterResult.writtenFilePath` carries the **exact written path** (accounting for organization presets). Use this — never reconstruct the path from `destPath + rootName`.
- **Verify bar monotonicity**: each writer task snapshots `verifiedAtStart = await verifiedBytesForDest(dest)` before copy starts. Copy-phase progress emits carry this value so the verify bar never resets to 0% during the next file's copy.
- **Disk space pre-flight**: `FanOutCopier.run()` checks `DriveUtilities.liveAvailableBytes` against each dest's **needed** bytes (post-resume subset) before touching any file. Throws `Error.insufficientSpace` with a user-friendly message.
- **Verify modes**: Fast and Paranoid both re-read every destination file from disk and compare it to the copy-time source hash; Paranoid also re-reads the source. **Paranoid settle**: when any destination needs `F_FULLFSYNC` (exFAT USB, some SD cards may ignore the flush), every destination file is re-read at least `FanOutCopier.fullFsyncSettle` (1 s) after it was written (`DestWriterResult.finalizedAt`, monotonic `systemUptime`; `settleRemaining`). It used to be a fixed 1 s from verify-lane pickup: same minimum gap, never a longer wait, and the source re-read no longer waits. Fast never waits (no evidence the settle prevents anything; adding it to Fast would slow small-file cards a lot). Rule from the owner: a change reaches `main` only if it is proven not slower and not less safe. **Fast is the mode most users run: the owner wants it as safe as possible and as fast as possible (faster than what OffShoot announces).** Weigh every change to it against both; changing verification behaviour needs the owner's go-ahead.
- **Never an incomplete file** (session 1): `DestWriter.finalize` refuses a temp whose byte count differs from the source (`sizeMismatch`); a source read error mid-file discards the temp and fails that file per destination (not a run-level throw, the dest is not marked dead); a flush/close/rename failure removes the temp. A Paranoid source re-read that yields nothing is a verification failure. Source corruption deletes only files this run wrote. `run()` closes every manifest as partial before throwing.
- **Never overwrite without consent** (session 3): a manifested file whose source changed is a pre-flight conflict (`ConflictScanner` kind `differsFromManifest`), resolved by the duplicate policy; an unanswered Ask/Verify keeps the existing file. Every planned file must resolve to its own path at each destination (case/normalization insensitive) or the run stops with `duplicateTargetPaths` before any write. The duplicate prompt carries the list and asks file by file ("Apply to all" answers the rest). Roll names go through `OrganizationTemplate.rollNameAsWritten` (no leading dot). The main window refuses several loose files, like Quick Copy.
- **Stop during verification** (session 5) is a cancellation, not a mismatch; a failed card status is never overwritten by a late active. Sequential copy: a waiting destination the user stopped is skipped and reported cancelled.
- **Fan-out result explosion**: `TransferViewModel.explodeFanOutResult` converts one aggregate `TransferResult{destinationResults:[N]}` into N per-dest records so history and notifications show correct ✓/✗ per destination.
- **Organization preset**: `FanOutCopier.Configuration` carries `organizationPreset` and `copyFolderContents`. Path resolution uses `OrganizationTemplate.resolve` in `processSource` per writer task.
- **Copy folder contents only** (`FanOutCopier.isFlatRoll`: `copyFolderContents`, roll name neither assigned nor disambiguated): the roll folder is the folder holding the files (dest or preset folder), so `ascmhl/`, `roll.json`, ledger sit there, shared by every card dumped there (one writer per folder, no cross-run "-N"). Resume skips a flat entry on a matching mtime, else only on a matching source hash. Report/catalog list `flatRollFiles`, never the folder. Rolls written before the fix keep `<folder>/<card>/ascmhl/` (read-only fallback, never migrated). Tests: `CopyFolderContentsManifestTests`.
- **Per-destination resume**: a file present+recorded at one destination but missing at another is copied **only where missing** (`destsNeeding(_:)`); the up-to-date destination skips it. Per-dest `skippedByDest`/`bytesTotalByDest` drive the UI. The progress bar spans the **whole job** (already-present + this run) — the per-dest counters (`finalizedBytesByDest`, `verifiedBytesByDest`, `completedFilesByDest`) are **seeded** with the resumed portion so the bar reads e.g. 30/500 not 0/470.
- **Copy bar = finalized + current file**: `finalizedBytesByDest` counts bytes actually renamed into place (what Finder shows); the live bar adds only the *current* file's in-flight bytes. On stop, `emitCancelled` snaps every in-progress dest back to finalized. Increment uses the planned `sourceSize` (same units as the bar total) so it reaches exactly 100%.
- **Resume reads the latest manifest ON DISK** (`ASCMHLChain.latestManifestFileName`), sealed *or* partial — a cancelled run writes a partial manifest (no chain entry), so chain-only lookup would miss it. A damaged latest generation is skipped for the previous readable one. Only **xxh128** entries count for resume (an md5/xxh64 entry from another tool proves nothing); carried entries keep their algorithm, `hashdate` and `action`. `ASCMHLChain.planGeneration`: the next complete run takes the number of unchained FilmCan partials and deletes them once chained (no hole; the reference `ascmhl` loads every `.mhl` in the folder). An unreadable `ascmhl_chain.xml` is never rewritten: it is renamed `ascmhl_chain.xml.unreadable-<stamp>Z` and the seal fails (→ `manifestUnsealedReason` warning). `lastmodificationdate` is ISO 8601 (`xs:dateTime`); the reader also accepts the pre-fix integer epoch.
- **Writability preflight**: `run()` probes each destination (write+delete a `.filmcan-writeprobe`) and throws `Error.destinationUnwritable` before copying. A mid-copy write/finalize/verify failure or source corruption emits a per-dest `.failed` so the card flips red live while other dests continue.

## Movies only (no presets)

A movie is the only kind of settings (spec `docs/specs/2026-11-15-films-only.md`). Each movie keeps its own `OrganizationPreset` record (`ownerFilmId == movie id`, pointed at by `selectedOrganizationPresetId`); the engine path is unchanged. Shared presets are gone: `FilmPresetOwnership.migrateToFilmsOnly` (adopt, delete shared, delete orphans) runs once at `ConfigurationStorage.load`. New movies come from `FilmStarter` (blank / Netflix Ingest / like another) or a `.filmcan-movie` file (`MovieSettingsFile`, Models/FilmsOnly.swift); the "+" button shows `NewMovieChoice`. Quick Copy reads the picked movie's own record (`QuickCopyFormModel.selectedPreset`), never writes it. The "Organize folders" on/off switch is gone (2026-12-18): `FilmPresetOwnership.bringBackSetAside` (inside `migrateToFilmsOnly`) points a movie left on "Off" with a set-aside record back at it, rewritten to run exactly as "Off" did. Verification labels: Paranoid / Fast check / Off everywhere.

## Features added in the 1.3.x trial merge (Nov 2026)

Merged to `main` from `qt1/essai` on 2026-11-16. User docs in `docs/features/`.

- **Card seal**: `CardSealService` writes `<source>/.filmcan/seal.json` (`CardSeal`) after a run. `shouldSeal`: the seal covers the engine's `RunPlan` (files enumerated at run start, never a re-walk), and every planned destination must prove every planned file by hash (`DestResult.verifiedSourcePaths`: verified this run, or skipped on resume from a verified manifest, or re-hashed when `UnverifiedLedger` lists it as written with Verification Off). Verification Off, ignored unreadable items and the demo movie never seal. Skip policy hash-compares an unmanifested homonym (identical → inscribed; different → `.conflict`, dest fails). Seal schema 2 adds mtime; v1 seals read as not sealed. Best-effort: a seal write failure never fails the backup. `SealState` feeds the badge and the eject guard.
- **Catalog** (`MediaCatalog`, `MediaCatalogStore` → `~/Library/Application Support/FilmCan/catalog.json`, `CatalogView`, `CatalogWindowController`): rolls per movie; the standalone window follows the selected movie tab. A card is recognised by its clips (`CardFingerprint`: `name|size|modified` of files ≥ 1 MiB, or ≥ 64 KiB on a card with none that big such as short sound takes; folders ignored), whatever roll name it got. Matching (`CardFingerprint.matchingClipCount`) accepts one whole-hour date shift (≤ ±14 h) for the whole card, because FAT32/exFAT store local time and a time-zone or DST change shifts every date. Drives compare by volume UUID, never by volume name.
- **Roll names**: `RollNumberer` (per-movie counters, card key = volume UUID + root; ARRI/RED keep their reel name), `RollNumbering` (day auto-advance), `GenericCardName` + `GenericRollNameScanner` ("Untitled" cards get `Untitled_NN`), `RollIdentity` (`<rollFolder>/.filmcan/roll.json`: same card = resume, other card with same name = own folder). Settings › Recognition (`RecognitionGuide`, `CameraCardDetector`).
- **PDF report** (`BackupReport`, `BackupReportWriter`): per roll, up to 3 stills per video via AVFoundation (MXF only with Apple Pro Video Formats; BRAW/R3D/ARRIRAW get none). Status per file; a checksum only when the checksum list proves it (xxh128, same size, not a Verification-Off write); rendered off the main thread; written even with the log off. `ReportArchive` keeps a local copy under `<base>/<film>/<day>/<drive>/`. `ReportRecreation` rebuilds a report after the fact from the drive's checksum list, never inventing a checksum.
- **Phone push** (`PhonePush`, `Settings/PhonePushQRBlock`, `QRCodeImage`): no local server. A random `filmcan-…` topic on `https://ntfy.sh`, subscribed by QR code. The topic is the secret and lives in preferences, not the keychain. Custom mode keeps the user's own ntfy URL + token.
- **Secrets**: `KeychainStore` (service `com.filmcan.app`, `kSecAttrAccessibleAfterFirstUnlock`) holds `ntfyBearerToken` and `webhookHeaders`. `SecretsMigration` (at launch) moves pre-`5856ad4` plaintext `UserDefaults` copies into the keychain, then turns a legacy `webhookSecret` into an `Authorization: Bearer` header when no header is set (nothing else reads `webhookSecret`). ntfy titles with non-ASCII characters are sent RFC 2047-encoded (`WebhookService.ntfyHeaderValue`); a rejected ntfy URL is logged as scheme + host only (the topic is the secret). Token loss on update: see Conventions.
- **Speed advice** (`SpeedAdvice` pure rules, `SpeedAdviceProbe`, `NetworkSpeedProbe`): one note before the copy, one sentence after.
- **Demo mode** (`DemoSession`, debug `DemoMode`): "Try with made-up cards" runs a real copy on folders; `stop` removes everything tied to the demo movie only.
- **Calmer main screen** (`MainScreenSummary`): shoot-day stepper + sentence under Run.
- **Repair / Verify data** (session 5): repair from a sibling covers every roll (`DestResult.mhlPaths`) and succeeds only if every file lands and reads back; repair from source reuses the run's shoot metadata (`RunContext.shootMetadata`). Verify data resolves rolls with the run's names, preset, tokens and Camera/Sound tags. Netflix auto-fix (`NetflixNameValidator.fixedRollNames`) names the roll at the destination only, never the card. The Copy order option is gone (it never reached the engine); its saved field stays readable.
- **Run click stays fluid**: `startTransfer` reads every drive fact once off the main thread (`TransferViewModel.probeRun` → `RunProbe`: card keys, camera detection, capacities, IOKit `DriveInfo`) and uses it at the same steps; it claims the run (`isTransferring`, `activeConfigId`) before that suspension. The "already copied" check reads clip keys with `CardFingerprint.keys(forSources:)` (detached) and `BackupEditorView.isPreparingRun` blocks a second click meanwhile. Logs are written with `BackupLogWriter.writeFanOutLogsOffMain`. `DriveListTicker` is the one app-wide 6 s tick + mount/unmount observer behind `.filmCanDriveListChanged` (windows attach/detach).

## Netflix Ingest & Camera/Sound Routing

- **Netflix Ingest preset** (`OrganizationPreset.netflixIngest()`, name `OrganizationPreset.netflixIngestName`): camera template `{date}_{episode}_{day}_{unit}/Camera_Media/{cameraFormat}`, sound template `{date}_{episode}_{day}_{unit}/Sound_Media`. Roll folder auto-appended. Scaffolds sibling `Reports/` + `Sound_Media/`. Shoot metadata = `BackupConfiguration.episode/day/unit/cameraFormat` → `ShootMetadata` tokens.
- **Camera/Sound per source**: `SourceMediaKind` (camera/sound), tagged in `BackupConfiguration.sourceMediaKinds[path]` (absent ⇒ camera). `OrganizationTemplate.resolve(…, mediaKind:)` picks the sound template for sound sources; threaded through `FanOutCopier.Configuration.sourceMediaKinds` → `resolveDestFilePath/resolveRollFolder(mediaKind:)`. Each sound roll gets its own `ascmhl/`, verify and resume — identical treatment, just under `Sound_Media/`.
- **Editable templates**: `config.cameraFolderTemplate` / `config.soundFolderTemplate` override the Netflix preset's paths (applied in `TransferViewModel.resolveOrganizationPreset`, gated to the Netflix preset). Edited in **Movie settings › Destinations › Folder layout** (as a tree, or as text).
- **Sound auto-detect**: `config.soundAutoDetectEnabled` + `soundAutoDetectPatterns`. `BackupEditorViewModel.refreshAutoDetectedSoundSources()` mirrors the camera detector — adds matching drives to sources AND tags them Sound, live on pattern/enable/drive-refresh.
- **ASC MHL**: `ASCMHLWriter` (generation-aware, lazy dir creation, skips empty generations) + `ASCMHLChain` (C4-hashed `ascmhl_chain.xml`) + `ASCMHLReader`. `MHLWriting` protocol abstracts ASC MHL vs `SimpleMHLWriter` (hidden `.filmcan/hashlists/<roll>.mhl`), chosen by `config.hashListStyle`. `NetflixNameValidator` enforces prohibited chars + unique roll names. See `docs/features/netflix-ingest.md` and `docs/reference/netflix-asc-mhl-requirements.md`.

## Quick Copy (Finder)

Finder right-click → Services → "FilmCan Copy" (or a Dock-icon drop) opens a small window, copies with the same fan-out engine, and never shows the main window. User doc: `docs/features/quick-copy.md`. Spec: `docs/superpowers/specs/2026-10-15-quick-copy-design.md` (gitignored, local).

- **Layout**: ~900 pt window, two columns (Copy From + Settings left, Save To right); the preset summary is a row of chips (details in the tooltip); the folder tree is shared and fully expanded.
- **Units** (`Sources/QuickCopy/`): `QuickCopyFormModel` (pure struct: form → temporary `BackupConfiguration` + run `OrganizationPreset`, blockers, folder-tree preview), `MediaKindGuesser` (Camera/Sound from content), `QuickCopySession` (one window's state + its own `TransferViewModel(isBackgroundWorker: true)`), `QuickCopyViews`, `QuickCopyCoordinator` (`@MainActor` singleton: one `NSWindow` + `NSHostingView` per request, launch flag, auto-quit, hides the SwiftUI main window), `QuickCopyServiceProvider` (`NSServices` handler).
- **Hooks in existing code**: `TransferViewModel.startTransfer(config:organizationPresetOverride:)` (the run preset travels outside the config because the `offOrganization*` fallback drops `soundFolderTemplate`) and `markAsUsed` only for configs that exist in storage. `FilmCanApp` registers the services provider, handles `application(_:open:)` and Dock reopen, and counts running quick copies in the quit guard. `Info.plist` declares `NSServices` + `CFBundleDocumentTypes` (rank Alternate).
- **Temporary config**: never written to `configs.json`. Presets: `OrganizationPreset.projectName` / `hashListStyle` are read only by Quick Copy.
- **Launched-for-quick-copy** = request within 10 s of `NSRunningApplication.current.launchDate`; then the main window is hidden and FilmCan quits when the last Quick Copy window closes and nothing else runs.
- **Known limits**: Stop only (no Pause). Two or more loose files in one selection are blocked. The engine reason is gone (rolls that resolve to one folder now share one `ASCMHLWriter`, one generation listing all: `test_twoLooseFiles_shareAscmhlFolder_oneGenerationListsBoth`); lifting the blocker is a product decision. Picking a movie also adds its mounted sources + destinations (`FilmDriveDetector`: own paths that exist + auto-detect rules, read-only — the editor's rule matching delegates to it); switching movie removes only what the previous one added. The open window follows the drives (`QuickCopySession.startFollowingDrives` → `QuickCopyFormModel.updateFilmDrives`; a removed card stays out until replugged, a missing destination stays listed, is skipped by Run with a warning — `runDestinations` — and Run is blocked only when none is connected). Card detection (main window and Quick Copy, both through `FilmDriveDetector.detectedCardRole`) skips drives holding a `roll.json` (`holdsBackup`); a drive already saved in a movie's sources is not removed. A Quick Copy is filed under the film picked in its window (`startTransfer(recordAs:)` rewrites only the history/catalog record's id+name — the run keeps the temporary config, since a stored id would make `startTransfer` swap in the film's own sources); without a film its history entry is saved but not listed. It does not consume the film's roll numbering/day auto-advance. `RunContext` / `verifyAlreadyBackedUp` / `repairFromSource` do not know the override preset (the Quick Copy UI never calls them).
- **Manual gate**: `docs/smoke-qa-checklist.md` → Tier C3 (Quick Copy) and C4 (eject), rest in Tier D. Unit tests cannot cover Services registration, window hiding or auto-quit.
- To run a branch build without touching `/Applications`: `xcodebuild build -project FilmCan/FilmCan.xcodeproj -scheme FilmCan -configuration Debug -destination platform=macOS -derivedDataPath FilmCan/build/qc`, then `open FilmCan/build/qc/Build/Products/Debug/FilmCan.app`. Quit other FilmCan copies first (same bundle id).

## Fan-Out UI Components

| Component | File | Purpose |
|-----------|------|---------|
| `FanOutProgressBar` | `Views/Components/FanOutProgressBar.swift` | Two-color bar: copy=yellow fill, verify=green overlay (Offshoot-style) |
| `InlineFanOutProgress` | `Views/Components/InlineFanOutProgress.swift` | Per-dest progress row: bar + speed + ETA + current file + status badge |
| `FailedDestRetryPanel` | `Views/Components/FailedDestRetryPanel.swift` | Retry sheet after partial fan-out failure |
| `DriveFlushBanner` | `Views/Components/DriveFlushBanner.swift` | "DO NOT UNPLUG" banner while a destination that needs F_FULLFSYNC (any external drive, exFAT, NTFS, network share) is copying |
| `DriveCapacityBar` | `Views/Components/DriveCapacityBar.swift` | Capacity bar, left to right = used · to copy · free (same order as the vertical bar bottom-up); used by Save To cards and Quick Copy |
| `FolderTreePreview` | `Views/Components/FolderTreePreview.swift` | Resolved destination folder tree, always fully expanded; "Folders on every drive" when all destinations match, else one per drive (main window Save To + Quick Copy) |
| `CameraSoundSwitch` | `Views/Components/CameraSoundSwitch.swift` | Two-position Camera/Sound switch (either side flips it); main window source cards + Quick Copy rows |
| `FCCard` | `Views/Components/FCCard.swift` | Shared card chrome for the main window and Quick Copy |

Progress is mounted **inside each destination card** in `DestinationListView` — not in a separate block below.

## Known Technical Debt

`docs/technical-debt.md` is canonical (refreshed 2026-11-16) — read it there, don't trust summaries copied elsewhere (this file's copy drifted once already). Headline areas: progress/verification state scattered, duplicate-detection branches intertwined, CustomCopierService/FanOutCopier complexity, HistoryView mixing logic and UI, nondeterministic drive refresh, log/hashlist lifecycle spread, dormant code.

## Conventions

- SwiftUI with MVVM — views stay thin, logic in ViewModels/Services
- No generated code beyond XcodeGen's project file
- Privacy-sensitive APIs (camera, removable storage) — entitlements in `FilmCan.entitlements`
- Release script (`scripts/package_release.sh`) creates a universal DMG (arm64 + x86_64), **still NOT notarized** (no Apple creds or network needed). Downloaders must get past Gatekeeper on the first launch. On macOS 15 and later, they click **Open Anyway** in System Settings > Privacy & Security. On macOS 13 and 14, they right-click the app and choose Open. The script signs with a **self-signed `FilmCan Release` certificate**, resolved by name, falling back to ad-hoc with a warning when absent, and fails the build if the designated requirement comes back cdhash-based. `project.yml` keeps `CODE_SIGN_IDENTITY: "-"` on purpose — the script's final `codesign --force --deep` replaces Xcode's signature anyway.
- **The saved ntfy token still disappears on update, and the certificate does NOT fix it.** The gate is the keychain **partition list**, pinned to `cdhash:` because a self-signed root is not Apple-anchored; normally-signed apps get a stable `teamid:`. Seven approaches were measured and all failed — read `docs/release.md` before touching signing, and do not re-derive a fix from the designated-requirement string.
- Docs are in `docs/` — `architecture.md`, `technical-debt.md`, `qa.md`, `contributing.md`
