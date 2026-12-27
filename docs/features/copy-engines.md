<!-- lang:en -->
# Copy Engine

FilmCan copies with one purpose-built engine: the **FilmCan Engine**, a fan-out
copier designed for cinema rushes: read the source once, write to every
destination at once, verify with cinema-grade hash lists, and recover a failed
drive with one click.

---

## How it works

1. **Read source once.** A single read pass pulls each file straight off the
   card, bypassing the Mac's memory cache, so a huge offload doesn't fill up
   your RAM with cached data.
2. **Broadcast to every destination at once.** One bounded channel feeds a
   writer task per drive. The slowest drive sets the pace; faster drives idle
   briefly. Destination writes bypass the memory cache too, so a
   multi-hundred-GB copy stays memory-bounded.
3. **Honest writes.** On exFAT, external, and USB drives, FilmCan forces the
   drive's own cache to flush to the physical media before marking a file
   done, so "copy finished" means the bytes are actually on the drive, not
   just queued in a buffer. Internal drives use the Mac's normal, faster save
   method, since they don't have this problem.
4. **Atomic finalize.** Each file is written to a hidden temp file first, then
   swapped into its final name only once it's complete, so you never see a
   half-written file at the destination.
5. **Verify** (see modes below), overlapping the copy of the next file.
6. **One checksum list per roll**, covering every file in it: a sealed ASC MHL
   generation in `<roll>/ascmhl/` (the default), or one hidden
   `.filmcan/hashlists/<roll>.mhl` in the folder that holds the roll, with **Checksum list format** set to Simple.

### Verify pipeline

Verification runs on its own lane **while the next file is still copying**, so a
paranoid re-read no longer roughly doubles the wall time. It mostly hides behind
the copy. Only the last file's verify tail runs alone (shown as "Verifying…").

---

## Verification modes

Pick in **Movie settings → Copy & Verify → Verification**.

| Mode | Catches | Cost |
|---|---|---|
| **Off** | nothing: a checksum is still written to the list, but no file is read back | fastest |
| **Fast** *(default for new projects)* | RAM bit-flips, PCI/USB corruption, partial writes, drive-firmware silent corruption, OS-cache lies: re-reads every destination file from disk and compares it with the hash computed during the copy; also spot-checks the card (see below) | extra disk I/O on the destinations plus samples of the card, overlapped with copying |
| **Paranoid** | all of Fast **+** a card that returns different data on a second read: re-reads every file of the card in full (not only samples) as well as every destination, and re-hashes | extra disk I/O, mostly overlapped with copying |

---

## Resume: re-running skips what's already there

Re-running a backup (including after **Stop**) does **not** recopy files that are
already done. Each destination is looked at on its own: a file is skipped there when
it is in that destination's checksum list, still on the drive **and** still the right size. A file missing
from one destination is copied to that one only; the progress row says how many *"files already here"*.

A clip whose date changed on the card is read again before it is skipped. Same content: skipped.
Different content: FilmCan follows **If a file already exists**.

A **Paranoid** run skips the files already backed up, those checked in **Fast** included: it does not read
them again. When there are some, it says how many, on the drive card and in the report (Fast reads only samples
of a file larger than 2 MB a second time on the card). To compare all of them, turn on **Re-verify on resume**
and run the backup again. FilmCan knows this only for copies made since it keeps that list
(`.filmcan/sampled.json` in the roll). A run that copies nothing writes no report: the popup says it.

- If the whole backup is already present, no history card is added. An **Already
  backed up** popup appears instead, with a **Verify data** button (the same
  hash-list check as History's *Check data*).
- A file deleted from a destination is re-copied (presence is checked, not just
  the hash list).
- **Force re-copy** (Movie settings › Copy & Verify) disables resume skip and re-copies everything.
- Caveat: with a `{date}` folder template, resuming on a *different day* re-copies
  into that day's folder (earlier files aren't matched).

---

## Directory sources

Drop a mounted card (e.g. `/Volumes/A001_C002`) or any folder. FilmCan walks the
tree, mirrors the layout under each destination, and aggregates one MHL per
source root. Hidden macOS junk (`.Spotlight-V100`, `.fseventsd`, `.DS_Store`,
`.Trashes`) is skipped automatically.

---

## Failed drives, one-click repair

When a drive fails mid-copy or fails verify and at least one other drive succeeded, a **Retry** button
appears on its row and opens the repair sheet:

- **Source**, re-runs the engine for that single drive, pulling from the
  original source(s) if still mounted.
- **Sibling: ‹drive›**, reads files from a verified neighbor drive's MHL, copies
  them to the failed drive, and hash-verifies each. The source card no longer
  needs to be mounted. Cinema-set workflow: keep going, fix the drive at lunch.

If every drive failed there is no **Retry**, even with the card connected: press
**Run Now** again. Only what is missing is copied.

---

## Performance & memory

- **Memory-bounded.** Source reads and destination writes bypass the Mac's
  memory cache, and the paranoid re-read releases memory as it goes chunk by
  chunk. In-flight memory is just a small per-destination buffer, capped
  between 32 MB and 96 MB depending on how much RAM the Mac has.
- **Multi-source concurrency** is capped to the number of distinct source
  physical drives, three clips from one card copy sequentially (no
  head-thrashing); card-A and card-B copy in parallel.
- **Chunk size** is chosen from the slowest destination's bus, 4 MB on slow
  buses, up to 16 MB on Thunderbolt / internal.
