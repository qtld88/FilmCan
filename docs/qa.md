# QA Checklist

> **Superseded (2026-12-14).** Manual QA now runs from `docs/smoke-qa-checklist.md`, which carries the
> status of every row and the handoff notes. This older list is kept for history only; do not run it.

Manual test procedure for FilmCan. This validates core flows and checks for doc/UI mismatches. (The FilmCan Engine is the only copy engine; rsync was retired from the UI in 1.2.0.)

---

## Test Setup

1. Create a source folder with a small text file, a medium file (10–100 MB), and a large file (1–5 GB if possible).
2. Create two destination folders on different drives, or two folders on the same drive if only one drive is available.
3. Ensure you can read the source and write to both destinations.

---

## Core Flow

1. In **Movie settings > Copy & Verify**, set **Verification** to `Off`. Click **Run Now**. Expected: copy completes; destination card shows 100% and Complete; no hash list written.
2. Set **Verification** to `Fast` and run to a fresh destination. Expected: yellow copy bar fills, green verify overlay; success; MHL written per source root.
3. Set **Verification** to `Paranoid` and run to a fresh destination. Expected: same, plus the "Verifying…" tail on the last file; verification of a file overlaps the next file's copy.
4. Open **Transfer History** (clock icon). Expected: one history card with correct date/time.
5. Right‑click the card and run **Check data** for a destination. Expected: verification report matches the run.

---

## Resume Skip

1. Run a Fast backup of a multi-file source to two destinations; let it finish.
2. Click **Run Now** again (unchanged). Expected: **no new history card** — an **Already backed up** popup appears. Click **Verify data** → report shows all files match.
3. Add one new file to the source and run again. Expected: only the new file copies; the row shows *"Resuming — N already backed up, copying the rest"*; a history card is added.
4. Delete one already-backed-up file from a destination and run. Expected: only that file is re-copied (presence check).
5. **Per-destination resume:** with two destinations, delete a file from **one** of them and run. Expected: that file is re-copied to the destination missing it only; the other destination skips it (its card shows *"Resuming — N already here, copying the rest"*, or *"Already backed up — nothing to copy"* + an **Up to date** badge if it has everything).
6. **Resume display:** on a partial resume the bar spans the **whole** job and starts at the already-present amount (e.g. `30 / 500 GB`), not `0 / 470 GB`.
7. **Live failure:** unplug one destination mid-copy. Expected: that destination's card turns **red** immediately (the others keep going); the run finishes with that destination marked failed.
8. Turn **Force re-copy** ON and run. Expected: every file is re-copied to every destination; no skip.

### Verify data — real file count (regression, 1.4.2)

Before 1.4.2 `Verify data` checked nothing and always sealed green. Re-run this whenever the
manifest format or its location changes:

1. Back up a card, then run the same backup again to get the **Already backed up** popup.
2. Press **Verify data**. Expected: the real file count, never `0 checked`. A backup with no
   readable hash list must read *"No hash list found for this backup"*, not a green seal.
3. Delete one file at the destination and verify again. Expected: it is reported as **missing**.

Passed 2026-08-09 on 1.4.2: files copied correctly, and files deleted by hand at the destination
were reported missing.

---

## Duplicate Handling

1. Run the same backup again with the same sources/destinations.
2. Set **Duplicate policy** to **Skip** and run. Expected: existing files remain unchanged.
3. Set **Duplicate policy** to **Overwrite** and run. Expected: timestamps update and file contents are replaced.
4. Set **Duplicate policy** to **Add counter** and run. Expected: new file names are created with a counter suffix.
5. Set **Duplicate policy** to **Ask each time** and run. Expected: a duplicate prompt appears for each conflict.

---

## Netflix Ingest preset

1. In **Movie settings > Destinations**, pick **Start from > Netflix Ingest**. Expected: the **Naming**
   fields appear below; the log location defaults to `Reports/`.
2. Set Episode `EP103`, Day `Day05`, Unit `MU`, Camera format `ARRI`. Add a card folder
   `A001` and a destination. Run.
3. Expected dest tree: `20260615_EP103_Day05_MU/Camera_Media/ARRI/A001/…`, plus sibling
   `Reports/` and `Sound_Media/`, an `A001/ascmhl/0001_A001_<date>Z.mhl` + `ascmhl_chain.xml`,
   and the transfer log in `Reports/`.
4. Run again unchanged. Expected: a new generation `0002_…` is added to the chain.
5. Name a source `B:01`. On Run, the validation sheet appears. Click **Auto-fix & run**.
   Expected: the source folder is renamed to `B_01` and the backup proceeds.
6. With fewer than 3 destinations, the metadata section shows the ≥3-copies reminder.

---

## Stop / Cancel

1. Start a transfer with several large files.
2. Click **Stop Backup** (or **Stop Backups**) during copy. Expected: a *"Stopping the backup(s) properly…"* indicator shows; the run stops within a few seconds; affected destinations show cancelled (red); no `.filmcan-*` orphans and no half-written final files in the destinations.
3. Click **Run Now** again. Expected: files completed before the stop are skipped (resume); only the rest copy.

---

## Drive Disconnect (Edge Case)

1. Disconnect one destination during copy.
2. Expected: transfer fails with a clear error message for that destination.
3. Reconnect the drive and re‑run.

---

## Permissions (Edge Case)

1. Choose a destination you cannot write to.
2. Expected: pre‑flight validation fails with a readable error.

---

## Logs + Hash Lists

1. Enable **Create log file** in **Movie settings > Logs & Reports**.
2. Run a backup.
3. Verify a log file exists at the configured location.
4. Verify a hash list exists (unless **Verification** is `Off`). With **Movie settings › Logs & Reports ›
   Checksum list format** = **ASC MHL**, expect `<destination>/<roll>/ascmhl/`; with **Simple**,
   expect a hidden `<destination>/.filmcan/hashlists/<roll>.mhl`.
5. Switch the style and re-run: the manifest lands in the matching location; resume-skip
   still detects already-copied files.
6. If a log or hash list cannot be created, expected: a warning message appears on the destination card.

---

## Organization Presets

1. In **Movie settings > Destinations**, enable **Folder layout** and **Rename files**.
2. Use tokens like `{date}`, `{source}`, `{filename}`, `{counter}`.
3. Run a backup. Expected: folders and filenames match the templates.

---

## Documentation Sanity Check

1. Skim docs for references to UI labels that don’t exist.
2. Confirm tokens listed in docs match the token chips in the app.
3. Confirm options listed in docs match the **Options** tabs in the UI.

---

## Result

Record any failures with:
1. macOS version
2. FilmCan version
3. Steps to reproduce
4. Expected vs actual behavior
