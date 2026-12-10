# FilmCan Real-Hardware Smoke QA Checklist

Run this checklist on a fresh, signed build before every release. Each row is
one independent test. Tick the box only after the result column matches.

## ⛔ RELEASE GATE — non-negotiable

**No release ships until the Gate block below is run on a real build and every
box is ticked.** Green unit tests + static review are NOT sufficient: every
defect in 1.3.2 (wrong default verify mode, false "not enough space" on the
internal drive, frozen progress bar) passed all unit tests and code review
because they only manifest at runtime, on real volumes, with the UI rendered.
Unit tests run in temp dirs on one volume and never render SwiftUI — they
structurally cannot catch these. The smoke run is the only thing that can.

| # | Gate check (run the actual .app) | Expected | Pass? |
|---|---|---|---|
| G1 | **New-tab default verify mode.** Create a brand-new backup tab, open Options → Verification. | Mode reads **Fast** by default (never Paranoid). | ☐ |
| G2 | **Space preflight vs Finder (internal drive).** Pick a destination on the internal APFS drive. Note Finder's "Available". Start a copy whose size is comfortably under Finder-free but possibly over strict statfs (e.g. 15 GB when Finder shows >40 GB free). | No false "Not enough space"; the number FilmCan shows is within a few % of Finder's Available, not tens of GB lower. Job runs. | ☐ |
| G3 | **Live progress movement.** Start a ≥10 GB copy to a real EXTERNAL drive (ideally a slow/HDD one). Watch the destination card for the first 30 s. | The copy bar, byte counter, speed, and ETA all visibly advance within a few seconds and keep moving — never frozen at 0 while bytes are clearly being written. | ☐ |
| G4 | **Throughput sanity.** During G3, compare observed MB/s to the drive's known write speed. | Within ~2× of the drive's real speed; not pathologically stalled by backpressure. | ☐ |
| G5 | **Purgeable space warning (same-disk / snapshot-heavy).** On a drive where Finder shows ample free but `df -h` (statfs) shows less than the job needs (mostly local snapshots), start a backup to it. | An OVERRIDABLE warning appears explaining Finder shows more than is usable now (snapshots/caches) and a real backup needs real bytes — with Continue Anyway. FilmCan does NOT silently fail at 26%: either the kernel reclaims as it writes and it completes, or it blocks/aborts cleanly. Cross-volume backup to a normal external drive shows no such warning and just works (Finder-parity). | ☐ |
| G6 | **Green verify bar steady + present in Fast.** Watch the destination card on a Fast-mode run, then a Paranoid run. | Fast: green verify bar tracks the yellow copy bar as it goes (inline stream verify) and completes on the disk re-read — steady, never flashing in/out. Paranoid: green advances during the separate verify pass, steady. Off mode: no green bar at all. | ☐ |
| G7 | **Nav responsiveness.** Build DEBUG, run `log stream --predicate 'subsystem == "com.filmcan.app"'`. With an external drive mounted, switch Film tabs, switch Options tabs (esp. Destinations), add/remove sources & dests. | No `MainThreadWatchdog: HANG` (>500ms) lines attributed to the drive/list regions (`sourceDriveNodes`, `destinationDriveNodes`, `sourceListSummaries`, `destListSummaries`, `getFileMetadata`). NOTE: residual `region='idle'` hangs from heavy editor view-body construction are a known, separately-tracked issue (see technical-debt) — not a release blocker yet. | ☐ |
| G8 | **Auto-update check.** Build version N (current `main`), install it. Bump `MARKETING_VERSION`/`CURRENT_PROJECT_VERSION` in `project.yml`, build version N+1, run `package_release.sh` for N+1 pointing `SUFeedURL` at a local/staging copy of the resulting `appcast.xml` (see spec Testing section). Launch version N, wait for the background check or trigger **Check for Updates…**. | Update alert appears with N+1's release notes; Install downloads, verifies the EdDSA signature, installs, and relaunches as N+1 with no crash. Confirm whether a Gatekeeper "unidentified developer" prompt appears on the relaunch (ad-hoc-signed app, not notarized) — record the answer either way; it is not a failure by itself, but it must be known before advertising auto-update to users. | ☐ |

If any Gate row fails, the release is blocked — fix and re-run, do not ship.

### Quick Copy gate (run when Quick Copy / Services code changed)