- **Live speed & ETA** use a moving average of recent combined (copy + verify)
  throughput, so the estimate is stable and honest from the first few seconds.

---

## Card reads and card health

FilmCan watches how the card behaves while it reads it.

- A read that fails is tried again, up to 5 attempts in all, with short pauses between them. A retry reads the same place again, so the drives never receive the bytes of a failed attempt.
- A read that takes more than 5 seconds counts as slow. The card is reported only after 3 slow reads in the same copy, or one of more than 30 seconds: a drive that wakes up says nothing.
- If the card is pulled out, the retries stop and the card is marked **disconnected**.

At the end each card gets a verdict: good, suspect or unreliable. It shows as **Failing card** (unreliable), **Check card** (suspect) or **Card disconnected**, in History, on the source card (Copy From), in the PDF report and in notifications. A failing or disconnected card is never sealed. A card to check is still sealed, because every read worked in the end. Slow reads do not say which part is at fault: the card, its contacts or the card reader. Try another reader to find out.

### Fast also spot-checks the card

After the copy, **Fast** re-reads samples of the card: 1 MiB windows spread through each file (files up to 2 MiB are re-read in full) and compares them with what was read during the copy. This runs alongside the re-read of the destinations.

- If a sample differs, or the file needed a retry or was slow, the whole source file is read again and re-hashed. A file that reads differently twice means the card is the problem, and that file fails.
- If the card cannot be read a second time (read error or disconnect) and no sample differed, the re-read of the destinations decides, as before. A copy that matches is kept, but the file is listed as **not re-read from the card** and a warning names it. The card is sealed only once a later run, with the card connected, reads that file again and it matches; if it then reads differently, that is a red alert.
- With **Verification Off** there is no spot check.
- **Paranoid** re-reads the whole card. If the card dies or is pulled out during that second read, the copies already made are kept but **not verified**, and they are left out of the checksum list. A warning names them: connect the card and run again to check them.

---

## Original dates kept

Each copied file gets the creation and modification dates of its source right after it is written. At the end of the run, the folders FilmCan filled get the dates of their source folders, also when the run stops early. Folders that only exist in the template (for example `Camera_Media` in Netflix Ingest) keep today's date, and `.filmcan/` and the roll's `ascmhl/` folder are not dated. A file already present and adopted on resume keeps its own dates.

Setting dates is best effort: a date that cannot be set never fails a file, and the log gets one warning per drive.

---

## Related

- [Multi-Destination Backups](./multi-destination.md)
- [Hash Lists](./hash-lists.md)
- [Options](./options.md)
- [Stop](./stop.md)

<!-- lang:fr -->
# Moteur de copie

FilmCan copie avec un moteur spécialisé : le **FilmCan Engine**, un copieur en fan-out
conçu pour les rushes de cinéma : lire la source une fois, écrire à chaque
destination à la fois, vérifier avec des listes de hachage de qualité cinéma, et récupérer un disque défaillant
en un clic.

---

## Comment ça marche

1. **Lire la source une fois.** Une seule lecture tire chaque fichier directement de la
   carte, en contournant le cache mémoire du Mac, donc un grand déchargement ne remplit pas
   votre RAM avec des données en cache.
2. **Diffuser à chaque destination à la fois.** Un canal limité alimente un
   tâche d'écriture par disque. Le disque le plus lent définit le rythme; les disques plus rapides sont
   brièvement oisifs. Les écritures destination contournent également le cache mémoire, donc un
   copie multi-centaines de Go reste délimitée en mémoire.
3. **Écritures honnêtes.** Sur exFAT, les disques externes et USB, FilmCan force le
   cache propre du disque pour être vidé sur le support physique avant de marquer un fichier
   terminé, donc « copie terminée » signifie que les octets sont réellement sur le disque, pas
   juste en queue d'attente dans un tampon. Les disques internes utilisent la méthode d'enregistrement normale et plus rapide du Mac,
   car ils n'ont pas ce problème.
4. **Finalisation atomique.** Chaque fichier est d'abord écrit dans un fichier temporaire caché, puis
   échangé en son nom final seulement une fois qu'il est complètement écrit, vous ne voyez donc jamais un
   fichier à moitié écrit à la destination.
5. **Vérification** (voir les modes ci-dessous), se chevauchant avec la copie du fichier suivant.
6. **Une checksum list par roll**, qui couvre tous ses fichiers : une génération ASC MHL
   scellée dans `<roll>/ascmhl/` (par défaut), ou un fichier caché
   `.filmcan/hashlists/<roll>.mhl` dans le dossier qui contient le roll, quand **Checksum list format** est sur Simple.

### Pipeline de vérification

La vérification s'exécute sur sa propre voie **tandis que le fichier suivant est toujours en cours de copie**, donc un
re-lecture paranoïaque ne double plus à peu près le temps réel. Elle se cache principalement derrière
la copie. Seule la queue de vérification du dernier fichier s'exécute seule (affichée comme « Vérification en cours… »).

---

## Modes de vérification

Choisissez dans **Movie settings → Copy & Verify → Verification**.

