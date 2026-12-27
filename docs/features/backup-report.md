<!-- lang:en -->
# PDF Backup Report

FilmCan can write a readable PDF for each destination after a backup, next to the transfer log (or where the log would go when the log is off).

---

## What is in it

- Header: project, episode/day/unit (when set), destination volume and path, start/end time and duration, status counted per file ("Verified ✓" only when every file is proved, else "Not everything is verified" or "Failed", followed by how many files were verified this run, come from an earlier backup, were copied without a check, or have no checksum), an error in red when the card's own checksum history disagrees with what FilmCan read (if any), warning (if any, wrapped over as many lines as needed), FilmCan version.
- Summary: one line per roll with kind (Camera/Sound), file count and total size.
- One section per roll: a row per file with a thumbnail, name, relative path, size, duration (video/audio), checksum and status. A checksum is shown only when the drive's ASC MHL list proves it (xxh128 entry of the same size; a damaged newest list falls back to the previous one). A file copied with Verification Off, missing from the list, or whose size changed shows no checksum and says why. A folder of more than 12 pictures or frames makes one row in the PDF; the CSV and the JSON list every file.
- Card health: when a card needed retries, read slowly, gave different data when read twice, or was disconnected, a block under the header says so ("Failing card", "Check card" or "Card disconnected"), with the facts and what to do. Nothing is printed when every card read cleanly. A run that stops on an error writes no report, so its card health then shows only in History and in notifications.

The report lists everything in the roll folder on the drive, including files skipped on a resumed run. Hidden files of the card are listed too; FilmCan's own files and the `ascmhl/` folder are left out. When the drive was gone before the report was written, the report lists what the run knows and says so. XML sidecars and other non-media files are listed with their file icon.

**Sony camera values.** For a video clip `X.MP4` / `X.MXF` with Sony's `XM01.XML` (or `XM01.xml`) beside it in the roll folder on the drive, up to two lines under the stills give what the XML says: start timecode, camera and serial, ISO/EI, white balance, shutter, ND; then codec, resolution and frame rate (sensor rate when different), lens, focal length, iris, colour space / gamma. Read from the destination copy only (never the card), never written; an XML of 1 MiB or more, a link, or a file that is not Sony's NonRealTimeMeta gives no line. A report created later reads them the same way. Parser ported from AlphaReplica (GPL-3.0).

**RAW stills.** AVFoundation cannot decode R3D, ARRIRAW or Blackmagic RAW, so for those FilmCan runs the camera maker's free tool on the destination copy, when it is installed:

| Format | Tool | Where FilmCan looks |
|--------|------|---------------------|
| R3D (`.R3D`, one clip = the segments of its `.RDC` folder, asked once from `_001.R3D`) | REDline, installed with REDCINE-X PRO (free from RED) | `/Applications/REDCINE-X Professional/REDCINE-X PRO.app/Contents/MacOS/REDline` |
| ARRIRAW (`.ari`/`.arx`, and `.mxf` named like an ARRI clip) | ARRI Reference Tool CMD, `art-cmd` (free from ARRI; the ARRI Reference Tool app alone does not include it) | `/Applications/art-cmd/bin`, `/Applications/ARRI Reference Tool CMD/bin`, or the shallowest `art-cmd` in a `/Applications/art-cmd…` folder |
| Blackmagic RAW (`.braw`) | FilmCan's `braw-still` helper, built by you against the free Blackmagic RAW SDK | `~/Library/Application Support/FilmCan/Tools/braw-still/braw-still` |

