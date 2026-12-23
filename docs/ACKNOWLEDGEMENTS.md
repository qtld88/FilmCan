# Acknowledgements

FilmCan is built primarily on Apple frameworks and does not currently use any third-party
libraries managed by Swift Package Manager, CocoaPods, or Carthage. Some code and ideas come from
the projects credited below.

## Bundled Tools

- rsync
  - Used for file synchronization and transfers (bundled with the app).
  - Project: https://rsync.samba.org/
  - License: GNU General Public License (GPL)

## AlphaReplica

Parts of FilmCan are ported from AlphaReplica under the GPL-3.0 licence that both projects
share. Each ported file names its origin in a comment.

- Card read retries and slow-read counting (`SourceReads.swift`)
- The Fast verify spot check of the card (`SpotCheck.swift`)
- Reading a card's own ASC MHL history (`CardHistory.swift`)
- The Sony clip XML parser (`SonyClipXML.swift`)
- Handling of the camera makers' RAW still tools (`RawStills.swift`)
- The CSV layout of the backup report and its formula guard (`BackupReportExport.swift`)

The `braw-still` helper (`FilmCan/Tools/braw-still`) is adapted from AlphaReplica's braw plugin
under the MIT licence. The copyright line is in `FilmCan/Tools/braw-still/LICENSE`.

The Blackmagic RAW SDK is not bundled with FilmCan. Whoever wants BRAW stills installs the free
SDK from Blackmagic Design and builds the helper on their own Mac.
