<!-- lang:en -->
# Hash Lists

Checksum files to check a copy later. FilmCan writes one for every backup, whatever the Verification mode. With **Verification Off** the files are marked as never checked: having a list does not prove the copy is good.

---

## Limitations

- Hash lists are stored locally on the destination drive.
- If the destination is unavailable, the hash list cannot be re‑verified.

---

## Style: ASC MHL vs Simple

**Movie settings › Logs & Reports › Checksum list format** picks the manifest format:

| Style | What it writes | For |
|-------|----------------|-----|
| **ASC MHL** (default) | Visible `ascmhl/` folder: a per-generation manifest + `ascmhl_chain.xml` (C4 chain of custody) | Delivery-grade, Netflix-conformant |
| **Simple (hidden)** | One hidden `.filmcan/hashlists/<roll>.mhl` per roll, in the folder that holds the roll, no chain | Users who just want verification, clean destination |

Resume-skip and verification behave the same either way. A movie with the **Netflix Ingest** folders
always forces ASC MHL (the picker is locked).

---

## Format (ASC MHL)

FilmCan writes a spec-faithful **ASC MHL v2.0** manifest per roll (xxHash128 /
xxh3-128 file hashes), plus an `ascmhl_chain.xml` index recording each generation by
its **C4** hash, a chain of custody accepted by the reference ASC MHL tooling.

```xml
<hashlist version="2.0" xmlns="urn:ASC:MHL:v2.0">
  <hashes>
    <hash>
      <path size="…">A001C001.mov</path>
      <xxh128 action="original" hashdate="…">…</xxh128>
    </hash>
  </hashes>
</hashlist>
```

---

## When Generated

The xxHash128 of each file is computed during the copy and written to the manifest
as the file finalizes, whatever **Verification** is set to. With `Off`, no file is read back
afterwards: the list says so, and those entries count as never checked. Each backup run adds
a new **sealed generation** to the roll's chain.

---

## Location

**ASC MHL**, at each roll's `ascmhl/` folder (the roll = the source-root folder at
the destination):

```
<destination>/<roll-folder>/ascmhl/0001_<roll>_<date>Z.mhl
<destination>/<roll-folder>/ascmhl/ascmhl_chain.xml
```

**Simple**, one hidden file per roll:

```
<folder that holds the roll>/.filmcan/hashlists/<roll>.mhl
```

For a roll copied straight to the drive, that folder is the destination itself. Filed by day, the list sits in the day's folder.

(Backups made before 1.3 used the `.filmcan/hashlists/` location for all styles;
resume still reads those once.)

---

## A card that already has an ASC MHL history

Some cards already carry their own `ascmhl/` folder at the root, written by the camera or another tool. FilmCan never copies that folder as media. It reads it with strict checks and, when it can, **continues** that history at the destination: the card's generations are copied unchanged into each roll's `ascmhl/` folder, and FilmCan's own list takes the next number, so the chain shows the card's history and then yours.

FilmCan continues the history only when all of this is true:

- The hash list style is **ASC MHL**.
- The card keeps its own folder at the destination, with its folders as they are (**Copy folder contents only** is off).
- Every file the card's history lists is in the backup and has a checksum.
- The destination has no history yet, or already continues this one.
- At the end, every checksum the card recorded matches what FilmCan read.

If FilmCan cannot continue it, the backup goes on as usual and verifies everything. A warning explains why ("the card's own ASC MHL history (its ascmhl folder) was not continued"), the destination's history starts with FilmCan's own list, and the card's history is kept under the roll's `.filmcan/card-ascmhl-refused/` (except when the backup failed).

If the card records a checksum that differs from what FilmCan read, it is not a warning but a **red alert**: on the destination card (and the Quick Copy row), in the PDF report, in the copy log, and always in notifications. Treat that card as suspect.

On a later run, FilmCan trusts only the generations it wrote itself, never the card's or another tool's.

---

## Verify Later

1. Open **Transfer History** (click the **clock** icon)
2. Right-click a transfer
3. Choose **Check data**

FilmCan compares files against the saved hashes.

If a transfer is cancelled or fails, or the hash list cannot be written, the list may not be saved.

---

## Related

- [Copy Engines](./copy-engines.md)
- [Transfer History](./transfer-history.md)
- [Options](./options.md)

<!-- lang:fr -->
# Listes de hash