| Mode | Détecte | Coût |
|---|---|---|
| **Off** | rien : un checksum est quand même écrit dans la liste, mais aucun fichier n'est relu | le plus rapide |
| **Fast** *(par défaut pour les nouveaux projets)* | Bit-flips RAM, corruption PCI/USB, écritures partielles, corruption silencieuse du microprogramme, mensonges du cache OS : relit chaque fichier de destination depuis le disque et le compare au hachage calculé pendant la copie ; contrôle aussi la carte par échantillons (voir ci-dessous) | I/O disque supplémentaire sur les destinations plus des échantillons de la carte, chevauchés avec la copie |
| **Paranoid** | tout de Fast **+** une carte qui renvoie d'autres données à la deuxième lecture : relit en entier chaque fichier de la carte (pas seulement des échantillons) ainsi que chaque destination, et rehache | I/O disque supplémentaire, principalement chevauchée avec la copie |

---

## Reprise : réexécution ignore ce qui existe déjà

Réexécuter une sauvegarde (y compris après **Stop**) ne recopie **pas** les fichiers qui sont
déjà terminés. Chaque destination est regardée séparément : un fichier y est sauté quand il est dans
la checksum list de cette destination, toujours sur le disque **et** toujours de la bonne taille. Un fichier qui manque
sur une destination n'est copié que sur celle-là ; la ligne de progression indique combien de *« files already here »*.

Un clip dont la date a changé sur la carte est relu avant d'être sauté. Même contenu : sauté.
Autre contenu : FilmCan applique **If a file already exists**.

Un run **Paranoid** saute les fichiers déjà sauvegardés, y compris ceux vérifiés en **Fast** : il ne les relit
pas. S'il y en a, il dit combien, sur la carte du disque et dans le rapport (Fast ne relit sur la carte que des
échantillons d'un fichier de plus de 2 Mo). Pour tout comparer, activez **Re-verify on resume** et relancez la
sauvegarde. FilmCan ne le sait que pour les copies faites depuis qu'il tient cette liste
(`.filmcan/sampled.json` dans le roll). Un run qui ne copie rien n'écrit pas de rapport : le popup le dit.

- Si la sauvegarde complète est déjà présente, aucune carte d'historique n'est ajoutée. Un popup
  **Déjà sauvegardé** apparaît à la place, avec un bouton **Verify data** (le même
  vérification de liste de hachage que *Check data* de l'historique).
- Un fichier supprimé d'une destination est recopié (la présence est vérifiée, pas seulement
  la liste de hachage).
- **Force re-copy** (Movie settings › Copy & Verify) désactive la reprise du saut et recopie tout.
- Attention : avec un modèle de dossier `{date}`, la reprise sur un *jour différent* recopie
  dans le dossier de ce jour (les fichiers antérieurs ne sont pas mis en correspondance).

---

## Sources de répertoire

Déposez une carte montée (par ex. `/Volumes/A001_C002`) ou n'importe quel dossier. FilmCan parcourt l'arborescence,
reflète la disposition sous chaque destination et agrège un MHL par
racine source. Les fichiers cachés macOS (`.Spotlight-V100`, `.fseventsd`, `.DS_Store`,
`.Trashes`) sont ignorés automatiquement.

---

## Disques défaillants, réparation en un clic

Quand un disque tombe en panne à mi-copie ou échoue à la vérification et qu'au moins un autre disque a réussi,
un bouton **Retry** apparaît sur sa ligne et ouvre la feuille de réparation :

- **Source**, réexécute le moteur pour ce seul disque, en tirant de la
  source(s) d'origine si toujours montée(s).
- **Sibling: ‹drive›**, lit les fichiers du MHL d'un disque voisin vérifié, les copie
  vers le disque défaillant et vérifie chaque fichier. La carte source n'a plus
  besoin d'être montée. Flux de travail d'ensemble de cinéma : continuer, réparer le disque à midi.

Si tous les disques ont échoué, il n'y a pas de **Retry**, même carte branchée : cliquez de nouveau sur
**Run Now**. Seul ce qui manque est copié.

---

## Performance et mémoire

- **Délimitée en mémoire.** Les lectures source et les écritures destination contournent le
  cache mémoire du Mac, et la relecture paranoïaque libère la mémoire au fur et à mesure,
  morceau par morceau. La mémoire en vol est juste un petit tampon par destination, plafonné
  entre 32 Mo et 96 Mo selon la quantité de RAM du Mac.
- **La concurrence multi-source** est plafonnée au nombre de disques sources physiques distincts,
  trois clips d'une carte copient séquentiellement (sans secousse de tête); la carte A et la carte B copient en parallèle.
- **La taille du bloc** est choisie à partir du bus de la destination la plus lente, 4 Mo sur les
  buses lentes, jusqu'à 16 Mo sur Thunderbolt/interne.
- **La vitesse et l'ETA en direct** utilisent une moyenne mobile du débit combiné récent (copie + vérification),
  l'estimation est donc stable et honnête dès les premières secondes.

---

## Lectures de la carte et santé de la carte

FilmCan observe le comportement de la carte pendant la lecture.

- Une lecture qui échoue est retentée, jusqu'à 5 essais au total, avec de courtes pauses entre eux. Un nouvel essai relit le même endroit, donc les disques ne reçoivent jamais les octets d'un essai raté.
- Une lecture qui dure plus de 5 secondes est comptée comme lente. La carte n'est signalée qu'après 3 lectures lentes dans la même copie, ou une seule de plus de 30 secondes : le réveil d'un disque ne signale rien.
- Si la carte est retirée, les essais s'arrêtent et la carte est marquée **disconnected**.

