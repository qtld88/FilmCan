# Smoke QA 2026-12-10 Fixes — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Fix the lies, dead UI and cheap UX bugs found by the smoke QA pass of 2026-12-10 (`~/FilmCanQA/results.md`, build main `46bb426`), without changing what Fast or Paranoid verification does.

**Architecture:** Each fix sits at the narrowest layer that owns the wrong value: `DestResultBuilder` / the seal loop in `FanOutCopier` for result truth, `TransferViewModel` for what the UI and history receive, the SwiftUI views only for mount/visibility bugs. Every logic change is a pure static function or an existing pure type, so it gets an XCTest in an **existing** test file (a new test file needs `xcodegen generate`).

**Tech Stack:** Swift 5.9, SwiftUI, XCTest, XcodeGen. Worktree `.claude/worktrees/qa-fixes`, branch `qt1/qa-fixes-2026-12-11` from `main` `46bb426`.

---

## Ground rules

- Test command per task (never two xcodebuilds on `build/qa` at once), run from `FilmCan/`:
  `xcodebuild test -project FilmCan.xcodeproj -scheme FilmCan -destination platform=macOS -derivedDataPath build/qa -only-testing:FilmCanTests/<Class>`
- Full suite at the end of each tier (same command without `-only-testing`).
- Verification behaviour (what is re-read, when, Fast vs Paranoid) is **not** changed. Owner rule (CLAUDE.md).
- Commit after each task. No merge, no push.
- Overlap: `qt1/alphareplica-top5` (unmerged) also edits `TransferViewModel.explodeFanOutResult` (warning → `destinationWarning(dr)`) and the `catch` of the fan-out run (→ `failedRunResult`). Expect small conflicts in Tasks A1 and A4; resolve by keeping both changes (gate `destinationWarning` on `dr.success` the same way).
- Task 0 (done): the committed `project.pbxproj` referenced 3 deleted files; regenerated with `xcodegen generate` and committed.

## Triage of results.md