Fichiers de sommes de contrôle pour vérifier une copie plus tard. FilmCan en écrit un à chaque sauvegarde, quel que soit le mode de Verification. Avec **Verification Off**, les fichiers sont marqués comme jamais contrôlés : avoir une liste ne prouve pas que la copie est bonne.

---

## Limitations

- Les listes de hash sont stockées localement sur le disque de destination.
- Si la destination n'est pas disponible, la liste de hash ne peut pas être re-vérifiée.

---

## Style: ASC MHL vs Simple

**Movie settings › Logs & Reports › Checksum list format** choisit le format du manifeste:

| Style | Ce qu'il écrit | Pour |
|-------|----------------|-----|
| **ASC MHL** (par défaut) | Dossier visible `ascmhl/`: un manifeste par génération + `ascmhl_chain.xml` (chaîne de garde C4) | Qualité de livraison, conforme Netflix |
| **Simple (caché)** | Un fichier caché `.filmcan/hashlists/<roll>.mhl` par roll, dans le dossier qui contient le roll, pas de chaîne | Les utilisateurs qui veulent juste la vérification, destination propre |

Le saut de reprise et la vérification se comportent de la même façon de toute façon. Un film avec les dossiers **Netflix Ingest**
force toujours ASC MHL (le sélecteur est verrouillé).

---

## Format (ASC MHL)

FilmCan écrit un manifeste **ASC MHL v2.0** conforme aux spécifications par roll (xxHash128 /
haches de fichiers xxh3-128), plus un index `ascmhl_chain.xml` enregistrant chaque génération par
son hache **C4**, une chaîne de garde acceptée par les outils ASC MHL de référence.

```xml
<hashlist version="2.0" xmlns="urn:ASC:MHL:v2.0">
  <hashes>
    <hash>
      <path size="…">A001C001.mov</path>
      <xxh128 action="original" hashdate="…">…</xxh128>
    </hash>
  </hashes>
</hashlist>
```

---

## Quand générée

Le xxHash128 de chaque fichier est calculé pendant la copie et écrit au manifeste
à mesure que le fichier se finalise, quel que soit le réglage de **Verification**. Avec `Off`, aucun fichier
n'est relu ensuite : la liste le dit, et ces entrées comptent comme jamais contrôlées. Chaque run de backup ajoute
une nouvelle **génération scellée** à la chaîne du roll.

---

## Localisation

**ASC MHL**, au dossier `ascmhl/` de chaque roll (le roll = le dossier racine source à
la destination):

```
<destination>/<roll-folder>/ascmhl/0001_<roll>_<date>Z.mhl
<destination>/<roll-folder>/ascmhl/ascmhl_chain.xml
```

**Simple**, un fichier caché par roll:

```
<dossier qui contient le roll>/.filmcan/hashlists/<roll>.mhl
```

Pour un roll copié directement sur le disque, ce dossier est la destination elle-même. Avec un rangement par jour, la liste est dans le dossier du jour.

(Les backups faits avant 1.3 utilisaient l'emplacement `.filmcan/hashlists/` pour tous les styles;
la reprise lit toujours ceux-ci une fois.)

---

## Une carte qui a déjà un historique ASC MHL

Certaines cartes portent déjà leur propre dossier `ascmhl/` à la racine, écrit par la caméra ou un autre outil. FilmCan ne copie jamais ce dossier comme un média. Il le lit avec des contrôles stricts et, quand il le peut, **poursuit** cet historique à la destination : les générations de la carte sont copiées telles quelles dans le dossier `ascmhl/` de chaque roll, et la liste propre à FilmCan prend le numéro suivant, si bien que la chaîne montre l'historique de la carte puis le vôtre.

FilmCan ne poursuit l'historique que si tout ceci est vrai :

- Le style de liste de hash est **ASC MHL**.
- La carte garde son propre dossier à la destination, avec ses dossiers tels quels (**Copy folder contents only** est désactivé).
- Chaque fichier listé par l'historique de la carte est dans la sauvegarde et a une somme de contrôle.
- La destination n'a pas encore d'historique, ou poursuit déjà celui-ci.
- À la fin, chaque somme de contrôle enregistrée par la carte correspond à ce que FilmCan a lu.

