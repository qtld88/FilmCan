# Netflix Footage Ingest & ASC MHL — Requirements Memento + FilmCan Gap Analysis

Condensed from Netflix Partner Help (Production Assets Data Management, Footage
Ingest: Preparing Media, Footage Ingest: Folder Template) and the ASC MHL spec
(github.com/ascmitc/mhl). Use as the reference for making FilmCan output
"Netflix-ingest-ready".

---

## A. The requirements (condensed)

### Copies & media
- **≥ 3 copies** of all OCF (original camera files) + OPA (original production audio).
- **≥ 2 different media types**; **≥ 1 copy off-site** (different geographic location).
- RAID 5/6/10+ for backup; **RAID 0 only for shuttle/transfer, never backup**.
- LTO (if used): generations 6–9, **LTFS v2.0.0+**. Max **100 rolls or 10 TB per upload dir**.

### Checksums & manifest
- **Accepted hashes: xxHash64BE, xxHash128, or MD5.**
- **ASC MHL** is the recommended manifest format. One **MHL per roll**, generated at offload.
- MHL sits at the **roll directory root**: `…/A001/A001.mhl` or `…/A001/ascmhl/A001.mhl`.
- **Reel name = the folder directly above the MHL.**
- Roll is **sealed** after creation — don't modify; recreate/update if files change.
- **Verify after every copy** against the original checksums; chain of custody from
  the first offload through every subsequent copy to archive.

### Folder template (Netflix)
- Root: **`YYYYMMDD_EP###_Day##_Unit`** (e.g. `20230510_EP103_Day05_MU`).
  - Episode field: `Block##` / `B##` / `BK#` / `EP###` (omit for features/multi-ep single day).
  - Day field: `Day###` / `D##` / `D###` / `##`.
  - Unit: MU/1U (main), SU/2U (second), TU/3U (third), SP, UU/PU (pickup), AP, RS, DU (drone), AU (array).
- Subdirs: **`Reports/`**, **`Camera_Media/[optional Camera_Format/]<Roll>/`**, **`Sound_Media/`**.
- Each camera/sound roll in **its own folder, nested under a parent** (never at root).
- **Prohibited filename chars:** ``@ # $ % ^ & * ( ) ` ; : < > ? , [ ] { } / \ ' " | ~``. Roll names unique.

### Drives / handling
- **APFS preferred; avoid exFAT.** NVMe/M.2 SSD, USB-C/TB, 10 Gbps+. Reformat before offload.
- Dest drive **not slower than source**. QC from a checksum-verified safety copy (not the card), 3840×2160+.

### ASC MHL format (vs legacy MHL v1.1)
- `ascmhl/` folder per directory holds: per-generation XML manifests + **`ascmhl_chain.xml`** (verification history).
- **Generations**: each copy/verify appends a new manifest generation → chain of custody, detects renamed/missing files, directory hashes from contained files.
- XML carries **creatorinfo** (author, location, tool, timestamp) + file records (path, size, hash).
- Hashes supported by ASC MHL: **xxHash (64 / XXH3-64 / XXH3-128), MD5, SHA1, C4**.
- Reference tooling: `mhllib`, `ascmhl` CLI (create generation / verify / flatten).

---

## B. Where FilmCan stands today

_Refreshed 2026-12-23. The gaps listed here in the first version are closed._

| Requirement | FilmCan | Status |
|---|---|---|
| Checksum | xxHash128, computed while copying and compared again by re-reading each destination (Fast check, Paranoid) | ✅ |
| ASC MHL v2.0 manifest at the roll root | `ASCMHLWriter` writes `<roll>/ascmhl/NNNN_<roll>_<date>Z.mhl`, one generation per run | ✅ |
| Chain of custody | `ascmhl_chain.xml` with a C4 hash per generation (`ASCMHLChain`); a card's own history is carried over (`CardHistory`) | ✅ |
| Conformance | output checked against the reference `ascmhl` tool (`ASCMHLConformanceTests`, skipped when the tool is not installed) | ✅ |
| Folder template | **Netflix Ingest** movie: `{date}_{episode}_{day}_{unit}/Camera_Media/{cameraFormat}/<roll>`, with `Sound_Media/` and `Reports/` | ✅ |
| Names | prohibited characters and duplicate roll names are caught before the run; "Auto-fix & run" changes the name at the destination only (`NetflixNameValidator`) | ✅ |
| Drive guidance | "DO NOT UNPLUG" banner for drives that need a full flush; no advice on the number or the type of media | ⚠️ partial |

User page: [Netflix Ingest](../features/netflix-ingest.md).

---

## C. What is left (nothing planned)

- No warning when a destination goes over **100 rolls / 10 TB**.
- No hint on the three copies on two kinds of media, or on RAID-0.
- xxHash128 is the only algorithm FilmCan writes. xxHash64BE and MD5 are read, never written.

---

## D. Sources
- Netflix Partner Help — Production Assets Data Management
- Netflix Partner Help — Footage Ingest: Preparing Your Media For Upload
- Netflix Partner Help — Footage Ingest: Folder Template
- ASC MHL spec + reference tools — https://github.com/ascmitc/mhl