À la fin, chaque carte reçoit un verdict : bonne, suspecte ou peu fiable. Il s'affiche comme **Failing card** (peu fiable), **Check card** (suspecte) ou **Card disconnected**, dans l'historique, sur la carte source (Copy From), dans le rapport PDF et dans les notifications. Une carte défaillante ou déconnectée n'est jamais scellée. Une carte à vérifier est quand même scellée, car chaque lecture a fini par réussir. Des lectures lentes ne disent pas ce qui est en cause : la carte, ses contacts ou le lecteur. Essayez un autre lecteur pour le savoir.

### Fast contrôle aussi la carte par échantillons

Après la copie, **Fast** relit des échantillons de la carte : des fenêtres de 1 MiB réparties dans chaque fichier (les fichiers jusqu'à 2 MiB sont relus en entier) et les compare à ce qui a été lu pendant la copie. Cela tourne en même temps que la relecture des destinations.

- Si un échantillon diffère, ou si le fichier a demandé un nouvel essai ou était lent, le fichier source entier est relu et re-haché. Un fichier qui se lit différemment deux fois signifie que la carte est en cause, et ce fichier échoue.
- Si la carte ne peut pas être lue une seconde fois (erreur de lecture ou déconnexion) et qu'aucun échantillon ne différait, la relecture des destinations tranche, comme avant. Une copie conforme est gardée, mais le fichier est listé comme **non relu depuis la carte** et un avertissement le nomme. La carte n'est scellée qu'une fois qu'une sauvegarde suivante, carte branchée, relit ce fichier et qu'il correspond ; s'il se lit alors différemment, c'est une alerte rouge.
- Avec **Verification Off**, il n'y a pas de contrôle par échantillons.
- **Paranoid** relit toute la carte. Si la carte lâche ou est retirée pendant cette deuxième lecture, les copies déjà faites sont gardées mais **non vérifiées**, et hors de la liste de sommes de contrôle. Un avertissement les nomme : rebranchez la carte et relancez pour les contrôler.

---

## Dates d'origine conservées

Chaque fichier copié reçoit les dates de création et de modification de sa source juste après son écriture. À la fin du run, les dossiers remplis par FilmCan reçoivent les dates de leurs dossiers source, aussi quand le run s'arrête avant la fin. Les dossiers qui n'existent que dans le modèle (par exemple `Camera_Media` dans Netflix Ingest) gardent la date du jour, et `.filmcan/` et le dossier `ascmhl/` du rouleau ne sont pas datés. Un fichier déjà présent et repris à la reprise garde ses propres dates.

Poser les dates se fait au mieux : une date impossible à poser ne fait jamais échouer un fichier, et le journal reçoit un avertissement par disque.

---

## Liens

- [Multi-Destination Backups](./multi-destination.md)
- [Hash Lists](./hash-lists.md)
- [Options](./options.md)
- [Stop](./stop.md)

<!-- lang:de -->
# Kopier-Engine

FilmCan kopiert mit einem speziell entwickelten Engine : der **FilmCan Engine**, einem Fan-out-
Kopier entworfen für Kino-Rushes : Quelle einmal lesen, auf jedes
Ziel gleichzeitig schreiben, mit Kino-Grade Hash-Listen verifizieren und einen fehlerhaften Datenträger
mit einem Klick wiederherstellen.

---

## Wie es funktioniert

1. **Quelle einmal lesen.** Ein einzelner Lesedurchgang zieht jede Datei direkt von der
   Karte, wobei der Memory-Cache des Mac umgangen wird, damit eine große Offload nicht
   Ihren RAM mit zwischengespeicherten Daten füllt.
2. **An jedes Ziel gleichzeitig senden.** Ein begrenzter Kanal speist einen
   Schreiber-Task pro Laufwerk. Das langsamste Laufwerk setzt das Tempo; schnellere Laufwerke sind
   kurz untätig. Zielschreiben umgehen auch den Memory-Cache, daher ein
   Kopieren von über hundert GB bleibt speicherbegrenzt.
3. **Ehrliche Schreiben.** Auf exFAT-, externen und USB-Laufwerken erzwingt FilmCan
   den Eign-Cache des Laufwerks, um vor dem Markieren einer Datei
   auf das physische Medium zu leeren abgeschlossen, also « Copy beendet » bedeutet die Bytes sind tatsächlich auf dem Laufwerk, nicht
   nur in einem Puffer in der Warteschlange. Interne Laufwerke verwenden die normale, schnellere Speichermethode des Mac,
   da sie dieses Problem nicht haben.
4. **Atomare Fertigstellung.** Jede Datei wird zunächst in eine verborgene temporäre Datei geschrieben, dann
   nur einmal es ist vollständig in seinen endgültigen Namen ausgetauscht, Sie sehen also nie ein
   halb geschriebene Datei am Ziel.
5. **Verifizieren** (siehe Modi unten), während die nächste Datei kopiert wird.
6. **Eine Prüfsummenliste pro Roll** mit allen seinen Dateien: eine versiegelte ASC-MHL-Generation
   in `<roll>/ascmhl/` (Standard) oder eine verborgene Datei
   `.filmcan/hashlists/<roll>.mhl` in dem Ordner, der den Roll enthält, wenn **Checksum list format** auf Simple steht.

### Verifizierungs-Pipeline

Die Verifizierung läuft auf ihrer eigenen Spur **während die nächste Datei noch kopiert wird**, daher a
Paranoid-Neulesevorgänge verdoppeln nicht mehr die Wandzeit. Sie versteckt sich größtenteils hinter
die Kopie. Nur der Verifizierungsschwanz der letzten Datei wird alleine ausgeführt (angezeigt als « Verifizieren… »).

---

## Verifizierungsmodi

Wählen Sie in **Movie settings → Copy & Verify → Verification**.

| Modus | Erfasst | Kosten |
|---|---|---|
| **Off** | nichts: Eine Prüfsumme wird trotzdem in die Liste geschrieben, aber keine Datei wird zurückgelesen | am schnellsten |
| **Fast** *(Standard für neue Projekte)* | RAM-Bitflips, PCI/USB-Beschädigungen, Teilschreiben, stille Firmware-Beschädigungen, OS-Cache-Lügen: liest jede Zieldatei von der Festplatte neu und vergleicht sie mit dem beim Kopieren berechneten Hash; prüft außerdem die Karte stichprobenartig (siehe unten) | zusätzliche Festplatten-I/O auf den Zielen plus Stichproben der Karte, mit dem Kopieren überlappt |
| **Paranoid** | alles von Fast **+** eine Karte, die beim zweiten Lesen andere Daten liefert: liest jede Datei der Karte vollständig (nicht nur Stichproben) und jedes Ziel neu und hasht erneut | zusätzliche Festplatte I/O, größtenteils mit dem Kopieren überlappt |

---

## Fortsetzen : Neuausführung überspringt, was bereits vorhanden ist

Eine Sicherung erneut auszuführen (einschließlich nach **Stop**) kopiert **keine** Dateien, die
bereits abgeschlossen sind. Jedes Ziel wird einzeln geprüft: Eine Datei wird dort übersprungen, wenn sie in der
Prüfsummenliste dieses Ziels steht, noch auf dem Laufwerk liegt **und** noch die richtige Größe hat. Eine Datei, die auf einem
Ziel fehlt, wird nur dorthin kopiert; die Fortschrittszeile zeigt, wie viele *„files already here“* sind.

Ein Clip, dessen Datum sich auf der Karte geändert hat, wird vor dem Überspringen erneut gelesen. Gleicher Inhalt: übersprungen.
Anderer Inhalt: FilmCan folgt **If a file already exists**.

Ein **Paranoid**-Lauf überspringt bereits gesicherte Dateien, auch die mit **Fast** geprüften: Er liest sie nicht
erneut. Gibt es solche Dateien, nennt er ihre Anzahl auf der Laufwerkskarte und im Bericht (Fast liest von einer
Datei über 2 MB nur Stichproben ein zweites Mal von der Karte). Um alles zu vergleichen, aktivieren Sie
**Re-verify on resume** und starten Sie die Sicherung erneut. FilmCan weiß das nur für Kopien, die gemacht wurden,
seit es diese Liste führt (`.filmcan/sampled.json` im Roll). Ein Lauf, der nichts kopiert, schreibt keinen Bericht: Das Popup sagt es.

- Wenn die gesamte Sicherung bereits vorhanden ist, wird keine Verlaufskarte hinzugefügt. Ein **Bereits
  gesichert** Popup erscheint stattdessen mit einem **Verify data**-Button (die gleiche
  Hash-Listen-Überprüfung wie *Check data* des Verlaufs).
- Eine Datei, die von einem Ziel gelöscht wird, wird neu kopiert (Präsenz wird überprüft, nicht nur
  die Hash-Liste).
- **Force re-copy** (Movie settings › Copy & Verify) deaktiviert die Fortsetzen-Übersprung und kopiert alles erneut.
- Vorbehalt: Bei einer Ordnervorlage `{date}` führt die Fortsetzung an einem *anderen Tag* zu einer Neukopie
  in das Verzeichnis dieses Tages (frühere Dateien werden nicht abgeglichen).

---

## Verzeichnisquellen

Legen Sie eine bereitgestellte Karte ab (z. B. `/Volumes/A001_C002`) oder einen beliebigen Ordner. FilmCan durchsucht den Baum,
spiegelt das Layout unter jedem Ziel und aggregiert ein MHL pro
Quellwurzel. Versteckte macOS-Dateien (`.Spotlight-V100`, `.fseventsd`, `.DS_Store`,
`.Trashes`) werden automatisch übersprungen.

---

## Fehlerhafte Laufwerke, Reparatur mit einem Klick

Wenn ein Laufwerk während der Kopie ausfällt oder die Verifizierung fehlschlägt und mindestens ein anderes Laufwerk
erfolgreich war, erscheint in seiner Zeile ein **Retry**-Button, der das Reparaturblatt öffnet:

- **Source**, führt das Engine für dieses einzelne Laufwerk erneut aus und zieht von der
  ursprünglichen Quelle(n), falls noch bereitgestellt.
- **Sibling: ‹drive›**, liest Dateien aus dem MHL eines verifizierten Nachbar-Laufwerks, kopiert sie
  auf das fehlerhafte Laufwerk und verifiziert jede. Die Quellkarte muss nicht mehr
  bereitgestellt werden. Kino-Set-Workflow: Weitermachen, Laufwerk zur Mittagszeit reparieren.

Sind alle Laufwerke fehlgeschlagen, gibt es kein **Retry**, auch nicht mit angeschlossener Karte: Klicken Sie erneut auf
**Run Now**. Es wird nur kopiert, was fehlt.

---

## Leistung und Speicher

- **Speicherbegrenzt.** Quelllesevorgänge und Zielschreiben umgehen den
  Memory-Cache des Mac, und die Paranoid-Neulesevorgänge geben Speicher frei, während er
  Stück für Stück abläuft. In-Flight-Speicher ist nur ein kleiner pro-Ziel-Puffer, begrenzt
  zwischen 32 MB und 96 MB, je nachdem wie viel RAM der Mac hat.
- **Multi-Source-Parallelität** ist auf die Anzahl unterschiedlicher Quell-
  physischer Laufwerke begrenzt, drei Clips von einer Karte kopieren sequenziell (kein
  Kopfwackeln); Karte A und Karte B kopieren parallel.
- **Blockgröße** wird aus dem langsamsten Zielbus gewählt, 4 MB auf langsamen
  Bussen, bis zu 16 MB auf Thunderbolt/intern.
- **Live-Geschwindigkeit und ETA** verwenden einen gleitenden Durchschnitt des kombiniertes Durchsatzes (Kopieren + Verifizierung), daher
  die Schätzung ist vom ersten Moment an stabil und ehrlich.

---

## Kartenlesen und Kartenzustand

FilmCan beobachtet, wie sich die Karte beim Lesen verhält.

- Ein fehlgeschlagener Lesevorgang wird wiederholt, insgesamt bis zu 5 Versuche, mit kurzen Pausen dazwischen. Ein neuer Versuch liest dieselbe Stelle erneut, daher erhalten die Laufwerke nie die Bytes eines gescheiterten Versuchs.
- Ein Lesevorgang, der länger als 5 Sekunden dauert, gilt als langsam. Die Karte wird erst nach 3 langsamen Lesevorgängen in derselben Kopie gemeldet, oder nach einem von mehr als 30 Sekunden: Ein aufwachendes Laufwerk meldet nichts.
- Wird die Karte abgezogen, enden die Versuche und die Karte wird als **disconnected** markiert.

Am Ende erhält jede Karte ein Urteil: gut, verdächtig oder unzuverlässig. Es erscheint als **Failing card** (unzuverlässig), **Check card** (verdächtig) oder **Card disconnected**, im Verlauf, auf der Quellkarte (Copy From), im PDF-Bericht und in Benachrichtigungen. Eine fehlerhafte oder getrennte Karte wird nie versiegelt. Eine zu prüfende Karte wird trotzdem versiegelt, weil am Ende jeder Lesevorgang gelang. Langsame Lesevorgänge sagen nicht, woran es liegt: an der Karte, ihren Kontakten oder dem Kartenleser. Probieren Sie einen anderen Leser aus.

### Fast prüft die Karte auch stichprobenartig

Nach dem Kopieren liest **Fast** Stichproben der Karte erneut: 1-MiB-Fenster, verteilt über jede Datei (Dateien bis 2 MiB werden vollständig gelesen), und vergleicht sie mit dem, was beim Kopieren gelesen wurde. Das läuft parallel zum erneuten Lesen der Ziele.

- Weicht eine Stichprobe ab, oder brauchte die Datei einen neuen Versuch oder war langsam, wird die ganze Quelldatei erneut gelesen und neu gehasht. Eine Datei, die zweimal unterschiedlich gelesen wird, bedeutet, dass die Karte das Problem ist, und diese Datei schlägt fehl.
- Lässt sich die Karte kein zweites Mal lesen (Lesefehler oder Trennung) und wich keine Stichprobe ab, entscheidet das erneute Lesen der Ziele, wie bisher. Eine übereinstimmende Kopie bleibt erhalten, die Datei wird aber als **nicht erneut von der Karte gelesen** aufgeführt und in einer Warnung genannt. Die Karte wird erst versiegelt, wenn ein späterer Lauf mit angeschlossener Karte diese Datei erneut liest und sie übereinstimmt; liest sie sich dann anders, ist das ein roter Alarm.
- Bei **Verification Off** gibt es keine Stichprobenprüfung.
- **Paranoid** liest die ganze Karte erneut. Fällt die Karte bei diesem zweiten Lesen aus oder wird sie abgezogen, bleiben die fertigen Kopien erhalten, sind aber **nicht verifiziert** und stehen nicht in der Prüfsummenliste. Eine Warnung nennt sie: Schließen Sie die Karte an und starten Sie erneut, um sie zu prüfen.

---

## Originaldaten bleiben erhalten

Jede kopierte Datei erhält direkt nach dem Schreiben das Erstellungs- und Änderungsdatum ihrer Quelle. Am Ende des Laufs erhalten die von FilmCan gefüllten Ordner die Daten ihrer Quellordner, auch wenn der Lauf vorzeitig endet. Ordner, die nur in der Vorlage existieren (zum Beispiel `Camera_Media` in Netflix Ingest), behalten das heutige Datum, und `.filmcan/` sowie der `ascmhl/`-Ordner der Rolle werden nicht datiert. Eine beim Fortsetzen übernommene Datei behält ihre eigenen Daten.

Das Setzen der Daten erfolgt nach bestem Bemühen: Ein Datum, das sich nicht setzen lässt, lässt nie eine Datei fehlschlagen, und das Protokoll erhält eine Warnung pro Laufwerk.

---

## Links

- [Multi-Destination Backups](./multi-destination.md)
- [Hash Lists](./hash-lists.md)
- [Options](./options.md)
- [Stop](./stop.md)

<!-- lang:es -->
# Motor de copia

FilmCan copia con un motor especialmente diseñado: el **FilmCan Engine**, un copiador en fan-out
diseñado para rushes de cine: leer el origen una vez, escribir en cada
destino a la vez, verificar con listas de hash de calidad de cine, y recuperar un disco defectuoso
con un clic.

---

## Cómo funciona

1. **Leer el origen una vez.** Un único paso de lectura extrae cada archivo directamente de la
   tarjeta, evitando el caché de memoria del Mac, por lo que una descarga grande no llena
   su RAM con datos almacenados en caché.
2. **Transmitir a cada destino a la vez.** Un canal acotado alimenta un
   tarea de escritor por unidad. La unidad más lenta marca el ritmo; las unidades más rápidas están
   brevemente inactivas. Las escrituras de destino también evitan el caché de memoria, por lo que un
   copia de cientos de GB se mantiene limitada en memoria.
3. **Escrituras honestas.** En unidades exFAT, externas y USB, FilmCan obliga a
   caché propia de la unidad para vaciarse en el medio físico antes de marcar un archivo
   como completado, así « copiar finalizado » significa que los bytes están realmente en la unidad, no
   solo en cola en un búfer. Las unidades internas usan el método de guardado normal y más rápido del Mac,
   ya que no tienen este problema.
4. **Finalización atómica.** Cada archivo se escribe primero en un archivo temporal oculto, luego
   se cambia a su nombre final solo cuando está completamente escrito, nunca verá un
   archivo a medio escribir en el destino.
5. **Verificación** (ver modos a continuación), superpuesto con la copia del siguiente archivo.
6. **Una lista de checksums por roll**, con todos sus archivos: una generación ASC MHL sellada
   en `<roll>/ascmhl/` (por defecto), o un archivo oculto
   `.filmcan/hashlists/<roll>.mhl` en la carpeta que contiene el roll, si **Checksum list format** está en Simple.

### Canalización de verificación

La verificación se ejecuta en su propio carril **mientras el siguiente archivo aún se está copiando**, por lo que un
releer paranoico ya no duplica aproximadamente el tiempo de pared. Se oculta principalmente detrás
la copia. Solo la cola de verificación del último archivo se ejecuta sola (se muestra como « Verificando… »).

---

## Modos de verificación

Elija en **Movie settings → Copy & Verify → Verification**.

| Modo | Detecta | Costo |
|---|---|---|
| **Off** | nada: se escribe igualmente un checksum en la lista, pero no se relee ningún archivo | el más rápido |
| **Fast** *(predeterminado para nuevos proyectos)* | Cambios de bits de RAM, corrupción PCI/USB, escrituras parciales, corrupción silenciosa del firmware, mentiras del caché del SO: relee cada archivo de destino desde el disco y lo compara con el hash calculado durante la copia; también comprueba la tarjeta por muestras (ver abajo) | I/O de disco adicional en los destinos más muestras de la tarjeta, superpuestas con la copia |
| **Paranoid** | todo de Fast **+** una tarjeta que devuelve otros datos en una segunda lectura: relee por completo cada archivo de la tarjeta (no solo muestras) y cada destino, y rehace hash | I/O de disco adicional, principalmente superpuesto con copia |

---

## Reanudación: la re-ejecución omite lo que ya está ahí

Volver a ejecutar una copia de seguridad (incluso después de **Stop**) **no** vuelve a copiar los archivos que
ya están hechos. Cada destino se mira por separado: un archivo se omite en él cuando está en la lista de
checksums de ese destino, sigue en el disco **y** conserva el tamaño correcto. Un archivo que falta en un destino se copia solo en ese;
la fila de progreso dice cuántos *«files already here»* hay.

Un clip cuya fecha ha cambiado en la tarjeta se relee antes de omitirlo. Mismo contenido: se omite.
Otro contenido: FilmCan aplica **If a file already exists**.

Una copia en **Paranoid** omite los archivos ya respaldados, incluidos los verificados en **Fast**: no los relee.
Si los hay, dice cuántos, en la ficha de la unidad y en el informe (Fast solo relee en la tarjeta muestras de un
archivo de más de 2 MB). Para compararlo todo, active **Re-verify on resume** y vuelva a lanzar la copia.
FilmCan solo lo sabe para las copias hechas desde que lleva esa lista (`.filmcan/sampled.json` en el roll).
Una ejecución que no copia nada no escribe informe: lo dice la ventana emergente.

- Si la copia de seguridad completa ya está presente, no se añade ninguna tarjeta de historial. Un **Ya
  respaldado** popup aparece en su lugar, con un botón **Verify data** (la misma
  verificación de lista de hash que *Check data* del historial).
- Un archivo eliminado de un destino se recopian (se comprueba la presencia, no solo
  la lista de hash).
- **Force re-copy** (Movie settings › Copy & Verify) deshabilita la omisión de reanudación y recopian todo.
- Advertencia: con una plantilla de carpeta `{date}`, reanudar en un *día diferente* recopian
  en la carpeta de ese día (los archivos anteriores no coinciden).

---

## Orígenes de directorio

Suelte una tarjeta montada (por ejemplo, `/Volumes/A001_C002`) o cualquier carpeta. FilmCan recorre el árbol,
refleja el diseño bajo cada destino y agrega un MHL por
origen raíz. Los archivos ocultos de macOS (`.Spotlight-V100`, `.fseventsd`, `.DS_Store`,
`.Trashes`) se omiten automáticamente.

---

## Discos defectuosos, reparación con un clic

Cuando un disco falla a mitad de la copia o en la verificación y al menos otro disco ha terminado bien,
aparece en su fila un botón **Retry** que abre la hoja de reparación:

- **Source**, re-ejecuta el motor para ese único disco, extrayendo de la
  fuente(s) original(es) si aún está montada(s).
- **Sibling: ‹drive›**, lee archivos del MHL de un disco vecino verificado, los copia
  al disco fallido y verifica hash a cada uno. Ya no es necesario montar la tarjeta de origen.
  Flujo de trabajo de conjunto de cine: continuar, reparar el disco al mediodía.

Si han fallado todos los discos no hay **Retry**, ni siquiera con la tarjeta conectada: pulse
**Run Now** de nuevo. Solo se copia lo que falta.

---

## Rendimiento y memoria

- **Limitado en memoria.** Las lecturas de origen y las escrituras de destino evitan el
  caché de memoria del Mac, y la relectura paranoica libera memoria a medida que avanza,
  fragmento por fragmento. La memoria en vuelo es solo un pequeño búfer por destino, limitado
  entre 32 MB y 96 MB según la cantidad de RAM que tenga la Mac.
- **La concurrencia multi-origen** se limita al número de origen físico distinto
  unidades, tres clips de una tarjeta se copian secuencialmente (sin
  trashing de cabeza); la tarjeta A y la tarjeta B se copian en paralelo.
- **El tamaño del fragmento** se elige desde el bus de destino más lento, 4 MB en
  buses lentos, hasta 16 MB en Thunderbolt/interno.
- **La velocidad en vivo y ETA** utilizan un promedio móvil del rendimiento combinado reciente (copia + verificación),
  por lo que la estimación es estable y honesta desde los primeros segundos.

---

## Lecturas de la tarjeta y estado de la tarjeta

FilmCan observa cómo se comporta la tarjeta mientras la lee.

- Una lectura que falla se reintenta, hasta 5 intentos en total, con pausas cortas entre ellos. Un reintento lee el mismo lugar de nuevo, así que las unidades nunca reciben los bytes de un intento fallido.
- Una lectura que tarda más de 5 segundos cuenta como lenta. La tarjeta solo se señala tras 3 lecturas lentas en la misma copia, o una de más de 30 segundos: una unidad que despierta no señala nada.
- Si se extrae la tarjeta, los reintentos se detienen y la tarjeta se marca como **disconnected**.

Al final cada tarjeta recibe un veredicto: buena, sospechosa o poco fiable. Aparece como **Failing card** (poco fiable), **Check card** (sospechosa) o **Card disconnected**, en el historial, en la tarjeta de origen (Copy From), en el informe PDF y en las notificaciones. Una tarjeta defectuosa o desconectada nunca se sella. Una tarjeta por revisar sí se sella, porque todas las lecturas acabaron funcionando. Las lecturas lentas no dicen qué falla: la tarjeta, sus contactos o el lector. Pruebe otro lector para saberlo.

### Fast también comprueba la tarjeta por muestras

Después de la copia, **Fast** vuelve a leer muestras de la tarjeta: ventanas de 1 MiB repartidas por cada archivo (los archivos de hasta 2 MiB se releen enteros) y las compara con lo leído durante la copia. Esto se ejecuta a la vez que la relectura de los destinos.

- Si una muestra difiere, o el archivo necesitó un reintento o fue lento, se vuelve a leer y a calcular el hash de todo el archivo de origen. Un archivo que se lee distinto dos veces significa que el problema es la tarjeta, y ese archivo falla.
- Si la tarjeta no se puede leer una segunda vez (error de lectura o desconexión) y ninguna muestra difería, decide la relectura de los destinos, como antes. Una copia que coincide se conserva, pero el archivo se lista como **no releído desde la tarjeta** y un aviso lo nombra. La tarjeta solo se sella cuando una copia posterior, con la tarjeta conectada, vuelve a leer ese archivo y coincide; si entonces se lee distinto, es una alerta roja.
- Con **Verification Off** no hay comprobación por muestras.
- **Paranoid** relee toda la tarjeta. Si la tarjeta falla o se extrae durante esa segunda lectura, las copias ya hechas se conservan pero **sin verificar**, y fuera de la lista de checksums. Un aviso las nombra: conecte la tarjeta y vuelva a ejecutar para comprobarlas.

---

## Fechas originales conservadas

Cada archivo copiado recibe las fechas de creación y modificación de su origen justo después de escribirse. Al final de la ejecución, las carpetas que FilmCan llenó reciben las fechas de sus carpetas de origen, también cuando la ejecución se detiene antes. Las carpetas que solo existen en la plantilla (por ejemplo `Camera_Media` en Netflix Ingest) conservan la fecha de hoy, y `.filmcan/` y la carpeta `ascmhl/` del rollo no se fechan. Un archivo ya presente y adoptado al reanudar conserva sus propias fechas.

Poner las fechas es un esfuerzo razonable: una fecha que no se puede poner nunca hace fallar un archivo, y el registro recibe un aviso por unidad.

---

## Relacionado

- [Multi-Destination Backups](./multi-destination.md)
- [Hash Lists](./hash-lists.md)
- [Options](./options.md)
- [Stop](./stop.md)