REDline and `art-cmd` are also looked for in `/usr/local/bin`, `/opt/homebrew/bin` and `/opt/local/bin` (fixed folders, never `$PATH`); the BRAW helper only in its own folder, and only when other users cannot change it. R3D and BRAW get three stills (first frame, middle, last frame); ARRIRAW gets the first frame only (FilmCan cannot read an ARRI clip's length), and a folder of `.ari` frames gets one still, from its first file (the other frames of the folder get a compact line, like a sidecar). The tools run one at a time, from a temporary folder, writing into a temporary folder; nothing is written on the card or the drive. Each clip has 90 seconds for all its stills; a tool still running then is stopped, with every process it started. When a format's tool is stopped this way for 2 clips in a row, the other clips of that format in this report are not handed to it, and the Summary says the tool did not answer. A tool's output is capped at 1 MiB and an image it writes at 200 MB. Temporary work folders left by a FilmCan that quit mid-report are removed after a day. A tool that fails or is stopped gives no still (the file icon) and a line in FilmCan's log; the report is always written. A clip that is a link, or reached through a link out of its roll folder, is not handed to a tool. When a format's tool is missing, the Summary ends with one line saying which free tool to install. While a report is still being written after the backup ends, its drive cannot be ejected, quitting FilmCan asks first, and a Quick Copy launch waits for it before quitting.

**Building the BRAW helper.** FilmCan does not ship Blackmagic's SDK. Install the free Blackmagic RAW SDK from Blackmagic Design and Apple's command line tools, then run `FilmCan/Tools/braw-still/build.sh` from FilmCan's source (set `BRAW_SDK` if the SDK is not in `/Applications/Blackmagic RAW/Blackmagic RAW SDK/Mac`). It installs the helper and the SDK's libraries in `~/Library/Application Support/FilmCan/Tools/braw-still/`. The helper's source comes from AlphaReplica (MIT).

---

## Enable it

Movie settings › Logs & Reports › **PDF report with thumbnails**. It works with or without **Create log file**. It is on for a new movie; movies you already had keep their setting.

---

## Where it goes

`<log file name>_report.pdf`, in the same folder as the log (with the log off: the folder and name the log would have had). With the Netflix Ingest folders the log goes in the shoot-day `Reports/` folder, so the PDF does too.

From History, right-click a card and choose **Open report** when the PDF exists. With several destinations, the menu has one **Open report** entry per destination.

---

## Checksum list fingerprint (SHA-256)

Under each roll in the Summary, the PDF prints the name of the roll's checksum list and the SHA-256 of that file, in full. Anyone can check that the list on the drive is the one the report was made from: `shasum -a 256 <file>` must print the same value.

- The file hashed is the roll's latest ASC MHL generation (`<roll>/ascmhl/NNNN_….mhl`). With the simple hidden list style it is `.filmcan/hashlists/<roll>.mhl` in the folder that holds the roll; when the movie's style has no list, the other style's list is used.
- No line when the roll has no list, or when the latest ASC MHL generation does not parse (the checksums then came from an earlier generation, so that file's hash would prove nothing).
- A report created later hashes the latest ASC MHL generation only.

---

## CSV and JSON

Next to every PDF, with the same name: `<name>_report.csv` and `<name>_report.json` (a report created later: `<roll>_report_recreated.csv` / `.json`). They are copied with the PDF to the reports folder on your Mac. Writing them is best effort: a failure is logged and never fails the report or the backup; an older CSV/JSON of the same name is deleted first, so a stale one never sits next to a new PDF.

**CSV**: UTF-8 with a byte order mark (so Excel shows accents), CRLF line ends, a header row, one row per file listed in the PDF, RFC 4180 quoting (a cell holding a comma, a quote or a line break is quoted, quotes doubled). Columns:

| Column | Meaning |
|--------|---------|
| `roll` | Roll name (the source folder's name). |
| `path` | Path relative to the roll folder. |
| `size` | Size in bytes, as on the drive. |
| `status` | What this backup says about the file: `Verified this run`, `Copied, not verified`, `From an earlier backup, checksum list`, `No checksum`. Empty in a report created later (that report never vouches for a file). |
| `xxh128` | The checksum, only when the PDF shows one: an xxh128 entry in the drive's ASC MHL list, same size as the file, not written with Verification Off (and, after a re-read, matching). Empty otherwise. |
| `destination` | The destination of this report (one report per destination). |
| `note` | Why a file has no checksum: `Not in the checksum list`, `Size changed since the backup`, `Does not match the checksum list`, `Never verified: written with Verification Off, or its check did not finish`, `Its check did not finish`, `Not checked by this backup`, `The drive could not be read when this report was written`. Empty otherwise. |

File names come from cards: a CSV cell that a spreadsheet would run as a formula (starts with `=`, `+`, `-`, `@`, tab or CR) gets a leading `'`. The JSON always keeps the raw value.

**JSON**: UTF-8, keys sorted, dates in ISO 8601 (UTC). Every key is always present; a value that does not apply is `null`.

| Key | Meaning |
|-----|---------|
| `schemaVersion` | `1`. Raised when a key changes meaning or disappears. |
| `generator` | `FilmCan <version>`. |
| `film`, `episode`, `day`, `unit` | The movie and its shoot fields (empty strings when not set). |
| `startedAt`, `endedAt` | The run's start and end (a report created later: the backup's date, twice). |
| `verifyMode` | `paranoid`, `fast`, `off`; `null` for a report created later. |
| `success`, `verified` | The run succeeded; every file listed is proved, and nothing on the card was left out (never true for a report created later). For a report created later, `success` is false when something on the drive is wrong or missing. |
| `status` | The PDF's status line. |
| `warning` | The run's warning, or `null`. |
| `alert` | The card's own checksum history disagrees with what FilmCan read (shown in red), or `null`. |
| `recreated` | `null` for a backup's own report; else `createdAt`, `hasChecksumList`, `missingFiles` (in the list, not on the drive), `rechecked` (files were re-read), `neverChecked` (files written with Verification Off), `lacking` (clips of the roll never copied to this drive), `originalUnproven` (the original backup did not finish or was not verified). |
| `sources` | Source folders of the rolls (empty for a report created later). |
| `destinations` | `[{ "path", "volumeName" }]`: this report's destination. |
| `sourceHealth` | `null` when unknown (report created later, older run). Else `verdict` for the whole run (`good`, `suspect`, `unreliable`, or `disconnected` when a card was pulled and nothing else went wrong) and `cards`: one entry per source with `source`, `verdict` (`good`/`suspect`/`unreliable`), `retriedReads`, `slowReads`, `failedReads`, `spotMismatches`, `filesReadDifferently`, `disconnected`, `files` (at most 10) and `moreFiles`. |
| `notices` | The card blocks printed in the PDF (`title`, `card`, `sentence`, `files`); empty when every card read cleanly. |
| `leftOut` | Items that could not be read on the card, and links (marked "(link, not followed)"), left out with your consent. Such a report never says "Verified". |
| `missingFiles` | For a run that failed or was stopped: the planned files that are not on this drive. |
| `rolls` | Per roll: `name`, `mediaKind` (`camera`/`sound`), `folder`, `files` (count), `bytes`, `checksumList` (`{ "file", "sha256" }` as printed in the PDF, or `null`), `outcome` (`already there`, `not copied`, `3 of 6 files`, or `null` when the run copied the card). |
| `files` | One object per file, with the CSV's column names as keys (`roll`, `path`, `size`, `status`, `xxh128`, `destination`, `note`); `null` where the CSV cell is empty. Raw values, no formula guard. Plus `camera` (JSON only, not in the CSV): `null` without a Sony clip XML, else an object whose keys are always all present (`null` when the XML does not give it): `timecode`, `codec`, `resolution`, `fps`, `model` (camera model), `serial`, `iso`, `whiteBalance`, `tint`, `lens`, `focalLength`, `shutter`, `iris`, `nd`, `sensorFps`, `gamma`. Strings as printed in the PDF (e.g. `"10:42:30:15"`, `"180°"`, `"T2.8"`, `"1/4"`). |

---

## A copy on your Mac

FilmCan also keeps a copy of every report on your Mac, in `Documents/FilmCan Reports`, sorted by movie, then day, then drive. Each folder holds the PDF (with its CSV and JSON) and the checksum list of every roll, so you can read them with the drives unplugged.

Settings › General › **PDF reports** switches this off or picks another folder. If you pick a folder synced by iCloud or Dropbox, that tool does the syncing; FilmCan itself sends nothing anywhere. The copy is made only for backups that write a PDF report. Each destination has its own folder: a second one on the same drive, or a drive of the same name, goes to `<drive> (<folder>)` or `<drive> 2`. If the folder you picked is not there, or a report could not be written, this page says so, and so does the menu of the History entry.

---

## Create a report later

A roll backed up without a report (or whose report was lost) can get one afterwards. Open the **Catalog**, right-click the roll and choose **Create report from <drive>**; the drive that holds the roll must be connected (it is found even if it is now mounted under another name). With the roll on several connected drives, there is one entry per drive.

- The PDF (with its CSV and JSON) goes to the reports folder on your Mac (`Documents/FilmCan Reports/<movie>/<day>/<drive>/<roll>_report_recreated.pdf`) and is shown in Finder. Nothing is written on the drive.
- The report says it was created after the backup, and when.
- Checksums are taken from the ASC MHL checksum list already on the drive; they are **not** recomputed. A file that is not in the list, whose size no longer matches it, or that was written with Verification Off, shows no checksum and says why. Files in the list that are no longer on the drive are listed as missing. Such a report never says "Verified".
- **Create report from <drive>, re-reading every file (slow)** reads every file again and compares it to the list. A file that does not match shows no checksum.
- A roll without an ASC MHL checksum list (another tool, the list was deleted, or the movie uses the simple hidden list) gets a report without checksums, and says so.

---

## Good to know

- A report never replaces another one: a second report of the same name gets a number (`_report 2.pdf`). After a **Retry** that completes a failed drive, a new report is written and the first one is kept.
- Each drive can be ejected as soon as its own report is done. Ejecting earlier offers to finish the report without the remaining pictures.
- Generated in the background after history and notifications; it never delays or fails the backup.
- Only runs that copied something produce a report.
- Checksums (xxh128) come from the roll's latest ASC MHL manifest. With the simple hidden hash list style, checksums are left blank.
- Video stills come from AVFoundation, then macOS QuickLook. R3D, ARRIRAW and BRAW clips get stills only through the RAW tools above; without them they show a file icon. Audio files show a waveform icon.
- Large cards (hundreds of clips) can take a few minutes.

<!-- lang:fr -->
# Rapport de sauvegarde PDF

FilmCan peut écrire un PDF lisible pour chaque destination après une sauvegarde, à côté du journal de transfert.

---

## Ce qu'il contient

- En-tête : projet, épisode/jour/unité (si renseignés), volume et chemin de destination, heures de début et de fin et durée, statut compté par fichier (« Verified ✓ » seulement si chaque fichier est prouvé, sinon « Not everything is verified » ou « Failed », suivi du nombre de fichiers vérifiés pendant cette exécution, venant d'une sauvegarde précédente, copiés sans contrôle ou sans somme de contrôle), une erreur en rouge quand l'historique de sommes de contrôle de la carte elle-même diffère de ce que FilmCan a lu (le cas échéant), avertissement (le cas échéant, sur autant de lignes que nécessaire), version de FilmCan.
- Résumé : une ligne par roll avec le type (Camera/Sound), le nombre de fichiers et la taille totale.
- Une section par roll : une ligne par fichier avec une vignette, le nom, le chemin relatif, la taille, la durée (vidéo/audio) et la somme de contrôle. Une somme de contrôle n'est affichée que si la liste ASC MHL du disque la prouve (entrée xxh128 de même taille ; si la dernière liste est abîmée, la précédente sert). Un fichier copié avec Verification Off, absent de la liste ou dont la taille a changé n'affiche pas de somme de contrôle et dit pourquoi. Un dossier de plus de 12 images occupe une seule ligne du PDF ; le CSV et le JSON listent chaque fichier.
- Santé de la carte : si une carte a demandé des nouvelles tentatives, a lu lentement, a donné des données différentes à deux lectures ou a été déconnectée, un bloc sous l'en-tête le dit (« Failing card », « Check card » ou « Card disconnected »), avec les faits et la marche à suivre. Rien n'est imprimé quand toutes les cartes se sont lues sans accroc. Une exécution qui s'arrête sur une erreur n'écrit pas de rapport : la santé de la carte n'apparaît alors que dans History et dans les notifications.

Le rapport liste tout ce qui se trouve dans le dossier du roll sur le disque, y compris les fichiers sautés lors d'une reprise. Les fichiers cachés de la carte sont listés aussi ; ceux de FilmCan et le dossier `ascmhl/` sont exclus. Si le disque n'était plus là au moment du rapport, le rapport liste ce que la copie sait et le dit. Les fichiers annexes XML et les autres fichiers non média sont listés avec leur icône de fichier.

**Valeurs caméra Sony.** Pour un clip vidéo `X.MP4` / `X.MXF` avec le `XM01.XML` (ou `XM01.xml`) de Sony à côté dans le dossier du roll sur le disque, jusqu'à deux lignes sous les vignettes donnent ce que dit le XML : timecode de départ, caméra et numéro de série, ISO/EI, balance des blancs, obturateur, ND ; puis codec, résolution et cadence (cadence capteur si différente), objectif, focale, diaphragme, espace colorimétrique / gamma. Lues uniquement dans la copie de destination (jamais la carte), jamais modifiées ; un XML de 1 Mo ou plus, un lien, ou un fichier qui n'est pas du NonRealTimeMeta de Sony ne donne aucune ligne. Un rapport créé plus tard les lit de la même façon. Analyseur porté depuis AlphaReplica (GPL-3.0).

**Images RAW.** AVFoundation ne sait pas décoder le R3D, l'ARRIRAW ni le Blackmagic RAW. Pour ces formats, FilmCan lance donc l'outil gratuit du fabricant sur la copie de destination, s'il est installé :

| Format | Outil | Où FilmCan cherche |
|--------|-------|--------------------|
| R3D (`.R3D`, un clip = les segments de son dossier `.RDC`, demandé une fois à partir de `_001.R3D`) | REDline, installé avec REDCINE-X PRO (gratuit chez RED) | `/Applications/REDCINE-X Professional/REDCINE-X PRO.app/Contents/MacOS/REDline` |
| ARRIRAW (`.ari`/`.arx`, et `.mxf` nommé comme un clip ARRI) | ARRI Reference Tool CMD, `art-cmd` (gratuit chez ARRI ; l'application ARRI Reference Tool seule ne l'inclut pas) | `/Applications/art-cmd/bin`, `/Applications/ARRI Reference Tool CMD/bin`, ou le `art-cmd` le moins profond dans un dossier `/Applications/art-cmd…` |
| Blackmagic RAW (`.braw`) | l'assistant `braw-still` de FilmCan, que vous compilez avec le SDK Blackmagic RAW gratuit | `~/Library/Application Support/FilmCan/Tools/braw-still/braw-still` |

REDline et `art-cmd` sont aussi cherchés dans `/usr/local/bin`, `/opt/homebrew/bin` et `/opt/local/bin` (dossiers fixes, jamais `$PATH`) ; l'assistant BRAW seulement dans son propre dossier, et seulement si les autres utilisateurs ne peuvent pas le modifier. Le R3D et le BRAW donnent trois images (première image, milieu, dernière image) ; l'ARRIRAW seulement la première image (FilmCan ne peut pas lire la durée d'un clip ARRI), et un dossier d'images `.ari` donne une seule image, tirée de son premier fichier (les autres images du dossier reçoivent une ligne compacte, comme un fichier annexe). Les outils tournent un par un, depuis un dossier temporaire, en écrivant dans un dossier temporaire ; rien n'est écrit sur la carte ni sur le disque. Chaque clip dispose de 90 secondes pour toutes ses images ; un outil encore actif à ce moment est arrêté, avec tous les processus qu'il a lancés. Quand l'outil d'un format est arrêté ainsi pour 2 clips de suite, les autres clips de ce format dans ce rapport ne lui sont plus confiés, et le Résumé indique que l'outil n'a pas répondu. La sortie d'un outil est plafonnée à 1 Mo et une image qu'il écrit à 200 Mo. Les dossiers de travail temporaires laissés par un FilmCan fermé en plein rapport sont supprimés au bout d'un jour. Un outil qui échoue ou est arrêté ne donne pas d'image (l'icône de fichier) et une ligne dans le journal de FilmCan ; le rapport est toujours écrit. Un clip qui est un lien, ou atteint par un lien hors de son dossier de roll, n'est pas confié à un outil. Quand l'outil d'un format manque, le Résumé se termine par une ligne disant quel outil gratuit installer. Tant qu'un rapport est en cours d'écriture après la fin de la sauvegarde, son disque ne peut pas être éjecté, quitter FilmCan demande d'abord confirmation, et un lancement Quick Copy attend la fin du rapport avant de se fermer.

**Compiler l'assistant BRAW.** FilmCan ne livre pas le SDK de Blackmagic. Installez le SDK Blackmagic RAW gratuit de Blackmagic Design et les outils en ligne de commande d'Apple, puis lancez `FilmCan/Tools/braw-still/build.sh` depuis les sources de FilmCan (définissez `BRAW_SDK` si le SDK n'est pas dans `/Applications/Blackmagic RAW/Blackmagic RAW SDK/Mac`). Il installe l'assistant et les bibliothèques du SDK dans `~/Library/Application Support/FilmCan/Tools/braw-still/`. Le code de l'assistant vient d'AlphaReplica (MIT).

---

## L'activer

Movie settings › Logs & Reports › **PDF report with thumbnails**. Il fonctionne avec ou sans **Create log file**. Il est activé sur un nouveau film ; les films déjà créés gardent leur réglage.

---

## Où il va

`<nom du fichier journal>_report.pdf`, dans le même dossier que le journal (journal désactivé : le dossier et le nom que le journal aurait eus). Avec les dossiers Netflix Ingest, le journal va dans le dossier `Reports/` du jour de tournage, donc le PDF aussi.

Depuis History, faites un clic droit sur une carte et choisissez **Open report** quand le PDF existe. Avec plusieurs destinations, le menu contient une entrée **Open report** par destination.

---

## Empreinte de la liste de sommes de contrôle (SHA-256)

Sous chaque roll du Résumé, le PDF imprime le nom de la liste de sommes de contrôle du roll et le SHA-256 de ce fichier, en entier. Chacun peut vérifier que la liste sur le disque est celle dont le rapport est tiré : `shasum -a 256 <fichier>` doit afficher la même valeur.

- Le fichier haché est la dernière génération ASC MHL du roll (`<roll>/ascmhl/NNNN_….mhl`). Avec le style simple caché, c'est `.filmcan/hashlists/<roll>.mhl` dans le dossier qui contient le roll ; quand le style du film n'a pas de liste, la liste de l'autre style est utilisée.
- Pas de ligne quand le roll n'a pas de liste, ou quand la dernière génération ASC MHL ne se lit pas (les sommes de contrôle venaient alors d'une génération antérieure, donc le hachage de ce fichier ne prouverait rien).
- Un rapport créé plus tard ne hache que la dernière génération ASC MHL.

---

## CSV et JSON

À côté de chaque PDF, avec le même nom : `<nom>_report.csv` et `<nom>_report.json` (rapport créé plus tard : `<roll>_report_recreated.csv` / `.json`). Ils sont copiés avec le PDF dans le dossier des rapports sur votre Mac. Leur écriture est au mieux : un échec est consigné dans le journal et ne fait jamais échouer le rapport ni la sauvegarde ; un ancien CSV/JSON du même nom est d'abord supprimé, pour qu'un fichier périmé ne reste jamais à côté d'un nouveau PDF.

**CSV** : UTF-8 avec marque d'ordre des octets (pour qu'Excel affiche les accents), fins de ligne CRLF, une ligne d'en-tête, une ligne par fichier listé dans le PDF, guillemets RFC 4180 (une cellule contenant une virgule, un guillemet ou un saut de ligne est entre guillemets, les guillemets doublés). Colonnes :

| Colonne | Signification |
|---------|---------------|
| `roll` | Nom du roll (le nom du dossier source). |
| `path` | Chemin relatif au dossier du roll. |
| `size` | Taille en octets, comme sur le disque. |
| `status` | Ce que cette sauvegarde dit du fichier : `Verified this run`, `Copied, not verified`, `From an earlier backup, checksum list`, `No checksum`. Vide dans un rapport créé plus tard (un tel rapport ne se porte jamais garant d'un fichier). |
| `xxh128` | La somme de contrôle, seulement quand le PDF en montre une : une entrée xxh128 dans la liste ASC MHL du disque, de même taille que le fichier, non écrite avec Verification Off (et, après une relecture, concordante). Vide sinon. |
| `destination` | La destination de ce rapport (un rapport par destination). |
| `note` | Pourquoi un fichier n'a pas de somme de contrôle : `Not in the checksum list`, `Size changed since the backup`, `Does not match the checksum list`, `Never verified: written with Verification Off, or its check did not finish`, `Its check did not finish`, `Not checked by this backup`, `The drive could not be read when this report was written`. Vide sinon. |

Les noms de fichiers viennent des cartes : une cellule CSV qu'un tableur exécuterait comme une formule (commence par `=`, `+`, `-`, `@`, tabulation ou CR) reçoit un `'` initial. Le JSON garde toujours la valeur brute.

**JSON** : UTF-8, clés triées, dates en ISO 8601 (UTC). Chaque clé est toujours présente ; une valeur sans objet vaut `null`.

| Clé | Signification |
|-----|---------------|
| `schemaVersion` | `1`. Augmentée quand une clé change de sens ou disparaît. |
| `generator` | `FilmCan <version>`. |
| `film`, `episode`, `day`, `unit` | Le film et ses champs de tournage (chaînes vides si non renseignés). |
| `startedAt`, `endedAt` | Début et fin de l'exécution (rapport créé plus tard : la date de la sauvegarde, deux fois). |
| `verifyMode` | `paranoid`, `fast`, `off` ; `null` pour un rapport créé plus tard. |
| `success`, `verified` | L'exécution a réussi ; chaque fichier listé est prouvé et rien sur la carte n'a été écarté (jamais vrai pour un rapport créé plus tard). Pour un rapport créé plus tard, `success` est faux quand quelque chose est faux ou manque sur le disque. |
| `status` | La ligne de statut du PDF. |
| `warning` | L'avertissement de l'exécution, ou `null`. |
| `alert` | L'historique de sommes de contrôle de la carte elle-même diffère de ce que FilmCan a lu (affiché en rouge), ou `null`. |
| `recreated` | `null` pour le rapport propre à une sauvegarde ; sinon `createdAt`, `hasChecksumList`, `missingFiles` (dans la liste, absents du disque), `rechecked` (les fichiers ont été relus), `neverChecked` (fichiers écrits avec la vérification désactivée), `lacking` (clips du roll jamais copiés sur ce disque), `originalUnproven` (la sauvegarde d'origine n'est pas allée au bout ou n'a pas été vérifiée). |
| `sources` | Dossiers source des rolls (vide pour un rapport créé plus tard). |
| `destinations` | `[{ "path", "volumeName" }]` : la destination de ce rapport. |
| `sourceHealth` | `null` quand inconnu (rapport créé plus tard, ancienne exécution). Sinon `verdict` pour toute l'exécution (`good`, `suspect`, `unreliable`, ou `disconnected` quand une carte a été retirée sans autre problème) et `cards` : une entrée par source avec `source`, `verdict` (`good`/`suspect`/`unreliable`), `retriedReads`, `slowReads`, `failedReads`, `spotMismatches`, `filesReadDifferently`, `disconnected`, `files` (10 au plus) et `moreFiles`. |
| `notices` | Les blocs de carte imprimés dans le PDF (`title`, `card`, `sentence`, `files`) ; vide quand chaque carte s'est lue sans accroc. |
| `leftOut` | Les éléments illisibles sur la carte et les liens (notés « (link, not followed) »), laissés de côté avec votre accord. Un tel rapport ne dit jamais « Verified ». |
| `missingFiles` | Pour un backup en échec ou arrêté : les fichiers prévus qui ne sont pas sur ce disque. |
| `rolls` | Par roll : `name`, `mediaKind` (`camera`/`sound`), `folder`, `files` (nombre), `bytes`, `checksumList` (`{ "file", "sha256" }` tel qu'imprimé dans le PDF, ou `null`), `outcome` (`already there`, `not copied`, `3 of 6 files`, ou `null` quand la carte a été copiée par ce backup). |
| `files` | Un objet par fichier, avec les noms de colonnes du CSV comme clés (`roll`, `path`, `size`, `status`, `xxh128`, `destination`, `note`) ; `null` là où la cellule CSV est vide. Valeurs brutes, sans protection contre les formules. Plus `camera` (JSON seulement, pas dans le CSV) : `null` sans XML de clip Sony, sinon un objet dont toutes les clés sont toujours présentes (`null` quand le XML ne les donne pas) : `timecode`, `codec`, `resolution`, `fps`, `model` (modèle de caméra), `serial`, `iso`, `whiteBalance`, `tint`, `lens`, `focalLength`, `shutter`, `iris`, `nd`, `sensorFps`, `gamma`. Chaînes telles qu'imprimées dans le PDF (par ex. `"10:42:30:15"`, `"180°"`, `"T2.8"`, `"1/4"`). |

---

## Une copie sur votre Mac

FilmCan garde aussi une copie de chaque rapport sur votre Mac, dans `Documents/FilmCan Reports`, rangée par film, puis par jour, puis par disque. Chaque dossier contient le PDF (avec son CSV et son JSON) et la liste de sommes de contrôle de chaque roll : vous pouvez les lire disques débranchés.

Settings › General › **PDF reports** permet de désactiver cette copie ou de choisir un autre dossier. Si vous choisissez un dossier synchronisé par iCloud ou Dropbox, c'est cet outil qui synchronise ; FilmCan n'envoie rien nulle part. La copie n'est faite que pour les sauvegardes qui écrivent un rapport PDF. Chaque destination a son propre dossier : une deuxième sur le même disque, ou un disque du même nom, va dans `<disque> (<dossier>)` ou `<disque> 2`. Si le dossier choisi est introuvable, ou si un rapport n'a pas pu être écrit, cette page le dit, ainsi que le menu de l'entrée dans History.

---

## Créer un rapport plus tard

Un roll sauvegardé sans rapport (ou dont le rapport a été perdu) peut en recevoir un après coup. Ouvrez le **Catalog**, faites un clic droit sur le roll et choisissez **Create report from <disque>** ; le disque qui contient le roll doit être connecté (il est retrouvé même s'il est maintenant monté sous un autre nom). Si le roll est sur plusieurs disques connectés, il y a une entrée par disque.

- Le PDF (avec son CSV et son JSON) va dans le dossier des rapports sur votre Mac (`Documents/FilmCan Reports/<film>/<jour>/<disque>/<roll>_report_recreated.pdf`) et s'affiche dans le Finder. Rien n'est écrit sur le disque.
- Le rapport indique qu'il a été créé après la sauvegarde, et quand.
- Les sommes de contrôle sont prises dans la liste ASC MHL déjà présente sur le disque ; elles ne sont **pas** recalculées. Un fichier absent de la liste, dont la taille ne correspond plus, ou écrit avec Verification Off, n'affiche pas de somme de contrôle et dit pourquoi. Les fichiers de la liste qui ne sont plus sur le disque sont listés comme manquants. Un tel rapport ne dit jamais « Verified ».
- **Create report from <disque>, re-reading every file (slow)** relit chaque fichier et le compare à la liste. Un fichier qui ne correspond pas n'affiche pas de somme de contrôle.
- Un roll sans liste ASC MHL (autre outil, liste supprimée, ou film en liste simple cachée) reçoit un rapport sans sommes de contrôle, et le dit.

---

## Bon à savoir

- Un rapport n'en remplace jamais un autre : un deuxième rapport du même nom reçoit un numéro (`_report 2.pdf`). Après un **Retry** qui complète un disque en échec, un nouveau rapport est écrit et le premier est gardé.
- Chaque disque peut être éjecté dès que son propre rapport est fini. Une éjection plus tôt propose de finir le rapport sans les images restantes.
- Généré en arrière-plan après l'historique et les notifications ; il ne retarde jamais la sauvegarde et ne la fait jamais échouer.
- Seules les exécutions qui ont copié quelque chose produisent un rapport.
- Les sommes de contrôle (xxh128) viennent du dernier manifeste ASC MHL du roll. Avec le style de liste de hachage simple cachée, les sommes de contrôle restent vides.
- Les vignettes vidéo viennent d'AVFoundation, puis de QuickLook de macOS. Les clips R3D, ARRIRAW et BRAW n'ont d'images qu'avec l'outil gratuit du fabricant (voir « Images RAW » ci-dessus) ; sans lui, ils affichent une icône de fichier. Les fichiers audio affichent une icône de forme d'onde.
- Les grosses cartes (des centaines de clips) peuvent prendre quelques minutes.

<!-- lang:de -->
# PDF-Sicherungsbericht

FilmCan kann nach einer Sicherung für jedes Ziel ein lesbares PDF schreiben, neben dem Übertragungsprotokoll.

---

## Was enthalten ist

- Kopfbereich: Projekt, Episode/Tag/Einheit (falls gesetzt), Zielvolume und -pfad, Start- und Endzeit sowie Dauer, pro Datei gezählter Status („Verified ✓“ nur, wenn jede Datei belegt ist, sonst „Not everything is verified“ oder „Failed“, gefolgt von der Zahl der Dateien, die in diesem Durchlauf verifiziert wurden, aus einem früheren Backup stammen, ohne Prüfung kopiert wurden oder keine Prüfsumme haben), ein roter Fehler, wenn die eigene Prüfsummen-Historie der Karte von dem abweicht, was FilmCan gelesen hat (falls vorhanden), Warnung (falls vorhanden, auf so vielen Zeilen wie nötig), FilmCan-Version.
- Zusammenfassung: eine Zeile pro Roll mit Art (Camera/Sound), Dateianzahl und Gesamtgröße.
- Ein Abschnitt pro Roll: eine Zeile pro Datei mit Vorschaubild, Name, relativem Pfad, Größe, Dauer (Video/Audio) und Prüfsumme. Eine Prüfsumme wird nur gezeigt, wenn die ASC-MHL-Liste des Laufwerks sie belegt (xxh128-Eintrag gleicher Größe; ist die neueste Liste beschädigt, gilt die vorherige). Eine Datei, die mit Verification Off kopiert wurde, in der Liste fehlt oder deren Größe sich geändert hat, zeigt keine Prüfsumme und nennt den Grund. Ein Ordner mit mehr als 12 Bildern belegt eine einzige Zeile im PDF; CSV und JSON führen jede Datei auf.
- Kartenzustand: Wenn eine Karte Wiederholungen brauchte, langsam las, bei zwei Lesevorgängen unterschiedliche Daten lieferte oder getrennt wurde, sagt ein Block unter dem Kopfbereich es („Failing card“, „Check card“ oder „Card disconnected“), mit den Fakten und dem, was zu tun ist. Wenn jede Karte sauber gelesen wurde, wird nichts gedruckt. Ein Durchlauf, der mit einem Fehler endet, schreibt keinen Bericht; der Kartenzustand erscheint dann nur in History und in den Benachrichtigungen.

Der Bericht listet alles im Roll-Ordner auf dem Laufwerk auf, auch Dateien, die bei einem fortgesetzten Durchlauf übersprungen wurden. Versteckte Dateien der Karte werden ebenfalls aufgeführt; FilmCans eigene Dateien und der Ordner `ascmhl/` bleiben außen vor. War das Laufwerk beim Schreiben des Berichts nicht mehr da, listet er auf, was der Durchlauf weiß, und sagt das. XML-Sidecars und andere Nicht-Mediendateien werden mit ihrem Dateisymbol aufgeführt.

**Sony-Kamerawerte.** Liegt neben einem Videoclip `X.MP4` / `X.MXF` im Roll-Ordner auf dem Laufwerk Sonys `XM01.XML` (oder `XM01.xml`), geben bis zu zwei Zeilen unter den Vorschaubildern wieder, was die XML sagt: Start-Timecode, Kamera und Seriennummer, ISO/EI, Weißabgleich, Verschluss, ND; dann Codec, Auflösung und Bildrate (Sensor-Bildrate, wenn abweichend), Objektiv, Brennweite, Blende, Farbraum / Gamma. Gelesen wird nur die Kopie am Ziel (nie die Karte), geschrieben wird nie etwas; eine XML ab 1 MiB, ein Link oder eine Datei, die kein Sony-NonRealTimeMeta ist, ergibt keine Zeile. Ein später erstellter Bericht liest sie genauso. Der Parser stammt aus AlphaReplica (GPL-3.0).

**RAW-Vorschaubilder.** AVFoundation kann R3D, ARRIRAW und Blackmagic RAW nicht dekodieren. Für diese Formate startet FilmCan deshalb das kostenlose Werkzeug des Kameraherstellers auf der Kopie am Ziel, sofern es installiert ist:

| Format | Werkzeug | Wo FilmCan sucht |
|--------|----------|------------------|
| R3D (`.R3D`, ein Clip = die Segmente seines `.RDC`-Ordners, einmal ab `_001.R3D` angefragt) | REDline, mit REDCINE-X PRO installiert (kostenlos bei RED) | `/Applications/REDCINE-X Professional/REDCINE-X PRO.app/Contents/MacOS/REDline` |
| ARRIRAW (`.ari`/`.arx`, und `.mxf` mit ARRI-Clip-Namen) | ARRI Reference Tool CMD, `art-cmd` (kostenlos bei ARRI; die App ARRI Reference Tool allein enthält es nicht) | `/Applications/art-cmd/bin`, `/Applications/ARRI Reference Tool CMD/bin` oder das am wenigsten tief liegende `art-cmd` in einem Ordner `/Applications/art-cmd…` |
| Blackmagic RAW (`.braw`) | FilmCans Hilfsprogramm `braw-still`, das Sie selbst mit dem kostenlosen Blackmagic RAW SDK bauen | `~/Library/Application Support/FilmCan/Tools/braw-still/braw-still` |

REDline und `art-cmd` werden auch in `/usr/local/bin`, `/opt/homebrew/bin` und `/opt/local/bin` gesucht (feste Ordner, nie `$PATH`); das BRAW-Hilfsprogramm nur in seinem eigenen Ordner und nur, wenn andere Benutzer es nicht ändern können. R3D und BRAW bekommen drei Bilder (erstes Bild, Mitte, letztes Bild); ARRIRAW nur das erste Bild (FilmCan kann die Länge eines ARRI-Clips nicht lesen), und ein Ordner mit `.ari`-Einzelbildern bekommt ein Bild aus seiner ersten Datei (die übrigen Bilder des Ordners erhalten eine kompakte Zeile wie ein Sidecar). Die Werkzeuge laufen nacheinander, aus einem temporären Ordner, und schreiben in einen temporären Ordner; auf der Karte oder dem Laufwerk wird nichts geschrieben. Jeder Clip hat 90 Sekunden für alle seine Bilder; ein dann noch laufendes Werkzeug wird samt allen gestarteten Prozessen gestoppt. Wird das Werkzeug eines Formats bei 2 Clips hintereinander so gestoppt, werden die übrigen Clips dieses Formats in diesem Bericht nicht mehr an es übergeben, und die Zusammenfassung sagt, dass das Werkzeug nicht geantwortet hat. Die Ausgabe eines Werkzeugs ist auf 1 MiB begrenzt, ein von ihm geschriebenes Bild auf 200 MB. Temporäre Arbeitsordner, die ein mitten im Bericht beendetes FilmCan hinterlassen hat, werden nach einem Tag entfernt. Ein Werkzeug, das fehlschlägt oder gestoppt wird, liefert kein Bild (das Dateisymbol) und eine Zeile in FilmCans Protokoll; der Bericht wird immer geschrieben. Ein Clip, der ein Link ist oder über einen Link außerhalb seines Roll-Ordners erreicht wird, wird keinem Werkzeug übergeben. Fehlt das Werkzeug eines Formats, endet die Zusammenfassung mit einer Zeile, welches kostenlose Werkzeug zu installieren ist. Solange ein Bericht nach Ende der Sicherung noch geschrieben wird, kann sein Laufwerk nicht ausgeworfen werden, FilmCan fragt vor dem Beenden nach, und ein Quick-Copy-Start wartet auf den Bericht, bevor er sich beendet.

**Das BRAW-Hilfsprogramm bauen.** FilmCan liefert Blackmagics SDK nicht mit. Installieren Sie das kostenlose Blackmagic RAW SDK von Blackmagic Design und Apples Command Line Tools und führen Sie dann `FilmCan/Tools/braw-still/build.sh` aus dem FilmCan-Quellcode aus (setzen Sie `BRAW_SDK`, wenn das SDK nicht in `/Applications/Blackmagic RAW/Blackmagic RAW SDK/Mac` liegt). Es installiert das Hilfsprogramm und die SDK-Bibliotheken in `~/Library/Application Support/FilmCan/Tools/braw-still/`. Der Quellcode des Hilfsprogramms stammt aus AlphaReplica (MIT).

---

## Aktivieren

Movie settings › Logs & Reports › **PDF report with thumbnails**. Er funktioniert mit oder ohne **Create log file**. Bei einem neuen Film ist er an; bereits vorhandene Filme behalten ihre Einstellung.

---

## Wohin es geht

`<Name der Protokolldatei>_report.pdf`, im selben Ordner wie das Protokoll (bei ausgeschaltetem Protokoll: Ordner und Name, die das Protokoll gehabt hätte). Mit den Netflix-Ingest-Ordnern landet das Protokoll im Ordner `Reports/` des Drehtags, also auch das PDF.

Klicken Sie in History mit der rechten Maustaste auf eine Karte und wählen Sie **Open report**, sobald das PDF existiert. Bei mehreren Zielen enthält das Menü pro Ziel einen Eintrag **Open report**.

---

## Fingerabdruck der Prüfsummenliste (SHA-256)

Unter jedem Roll in der Zusammenfassung druckt das PDF den Namen der Prüfsummenliste des Rolls und den SHA-256 dieser Datei, vollständig. So kann jeder prüfen, dass die Liste auf dem Laufwerk die ist, aus der der Bericht entstand: `shasum -a 256 <Datei>` muss denselben Wert ausgeben.

- Gehasht wird die neueste ASC-MHL-Generation des Rolls (`<Roll>/ascmhl/NNNN_….mhl`). Beim einfachen versteckten Listenstil ist es `.filmcan/hashlists/<Roll>.mhl` in dem Ordner, der den Roll enthält; hat der Stil des Films keine Liste, wird die Liste des anderen Stils verwendet.
- Keine Zeile, wenn der Roll keine Liste hat oder die neueste ASC-MHL-Generation sich nicht lesen lässt (die Prüfsummen stammten dann aus einer früheren Generation, der Hash dieser Datei würde also nichts belegen).
- Ein später erstellter Bericht hasht nur die neueste ASC-MHL-Generation.

---

## CSV und JSON

Neben jedem PDF, mit demselben Namen: `<Name>_report.csv` und `<Name>_report.json` (später erstellter Bericht: `<Roll>_report_recreated.csv` / `.json`). Sie werden mit dem PDF in den Berichtsordner auf Ihrem Mac kopiert. Das Schreiben erfolgt nach bestem Bemühen: Ein Fehler wird protokolliert und lässt weder den Bericht noch die Sicherung fehlschlagen; eine ältere CSV/JSON gleichen Namens wird zuvor gelöscht, damit nie eine veraltete Datei neben einem neuen PDF liegt.

**CSV**: UTF-8 mit Byte Order Mark (damit Excel Umlaute zeigt), CRLF-Zeilenenden, eine Kopfzeile, eine Zeile pro im PDF aufgeführter Datei, RFC-4180-Anführungszeichen (eine Zelle mit Komma, Anführungszeichen oder Zeilenumbruch steht in Anführungszeichen, enthaltene Anführungszeichen werden verdoppelt). Spalten:

| Spalte | Bedeutung |
|--------|-----------|
| `roll` | Name des Rolls (Name des Quellordners). |
| `path` | Pfad relativ zum Roll-Ordner. |
| `size` | Größe in Bytes, wie auf dem Laufwerk. |
| `status` | Was dieses Backup über die Datei sagt: `Verified this run`, `Copied, not verified`, `From an earlier backup, checksum list`, `No checksum`. Leer in einem später erstellten Bericht (ein solcher Bericht bürgt nie für eine Datei). |
| `xxh128` | Die Prüfsumme, nur wenn das PDF eine zeigt: ein xxh128-Eintrag in der ASC-MHL-Liste des Laufwerks, gleiche Größe wie die Datei, nicht mit Verification Off geschrieben (und nach einem erneuten Lesen übereinstimmend). Sonst leer. |
| `destination` | Das Ziel dieses Berichts (ein Bericht pro Ziel). |
| `note` | Warum eine Datei keine Prüfsumme hat: `Not in the checksum list`, `Size changed since the backup`, `Does not match the checksum list`, `Never verified: written with Verification Off, or its check did not finish`, `Its check did not finish`, `Not checked by this backup`, `The drive could not be read when this report was written`. Sonst leer. |

Dateinamen stammen von Karten: Eine CSV-Zelle, die eine Tabellenkalkulation als Formel ausführen würde (beginnt mit `=`, `+`, `-`, `@`, Tabulator oder CR), erhält ein vorangestelltes `'`. Das JSON behält immer den Rohwert.

**JSON**: UTF-8, sortierte Schlüssel, Daten im Format ISO 8601 (UTC). Jeder Schlüssel ist immer vorhanden; ein nicht zutreffender Wert ist `null`.

| Schlüssel | Bedeutung |
|-----------|-----------|
| `schemaVersion` | `1`. Wird erhöht, wenn ein Schlüssel seine Bedeutung ändert oder entfällt. |
| `generator` | `FilmCan <Version>`. |
| `film`, `episode`, `day`, `unit` | Der Film und seine Drehfelder (leere Strings, wenn nicht gesetzt). |
| `startedAt`, `endedAt` | Start und Ende des Durchlaufs (später erstellter Bericht: das Datum des Backups, zweimal). |
| `verifyMode` | `paranoid`, `fast`, `off`; `null` bei einem später erstellten Bericht. |
| `success`, `verified` | Der Durchlauf war erfolgreich; jede aufgeführte Datei ist belegt, und nichts auf der Karte wurde ausgelassen (bei einem später erstellten Bericht nie wahr). Bei einem später erstellten Bericht ist `success` falsch, wenn auf dem Laufwerk etwas nicht stimmt oder fehlt. |
| `status` | Die Statuszeile des PDF. |
| `warning` | Die Warnung des Durchlaufs oder `null`. |
| `alert` | Die eigene Prüfsummen-Historie der Karte weicht von dem ab, was FilmCan gelesen hat (rot angezeigt), oder `null`. |
| `recreated` | `null` für den eigenen Bericht eines Backups; sonst `createdAt`, `hasChecksumList`, `missingFiles` (in der Liste, nicht auf dem Laufwerk), `rechecked` (Dateien wurden erneut gelesen), `neverChecked` (mit ausgeschalteter Prüfung geschriebene Dateien), `lacking` (Clips der Rolle, die nie auf dieses Laufwerk kopiert wurden), `originalUnproven` (das ursprüngliche Backup wurde nicht beendet oder nicht geprüft). |
| `sources` | Quellordner der Rolls (leer bei einem später erstellten Bericht). |
| `destinations` | `[{ "path", "volumeName" }]`: das Ziel dieses Berichts. |
| `sourceHealth` | `null`, wenn unbekannt (später erstellter Bericht, älterer Durchlauf). Sonst `verdict` für den ganzen Durchlauf (`good`, `suspect`, `unreliable` oder `disconnected`, wenn eine Karte abgezogen wurde und sonst nichts schiefging) und `cards`: ein Eintrag pro Quelle mit `source`, `verdict` (`good`/`suspect`/`unreliable`), `retriedReads`, `slowReads`, `failedReads`, `spotMismatches`, `filesReadDifferently`, `disconnected`, `files` (höchstens 10) und `moreFiles`. |
| `notices` | Die im PDF gedruckten Kartenblöcke (`title`, `card`, `sentence`, `files`); leer, wenn jede Karte sauber gelesen wurde. |
| `leftOut` | Auf der Karte nicht lesbare Elemente und Verknüpfungen (mit „(link, not followed)“ markiert), die mit Ihrer Zustimmung ausgelassen wurden. Ein solcher Bericht sagt nie „Verified“. |
| `missingFiles` | Bei einem fehlgeschlagenen oder gestoppten Backup: die geplanten Dateien, die nicht auf diesem Laufwerk sind. |
| `rolls` | Pro Roll: `name`, `mediaKind` (`camera`/`sound`), `folder`, `files` (Anzahl), `bytes`, `checksumList` (`{ "file", "sha256" }` wie im PDF gedruckt, oder `null`), `outcome` (`already there`, `not copied`, `3 of 6 files`, oder `null`, wenn dieses Backup die Karte kopiert hat). |
| `files` | Ein Objekt pro Datei, mit den Spaltennamen der CSV als Schlüssel (`roll`, `path`, `size`, `status`, `xxh128`, `destination`, `note`); `null`, wo die CSV-Zelle leer ist. Rohwerte, ohne Formelschutz. Dazu `camera` (nur JSON, nicht in der CSV): `null` ohne Sony-Clip-XML, sonst ein Objekt, dessen Schlüssel immer alle vorhanden sind (`null`, wenn die XML sie nicht liefert): `timecode`, `codec`, `resolution`, `fps`, `model` (Kameramodell), `serial`, `iso`, `whiteBalance`, `tint`, `lens`, `focalLength`, `shutter`, `iris`, `nd`, `sensorFps`, `gamma`. Strings wie im PDF gedruckt (z. B. `"10:42:30:15"`, `"180°"`, `"T2.8"`, `"1/4"`). |

---

## Eine Kopie auf Ihrem Mac

FilmCan behält außerdem eine Kopie jedes Berichts auf Ihrem Mac, in `Documents/FilmCan Reports`, sortiert nach Film, dann Tag, dann Laufwerk. Jeder Ordner enthält das PDF (mit CSV und JSON) und die Prüfsummenliste jeder Rolle, sodass Sie sie auch ohne angeschlossene Laufwerke lesen können.

Unter Settings › General › **PDF reports** schalten Sie das aus oder wählen einen anderen Ordner. Wenn Sie einen von iCloud oder Dropbox synchronisierten Ordner wählen, übernimmt dieses Werkzeug die Synchronisierung; FilmCan selbst sendet nichts. Die Kopie entsteht nur bei Backups, die einen PDF-Bericht schreiben. Jedes Ziel hat seinen eigenen Ordner: ein zweites auf demselben Laufwerk oder ein gleichnamiges Laufwerk kommt nach `<Laufwerk> (<Ordner>)` oder `<Laufwerk> 2`. Fehlt der gewählte Ordner oder konnte ein Bericht nicht geschrieben werden, steht das auf dieser Seite und im Menü des Eintrags in History.

---

## Einen Bericht später erstellen

Ein Roll, der ohne Bericht gesichert wurde (oder dessen Bericht verloren ging), kann nachträglich einen bekommen. Öffnen Sie den **Catalog**, klicken Sie mit der rechten Maustaste auf den Roll und wählen Sie **Create report from <Laufwerk>**; das Laufwerk mit dem Roll muss angeschlossen sein (es wird auch gefunden, wenn es jetzt unter einem anderen Namen eingebunden ist). Liegt der Roll auf mehreren angeschlossenen Laufwerken, gibt es einen Eintrag pro Laufwerk.

- Das PDF (mit CSV und JSON) landet im Berichtsordner auf Ihrem Mac (`Documents/FilmCan Reports/<Film>/<Tag>/<Laufwerk>/<Roll>_report_recreated.pdf`) und wird im Finder angezeigt. Auf dem Laufwerk wird nichts geschrieben.
- Der Bericht sagt, dass er nach der Sicherung erstellt wurde, und wann.
- Die Prüfsummen stammen aus der ASC-MHL-Prüfsummenliste, die schon auf dem Laufwerk liegt; sie werden **nicht** neu berechnet. Eine Datei, die nicht in der Liste steht, deren Größe nicht mehr passt oder die mit Verification Off geschrieben wurde, zeigt keine Prüfsumme und nennt den Grund. Dateien aus der Liste, die nicht mehr auf dem Laufwerk sind, werden als fehlend aufgeführt. Ein solcher Bericht sagt nie „Verified“.
- **Create report from <Laufwerk>, re-reading every file (slow)** liest jede Datei erneut und vergleicht sie mit der Liste. Eine Datei, die nicht passt, zeigt keine Prüfsumme.
- Ein Roll ohne ASC-MHL-Prüfsummenliste (anderes Werkzeug, Liste gelöscht oder Film mit einfacher versteckter Liste) bekommt einen Bericht ohne Prüfsummen und sagt das.

---

## Gut zu wissen

- Ein Bericht ersetzt nie einen anderen: Ein zweiter Bericht mit demselben Namen bekommt eine Nummer (`_report 2.pdf`). Nach einem **Retry**, der ein fehlgeschlagenes Laufwerk vervollständigt, wird ein neuer Bericht geschrieben und der erste behalten.
- Jedes Laufwerk kann ausgeworfen werden, sobald sein eigener Bericht fertig ist. Wird es früher ausgeworfen, bietet FilmCan an, den Bericht ohne die restlichen Bilder abzuschließen.
- Wird nach Verlauf und Benachrichtigungen im Hintergrund erzeugt; es verzögert die Sicherung nie und lässt sie nie fehlschlagen.
- Nur Durchläufe, die etwas kopiert haben, erzeugen einen Bericht.
- Die Prüfsummen (xxh128) stammen aus dem neuesten ASC-MHL-Manifest des Rolls. Beim einfachen versteckten Hash-Listen-Stil bleiben die Prüfsummen leer.
- Videovorschauen stammen von AVFoundation, dann von macOS QuickLook. R3D-, ARRIRAW- und BRAW-Clips bekommen Bilder nur mit dem kostenlosen Werkzeug des Herstellers (siehe „RAW-Vorschaubilder“ oben); ohne es zeigen sie ein Dateisymbol. Audiodateien zeigen ein Wellenform-Symbol.
- Große Karten (Hunderte Clips) können einige Minuten dauern.

<!-- lang:es -->
# Informe de respaldo en PDF

FilmCan puede escribir un PDF legible para cada destino tras un respaldo, junto al registro de transferencia.

---

## Qué contiene

- Cabecera: proyecto, episodio/día/unidad (si están definidos), volumen y ruta de destino, hora de inicio y fin y duración, estado contado por archivo («Verified ✓» solo si cada archivo está probado; si no, «Not everything is verified» o «Failed», seguido de cuántos archivos se verificaron en esta ejecución, proceden de un respaldo anterior, se copiaron sin comprobación o no tienen suma de comprobación), un error en rojo cuando el historial de sumas de comprobación de la propia tarjeta discrepa de lo que FilmCan leyó (si lo hay), advertencia (si la hay, en tantas líneas como haga falta), versión de FilmCan.
- Resumen: una línea por roll con el tipo (Camera/Sound), el número de archivos y el tamaño total.
- Una sección por roll: una fila por archivo con miniatura, nombre, ruta relativa, tamaño, duración (vídeo/audio) y suma de comprobación. Una suma de comprobación solo se muestra cuando la lista ASC MHL de la unidad la prueba (entrada xxh128 del mismo tamaño; si la última lista está dañada, se usa la anterior). Un archivo copiado con Verification Off, ausente de la lista o cuyo tamaño cambió no muestra suma de comprobación y dice por qué. Una carpeta con más de 12 imágenes ocupa una sola fila del PDF; el CSV y el JSON incluyen cada archivo.
- Salud de la tarjeta: si una tarjeta necesitó reintentos, leyó con lentitud, dio datos distintos en dos lecturas o se desconectó, un bloque bajo la cabecera lo dice («Failing card», «Check card» o «Card disconnected»), con los hechos y lo que hay que hacer. No se imprime nada cuando todas las tarjetas se leyeron sin problemas. Una ejecución que se detiene por un error no escribe informe; la salud de la tarjeta solo aparece entonces en History y en las notificaciones.

El informe lista todo lo que hay en la carpeta del roll en la unidad, incluidos los archivos omitidos en una ejecución reanudada. Los archivos ocultos de la tarjeta también se listan; los de FilmCan y la carpeta `ascmhl/` se excluyen. Si la unidad ya no estaba al escribir el informe, este lista lo que la copia sabe y lo dice. Los archivos auxiliares XML y otros archivos que no son medios se listan con su icono de archivo.

**Valores de cámara Sony.** Para un clip de vídeo `X.MP4` / `X.MXF` con el `XM01.XML` (o `XM01.xml`) de Sony al lado, en la carpeta del roll en la unidad, hasta dos líneas bajo las miniaturas dan lo que dice el XML: timecode inicial, cámara y número de serie, ISO/EI, balance de blancos, obturador, ND; luego códec, resolución y velocidad de fotogramas (la del sensor si es distinta), objetivo, distancia focal, diafragma, espacio de color / gamma. Se leen solo de la copia en el destino (nunca de la tarjeta) y nunca se escriben; un XML de 1 MiB o más, un enlace o un archivo que no es NonRealTimeMeta de Sony no da ninguna línea. Un informe creado más tarde los lee igual. El analizador está portado de AlphaReplica (GPL-3.0).

**Imágenes RAW.** AVFoundation no puede decodificar R3D, ARRIRAW ni Blackmagic RAW, así que para esos formatos FilmCan ejecuta la herramienta gratuita del fabricante de la cámara sobre la copia en el destino, si está instalada:

| Formato | Herramienta | Dónde busca FilmCan |
|---------|-------------|---------------------|
| R3D (`.R3D`, un clip = los segmentos de su carpeta `.RDC`, pedido una vez desde `_001.R3D`) | REDline, instalado con REDCINE-X PRO (gratuito en RED) | `/Applications/REDCINE-X Professional/REDCINE-X PRO.app/Contents/MacOS/REDline` |
| ARRIRAW (`.ari`/`.arx`, y `.mxf` con nombre de clip ARRI) | ARRI Reference Tool CMD, `art-cmd` (gratuito en ARRI; la aplicación ARRI Reference Tool sola no lo incluye) | `/Applications/art-cmd/bin`, `/Applications/ARRI Reference Tool CMD/bin`, o el `art-cmd` menos profundo en una carpeta `/Applications/art-cmd…` |
| Blackmagic RAW (`.braw`) | el ayudante `braw-still` de FilmCan, que usted compila con el SDK gratuito de Blackmagic RAW | `~/Library/Application Support/FilmCan/Tools/braw-still/braw-still` |

REDline y `art-cmd` también se buscan en `/usr/local/bin`, `/opt/homebrew/bin` y `/opt/local/bin` (carpetas fijas, nunca `$PATH`); el ayudante BRAW solo en su propia carpeta, y solo si otros usuarios no pueden modificarlo. R3D y BRAW dan tres imágenes (primer fotograma, mitad, último fotograma); ARRIRAW solo el primer fotograma (FilmCan no puede leer la duración de un clip ARRI), y una carpeta de fotogramas `.ari` da una sola imagen, del primer archivo (los demás fotogramas de la carpeta reciben una línea compacta, como un archivo auxiliar). Las herramientas se ejecutan una por una, desde una carpeta temporal, escribiendo en una carpeta temporal; no se escribe nada en la tarjeta ni en la unidad. Cada clip dispone de 90 segundos para todas sus imágenes; una herramienta que siga en marcha entonces se detiene, junto con todos los procesos que lanzó. Cuando la herramienta de un formato se detiene así en 2 clips seguidos, los demás clips de ese formato en este informe ya no se le entregan, y el Resumen dice que la herramienta no respondió. La salida de una herramienta está limitada a 1 MiB y una imagen que escriba a 200 MB. Las carpetas de trabajo temporales que deja un FilmCan cerrado a mitad de informe se eliminan al cabo de un día. Una herramienta que falla o se detiene no da imagen (el icono de archivo) y deja una línea en el registro de FilmCan; el informe siempre se escribe. Un clip que es un enlace, o al que se llega por un enlace fuera de su carpeta de roll, no se entrega a ninguna herramienta. Cuando falta la herramienta de un formato, el Resumen termina con una línea que indica qué herramienta gratuita instalar. Mientras un informe se sigue escribiendo tras terminar el respaldo, su unidad no se puede expulsar, cerrar FilmCan pide confirmación antes, y un arranque de Quick Copy espera al informe antes de cerrarse.

**Compilar el ayudante BRAW.** FilmCan no incluye el SDK de Blackmagic. Instale el SDK gratuito de Blackmagic RAW de Blackmagic Design y las herramientas de línea de comandos de Apple, y ejecute `FilmCan/Tools/braw-still/build.sh` desde el código fuente de FilmCan (defina `BRAW_SDK` si el SDK no está en `/Applications/Blackmagic RAW/Blackmagic RAW SDK/Mac`). Instala el ayudante y las bibliotecas del SDK en `~/Library/Application Support/FilmCan/Tools/braw-still/`. El código del ayudante procede de AlphaReplica (MIT).

---

## Activarlo

Movie settings › Logs & Reports › **PDF report with thumbnails**. Funciona con o sin **Create log file**. Está activado en una película nueva; las películas que ya tenía conservan su ajuste.

---

## Dónde se guarda

`<nombre del archivo de registro>_report.pdf`, en la misma carpeta que el registro (con el registro desactivado: la carpeta y el nombre que habría tenido). Con las carpetas Netflix Ingest el registro va a la carpeta `Reports/` del día de rodaje, así que el PDF también.

Desde History, haga clic derecho en una tarjeta y elija **Open report** cuando el PDF exista. Con varios destinos, el menú tiene una entrada **Open report** por destino.

---

## Huella de la lista de sumas de comprobación (SHA-256)

Bajo cada roll del Resumen, el PDF imprime el nombre de la lista de sumas de comprobación del roll y el SHA-256 de ese archivo, completo. Cualquiera puede comprobar que la lista de la unidad es aquella con la que se hizo el informe: `shasum -a 256 <archivo>` debe mostrar el mismo valor.

- El archivo que se procesa es la última generación ASC MHL del roll (`<roll>/ascmhl/NNNN_….mhl`). Con el estilo simple oculto es `.filmcan/hashlists/<roll>.mhl` en la carpeta que contiene el roll; cuando el estilo de la película no tiene lista, se usa la lista del otro estilo.
- Sin línea cuando el roll no tiene lista, o cuando la última generación ASC MHL no se puede leer (las sumas de comprobación venían entonces de una generación anterior, así que el hash de ese archivo no probaría nada).
- Un informe creado más tarde solo calcula el hash de la última generación ASC MHL.

---

## CSV y JSON

Junto a cada PDF, con el mismo nombre: `<nombre>_report.csv` y `<nombre>_report.json` (informe creado más tarde: `<roll>_report_recreated.csv` / `.json`). Se copian con el PDF a la carpeta de informes de su Mac. Escribirlos es de mejor esfuerzo: un fallo se registra y nunca hace fallar el informe ni el respaldo; un CSV/JSON anterior con el mismo nombre se borra antes, para que nunca quede uno obsoleto junto a un PDF nuevo.

**CSV**: UTF-8 con marca de orden de bytes (para que Excel muestre los acentos), fines de línea CRLF, una fila de encabezado, una fila por archivo listado en el PDF, comillas RFC 4180 (una celda con coma, comillas o salto de línea va entrecomillada, con las comillas duplicadas). Columnas:

| Columna | Significado |
|---------|-------------|
| `roll` | Nombre del roll (el nombre de la carpeta de origen). |
| `path` | Ruta relativa a la carpeta del roll. |
| `size` | Tamaño en bytes, como en la unidad. |
| `status` | Lo que este respaldo dice del archivo: `Verified this run`, `Copied, not verified`, `From an earlier backup, checksum list`, `No checksum`. Vacío en un informe creado más tarde (ese informe nunca avala un archivo). |
| `xxh128` | La suma de comprobación, solo cuando el PDF muestra una: una entrada xxh128 en la lista ASC MHL de la unidad, del mismo tamaño que el archivo, no escrita con Verification Off (y, tras una relectura, coincidente). Vacía en otro caso. |
| `destination` | El destino de este informe (un informe por destino). |
| `note` | Por qué un archivo no tiene suma de comprobación: `Not in the checksum list`, `Size changed since the backup`, `Does not match the checksum list`, `Never verified: written with Verification Off, or its check did not finish`, `Its check did not finish`, `Not checked by this backup`, `The drive could not be read when this report was written`. Vacía en otro caso. |

Los nombres de archivo vienen de las tarjetas: una celda CSV que una hoja de cálculo ejecutaría como fórmula (empieza por `=`, `+`, `-`, `@`, tabulador o CR) recibe un `'` inicial. El JSON conserva siempre el valor sin modificar.

**JSON**: UTF-8, claves ordenadas, fechas en ISO 8601 (UTC). Cada clave está siempre presente; un valor que no aplica es `null`.

| Clave | Significado |
|-------|-------------|
| `schemaVersion` | `1`. Aumenta cuando una clave cambia de significado o desaparece. |
| `generator` | `FilmCan <versión>`. |
| `film`, `episode`, `day`, `unit` | La película y sus campos de rodaje (cadenas vacías si no se definieron). |
| `startedAt`, `endedAt` | Inicio y fin de la ejecución (informe creado más tarde: la fecha del respaldo, dos veces). |
| `verifyMode` | `paranoid`, `fast`, `off`; `null` en un informe creado más tarde. |
| `success`, `verified` | La ejecución tuvo éxito; cada archivo listado está probado y nada de la tarjeta quedó fuera (nunca verdadero en un informe creado más tarde). En un informe creado más tarde, `success` es falso cuando algo está mal o falta en la unidad. |
| `status` | La línea de estado del PDF. |
| `warning` | La advertencia de la ejecución, o `null`. |
| `alert` | El historial de sumas de comprobación de la propia tarjeta discrepa de lo que FilmCan leyó (se muestra en rojo), o `null`. |
| `recreated` | `null` para el informe propio de un respaldo; si no, `createdAt`, `hasChecksumList`, `missingFiles` (en la lista, no en la unidad), `rechecked` (los archivos se releyeron), `neverChecked` (archivos escritos con la verificación desactivada), `lacking` (clips del rollo que nunca se copiaron a esta unidad), `originalUnproven` (el respaldo original no terminó o no se verificó). |
| `sources` | Carpetas de origen de los rolls (vacío en un informe creado más tarde). |
| `destinations` | `[{ "path", "volumeName" }]`: el destino de este informe. |
| `sourceHealth` | `null` cuando se desconoce (informe creado más tarde, ejecución antigua). Si no, `verdict` de toda la ejecución (`good`, `suspect`, `unreliable`, o `disconnected` cuando se retiró una tarjeta y nada más fue mal) y `cards`: una entrada por origen con `source`, `verdict` (`good`/`suspect`/`unreliable`), `retriedReads`, `slowReads`, `failedReads`, `spotMismatches`, `filesReadDifferently`, `disconnected`, `files` (10 como máximo) y `moreFiles`. |
| `notices` | Los bloques de tarjeta impresos en el PDF (`title`, `card`, `sentence`, `files`); vacío cuando cada tarjeta se leyó sin problemas. |
| `leftOut` | Elementos ilegibles en la tarjeta y enlaces (marcados «(link, not followed)»), omitidos con su acuerdo. Un informe así nunca dice «Verified». |
| `missingFiles` | En un respaldo fallido o detenido: los archivos previstos que no están en este disco. |
| `rolls` | Por roll: `name`, `mediaKind` (`camera`/`sound`), `folder`, `files` (número), `bytes`, `checksumList` (`{ "file", "sha256" }` tal como se imprime en el PDF, o `null`), `outcome` (`already there`, `not copied`, `3 of 6 files`, o `null` cuando este respaldo copió la tarjeta). |
| `files` | Un objeto por archivo, con los nombres de columna del CSV como claves (`roll`, `path`, `size`, `status`, `xxh128`, `destination`, `note`); `null` donde la celda CSV está vacía. Valores sin modificar, sin protección contra fórmulas. Además `camera` (solo JSON, no en el CSV): `null` sin XML de clip Sony; si no, un objeto cuyas claves están siempre todas presentes (`null` cuando el XML no la da): `timecode`, `codec`, `resolution`, `fps`, `model` (modelo de cámara), `serial`, `iso`, `whiteBalance`, `tint`, `lens`, `focalLength`, `shutter`, `iris`, `nd`, `sensorFps`, `gamma`. Cadenas tal como se imprimen en el PDF (p. ej. `"10:42:30:15"`, `"180°"`, `"T2.8"`, `"1/4"`). |

---

## Una copia en su Mac

FilmCan también guarda una copia de cada informe en su Mac, en `Documents/FilmCan Reports`, ordenada por película, luego día, luego unidad. Cada carpeta contiene el PDF (con su CSV y su JSON) y la lista de sumas de verificación de cada roll, para leerlos con las unidades desconectadas.

En Settings › General › **PDF reports** puede desactivarlo o elegir otra carpeta. Si elige una carpeta sincronizada por iCloud o Dropbox, esa herramienta hace la sincronización; FilmCan no envía nada a ninguna parte. La copia solo se hace en las copias de seguridad que escriben un informe PDF. Cada destino tiene su propia carpeta: un segundo destino en el mismo disco, o un disco del mismo nombre, va a `<disco> (<carpeta>)` o `<disco> 2`. Si la carpeta elegida no está, o si no se pudo escribir un informe, esta página lo indica, igual que el menú de la entrada en History.

---

## Crear un informe más tarde

Un roll respaldado sin informe (o cuyo informe se perdió) puede recibir uno después. Abra el **Catalog**, haga clic derecho en el roll y elija **Create report from <unidad>**; la unidad que contiene el roll debe estar conectada (se encuentra aunque ahora esté montada con otro nombre). Si el roll está en varias unidades conectadas, hay una entrada por unidad.

- El PDF (con su CSV y su JSON) va a la carpeta de informes de su Mac (`Documents/FilmCan Reports/<película>/<día>/<unidad>/<roll>_report_recreated.pdf`) y se muestra en el Finder. No se escribe nada en la unidad.
- El informe indica que se creó después del respaldo, y cuándo.
- Las sumas de comprobación se toman de la lista ASC MHL que ya está en la unidad; **no** se recalculan. Un archivo que no está en la lista, cuyo tamaño ya no coincide o que se escribió con Verification Off, no muestra suma de comprobación y dice por qué. Los archivos de la lista que ya no están en la unidad se listan como ausentes. Un informe así nunca dice «Verified».
- **Create report from <unidad>, re-reading every file (slow)** vuelve a leer cada archivo y lo compara con la lista. Un archivo que no coincide no muestra suma de comprobación.
- Un roll sin lista ASC MHL (otra herramienta, lista borrada o película con lista simple oculta) recibe un informe sin sumas de comprobación, y lo dice.

---

## Conviene saber

- Un informe nunca reemplaza a otro: un segundo informe del mismo nombre recibe un número (`_report 2.pdf`). Después de un **Retry** que completa una unidad fallida, se escribe un informe nuevo y se conserva el primero.
- Cada unidad puede expulsarse en cuanto termina su propio informe. Si se expulsa antes, FilmCan propone terminar el informe sin las imágenes restantes.
- Se genera en segundo plano después del historial y las notificaciones; nunca retrasa ni hace fallar el respaldo.
- Solo las ejecuciones que copiaron algo generan un informe.
- Las sumas de comprobación (xxh128) proceden del último manifiesto ASC MHL del roll. Con el estilo de lista de hash simple oculta, las sumas de comprobación quedan en blanco.
- Las miniaturas de vídeo vienen de AVFoundation y luego de QuickLook de macOS. Los clips R3D, ARRIRAW y BRAW solo tienen imágenes con la herramienta gratuita del fabricante (vea «Imágenes RAW» arriba); sin ella muestran un icono de archivo. Los archivos de audio muestran un icono de forma de onda.
- Las tarjetas grandes (cientos de clips) pueden tardar unos minutos.