Si FilmCan ne peut pas le poursuivre, la sauvegarde continue normalement et vérifie tout. Un avertissement explique pourquoi (« the card's own ASC MHL history (its ascmhl folder) was not continued »), l'historique de la destination commence par la liste propre à FilmCan, et l'historique de la carte est conservé dans `.filmcan/card-ascmhl-refused/` du roll (sauf si la sauvegarde a échoué).

Si la carte enregistre une somme de contrôle différente de ce que FilmCan a lu, ce n'est pas un avertissement mais une **alerte rouge** : sur la carte de destination (et la ligne Quick Copy), dans le rapport PDF, dans le journal de copie, et toujours dans les notifications. Considérez cette carte comme suspecte.

Lors d'une exécution ultérieure, FilmCan ne se fie qu'aux générations qu'il a écrites lui-même, jamais à celles de la carte ni d'un autre outil.

---

## Vérifier ultérieurement

1. Ouvrez **Transfer History** (cliquez sur l'icône **clock**)
2. Faites un clic droit sur un transfert
3. Choisissez **Check data**

FilmCan compare les fichiers contre les haches sauvegardées.

Si un transfert est annulé ou échoue, ou si la liste de hash ne peut pas être écrite, la liste peut ne pas être sauvegardée.

---

## Connexes

- [Copy Engines](./copy-engines.md)
- [Transfer History](./transfer-history.md)
- [Options](./options.md)

<!-- lang:de -->
# Hash-Listen

Prüfsummendateien, um eine Kopie später zu prüfen. FilmCan schreibt bei jedem Backup eine, egal welcher Verification-Modus gewählt ist. Mit **Verification Off** sind die Dateien als nie geprüft markiert: Eine Liste allein beweist nicht, dass die Kopie gut ist.

---

## Einschränkungen

- Hash-Listen werden lokal auf dem Zieldatenträger gespeichert.
- Wenn das Ziel nicht verfügbar ist, kann die Hash-Liste nicht erneut überprüft werden.

---

## Style: ASC MHL vs Simple

**Movie settings › Logs & Reports › Checksum list format** wählt das Manifestformat:

| Style | Was es schreibt | Für |
|-------|----------------|-----|
| **ASC MHL** (Standard) | Sichtbarer `ascmhl/`-Ordner: ein Manifest pro Generation + `ascmhl_chain.xml` (C4-Handhabungskette) | Lieferqualität, Netflix-konform |
| **Simple (verborgen)** | Eine verborgene Datei `.filmcan/hashlists/<roll>.mhl` pro Roll, im Ordner, der den Roll enthält, keine Kette | Benutzer, die nur Verifizierung wünschen, sauberes Ziel |

Resume-Skip und Verifizierung verhalten sich sowieso gleich. Ein Film mit den **Netflix Ingest**-Ordnern
erzwingt immer ASC MHL (die Auswahl ist gesperrt).

---

## Format (ASC MHL)

FilmCan schreibt ein spezifikationskonformes **ASC MHL v2.0**-Manifest pro roll (xxHash128 /
xxh3-128 Datei-Hashes) plus einen `ascmhl_chain.xml`-Index, der jede Generation nach
seinem **C4**-Hash aufzeichnet, eine Handhabungskette, die von den Reference ASC MHL-Tools akzeptiert wird.

```xml
<hashlist version="2.0" xmlns="urn:ASC:MHL:v2.0">
  <hashes>
    <hash>
      <path size="…">A001C001.mov</path>
      <xxh128 action="original" hashdate="…">…</xxh128>
    </hash>
  </hashes>
</hashlist>
```

---

## Wann generiert

Der xxHash128 jeder Datei wird während des Kopierens berechnet und ins Manifest geschrieben,
wenn die Datei finalisiert wird, unabhängig von der Einstellung **Verification**. Bei `Off` wird danach keine
Datei zurückgelesen: Die Liste vermerkt das, und diese Einträge gelten als nie geprüft. Jeder Backup-Run fügt
eine neue **versiegelte Generation** zur Kette des roll hinzu.

---

## Standort

**ASC MHL**, im `ascmhl/`-Ordner jedes roll (der roll = der Quellwurzelordner am
Ziel):

```
<destination>/<roll-folder>/ascmhl/0001_<roll>_<date>Z.mhl
<destination>/<roll-folder>/ascmhl/ascmhl_chain.xml
```

**Simple**, eine verborgene Datei pro roll:

```
<Ordner, der den Roll enthält>/.filmcan/hashlists/<roll>.mhl
```

Liegt der Roll direkt auf dem Laufwerk, ist dieser Ordner das Ziel selbst. Bei Ablage nach Tagen liegt die Liste im Ordner des Tages.

(Backups, die vor 1.3 erstellt wurden, verwendeten den Speicherort `.filmcan/hashlists/` für alle Styles;
Resume liest diese immer noch einmal.)

---

## Eine Karte, die schon eine ASC-MHL-Historie hat

Manche Karten tragen im Stammordner bereits einen eigenen Ordner `ascmhl/`, geschrieben von der Kamera oder einem anderen Werkzeug. FilmCan kopiert diesen Ordner nie als Medium. Es liest ihn mit strengen Prüfungen und **setzt** diese Historie am Ziel **fort**, wenn es kann: Die Generationen der Karte werden unverändert in den Ordner `ascmhl/` jedes Rolls kopiert, und FilmCans eigene Liste bekommt die nächste Nummer, sodass die Kette erst die Historie der Karte zeigt und dann Ihre.

FilmCan setzt die Historie nur fort, wenn alles Folgende zutrifft:

- Der Hash-Listen-Stil ist **ASC MHL**.
- Die Karte behält am Ziel ihren eigenen Ordner mit unveränderter Ordnerstruktur (**Copy folder contents only** ist aus).
- Jede Datei, die die Historie der Karte aufführt, ist im Backup und hat eine Prüfsumme.
- Das Ziel hat noch keine Historie oder setzt diese bereits fort.
- Am Ende stimmt jede von der Karte aufgezeichnete Prüfsumme mit dem überein, was FilmCan gelesen hat.

Kann FilmCan sie nicht fortsetzen, läuft die Sicherung normal weiter und verifiziert alles. Eine Warnung nennt den Grund („the card's own ASC MHL history (its ascmhl folder) was not continued“), die Historie des Ziels beginnt mit FilmCans eigener Liste, und die Historie der Karte bleibt unter `.filmcan/card-ascmhl-refused/` des Rolls erhalten (außer die Sicherung ist fehlgeschlagen).

Zeichnet die Karte eine Prüfsumme auf, die von dem abweicht, was FilmCan gelesen hat, ist das keine Warnung, sondern ein **roter Alarm**: auf der Zielkarte (und der Quick-Copy-Zeile), im PDF-Bericht, im Kopierprotokoll und immer in den Benachrichtigungen. Behandeln Sie diese Karte als verdächtig.

Bei einem späteren Durchlauf vertraut FilmCan nur den Generationen, die es selbst geschrieben hat, nie denen der Karte oder eines anderen Werkzeugs.

---

## Später verifizieren

1. Öffnen Sie **Transfer History** (klicken Sie auf das **clock**-Symbol)
2. Klicken Sie mit der rechten Maustaste auf eine Übertragung
3. Wählen Sie **Check data**

FilmCan vergleicht Dateien gegen die gespeicherten Hashes.

Wenn eine Übertragung abgebrochen oder fehlgeschlagen ist oder die Hash-Liste nicht geschrieben werden kann, wird die Liste möglicherweise nicht gespeichert.

---

## Verwandte

- [Copy Engines](./copy-engines.md)
- [Transfer History](./transfer-history.md)
- [Options](./options.md)

<!-- lang:es -->
# Listas de hash

Archivos de checksums para comprobar una copia más tarde. FilmCan escribe uno en cada copia, sea cual sea el modo de Verification. Con **Verification Off**, los archivos quedan marcados como nunca comprobados: tener una lista no prueba que la copia sea buena.

---

## Limitaciones

- Las listas de hash se almacenan localmente en la unidad de destino.
- Si el destino no está disponible, no se puede reverificar la lista de hash.

---

## Estilo: ASC MHL vs Simple

**Movie settings › Logs & Reports › Checksum list format** elige el formato del manifiesto:

| Estilo | Lo que escribe | Para |
|--------|----------------|-----|
| **ASC MHL** (predeterminado) | Carpeta visible `ascmhl/`: un manifiesto por generación + `ascmhl_chain.xml` (cadena de custodia C4) | Calidad de entrega, conforme con Netflix |
| **Simple (oculto)** | Un archivo oculto `.filmcan/hashlists/<roll>.mhl` por roll, en la carpeta que contiene el roll, sin cadena | Usuarios que solo desean verificación, destino limpio |

El skip de reanudación y la verificación se comportan igual de todas formas. Una película con las carpetas **Netflix Ingest**
siempre fuerza ASC MHL (el selector está bloqueado).

---

## Formato (ASC MHL)

FilmCan escribe un manifiesto **ASC MHL v2.0** conforme a las especificaciones por roll (xxHash128 /
hashes de archivo xxh3-128), más un índice `ascmhl_chain.xml` que registra cada generación por
su hash **C4**, una cadena de custodia aceptada por las herramientas de referencia de ASC MHL.

```xml
<hashlist version="2.0" xmlns="urn:ASC:MHL:v2.0">
  <hashes>
    <hash>
      <path size="…">A001C001.mov</path>
      <xxh128 action="original" hashdate="…">…</xxh128>
    </hash>
  </hashes>
</hashlist>
```

---

## Cuándo se genera

El xxHash128 de cada archivo se calcula durante la copia y se escribe en el manifiesto
a medida que el archivo se finaliza, sea cual sea el ajuste de **Verification**. Con `Off`, ningún archivo se
relee después: la lista lo indica, y esas entradas cuentan como nunca comprobadas. Cada ejecución de backup agrega
una nueva **generación sellada** a la cadena del roll.

---

## Ubicación

**ASC MHL**, en la carpeta `ascmhl/` de cada roll (el roll = la carpeta raíz de origen en
el destino):

```
<destination>/<roll-folder>/ascmhl/0001_<roll>_<date>Z.mhl
<destination>/<roll-folder>/ascmhl/ascmhl_chain.xml
```

**Simple**, un archivo oculto por roll:

```
<carpeta que contiene el roll>/.filmcan/hashlists/<roll>.mhl
```

Si el roll se copia directamente en el disco, esa carpeta es el propio destino. Si se ordena por día, la lista está en la carpeta del día.

(Los backups creados antes de 1.3 usaban la ubicación `.filmcan/hashlists/` para todos los estilos;
la reanudación aún lee esos una vez.)

---

## Una tarjeta que ya tiene historial ASC MHL

Algunas tarjetas ya traen su propia carpeta `ascmhl/` en la raíz, escrita por la cámara u otra herramienta. FilmCan nunca copia esa carpeta como medio. La lee con comprobaciones estrictas y, cuando puede, **continúa** ese historial en el destino: las generaciones de la tarjeta se copian sin cambios en la carpeta `ascmhl/` de cada roll, y la lista propia de FilmCan toma el número siguiente, de modo que la cadena muestra primero el historial de la tarjeta y luego el suyo.

FilmCan solo continúa el historial cuando se cumple todo esto:

- El estilo de lista de hash es **ASC MHL**.
- La tarjeta conserva su propia carpeta en el destino, con sus carpetas tal cual (**Copy folder contents only** está desactivado).
- Cada archivo que lista el historial de la tarjeta está en el respaldo y tiene suma de comprobación.
- El destino aún no tiene historial, o ya continúa este.
- Al final, cada suma de comprobación que registró la tarjeta coincide con lo que FilmCan leyó.

Si FilmCan no puede continuarlo, el respaldo sigue como siempre y verifica todo. Una advertencia explica el motivo («the card's own ASC MHL history (its ascmhl folder) was not continued»), el historial del destino empieza con la lista propia de FilmCan, y el historial de la tarjeta se conserva en `.filmcan/card-ascmhl-refused/` del roll (salvo que el respaldo haya fallado).

Si la tarjeta registra una suma de comprobación distinta de la que FilmCan leyó, no es una advertencia sino una **alerta roja**: en la tarjeta de destino (y la fila de Quick Copy), en el informe PDF, en el registro de copia y siempre en las notificaciones. Trate esa tarjeta como sospechosa.

En una ejecución posterior, FilmCan solo se fía de las generaciones que escribió él mismo, nunca de las de la tarjeta ni las de otra herramienta.

---

## Verificar más tarde

1. Abra **Transfer History** (haga clic en el icono **clock**)
2. Haga clic con el botón derecho en una transferencia
3. Elija **Check data**

FilmCan compara archivos contra los hashes guardados.

Si una transferencia se cancela o falla, o si la lista de hash no se puede escribir, es posible que la lista no se guarde.

---

## Relacionado

- [Copy Engines](./copy-engines.md)
- [Transfer History](./transfer-history.md)
- [Options](./options.md)
