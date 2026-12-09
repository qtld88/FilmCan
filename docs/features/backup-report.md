<!-- lang:en -->
# PDF Backup Report

FilmCan can write a readable PDF for each destination after a backup, next to the transfer log (or where the log would go when the log is off).

---

## What is in it

- Header: project, episode/day/unit (when set), destination volume and path, start/end time and duration, status counted per file ("Verified ✓" only when every file is proved, else "Not everything is verified" or "Failed", followed by how many files were verified this run, come from an earlier backup, were copied without a check, or have no checksum), an error in red when the card's own checksum history disagrees with what FilmCan read (if any), warning (if any, wrapped over as many lines as needed), FilmCan version.
- Summary: one line per roll with kind (Camera/Sound), file count and total size.
- One section per roll: a row per file with a thumbnail, name, relative path, size, duration (video/audio), checksum and status. A checksum is shown only when the drive's ASC MHL list proves it (xxh128 entry of the same size; a damaged newest list falls back to the previous one). A file copied with Verification Off, missing from the list, or whose size changed shows no checksum and says why.

The report lists everything in the roll folder on the drive, including files skipped on a resumed run. Hidden files and the `ascmhl/` folder are left out. XML sidecars and other non-media files are listed with their file icon.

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

Options › Logs › **PDF report with thumbnails**. It works with or without **Create log file**. It is on for a new movie; movies you already had keep their setting.

---

## Where it goes

`<log file name>_report.pdf`, in the same folder as the log (with the log off: the folder and name the log would have had). With the Netflix Ingest preset the log goes in the shoot-day `Reports/` folder, so the PDF does too.

From History, right-click a card and choose **Open report** when the PDF exists. With several destinations, the menu has one **Open report** entry per destination.

---

## Checksum list fingerprint (SHA-256)

Under each roll in the Summary, the PDF prints the name of the roll's checksum list and the SHA-256 of that file, in full. Anyone can check that the list on the drive is the one the report was made from: `shasum -a 256 <file>` must print the same value.