| # | Check (real .app, installed once) | Expected | Pass? |
|---|-----------------------------------|----------|-------|
| Q1 | Quit FilmCan. Finder: right-click a **folder** → Services → **FilmCan Copy**. | Quick Copy window opens; no main window (≤ 1 s flash tolerated); Dock icon visible. | ☐ |
| Q2 | Same with a **single file**, then with a **mounted card**. | Window opens; Camera/Sound pre-filled sensibly; Run works. | ☐ |
| Q3 | Quit FilmCan. Drop a folder on the **Dock icon**. | Same window; no second main window. | ☐ |
| Q4 | Two destinations, Project + day, Camera + Sound items, Run. | `YYYYMMDD_Project_Day/Camera_Media/<roll>` and `/Sound_Media/<roll>` on both, `ascmhl/` per roll, copy+verify bars move, both cards ✓. | ☐ |
| Q5 | **Show in Finder**, then **Close**. | Finder reveals the day folder; FilmCan quits (launched for quick copy). | ☐ |
| Q6 | With the main app open and a normal backup running, start a quick copy. | Both run; closing the quick copy does NOT quit FilmCan. | ☐ |
| Q7 | Start a quick copy, **Stop**, run it again to the same destination. | Second run resumes and copies only what is missing. (Stop, not Pause — Pause does not exist in Quick Copy) | ☐ |
| Q8 | During a quick copy press ⌘Q; and close the window. | Quit alert / "Stop the copy?" alert; Continue keeps copying. | ☐ |
| Q9 | After a completed quick copy. | macOS notification (and ntfy if configured) received; entry present in `history.json`. | ☐ |
| Q10 | Pick a movie whose duplicate policy is `Ask each time`. | The chips show *Skip existing files* (tooltip explains the mapping); no prompt appears. | ☐ |
| Q11 | After a Services-launched quick copy, quit, then open FilmCan normally. | Main window opens at its usual size/position (not the Quick Copy window's frame); no Quick Copy window. | ☐ |
| Q12 | Close the main window, click the Dock icon (no quick copy involved). | Exactly one main window reopens, as before this feature. | ☐ |
| Q13 | Quick Copy window → "Edit in FilmCan…" with the main window closed/hidden. | Main window appears; closing the quick copy afterwards does NOT quit FilmCan. | ☐ |
| Q14 | Pick a movie using the Netflix Ingest folders, source folder named with a prohibited character (e.g. `A001 (copy)`). | Run disabled with a message naming the characters. | ☐ |
| Q15 | File › New Window (⌥⌘N), then ⌘B in the front window. | A second main window opens; only ONE backup starts (front window's film). | ☐ |
| Q16 | File › New Quick Copy Window (⇧⌘N) right after launching FilmCan normally. | Empty Quick Copy window; main window stays visible; closing it does NOT quit FilmCan. | ☐ |
| Q17 | Eject icon next to a source/destination (main window card and Quick Copy row), no copy running. | Drive ejects; unsealed card asks first; Quick Copy drops every row on that drive. | ☐ |
| Q18 | During a copy: eject icon, context-menu Eject, and Finder's eject button on the card and on the backup drive. | App icons greyed (tooltip says why); Finder refuses ("in use"). After the run ends, Finder ejects normally. | ☐ |
| Q19 | Quick Copy settings card. | No Preset row and no "Save as preset" panel. The Movie picker lists "No movie" first. | ☐ |
| Q20 | Quit FilmCan. Drop a folder and a `.filmcan-movie` file together on the Dock icon. | A Quick Copy window opens for the folder; the main window is visible with the new movie. Closing the Quick Copy window does NOT quit FilmCan. | ☐ |

### First-launch defaults gate (run when new-film defaults or Info.plist usage texts changed)

| # | Check (real .app) | Expected | Pass? |
|---|-------------------|----------|-------|
| F1 | In Terminal: `tccutil reset All com.filmcan.app`. Launch FilmCan, add a camera card as a source. | The macOS dialog "FilmCan would like to access files on a removable volume" shows a sentence explaining why. | ☐ |
| F2 | Same reset, then pick a folder inside Documents, then Desktop, then Downloads. | Each macOS dialog shows its own explaining sentence. | ☐ |
| F3 | Plug a camera card. Click "+" to create a new movie. | The card appears in Copy From by itself, tagged Camera (a sound recorder card: Sound). | ☐ |
| F4 | In the new movie: Options › Source and Options › Logs. | "Detect camera and sound cards automatically" is on; "PDF report with thumbnails" is on. | ☐ |
| F5 | Open a movie that existed before this build. | Both switches are as you left them. | ☐ |
| F6 | New movie, one real card, one drive, run the backup. Time it. Switch the PDF report off, wipe the destination folder, run again, time it. | A `_report.pdf` sits next to the log after the first run. Note the time difference (thumbnail extraction). | ☐ |
| F7 | Finder › right-click a folder › Services › FilmCan Copy. Run it once with Movie = a movie whose « PDF report with thumbnails » is on, once with Movie = None. | With the movie: a PDF report is written next to the log, as in the main window. With None: no PDF. | ☐ |
| F8 | Back up a card named « Untitled » (roll folder proposed: `Untitled_01`). Eject it, plug in another card also named « Untitled ». | The new card sits in the same source slot and its Roll folder reads `Untitled_02`, not empty. Plug the first card back: it shows `Untitled_01` again. | ☐ |

### Phone notifications gate (run when Settings › Push or the `/phone/` site page changed)

The QR code opens `https://www.filmcan.eu/phone/`. That page is only online once `website/phone/index.html` has reached `main`.

| # | Check (real .app, one iPhone, one Android phone if available) | Expected | Pass? |
|---|-------------------|----------|-------|
| P1 | Fresh preferences (`defaults delete com.filmcan.app ntfyURL; defaults delete com.filmcan.app ntfyUseCustomServer; defaults delete com.filmcan.app phonePushTopic`). Settings › Push. | One switch "Send notifications to my phone", off. "Advanced" is folded. No QR code yet. | ☐ |
| P2 | Turn the switch on. | A QR code appears, with the server (`https://ntfy.sh`) above a channel name starting with `filmcan-`. | ☐ |
| P3 | Scan the code with a phone that does not have ntfy. | The FilmCan page opens in the phone's language, shows the same channel name, and offers the right store. | ☐ |
| P4 | Install ntfy, subscribe (button "Open in ntfy", else copy and paste the name). Click "Send a test" in FilmCan. | The phone receives "FilmCan test". From P2 to here: under 2 minutes. Note whether "Open in ntfy" worked on iPhone and on Android. | ☐ |
| P5 | Run a small backup. | The phone receives the end-of-backup message. | ☐ |
| P6 | Click "New code…", confirm. Send a test. | The code and the name change; the phone no longer receives until it scans again. | ☐ |
| P7 | Quit and relaunch FilmCan (and, when possible, install an update over it). | Same code, notifications still arrive, nothing to redo. | ☐ |
| P8 | A Mac where a Topic URL (and token) was already configured before this build. Open Settings › Push. | "Advanced" is open, "Use my own ntfy server or topic" is on, the URL and token are intact, no QR code. A backup notifies the same topic as before. | ☐ |
| P9 | In Advanced, switch "Use my own ntfy server or topic" off, then on again. | Off: the QR code appears. On: the own URL is used again, still filled in. | ☐ |
| P10 | `defaults write com.filmcan.app ntfyEnabled -bool true` with no Topic URL and no `phonePushTopic`. Open Settings › Push. | No QR code yet, a "Create my QR code" button instead; nothing was sent anywhere. Clicking it shows the code. | ☐ |
| P11 | Open `https://www.filmcan.eu/phone/` without anything after `#`. | The page asks to scan the code again; no error. | ☐ |

### Card families gate (run when `CameraCardDetector` changed; needs real cards or copies of their folder layout)

| # | Check (real .app, "Detect camera and sound cards automatically" on) | Expected | Pass? |
|---|-------------------|----------|-------|
| C1 | Plug a photo camera, drone or phone card with a `DCIM` folder holding video. | Added to Copy From, badge "Camera card", tagged Camera. | ☐ |
| C2 | Plug a `DCIM` card holding photos only. | Not added, no badge. | ☐ |
| C3 | Plug an Insta360 card. | Badge "Insta360 card". | ☐ |
| C4 | Plug an AVCHD camcorder card (`PRIVATE/AVCHD` or `AVCHD` at the root). | Badge "AVCHD card". A Panasonic card with `PANA_GRP` still says "Panasonic card"; a Sony card with `M4ROOT` still says "Sony card". | ☐ |
| C5 | Plug a Panasonic P2 card. | Badge "Panasonic card". | ☐ |
| C6 | Plug ARRI, RED, Sony, Canon, Blackmagic, GoPro, DJI and sound recorder cards you have. | Same badge as before this build. | ☐ |
| C7 | Plug a backup drive that happens to have a `DCIM` folder with video at its root. | It is proposed as a camera card (expected). Right-click › "Not a camera card": it leaves and does not come back. | ☐ |

### Report copies gate (run when `ReportArchive` or the report flow changed)

| # | Check (real .app) | Expected | Pass? |
|---|-------------------|----------|-------|
| R1 | Settings › History. | A "Reports" section: switch on, path `~/Documents/FilmCan Reports`. | ☐ |
| R2 | A movie with "PDF report with thumbnails" on, shoot day set (e.g. Day02), two drives. Run a backup. Wait for the report (a few seconds after the end). | `~/Documents/FilmCan Reports/<movie>/Day02/<drive A>/` and `/<drive B>/` each hold the PDF, its `.csv` and `.json`, and one `.mhl` per roll. macOS may ask once for access to Documents. | ☐ |
| R3 | Eject both drives. Open the PDF from that folder. | It opens, with thumbnails. | ☐ |
| R4 | A movie with no shoot day. Run a backup. | The day folder is today's date (`2026-11-11`). | ☐ |
| R5 | A movie with the PDF report off. Run a backup. | Nothing new in `FilmCan Reports`. | ☐ |
| R6 | "Choose…" another folder, run a backup. Then "Reset". | Copies go to the chosen folder; after Reset the path is back to Documents. | ☐ |
| R7 | Switch "Keep a copy of every report on this Mac" off, run a backup. | No copy is made; the report on the drive is still written. | ☐ |
| R8 | Compare the destination drive before and after this build for the same backup. | Same folders and files on the drive. | ☐ |

### Main screen gate (run when the main window layout changed)

| # | Check (real .app, window at 1280 × 800) | Expected | Pass? |
|---|-------------------|----------|-------|
| M1 | A movie whose folder template uses `{day}` (e.g. Netflix Ingest). | `‹ Day02 ›` next to the title. A movie without `{day}`: no stepper at all. Double-click the title to rename it: the stepper stays next to the title while you type. | ☐ |
| M2 | Click `›`, then `‹`. | The day changes in the stepper and in the Save To folder preview, in one click. Options › Source shows the same day. | ☐ |
| M3 | Turn on the automatic day counter, click `›`. | The "Today:" field in Options › Source › Cards & rolls changes at once; the next calendar day's first backup advances from it. | ☐ |
| M4 | Type a text-only day ("Pickups") in Options › Source. | The stepper shows it with both arrows greyed. | ☐ |
| M5 | 1 card, 2 drives, ready to copy. | No summary line above the columns: the header row is followed directly by Copy From / Save To. | ☐ |
| M6 | 3 cards, 2 drives. | Everything fits without scrolling at 1280 × 800; the flow links between the columns are where they were. | ☐ |
| M7 | Look under "Run Now" with no card, then no drive, then both, then after a completed backup. | "Add a card or a folder to copy", "Add a drive to save to", "N folders will be created" (one drive) or "N folders per drive will be created" (several drives getting the same folders), "Folders already exist: only missing files are copied". The button is not clipped. | ☐ |
| M8 | A whole card as source, then a subfolder of a card. | The card shows no path line (hover its name: tooltip with the path). The subfolder still shows its path. | ☐ |
| M9 | One source and one drive, then two of each. | No order number with one row; 1, 2 with two. Checkboxes stay aligned. | ☐ |
| M10 | After a completed backup, same cards and drives still plugged. | Save To shows one folded line "Folders already on every drive"; clicking it opens the tree. | ☐ |
| M11 | `defaults delete com.filmcan.app historyListView`, relaunch, open History. | Compact list. Switch to cards, relaunch: still cards. | ☐ |
| M12 | Start a backup. | The stepper (day text and both arrows) is visibly greyed during the copy and comes back after it; subtitle says "Backup in progress". | ☐ |

### Demo gate (run when the demo or the empty screen changed)

| # | Check (real .app) | Expected | Pass? |
|---|-------------------|----------|-------|
| D1 | First launch with no movie (or close every movie tab). | Under "Create First Movie": a "Try with made-up cards" button and two lines of explanation. | ☐ |
| D2 | Click it. | A "Demo" movie opens with two sources (Demo card A001, Demo sound S001 tagged Sound) and two destinations (Demo drive 1, Demo drive 2). A yellow band on top says it is a demo, with "Stop the demo". | ☐ |
| D3 | Start the backup. | A real copy runs for a few seconds on both drives: yellow bar, then green check bar, both to 100 %. | ☐ |
| D4 | While it runs, look at "Stop the demo". | Greyed until the backup has finished or been stopped. | ☐ |
| D5 | Open History and the Catalog. | The demo run and its two rolls are there, under "Demo". | ☐ |
| D6 | Click "Stop the demo". | The Demo tab is gone, as are its history entries and catalog rolls. `~/Library/Application Support/FilmCan/Demo` no longer exists. Other movies are untouched. | ☐ |
| D7 | With phone notifications configured, run the demo backup. | No message on the phone, no webhook call; the Mac's own notification may show. | ☐ |
| D8 | Start the demo, quit FilmCan, relaunch. | The Demo movie and its band are still there; "Stop the demo" still removes everything. | ☐ |
| D9 | Start the demo, close the Demo tab by hand (delete the movie), go to the empty screen. | "Try with made-up cards" is offered again; clicking it starts a clean demo. | ☐ |
| D10 | Start a copy of another movie, then start the demo copy while it runs. | "Stop the demo" stays greyed while the demo copies, even after the other movie has finished. | ☐ |

## Setup

- macOS 14 or later, Apple Silicon and Intel both covered.
- Hardware on hand:
  - SD-card reader with a real cinema card (Sony XAVC, RED .R3D, BMD BRAW, ARRI ProRes — at least one).
  - Two external SSDs (USB 3.2+ or Thunderbolt), different brands.
  - One external HDD (USB 3, spinning, exFAT) to exercise the slow / `F_FULLFSYNC` path.
- FilmCan app: built `Release` configuration, signed with Developer ID, installed in `/Applications`.

## Test matrix

| # | Scenario | Source kind | Dests | Verify mode | Expected | Pass? |
|---|---|---|---|---|---|---|
| 1 | Single file → 2× SSD | flat 5 GB MOV | SSD-A, SSD-B | paranoid | Both green checkmarks, MHL on each, no `.filmcan-*` orphans, throughput ≈ slowest dest write speed | ☐ |
| 2 | Card directory → 2× SSD | mounted card root | SSD-A, SSD-B | paranoid | Recursive tree mirrored under `<dest>/<cardName>/`, one MHL per source root with full file list, sealed `<sealed/>` tag | ☐ |
| 3 | Card directory → SSD + exFAT HDD | mounted card root | SSD-A, HDD-exFAT | paranoid | "DO NOT UNPLUG" banner visible while HDD active, both complete, HDD throughput visibly lower | ☐ |
| 4 | Multi-source job | 3 separate clips + 1 card dir | SSD-A, SSD-B | paranoid | Aggregate bytes counter monotonic (no rewinds), per-dest tile shows correct file N/M, all sources land at correct dest paths | ☐ |
| 5 | Fast mode | card dir | SSD-A, SSD-B | fast | Both finish faster than paranoid run; tiles show sealed checkmark (fast also stream-verifies) | ☐ |
| 6 | Cancel mid-copy | flat 20 GB clip | SSD-A, SSD-B | paranoid | Stop button kills both writers cleanly; no orphans in dest dirs; partial MHL shows `<filmcan:partial reason="…"/>` | ☐ |
| 7 | Insufficient free space | flat 100 GB clip | SSD with 50 GB free | paranoid | Pre-flight blocks the job with red "Not enough space" message; no temp files created | ☐ |
| 8 | One dest fails mid-copy | card dir | SSD-A (good), SSD-B (unplug at 50%) | paranoid | SSD-A completes & verifies; SSD-B shows ✗ + Retry button; `FailedDestRetryPanel` mounts; pressing Retry opens `RetryRepairSheet` | ☐ |
| 9 | Repair from sibling | continuation of #8 (re-plug SSD-B) | — | paranoid | Choose "From sibling"; all SSD-B files copied + hash-verified from SSD-A; row flips to green checkmark; MHL on SSD-B matches SSD-A | ☐ |
| 10 | Repair from source | continuation of #8 (SD card still mounted) | — | paranoid | Choose "From source"; SSD-B re-copied from source card with full paranoid re-read; row flips green | ☐ |
| 11 | Source unplugged mid-job | card dir | SSD-A, SSD-B | paranoid | Both dests report I/O failure with clear reason text; no half-written final files (only sealed `.filmcan-*` orphans, cleaned on next run) | ☐ |
| 12 | Dest unplugged at finalize | flat 5 GB | SSD-A (unplug after copy, before fsync) | paranoid | Failure surfaced; nothing reported as `success`; MHL marked partial | ☐ |
| 13 | Power-loss simulation | flat 10 GB → exFAT HDD | HDD-exFAT | paranoid + `F_FULLFSYNC` required | After hard reboot mid-copy: no half-written final filenames; only `.filmcan-*` orphans (which the next run cleans) | ☐ |
| 14 | Webhook v1 + v2 | any small job, v1 then v2 | SSD-A, SSD-B | fast | v1: one ntfy / webhook per dest. v2 (`webhookTemplateFormatVersion = 2`): single aggregated event with both dest summaries | ☐ |
| 15 | App relaunch mid-job | flat 50 GB | SSD-A, SSD-B | paranoid | Force-quit FilmCan during copy. Relaunch. Next run cleans `.filmcan-*` orphans from dests | ☐ |
| 16 | Off verify mode | card dir | SSD-A, SSD-B | off | Copy completes; tiles reach 100% + Complete; **no MHL written** on either dest | ☐ |
| 17 | Resume skip | re-run of #2 (unchanged) | SSD-A, SSD-B | fast | **No new history card** — "Already backed up" popup; "Verify data" matches all files | ☐ |
| 18 | Resume — partial | #2 source + one new clip added | SSD-A, SSD-B | fast | Only the new clip copies; row reads "Resuming — N files already backed up…"; a history card is added | ☐ |
| 19 | Resume — deleted file | #2, delete one file from SSD-B | SSD-A, SSD-B | fast | Only the deleted file is re-copied to SSD-B (presence check, not just MHL) | ☐ |
| 20 | Force re-copy | #2 with Force re-copy ON | SSD-A, SSD-B | fast | Every file re-copied; nothing skipped | ☐ |

### Movie settings gate (run when presets or movie creation changed)

Before the first launch of this build, keep a copy of `configs.json` and `presets.json` (Application Support › FilmCan).

| # | Check (real .app) | Expected | Pass? |
|---|-------------------|----------|-------|
| S1 | Launch on existing data where two movies used the same preset. | Both movies show the same folder preview as before; each now has its own settings. No preset anywhere. | ☐ |
| S2 | Run a backup of an existing movie with an existing card. | Same folders and files as with the previous build (resume finds everything). | ☐ |
| S3 | In movie A, change the folder template. Open movie B. | B's template and folder preview are unchanged. | ☐ |
| S4 | Look for a Preset menu in a movie's settings (Destinations) and anywhere else. | No Preset menu anywhere. Destinations has the folder organization switch and a "Use Netflix Ingest folders" button (it asks before replacing the movie's folder and naming settings). | ☐ |
| S4b | Click "+" in the tab bar (and File › New Backup, ⌘N). | It asks what to start from: Blank movie, Netflix Ingest, Like <movie> (newest first), From a settings file…. Each creates and selects a movie; closing the popover creates nothing. With no movie yet ("Create First Movie") the same choice shows, without the "Like" list. | ☐ |
| S4c | Export Settings… (right-click on a tab, or the movie settings), then "+" › From a settings file… on a test copy. | A new movie (never an overwrite) with the same folder settings, no drives, no day, no episode carried over; a name already taken gets " 2". An old presets file shows "Presets no longer exist. Create a movie and export its settings instead." | ☐ |
| S4d | Update with your current settings (keep a copy of `configs.json` and `presets.json` first), then back up with each movie. | Each movie copies to the same folders and files as before the update. | ☐ |
| S7 | Switch folder organization off, then on again. | The movie's own folders return unchanged. | ☐ |
| S9 | "+" › "Like <movie>". | A new movie with the same options, no cards, no drives, empty shoot day and episode. Unit and camera format are kept. | ☐ |
| S10 | Movie "Citizen K" with template `CITIZENK/{day}`; create a movie like it and rename it "Citizen L". | The new movie's template starts with `{movie}`; the preview shows `Citizen L/…`. The old movie still writes to `CITIZENK/…`. | ☐ |
| S11 | Type `{movie}` in a folder template (it is in the token list). | The preview shows the movie's name. | ☐ |
| S12 | Delete a movie, quit, open `presets.json`. | No record with that movie's `ownerFilmId` remains. | ☐ |
| S13 | Quick Copy: pick a movie, then another, then No movie. | There is no Preset row and no Save as preset panel. The movie's folder settings, project and day load; No movie goes back to the basic options. Nothing is written to the movie. | ☐ |
| S15 | Export a movie, delete it, import it back. | Same preset name, same folder preview as before the export. | ☐ |
| S16 | Finder: select an exported `.filmcan-movie` file, File › Get Info › "Open with". | FilmCan is the default app; the kind reads "FilmCan Movie Settings". | ☐ |
| S17 | Quit FilmCan. Double-click a `.filmcan-movie` file. | FilmCan launches with its main window visible and the new movie selected. Wait 30 s and close every Quick Copy window if any: FilmCan does NOT quit. | ☐ |
| S18 | FilmCan running (main window hidden or closed). Double-click a `.filmcan-movie` file. | The main window comes forward with the new movie; no Quick Copy window. | ☐ |
| S19 | Double-click a malformed file renamed `broken.filmcan-movie`. | An alert "Couldn't create the movie"; no movie created, no Quick Copy window. | ☐ |

### Settings layout gate (run when the settings panel or the Settings window changed)

| # | Check (real .app, window at 1280 × 800) | Expected | Pass? |
|---|-------------------|----------|-------|
| L1 | Look under Copy From / Save To, then at the top right. | Nothing under the columns (no line, no Options card). A gear sits left of the History and Catalog icons. | ☐ |
| L2 | Click the gear. | A panel opens on the right: the Preset menu, then Basic, Source, Destinations and Logs stacked as titles with a chevron. Click a title: its group opens or closes; several can be open. Copy From and Save To are still visible and readable. | ☐ |
| L3 | In the panel, change the folder layout. | The folder preview in Save To follows at once. | ☐ |
| L4 | Open all four groups, at 1280 × 800 and in a full-screen window. | Every setting that was in the Options card is there; every switch and menu on the right of a row stays inside the panel, nothing clipped or past the edge. Quit and relaunch: the same groups are open. | ☐ |
| L5 | With the panel open, open History, then Catalog. Then click the gear again. | The panel closes when History or Catalog opens; clicking the gear closes that pane and opens the panel. | ☐ |
| L6 | Panel open, switch movie tab; quit and relaunch. | The panel stays open and shows the current movie's settings. | ☐ |
| L8 | Narrow the window to its minimum with the panel open. | The panel takes the whole window (close button top right); closing it shows the cards again. | ☐ |
| L9 | Run the quick tour. | The former "Options Tabs" step highlights the gear. | ☐ |
| L10 | Open Settings (Cmd+,). | A sidebar with Appearance, Notifications, Phone & webhooks, History, Drives, Recognition, Shortcuts, About; each page shows what its tab showed. Reopen Settings: the last page is selected. | ☐ |
| L11 | Read the labels in Basic and Destinations. | "Full check (re-reads every file)", "If a file already exists", "Checksum list format", "Folder layout", "Rename files", "Custom date in names". | ☐ |
| L12 | Run a backup; open its log and history entry. | Same wording as before in logs and history (only the settings labels changed). | ☐ |

### Folder layout gate (run when the folder editor or the folder preview changed)

| # | Check (real .app) | Expected | Pass? |
|---|-------------------|----------|-------|
| T1 | Movie settings › Destinations, a new movie. | "Start from" with four choices (One day, Several days, Netflix Ingest, Free), then a small tree starting at "Drive". | ☐ |
| T2 | Click "Several days". | Tree: Movie name › Shoot day › Camera ("Cards go here") and Sound ("Sound goes here"). The folder preview in Save To shows the movie's name and the day. The text field below shows `{movie}/{day}/Camera`. | ☐ |
| T3 | "…" on "Camera" › Rename, type RUSHES, Return. | The tree, the text field and the preview all show RUSHES. | ☐ |
| T4 | "…" on a folder › Add a folder inside › Date; then Move up / Move down; then Remove. | Each action shows at once in the tree and the preview; Move is greyed when it cannot apply. | ☐ |
| T5 | "Put sound with the cards", then "Give sound its own folder". | One folder carries both marks; then a Sound folder appears next to the cards' folder. | ☐ |
| T6 | With a layout in place, click another "Start from" choice. | A confirmation is asked before replacing. | ☐ |
| T7 | Type `ARRI/{sourceDriveName}/CARD_{source}` in the text field. | The tree is replaced by one sentence saying the layout is edited as text; the preview still follows the text. | ☐ |
| T8 | A movie using Netflix Ingest. | The tree shows the Netflix layout; an edit in the tree changes the Camera folder / Sound folder fields above, and the reverse. | ☐ |
| T9 | An existing movie with its own layout, untouched. | Same folder preview and same folders written as before this build. | ☐ |
| T10 | Folder preview (Save To and Quick Copy) with a card never copied, then after its backup. | Folders to be created carry a small "new" mark; after the backup the mark is gone. Files and "contents of…" lines never carry it. | ☐ |
| T11 | Tree at the panel's narrowest width. | The four starting choices wrap; names, marks and the "…" button stay visible. | ☐ |
| T12 | A movie with a layout: switch "Folder layout" off. | The tree is replaced by "The folder layout is switched off. Switch it on to edit it here."; switching it on brings the same layout back. | ☐ |
| T13 | A movie with its own settings: Preset menu › Off. | The tree is replaced by a sentence saying the movie's settings are set aside; choosing "This movie's settings" in the Preset menu brings them back unchanged. | ☐ |
| T14 | Rename a folder in the tree to `Café`. | The folder is named `Caf` everywhere (tree, text, preview): the name a backup would write. | ☐ |

### Recognition page gate (run when the Recognition page or card memory changed)

| # | Check (real .app) | Expected | Pass? |
|---|-------------------|----------|-------|
| R1 | Open Settings (Cmd+,), click Recognition. | Four groups: how a card is recognised, cards it knows, your corrections, roll names. Nothing clipped, sentences wrap. | ☐ |
| R2 | Read "Cards it knows". | One line per family (ARRI … Sound recorder), each with a short reason. | ☐ |
| R3 | Plug a card, right-click it in Copy From › "Not a camera card". Go back to Settings › Recognition. | The drive is listed by name with "Not a card" and today's date. | ☐ |
| R4 | Click Forget on that line. Go back to the main window. | The line is gone; the card is proposed again in Copy From (detection on). | ☐ |
| R5 | Eject a corrected drive, reopen the page. | The drive keeps its name and reads "not connected". | ☐ |
| R6 | With roll numbering on, run a backup, open the page. | The movie is listed with its card count and last backup date; opening it shows the roll name and the drive. | ☐ |
| R7 | Forget one roll name, plug the same card again in that movie. | The card gets a new roll name, higher than every name used so far (its old name is not reused); other cards keep theirs. | ☐ |
| R8 | A correction made before this version (if you have one). | Listed as "Drive not connected (…)" until the drive is plugged, then by its name. | ☐ |

### Report-after-the-fact gate (run when report creation from the Catalog changed)

| # | Check (real .app) | Expected | Pass? |
|---|-------------------|----------|-------|
| G1 | Back up a card with the PDF report switched off. Open the Catalog, right-click the roll. | "Create report from <drive>" and the same with "re-reading every file (slow)", one pair per connected drive. | ☐ |
| G2 | Choose "Create report from <drive>". | A line "Creating the report for…" shows, then Finder opens on `<roll>_report_recreated.pdf` in the reports folder on the Mac. | ☐ |
| G3 | Open the PDF. | Thumbnails, sizes, checksums. Under the title: backed-up date, "Report created after the backup, on …". Status reads "Checksums from the backup's list. Files were not re-read". No "Verified". | ☐ |
| G4 | On the drive, delete one clip and add a text file to the roll; create the report again. | The deleted clip is under "missing from the drive"; the text file reads "Not in the checksum list"; status is red. | ☐ |
| G5 | Choose the "re-reading every file (slow)" entry on an intact roll. | Status: "Re-checked: N of N listed files match the checksum list" in green. Slower. | ☐ |
| G6 | Eject the drive, right-click the roll. | One greyed entry asking to connect a drive that holds the roll. | ☐ |
| G7 | Rename the drive in Finder, right-click the roll, create the report. | Works: the drive is found although its name changed. | ☐ |
| G8 | Look at the roll folder on the drive after G2–G5. | Nothing added on the drive. | ☐ |
| G9 | A movie set to the simple hidden checksum list: back up, then create the report. | Report without checksums; status says there is no ASC MHL checksum list. | ☐ |

### RAW stills gate (run when `RawStills` or the report stills changed; needs real cards and the vendors' tools)

| # | Check (real .app) | Expected | Pass? |
|---|-------------------|----------|-------|
| W1 | Without REDCINE-X PRO, art-cmd or the braw-still helper, back up an R3D, an ARRIRAW and a BRAW card with the PDF report on. | Report written; file icons for those clips; the Summary ends with one install line per format. | ☐ |
| W2 | Install REDCINE-X PRO; back up a real R3D card (a clip spanning several `_00N.R3D` segments if you have one). | Three stills per clip, on the `_001.R3D` row only; no install line for R3D. | ☐ |
| W3 | Install ARRI Reference Tool CMD (`/Applications/art-cmd…/bin/art-cmd`); back up a real ARRIRAW `.mxf` card (and `.ari` frames if you have them). | One still (first frame) per clip; one per `.ari` folder. | ☐ |
| W4 | Build the helper (`FilmCan/Tools/braw-still/build.sh` with the Blackmagic RAW SDK installed); back up a real BRAW card. | Three stills per clip. | ☐ |
| W5 | After W2–W4, compare the card and the roll folder on the drive with before. | Nothing added on the card or the drive (no `art.log`, no images). | ☐ |
| W6 | During a report on a RAW card (stills still coming), try to eject the destination, then quit FilmCan. | Eject refused while the report runs; the quit prompt says a report is still being written. | ☐ |
| W7 | Put a fake `REDline` that never exits (`#!/bin/sh` then `sleep 9999`, made executable) in `/usr/local/bin`, with no REDCINE-X PRO installed. Back up a card with at least 3 R3D clips. | The report is done in about 3 minutes (2 clips × 90 s, then the rest skipped); the Summary says REDline did not answer. No `REDline` process left (`pgrep REDline`). Remove the fake tool afterwards. | ☐ |
| W8 | With REDCINE-X PRO installed, start a backup while the report of a previous R3D backup is still making stills. Compare its speed with the same backup when no report runs. | No visible slowdown of the copy. | ☐ |

### Card history gate (run when `CardHistory`, the MHL writer or resume changed)

| # | Check (real .app) | Expected | Pass? |
|---|-------------------|----------|-------|
| H1 | A card that another tool already offloaded (its root holds `ascmhl/` with generations 0001…000N). Back up with ASC MHL on, folder layout that keeps the card's folders. | The roll's `ascmhl/` holds the card's generations unchanged plus FilmCan's as N+1; `ascmhl_chain.xml` lists all of them. If `ascmhl` is installed, `ascmhl verify <roll>` passes. No `ascmhl/` copied as media inside the roll's media folders. | ☐ |
| H2 | Same card, but use "Copy folder contents" so the roll does not mirror the card. | The backup completes and the card is sealed; the destination card shows an orange warning that the card's history was not continued; FilmCan's generation is numbered from its own history. The roll holds the card's `ascmhl/` unchanged under `.filmcan/card-ascmhl-refused/` (Finder: Cmd+Shift+. to see it), and the warning says so. | ☐ |
| H2b | Same card as H1, but edit one listed clip on a copy of the card first. | The destination card shows the disagreement in red (not the orange warning), naming the clip; the PDF prints it in red; the ntfy message says it. | ☐ |
| H3 | Card with `ascmhl/`: start a backup, Stop it early, run it again. | The second run resumes (copies only what is missing) and ends with the card's generations plus one FilmCan generation; no gap or duplicate number in the chain. | ☐ |
| H4 | After H1, look at the source card. | Nothing added or changed in its `ascmhl/`. | ☐ |

### Dates gate (run when `FileDates` or the folder dating changed)

| # | Check (real .app) | Expected | Pass? |
|---|-------------------|----------|-------|
| DT1 | Back up a real card to an APFS drive and to an exFAT drive. Finder › Get Info on a clip and on a clip folder, at the source and at each destination. | Created and Modified match the source on both drives (exFAT may round to 2 s). | ☐ |
| DT2 | Same backup with Netflix Ingest folders (or any template). | The template folders (day folder, `Camera_Media`, `Sound_Media`, `Reports`) carry today's date; the roll's own folders carry the card's dates. | ☐ |
| DT3 | Run the same backup a second time. | Everything is skipped as already backed up; nothing is copied again. | ☐ |

### Source health gate (run when `SourceReads`, `SpotCheck` or the card health surfaces changed)

| # | Check (real .app, phone notifications on) | Expected | Pass? |
|---|-------------------|----------|-------|
| SH1 | Start a Fast backup of a card, pull the card (or its reader) in the middle of the copy. | "Card disconnected" in the destination card, in the history record, in the PDF (when the run ends; a run that stops with an error writes no PDF), in the Mac notification and in the ntfy message. Never "good". | ☐ |
| SH2 | A known-bad card or reader, if one is available. Back up in Fast. | "Worn card" or "Failing card" with the file names, in the same places as SH1. A "Failing card" or "Card disconnected" card gets no seal badge (a worn one does). | ☐ |
| SH2b | Fast backup of a card; pull the card during the final verification (bar near 100 %, after the clip copied). | The copied clip stays on the drive with a note "card could not be re-read"; card shown "Card disconnected"; no seal badge. The roll's `.filmcan/not-reread.json` lists the clip (Finder: Cmd+Shift+.). | ☐ |
| SH2c | After SH2b, plug the card back and run the same backup again. | Nothing is recopied; the clip is re-read from the card; `not-reread.json` no longer lists it; the card gets its seal badge. | ☐ |
| SH2d | After H2b, open the copy log of that run. | An `Alert:` line names the clip whose card history disagrees. | ☐ |
| SH3 | A card with many small files (hundreds of files under 1 MiB). Time a Fast backup with this build and with the previous build, same drives. | This build is at most about 3.5 % slower (option A accepted by the owner). Report the two times. | ☐ |

### Report exports gate (run when the report CSV/JSON, the checksum list hash or Sony lines changed)

| # | Check (real .app, PDF report on) | Expected | Pass? |
|---|-------------------|----------|-------|
| E1 | Run a backup. Look next to the PDF on the drive and in `~/Documents/FilmCan Reports/…`. | A `.csv` and a `.json` with the PDF's name, in both places. Both open in Numbers (JSON: any text editor). | ☐ |
| E2 | In Terminal: `shasum -a 256 "<roll>/ascmhl/<latest>.mhl"`. | The hash equals the one printed for that roll in the PDF and in the JSON. | ☐ |
| E3 | Back up a real Sony FX card and a real VENICE card. | Each clip row has its camera lines (timecode, camera, EI, white balance, shutter, ND, lens…) under the stills; the same values are in the JSON. | ☐ |
| E4 | Open the PDFs of E1–E3 and of a card with a health block. | Nothing overlaps or is cut; the card health block fits or moves to the next page. | ☐ |

## Post-run sanity checks

- `find /Volumes/<dest> -name ".filmcan-*"` returns nothing after a clean job.
- Every successful copy has exactly one `.filmcan/hashlists/<root>.mhl` per source root, sealed.
- Open each MHL in a text editor and confirm one `<hash>` block per file.
- `xxh128sum` (or `mhlfile verify` if available) on a few destination files matches the value in the MHL.

## Known limitations to verify did NOT regress

- The FilmCan Engine is the only user-facing engine (rsync retired from the UI in
  1.2.0). There is no engine picker to test; rsync code is dormant.
- Sandbox stays disabled (entitlement file `com.apple.security.app-sandbox = false`).
- Drive speed classifier still flags exFAT external as "slow flush required" so the `DO NOT UNPLUG` banner appears.

### Speed advice gate (run when the speed advice changed; needs real drives)

| # | Check (real .app) | Expected | Pass? |
|---|-------------------|----------|-------|
| V1 | A movie with a USB 3 SSD and a USB 3 spinning hard drive as destinations, copy mode Automatic, a card loaded. | A band under the columns: "‘<hard drive>’ sets the pace for every drive", with "Copy to ‘<SSD>’ first" and "Dismiss". | ☐ |
| V2 | Click "Copy to ‘<SSD>’ first". | The SSD moves to the top of Save To; Options › copy mode shows "One destination at a time"; the band is gone. | ☐ |
| V3 | Put the hard drive back on top (drag). | A band "‘<SSD>’ waits behind ‘<hard drive>’" appears. | ☐ |
| V4 | Click "Dismiss", unplug and replug both drives. | The band does not come back for these two drives. | ☐ |
| V5 | Plug a card reader or drive into a USB 2 port or through a USB 2 cable. | A band "‘<name>’ is connected over USB 2". | ☐ |
| V6 | Plug two drives into the same external USB hub. | A band "‘A’ and ‘B’ share one USB hub". Plugged straight into the Mac: no band. | ☐ |
| V7 | An SSD destination that this copy would fill above 90 %. | A band "‘<SSD>’ will be over 90 % full after this copy". | ☐ |
| V8 | Two USB 3 SSDs (no hard drive). | No band about slow drives (macOS may call an external SSD "not solid state"; that alone must not trigger a band). | ☐ |
| V9 | While a copy runs. | No band shown. | ☐ |
| V10 | After a copy of at least 1 GB (one destination at a time, SSD + hard drive). | Under the columns: "‘<hard drive>’ was the slowest drive: … MB/s, against … MB/s for ‘<SSD>’." Gone when the next copy of this movie starts. | ☐ |
| V11 | Quick Copy of at least 1 GB. | No speed sentence appears for any movie. | ☐ |