| QA row | Tier | Task |
|---|---|---|
| #8 B1 "footage is safe" on a dead drive | A | A1 |
| #8/#12 "Verification mismatch" for a lost drive | A | A1 |
| #11 failed dest manifest sealed, no `<filmcan:partial>` | A | A2 |
| #3 / G3 no "DO NOT UNPLUG" banner | A | A3 |
| #20a space error filed under wrong dest, names folder; #6/#8 log "Bytes X of X" | A | A4 |
| #8 no Retry panel (#9, #10 blocked) | A | A5 |
| #8 obs capacity bar "Not enough space" after success; #17/#18 false space popup on rerun | B | B1 |
| M7 obs / #20a subtitle wording | B | B2 |
| G7 generic-card alerts on every tab open | B | B3 |
| G7 context menu only on the path line | B | B4 |
| #17 "at m16, m16"; #14 "1 files" | B | B5 |
| #4, #7, #16 checklist rows | B | B6 |
| Rename before verify (#12), Stop waits for paranoid re-read (#6b), MHL in Verification Off (#16), `wasVerified` meaning | C | owner decision |
| `refreshAllDriveData` 0.2–3.6 s on main (G7), speed readout lags (G2/#4) | C | needs investigation plan |
| False space popup when a dest is *partly* backed up (#8 resume) | C | editor needs post-resume bytes: design choice |
| Source folder named `ascmhl` (#4 bug), duplicate-card sheet wording (#4/#5/M1 obs), killed run leaves no history (#15), Sparkle App Management error (G8), About row overflow (L10), Movie settings overlap (G7), `package_release.sh` without xcodegen (G8) | C | follow-up |

---

## Tier A — lies and dead UI

### Task A1: A failed destination is never "safe and hash-verified", and a lost drive is not a "verification mismatch"

**Files:**
- Modify: `FilmCan/Sources/Services/FanOutCopier.swift` (`DestResultBuilder.build`, ~line 106)
- Modify: `FilmCan/Sources/ViewModels/TransferViewModel.swift` (`explodeFanOutResult`, ~line 972)
- Test: `FilmCan/Tests/ExplodeFanOutResultTests.swift`

- [ ] **Step 1: Failing tests** (append to `ExplodeFanOutResultTests`)

```swift
    func test_failedDest_neverGetsSafeAndVerifiedWarning() {
        let vm = TransferViewModel()
        var dr = DestResult(destinationPath: "/Volumes/SHUTTLE_B", displayName: "SHUTTLE_B")
        dr.success = false
        dr.failureReason = .ioError("The file couldn't be saved.")
        dr.manifestUnsealedReason = "No such file or directory"
        var fanOut = TransferResult(configurationName: "M", destination: dr.destinationPath,
                                    startTime: Date(), endTime: Date(), success: false)
        fanOut.destinationResults = [dr]
        let r = vm.explodeFanOutResult(fanOut, configName: "M")[0]
        XCTAssertNil(r.warningMessage)
        XCTAssertFalse(r.success)
    }

    func test_failureCause_ioFailureWinsOverVerifyLabel() {
        XCTAssertEqual(DestResultBuilder.failureCause(failures: [.ioError("gone")], verificationFailed: true,
                                                      destPath: "/tmp/x", exists: { _ in true }),
                       .ioError("gone"))
    }

    func test_failureCause_verifyOnlyKeepsVerifyLabel() {
        XCTAssertEqual(DestResultBuilder.failureCause(failures: [], verificationFailed: true,
                                                      destPath: "/tmp/x", exists: { _ in true }),
                       .verify)
    }

    func test_failureCause_driveGoneSaysDisconnected() {
        XCTAssertEqual(DestResultBuilder.failureCause(failures: [], verificationFailed: true,
                                                      destPath: "/Volumes/SHUTTLE_B/m12", exists: { _ in false }),
                       .ioError(DriveUtilities.driveNotConnectedMessage(driveName: "SHUTTLE_B")))
    }
```

- [ ] **Step 2: Run, expect FAIL** — `-only-testing:FilmCanTests/ExplodeFanOutResultTests`.

- [ ] **Step 3: Implement** — in `DestResultBuilder`:

```swift
    func build(skipped: Int = 0) -> DestResult {
        let ok = success && !verificationFailed
        return DestResult(
            // ...unchanged fields...
            failureReason: ok ? nil : Self.failureCause(failures: failures,
                                                       verificationFailed: verificationFailed,
                                                       destPath: destPath),
            // ...
            manifestUnsealedReason: ok ? manifestUnsealedReason : nil,
            // ...
        )
    }

    /// The cause the user reads. A lost drive or an I/O error is the cause; the
    /// verify re-read that failed after it is only a symptom.
    static func failureCause(failures: [DestFailureReason], verificationFailed: Bool,
                             destPath: String,
                             exists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) })
        -> DestFailureReason? {
        if let drive = DriveUtilities.disconnectedDriveName(for: destPath, exists: exists) {
            return .ioError(DriveUtilities.driveNotConnectedMessage(driveName: drive))
        }
        if let concrete = failures.first(where: { $0 != .verify }) { return concrete }
        return verificationFailed ? .verify : failures.first
    }
```

In `explodeFanOutResult`: `warningMessage: dr.success ? Self.manifestUnsealedWarning(dr.manifestUnsealedReason) : nil`.

- [ ] **Step 4: Run, expect PASS.**
- [ ] **Step 5: Commit** `fix(results): a failed destination is never reported safe; lost drive beats verify label`

### Task A2: A failed destination's manifest is finalized as partial, never sealed

**Files:**
- Modify: `FilmCan/Sources/Services/FanOutCopier.swift` (seal loop ~line 1491)
- Test: `FilmCan/Tests/FanOutCopierSafetyTests.swift`

- [ ] **Step 1: Failing test.** Reuse the source-read-failure seam already used by `FanOutCopierSafetyTests` (grep `_test` in `FanOutCopier.swift` for the seam list). Two files A, B; B fails to read; after `run()`, read the destination manifest XML and assert:

```swift
        let xml = try String(contentsOfFile: mhlPath)
        XCTAssertTrue(xml.contains("filmcan:partial"), "a failed destination must not seal a complete-looking manifest")
```

- [ ] **Step 2: Run, expect FAIL.**
- [ ] **Step 3: Implement** — in the seal loop:

```swift
        for (destPath, destMHLs) in sharedMHLsByDest {
            let destFailed = builders[destPath].map { !$0.success || $0.verificationFailed } ?? false
            let partial = wasCancelled || destFailed
            for (rootName, writer) in destMHLs {
                do {
                    if partial {
                        try await writer.finalizeAsPartial(reason: wasCancelled
                            ? "Run cancelled or failed before completion"
                            : "Destination failed before completion")
                    } else {
                        try await writer.seal()
                    }
                } catch {
                    DebugLog.error("MHL \(partial ? "partial-finalize" : "seal") failed for \(rootName) at \(destPath): \(error.localizedDescription)")
                    if !partial { builders[destPath]?.markManifestUnsealed(error.localizedDescription) }
                }
            }
        }
```

- [ ] **Step 4: Run `FanOutCopierSafetyTests`, `FanOutCopierIntegrationTests`, `ASCMHLChainTests`, expect PASS.**
- [ ] **Step 5: Commit** `fix(engine): failed destination writes a partial manifest, never a sealed generation`

### Task A3: "DO NOT UNPLUG" banner gets the F_FULLFSYNC flag

**Files:**
- Modify: `FilmCan/Sources/ViewModels/TransferViewModel.swift` (progress merge in the fan-out `progressHandler`)
- Test: `FilmCan/Tests/HonestOutcomeTests.swift`

- [ ] **Step 1: Failing test**

```swift
    func test_mergeProgress_stampsFullFsyncFlag() {
        var rows = [DestProgress(id: "/Volumes/EX", displayName: "EX", status: .preparing)]
        var incoming = DestProgress(id: "/Volumes/EX", displayName: "EX", status: .active)
        incoming.bytesCompleted = 10
        TransferViewModel.mergeProgress(into: &rows, incoming: [incoming], fullFsyncDests: ["/Volumes/EX"])
        XCTAssertTrue(rows[0].requiresFullFsync)
        XCTAssertEqual(rows[0].status, .active)
    }
```

- [ ] **Step 2: Run, expect FAIL** (no `mergeProgress`).
- [ ] **Step 3: Implement** — extract the merge loop:

```swift
    nonisolated static func mergeProgress(into rows: inout [DestProgress],
                                          incoming: [DestProgress],
                                          fullFsyncDests: Set<String>) {
        for var prog in incoming {
            prog.requiresFullFsync = fullFsyncDests.contains(prog.id)
            if let idx = rows.firstIndex(where: { $0.id == prog.id }) {
                let prev = rows[idx]
                if case .failed = prog.status {} else {
                    prog.bytesCompleted = max(prog.bytesCompleted, prev.bytesCompleted)
                    prog.verifyBytesCompleted = max(prog.verifyBytesCompleted, prev.verifyBytesCompleted)
                }
                prog.status = mergedStatus(previous: prev.status, incoming: prog.status)
                rows[idx] = prog
            } else {
                rows.append(prog)
            }
        }
    }
```

Call it with `Set(fanOutDests.filter(\.requiresFullFsync).map(\.destPath))` captured before the run.

- [ ] **Step 4: Run, expect PASS.**
- [ ] **Step 5: Commit** `fix(ui): exFAT "do not unplug" banner receives the full-fsync flag`

### Task A4: Run-level engine errors produce one result per destination, named by drive; logs carry the planned total

**Files:**
- Modify: `FilmCan/Sources/ViewModels/TransferViewModel.swift` (`catch` of the fan-out run, `explodeFanOutResult` totalBytes)
- Modify: `FilmCan/Sources/Services/FanOutCopier.swift` (`Error.insufficientSpace` text; builder `bytesPlanned`)
- Modify: `FilmCan/Sources/Models/DestResult.swift` (`var bytesPlanned: Int64 = 0`)
- Test: `FilmCan/Tests/ExplodeFanOutResultTests.swift`

- [ ] **Step 1: Failing tests**

```swift
    func test_runError_oneResultPerDestination_spaceErrorOnItsDrive() {
        let err = FanOutCopier.Error.insufficientSpace(destPath: "/Volumes/TINY_SSD/m16",
                                                       available: 1_680_000_000, required: 3_410_000_000)
        let rs = TransferViewModel.failedRunResults(
            error: err, configName: "M",
            destinations: ["/Volumes/BKP_HFS/QA/m16", "/Volumes/TINY_SSD/m16"], startedAt: Date())
        XCTAssertEqual(rs.map(\.destination), ["/Volumes/BKP_HFS/QA/m16", "/Volumes/TINY_SSD/m16"])
        XCTAssertTrue(rs.allSatisfy { !$0.success })
        XCTAssertTrue(rs[1].errorMessage!.contains("TINY_SSD"))
        XCTAssertTrue(rs[0].errorMessage!.hasPrefix("Not started"))
    }

    func test_explode_totalBytesIsPlannedTotal() {
        let vm = TransferViewModel()
        var dr = DestResult(destinationPath: "/Volumes/A", displayName: "A")
        dr.bytesTransferred = 5
        dr.bytesPlanned = 9
        var fanOut = TransferResult(configurationName: "M", destination: "/Volumes/A",
                                    startTime: Date(), endTime: Date(), success: false)
        fanOut.destinationResults = [dr]
        XCTAssertEqual(vm.explodeFanOutResult(fanOut, configName: "M")[0].totalBytes, 9)
    }
```

- [ ] **Step 2: Run, expect FAIL.**
- [ ] **Step 3: Implement**
  - `insufficientSpace` text: drive name = last component of `DriveUtilities.volumeRootPath(for:)` (fallback: folder name); message `Not enough space on "<drive>": needs X, only Y free. Nothing was copied. Free space or pick another drive.` (the engine gates on the optimistic figure, so the old "held by snapshots" sentence was wrong).
  - `nonisolated static func failedRunResults(error:configName:destinations:startedAt:) -> [TransferResult]`: for `.insufficientSpace(destPath:…)` / `.destinationUnwritable(path)` the destination equal to (or containing) that path gets `error.localizedDescription`; every other destination gets `"Not started: " + error.localizedDescription`. Any other error: every destination gets the error text. The `catch` appends all of them and returns the first.
  - Builder: `var bytesPlanned: Int64 = 0`, copied into `DestResult.bytesPlanned`; set in `run()` before `build()` from `bytesTotalByDest[dest]`. `explodeFanOutResult`: `totalBytes: max(dr.bytesPlanned, dr.bytesTransferred)`.
- [ ] **Step 4: Run, expect PASS.**
- [ ] **Step 5: Commit** `fix(results): engine errors name the drive and file one result per destination`

### Task A5: Retry panel shows after a run with a failed destination

**Files:**
- Modify: `FilmCan/Sources/Views/DestinationListView.swift` (`body` ~line 64, `transferControls` ~line 623)
- Modify: `FilmCan/Sources/ViewModels/TransferViewModel.swift` (`@Published var lastRunConfigId: UUID?`, set next to `results = []` at run start)

- [ ] **Step 1:** Move the `FailedDestRetryPanel` block out of `transferControls` into `body`, after `if isActiveTransfer { transferControls }`:

```swift
                if !isActiveTransfer,
                   transferViewModel.lastRunConfigId == configId,
                   latestFanOutDestResults.contains(where: { !$0.success }) {
                    FailedDestRetryPanel(results: latestFanOutDestResults,
                                         sourcePaths: transferViewModel.currentSources,
                                         onRepair: { failed, sibling, choice in
                                             Task { @MainActor in
                                                 _ = await transferViewModel.repairFailedDest(
                                                     failed: failed, sibling: sibling, choice: choice)
                                             }
                                         })
                }
```

- [ ] **Step 2:** Build. No unit test (SwiftUI mount). Manual gate rows #8, #9, #10 — the repair code was never reachable before, so it is untested in the real app.
- [ ] **Step 3: Commit** `fix(ui): retry panel mounts after the run instead of only during it`

---

## Tier B — cheap and isolated

### Task B1: A destination that holds this run's backup is not "short of space"

- `TransferViewModel`: at run end, `setVerifiedDestinations(existing ∪ successful destinations, for: activeConfig.id)` (already cleared at the next run start).
- `Utilities/DestinationSpaceCheck.swift`: `shortfalls(..., skip: Set<String> = [])` drops skipped destinations before grouping.
- `Views/BackupEditor/BackupEditorView+Actions.swift` `checkSpaceBeforeTransfer`: pass `skip: transferViewModel.verifiedDestinationsByConfig[viewModel.config.id] ?? []` unless `config.forceRecopy`.
- Test in `Tests/DestinationSpaceCheckTests.swift`:

```swift
    func test_skippedDestinationIsNotAShortfall() {
        let probe: (String) -> DestinationSpaceCheck.Probe? = { _ in .init(volumeKey: "v", available: 1, writableNow: 1) }
        XCTAssertTrue(DestinationSpaceCheck.shortfalls(destinations: ["/Volumes/A"], requiredBytes: 10,
                                                       probe: probe, skip: ["/Volumes/A"]).isEmpty)
    }
```

Commit `fix(space): a drive that already holds the backup is not reported short of space`.

### Task B2: Run Now subtitle tells the truth

`RunSubtitle.text(..., forceRecopy: Bool = false)`: `forceRecopy` → `"Every file is copied again"`; no new folders → `"Files already there are skipped"`. Update `runSubtitle()` and `MainScreenSummaryTests` (expectation for `[0, 0]` plus one new force case). Commit `fix(ui): run subtitle wording for empty folders and force re-copy`.

### Task B3: "Generic card name" alerts remembered per movie for the session

Move `BackupEditorViewModel.dismissedGenericCards` into `@MainActor final class GenericCardDismissals { static let shared = GenericCardDismissals(); private var byConfig: [UUID: Set<String>] = [:] }` (same file), keyed by `config.id`. Test where generic card prompts are already tested (grep `genericRollNames` in `Tests/`): two view models for the same config id; dismiss in the first; the second does not prompt. Commit `fix(editor): generic card alert is not asked again on every tab switch`.

### Task B4: Destination context menu on the whole drive card

`DestinationListView.swift` ~418: attach the drive menu (Choose a Folder… / Remove destination / Remove and eject) to the drive header too, not only the path row. Same check in `SourceListView`. Build; manual check. Commit `fix(ui): right-click on a destination's drive header opens its menu`.

### Task B5: Names and plurals

- `AlreadyBackedUpSheet.destNames`: drive name (last component of `DriveUtilities.volumeRootPath(for:)`), plus `/folder` only when two destinations would read the same.
- `"1 files"`: `NotificationService` line 108, `DestResultRow` line 19, webhook message builder (grep `filesTransferred` in `WebhookService.swift`): `n == 1 ? "1 file" : "\(n) files"`.

Commit `fix(text): drive names in "already backed up", singular "file"`.

### Task B6: Checklist rows match the app

`docs/smoke-qa-checklist.md`: #4 → "1 clip + 2 folders" (several loose files are blocked by design); #7 → space dialog is a warning with Continue Anyway, the engine blocks only when even the optimistic figure is short; #16 → Verification Off writes an MHL from copy-time hashes plus `.filmcan/unverified.json`. Commit `docs(qa): checklist rows #4 #7 #16 follow current behaviour`.

---

## Tier C — not in this plan (owner decision or own plan)

1. **Owner decisions (verification):** rename-before-verify (#12), Stop waiting for paranoid re-read (#6b: at least say "Finishing checks on N files…"), MHL written with Verification Off (#16), `wasVerified` = full re-read only.
2. **Investigate first:** `refreshAllDriveData` on main every 6 s (G7), speed readout under-reports (G2, #4).
3. **Design:** editor space check for a partly backed-up destination (#8 resume) needs post-resume bytes per destination.
4. **Follow-ups:** verified destinations are keyed by path, not volume UUID (a different drive mounted at the same path in one session counts as holding the backup), and the pre-run space check skips them even when the card gained files (the engine pre-flight still stops the run); `ascmhl` source folder collision, duplicate-card sheet wording, killed run leaves no history, Sparkle App Management error text, About donation row, Movie settings overlap at 900 px, `package_release.sh` should refuse a `project.yml` newer than the pbxproj.

## Tier C2 — owner decisions of 2026-12-11

Decided with the owner after the first pass. Engine facts from the design read (FO = `Sources/Services/FanOutCopier.swift`): a file that fails verify is deleted today (FO ~2214 stream mismatch, ~2411 re-read mismatch, ~2416 re-read nil; ~2288 and ~2306 are source-side and stay deletes); Stop already drops queued verifies at `verifySource` entry, the long wait is the in-flight `rereadHashDetached` that never checks cancellation; Off writes a normal-looking MHL plus `.filmcan/unverified.json`.

### C2.1 Quarantine instead of delete on a failed destination verify (#12)
Done (9320b82, merged). Keep finalize-then-verify. At the three destination-side sites rename the file to `<name>.filmcan-unverified` (best-effort, silent when the drive is gone), adopted pre-existing files included. Never on user cancel or Stop Now: an abandoned re-read throws its own error routed to `cancelledDestPaths`. A later verified copy removes the stale quarantine. Report/catalog walkers skip the suffix. Tests: Fast + Paranoid with `_testForceDestReadHashNil`, resume recopies and cleans, source-corruption path leaves neither.

### C2.2 Stop drains, Stop Now abandons (#6b)
Done (3fe7f5a, merged). First Stop stops copying but lets the verify lane finish and manifest the files already copied (`shouldAbandon` replaces `shouldCancel` at the verify entry). UI: "Checking N files before stopping…" (N = pending verify count, max over destinations) and a "Stop Now" button; same in Quick Copy. Stop Now makes `rereadHashDetached` / `rereadHash` and the settle sleep throw; abandoned files keep their final name, stay out of the manifest (partial), out of `verifiedSourcePaths`; resume re-verifies them through the unmanifested-homonym hash compare.

### C2.3 Verification Off keeps its MHL, marked unverified (#16)
Writers created for an Off destination render `<!-- filmcan:unverified reason="…" -->` in `processinfo` (ASC MHL; same comment in the simple list). Ledger unchanged. Checklist row #16 says so.

### C2.4 `wasVerified` = Fast or Paranoid
`TransferViewModel.explodeFanOutResult` and `CustomCopierService` use `verifyMode != .off`; webhook payload adds `verifyMode`. `CardSealServiceTests` expectation flips.

### C2.5 Investigations (owner asked for them)
- `refreshAllDriveData` on main every 6 s (0.2–3.6 s): measure, move blocking IOKit / statfs work off the main thread.
- Speed readout under-reports (G2/#4): find the window/averaging, compare with bytes over wall time.

Status: both done. Drive tick re-scans only on mount change (466d2a2); readout shows the measured copy rate while copying (b796a5f).

### C2.6 Small follow-ups
Done: duplicate-card sheet one line per roll (191afd2), About row wraps + Movie settings full-width below 1048 pt (436b755), killed run becomes an "interrupted" history entry at next launch (ceb66b6, b68fab7), `package_release.sh` stale-project guard (6d30e3e). Source folder named `ascmhl` landing in another roll's `ascmhl/` is refused before any write (see git log).

### C2.7 Bugs from the 2026-12-11 virtual-disk QA re-run
Done: repaired destination turns green and stays in the held set; Refresh Drives no longer drops that set (0e7e96a); sibling repair sweeps orphan temps (95117ff); space warning names drives (cd34220); lost destination records no checksum-list path (5fcc1fe). "Already copied" sheet ignores unverified copies (942df47, owner decision). DO NOT UNPLUG banner on HFS+ is intended (owner 2026-12-11: every external drive); checklist reworded, `ExFATBanner` renamed `DriveFlushBanner`.

## Manual gates to re-run after merge

Status lives in `docs/smoke-qa-checklist.md` (section "Status and handoff"). On 2026-12-14 done: #3, #6b, #8–#11, #17, #20, #21, #22, #23 (ex-#20a). Left: #24 (drive bars after Stop), #12 exact timing, #15, #16, #18, G7 follow-ups (B3, B4), #8b, #7.

### Manual results 2026-12-11 (branch build, virtual HFS+ disks)
- #20 PASS: run with a source folder named `ascmhl` refused before any write.
- #21 PASS: drive pulled mid-copy → run fails; the history now says "disconnected", not "source corruption" (fix e2ba459). Re-run to another drive: no "already copied" alert; catalog lists only the verified copy; resume on the failed drive keeps the unmanifested file after a hash compare and removes the crash temp.
- #8 / #9 / #22 PASS: drive pulled at ~370 MB → ✗ + Retry; repair "From sibling" → green, MHLs identical, no `.filmcan-*` left; Refresh + Run → "Already backed up", no space popup.
- #6b PASS: Stop shows "Checking N files before stopping…" + Stop Now, partial MHL lists the verified files. Stop Now (caught on a loaded machine at 40 MB/s): stops at once, the abandoned C0003 keeps its name and is not in the MHL.
- FIXED: after a Stop, the next Run warned "Insufficient Space" with the whole job as needed. `heldBytes` now also credits the verified part of an unfinished destination (`DestinationSpaceCheck.partialHeld`); bar shows "1.77 GB to copy", Run starts with no popup.
- Minor: the copy log's "Bytes: X of Y" after a Stop counts the in-flight file whose temp was discarded.