- The file hashed is the roll's latest ASC MHL generation (`<roll>/ascmhl/NNNN_….mhl`). With the simple hidden list style it is `<destination>/.filmcan/hashlists/<roll>.mhl`; when the movie's style has no list, the other style's list is used.
- No line when the roll has no list, or when the latest ASC MHL generation does not parse (the checksums then came from an earlier generation, so that file's hash would prove nothing).
- A report created later hashes the latest ASC MHL generation only.

---

## CSV and JSON

Next to every PDF, with the same name: `<name>_report.csv` and `<name>_report.json` (a report created later: `<roll>_report_recreated.csv` / `.json`). They are copied with the PDF to the reports folder on your Mac. Writing them is best effort: a failure is logged and never fails the report or the backup; an older CSV/JSON of the same name is deleted first, so a stale one never sits next to a new PDF.

**CSV**: UTF-8, CRLF line ends, a header row, one row per file listed in the PDF, RFC 4180 quoting (a cell holding a comma, a quote or a line break is quoted, quotes doubled). Columns:

| Column | Meaning |
|--------|---------|
| `roll` | Roll name (the source folder's name). |
| `path` | Path relative to the roll folder. |
| `size` | Size in bytes, as on the drive. |
| `status` | What this backup says about the file: `Verified this run`, `Copied, not verified`, `From an earlier backup, checksum list`, `No checksum`. Empty in a report created later (that report never vouches for a file). |
| `xxh128` | The checksum, only when the PDF shows one: an xxh128 entry in the drive's ASC MHL list, same size as the file, not written with Verification Off (and, after a re-read, matching). Empty otherwise. |
| `destination` | The destination of this report (one report per destination). |
| `note` | Why a file has no checksum: `Not in the checksum list`, `Size changed since the backup`, `Does not match the checksum list`, `Written with Verification Off: never checked`. Empty otherwise. |

File names come from cards: a CSV cell that a spreadsheet would run as a formula (starts with `=`, `+`, `-`, `@`, tab or CR) gets a leading `'`. The JSON always keeps the raw value.

**JSON**: UTF-8, keys sorted, dates in ISO 8601 (UTC). Every key is always present; a value that does not apply is `null`.

| Key | Meaning |
|-----|---------|
| `schemaVersion` | `1`. Raised when a key changes meaning or disappears. |
| `generator` | `FilmCan <version>`. |
| `film`, `episode`, `day`, `unit` | The movie and its shoot fields (empty strings when not set). |
| `startedAt`, `endedAt` | The run's start and end (a report created later: the backup's date, twice). |
| `verifyMode` | `paranoid`, `fast`, `off`; `null` for a report created later. |
| `success`, `verified` | The run succeeded; every file listed is proved (never true for a report created later). |
| `status` | The PDF's status line. |
| `warning` | The run's warning, or `null`. |
| `alert` | The card's own checksum history disagrees with what FilmCan read (shown in red), or `null`. |
| `recreated` | `null` for a backup's own report; else `createdAt`, `hasChecksumList`, `missingFiles` (in the list, not on the drive), `rechecked` (files were re-read). |
| `sources` | Source folders of the rolls (empty for a report created later). |
| `destinations` | `[{ "path", "volumeName" }]`: this report's destination. |
| `sourceHealth` | `null` when unknown (report created later, older run). Else `verdict` for the whole run (`good`, `suspect`, `unreliable`, or `disconnected` when a card was pulled and nothing else went wrong) and `cards`: one entry per source with `source`, `verdict` (`good`/`suspect`/`unreliable`), `retriedReads`, `slowReads`, `failedReads`, `spotMismatches`, `filesReadDifferently`, `disconnected`, `files` (at most 10) and `moreFiles`. |
| `notices` | The card blocks printed in the PDF (`title`, `card`, `sentence`, `files`); empty when every card read cleanly. |
| `rolls` | Per roll: `name`, `mediaKind` (`camera`/`sound`), `folder`, `files` (count), `bytes`, `checksumList` (`{ "file", "sha256" }` as printed in the PDF, or `null`). |
| `files` | One object per file, with the CSV's column names as keys (`roll`, `path`, `size`, `status`, `xxh128`, `destination`, `note`); `null` where the CSV cell is empty. Raw values, no formula guard. Plus `camera` (JSON only, not in the CSV): `null` without a Sony clip XML, else an object whose keys are always all present (`null` when the XML does not give it): `timecode`, `codec`, `resolution`, `fps`, `model` (camera model), `serial`, `iso`, `whiteBalance`, `tint`, `lens`, `focalLength`, `shutter`, `iris`, `nd`, `sensorFps`, `gamma`. Strings as printed in the PDF (e.g. `"10:42:30:15"`, `"180°"`, `"T2.8"`, `"1/4"`). |

---

## A copy on your Mac

FilmCan also keeps a copy of every report on your Mac, in `Documents/FilmCan Reports`, sorted by movie, then day, then drive. Each folder holds the PDF (with its CSV and JSON) and the checksum list of every roll, so you can read them with the drives unplugged.

Settings › History › **Reports** switches this off or picks another folder. If you pick a folder synced by iCloud or Dropbox, that tool does the syncing; FilmCan itself sends nothing anywhere. The copy is made only for backups that write a PDF report.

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

- En-tête : projet, épisode/jour/unité (si renseignés), volume et chemin de destination, heures de début et de fin et durée, statut (« Verified ✓ », « Copied, not verified » ou « Failed »), avertissement (le cas échéant), version de FilmCan.
- Résumé : une ligne par roll avec le type (Camera/Sound), le nombre de fichiers et la taille totale.
- Une section par roll : une ligne par fichier avec une vignette, le nom, le chemin relatif, la taille, la durée (vidéo/audio) et la somme de contrôle.

Le rapport liste tout ce qui se trouve dans le dossier du roll sur le disque, y compris les fichiers sautés lors d'une reprise. Les fichiers cachés et le dossier `ascmhl/` sont exclus. Les fichiers annexes XML et les autres fichiers non média sont listés avec leur icône de fichier.

---

## L'activer

Options › Logs › **PDF report with thumbnails**. Il fonctionne avec ou sans **Create log file**. Il est activé sur un nouveau film ; les films déjà créés gardent leur réglage.

---

## Où il va

`<nom du fichier journal>_report.pdf`, dans le même dossier que le journal. Avec le preset Netflix Ingest, le journal va dans le dossier `Reports/` du jour de tournage, donc le PDF aussi.

Depuis History, faites un clic droit sur une carte et choisissez **Open report** quand le PDF existe. Avec plusieurs destinations, le menu contient une entrée **Open report** par destination.

---

## Une copie sur votre Mac

FilmCan garde aussi une copie de chaque rapport sur votre Mac, dans `Documents/FilmCan Reports`, rangée par film, puis par jour, puis par disque. Chaque dossier contient le PDF et la liste de sommes de contrôle de chaque roll : vous pouvez les lire disques débranchés.

Settings › History › **Reports** permet de désactiver cette copie ou de choisir un autre dossier. Si vous choisissez un dossier synchronisé par iCloud ou Dropbox, c'est cet outil qui synchronise ; FilmCan n'envoie rien nulle part. La copie n'est faite que pour les sauvegardes qui écrivent un rapport PDF.

---

## Bon à savoir

- Généré en arrière-plan après l'historique et les notifications ; il ne retarde jamais la sauvegarde et ne la fait jamais échouer.
- Seules les exécutions qui ont copié quelque chose produisent un rapport.
- Les sommes de contrôle (xxh128) viennent du dernier manifeste ASC MHL du roll. Avec le style de liste de hachage simple cachée, les sommes de contrôle restent vides.
- Les vignettes vidéo viennent d'AVFoundation, puis de QuickLook de macOS. Les clips R3D, ARRIRAW et BRAW n'ont d'images qu'avec l'outil gratuit du fabricant (REDline, art-cmd, l'outil braw-still de FilmCan : voir la section anglaise « RAW stills ») ; sans lui, ils affichent une icône de fichier. Les fichiers audio affichent une icône de forme d'onde.
- Les grosses cartes (des centaines de clips) peuvent prendre quelques minutes.

