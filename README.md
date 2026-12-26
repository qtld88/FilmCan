# FilmCan

<p align="center"><img src="assets/icon.png" alt="FilmCan Icon" width="160"/></p>
<p align="center"><strong>Professional backup for camera cards.</strong></p>
<p align="center">Fast, verified, and free.</p>

<p align="center">
  <a href="docs/installation.md">Install</a> •
  <a href="docs/quickstart.md">Quick Start</a> •
  <a href="docs/index.md">Docs</a> •
  <a href="docs/faq.md">FAQ</a> •
  <a href="docs/privacy.md">Privacy</a>
</p>

---

## What It Does

FilmCan backs up camera cards, rushes, folders, or files to multiple destinations, with verification and folder settings kept per movie. Built for DITs, ACs, and cinematographers, on a fan-out copy engine that reads each source once.

- Copies multiple sources to multiple destinations in one pass (fan-out: source read once, broadcast to every drive)
- Two verify modes: **fast** (re-reads every destination file from disk and compares it with the hash taken during the copy, then spot-checks samples of the card again) and **paranoid** (also re-reads the whole source, bypassing the OS cache)
- **Card health**: failed card reads are retried, slow reads are counted, and a worn, failing, or disconnected card is flagged in History, notifications, and the report. A failing or disconnected card is never sealed
- Honest writes on external/exFAT drives via `F_FULLFSYNC` (forces drive cache flush, not just OS buffers)
- Per-destination ASC MHL hash lists with chain of custody, sealed at job end, validated against the reference `ascmhl` tool. A card that already carries its own `ascmhl` folder has that history continued at each destination
- Original creation and modification dates of files and folders are kept on the copies
- **Netflix Footage Ingest** folders: the required `Camera_Media` / `Sound_Media` / `Reports` structure, ASC MHL per roll, shoot-metadata folder tokens, and roll-name validation
- **Camera + Sound in one run**: tag each source Camera or Sound (or auto-detect sound drives). Camera lands in `Camera_Media/`, sound in `Sound_Media/`, source read once
- Per-destination resume: a file already on one drive but missing from another is copied only where missing; the bar spans the whole job (reads 30/500, not 0/470)
- Auto-detect drives, folders, files. Handles cinema card directory trees (RDC, RDM, BRAW, .ari, R3D)
- Live per-destination progress, and a "Keep this drive connected until the backup ends" banner on drives that write late
- **Retry from sibling**: if at least one drive succeeded, a failed drive rebuilds from a verified neighbor's MHL, no need to re-mount the card
- **Shoot-day counter** (optional, off by default): the day goes up after 12 hours without a copy, or after 8 hours when the date has changed since the day's first copy. A night shoot stays on its day past midnight
- Folder and file names built from templates, set per movie. A simple hidden hash list is available for non-delivery use
- **Quick Copy** from the Finder: right-click folders or one loose file, choose **Services → FilmCan Copy** (or drop them on the Dock icon), and copy with the same engine, no main window
- PDF backup report per destination, also as CSV and JSON (with the checksum list's SHA-256 and Sony camera values); RAW stills only with the camera maker's free tools installed
- Double-click a `.filmcan-movie` file to create a movie from it
- Webhook and ntfy push notifications

---

## Quick Start

1. Click **+** (or **File › New Movie…**)
2. Drag your card into **Copy From**
3. Drag drives into **Save To**
4. Click **Run Now**

Done. FilmCan copies, verifies, and saves the checksums.

[More details →](docs/quickstart.md)

**Or from the Finder:** select folders, or one loose file, right-click, **Services → FilmCan Copy**. [Quick Copy →](docs/features/quick-copy.md)

---

## Install

1. Download the **DMG** from [GitHub Releases](https://github.com/qtld88/FilmCan/releases) (recommended)
2. Open the DMG and drag `FilmCan.app` to **Applications**
3. Open FilmCan. The app is not notarized, so macOS blocks the first launch:
    - **macOS 15 and later:** open FilmCan once and dismiss the warning, then go to **System Settings → Privacy & Security** and click **Open Anyway**
    - **macOS 13 and 14:** right-click `FilmCan.app` and choose **Open**
4. Grant permissions when prompted

[Full install guide →](docs/installation.md)

---

## Screenshot
<p align="center"><img src="assets/screenshot-main.png" alt="FilmCan Icon" width="600"/></p>

---

## Support

- [Troubleshooting](docs/troubleshooting.md)
- [FAQ](docs/faq.md)
- [Documentation](docs/index.md)
- [Roadmap](docs/roadmap.md)
- [Privacy](docs/privacy.md)
- [AI Usage](docs/ai-usage.md)
- [Report a bug](docs/contributing.md)

---

## License

GNU GPL v3.0. See [LICENSE](LICENSE)

---

<p align="center"><strong>Get it in the can.</strong></p>