<!-- lang:de -->
# PDF-Sicherungsbericht

FilmCan kann nach einer Sicherung für jedes Ziel ein lesbares PDF schreiben, neben dem Übertragungsprotokoll.

---

## Was enthalten ist

- Kopfbereich: Projekt, Episode/Tag/Einheit (falls gesetzt), Zielvolume und -pfad, Start- und Endzeit sowie Dauer, Status („Verified ✓“, „Copied, not verified“ oder „Failed“), Warnung (falls vorhanden), FilmCan-Version.
- Zusammenfassung: eine Zeile pro Roll mit Art (Camera/Sound), Dateianzahl und Gesamtgröße.
- Ein Abschnitt pro Roll: eine Zeile pro Datei mit Vorschaubild, Name, relativem Pfad, Größe, Dauer (Video/Audio) und Prüfsumme.

Der Bericht listet alles im Roll-Ordner auf dem Laufwerk auf, auch Dateien, die bei einem fortgesetzten Durchlauf übersprungen wurden. Versteckte Dateien und der Ordner `ascmhl/` bleiben außen vor. XML-Sidecars und andere Nicht-Mediendateien werden mit ihrem Dateisymbol aufgeführt.

---

## Aktivieren

Options › Logs › **PDF report with thumbnails**. Er funktioniert mit oder ohne **Create log file**. Bei einem neuen Film ist er an; bereits vorhandene Filme behalten ihre Einstellung.

---

## Wohin es geht

`<Name der Protokolldatei>_report.pdf`, im selben Ordner wie das Protokoll. Mit dem Preset Netflix Ingest landet das Protokoll im Ordner `Reports/` des Drehtags, also auch das PDF.

Klicken Sie in History mit der rechten Maustaste auf eine Karte und wählen Sie **Open report**, sobald das PDF existiert. Bei mehreren Zielen enthält das Menü pro Ziel einen Eintrag **Open report**.

---

## Eine Kopie auf Ihrem Mac

FilmCan behält außerdem eine Kopie jedes Berichts auf Ihrem Mac, in `Documents/FilmCan Reports`, sortiert nach Film, dann Tag, dann Laufwerk. Jeder Ordner enthält das PDF und die Prüfsummenliste jeder Rolle, sodass Sie sie auch ohne angeschlossene Laufwerke lesen können.

Unter Settings › History › **Reports** schalten Sie das aus oder wählen einen anderen Ordner. Wenn Sie einen von iCloud oder Dropbox synchronisierten Ordner wählen, übernimmt dieses Werkzeug die Synchronisierung; FilmCan selbst sendet nichts. Die Kopie entsteht nur bei Backups, die einen PDF-Bericht schreiben.

---

## Gut zu wissen

- Wird nach Verlauf und Benachrichtigungen im Hintergrund erzeugt; es verzögert die Sicherung nie und lässt sie nie fehlschlagen.
- Nur Durchläufe, die etwas kopiert haben, erzeugen einen Bericht.
- Die Prüfsummen (xxh128) stammen aus dem neuesten ASC-MHL-Manifest des Rolls. Beim einfachen versteckten Hash-Listen-Stil bleiben die Prüfsummen leer.
- Videovorschauen stammen von AVFoundation, dann von macOS QuickLook. R3D-, ARRIRAW- und BRAW-Clips bekommen Bilder nur mit dem kostenlosen Werkzeug des Herstellers (REDline, art-cmd, FilmCans braw-still: siehe den englischen Abschnitt „RAW stills“); ohne es zeigen sie ein Dateisymbol. Audiodateien zeigen ein Wellenform-Symbol.
- Große Karten (Hunderte Clips) können einige Minuten dauern.

<!-- lang:es -->
# Informe de respaldo en PDF

FilmCan puede escribir un PDF legible para cada destino tras un respaldo, junto al registro de transferencia.

---

## Qué contiene

- Cabecera: proyecto, episodio/día/unidad (si están definidos), volumen y ruta de destino, hora de inicio y fin y duración, estado («Verified ✓», «Copied, not verified» o «Failed»), advertencia (si la hay), versión de FilmCan.
- Resumen: una línea por roll con el tipo (Camera/Sound), el número de archivos y el tamaño total.
- Una sección por roll: una fila por archivo con miniatura, nombre, ruta relativa, tamaño, duración (vídeo/audio) y suma de comprobación.

El informe lista todo lo que hay en la carpeta del roll en la unidad, incluidos los archivos omitidos en una ejecución reanudada. Los archivos ocultos y la carpeta `ascmhl/` se excluyen. Los archivos auxiliares XML y otros archivos que no son medios se listan con su icono de archivo.

---

## Activarlo

Options › Logs › **PDF report with thumbnails**. Funciona con o sin **Create log file**. Está activado en una película nueva; las películas que ya tenía conservan su ajuste.

---

## Dónde se guarda

`<nombre del archivo de registro>_report.pdf`, en la misma carpeta que el registro. Con el preset Netflix Ingest el registro va a la carpeta `Reports/` del día de rodaje, así que el PDF también.

Desde History, haga clic derecho en una tarjeta y elija **Open report** cuando el PDF exista. Con varios destinos, el menú tiene una entrada **Open report** por destino.

---

## Una copia en su Mac

FilmCan también guarda una copia de cada informe en su Mac, en `Documents/FilmCan Reports`, ordenada por película, luego día, luego unidad. Cada carpeta contiene el PDF y la lista de sumas de verificación de cada roll, para leerlos con las unidades desconectadas.

En Settings › History › **Reports** puede desactivarlo o elegir otra carpeta. Si elige una carpeta sincronizada por iCloud o Dropbox, esa herramienta hace la sincronización; FilmCan no envía nada a ninguna parte. La copia solo se hace en las copias de seguridad que escriben un informe PDF.

---

## Conviene saber

- Se genera en segundo plano después del historial y las notificaciones; nunca retrasa ni hace fallar el respaldo.
- Solo las ejecuciones que copiaron algo generan un informe.
- Las sumas de comprobación (xxh128) proceden del último manifiesto ASC MHL del roll. Con el estilo de lista de hash simple oculta, las sumas de comprobación quedan en blanco.
- Las miniaturas de vídeo vienen de AVFoundation y luego de QuickLook de macOS. Los clips R3D, ARRIRAW y BRAW solo tienen imágenes con la herramienta gratuita del fabricante (REDline, art-cmd, el braw-still de FilmCan: vea la sección inglesa «RAW stills»); sin ella muestran un icono de archivo. Los archivos de audio muestran un icono de forma de onda.
- Las tarjetas grandes (cientos de clips) pueden tardar unos minutos.
