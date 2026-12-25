<!-- lang:en -->
# Starting a movie from another

A movie is the only kind of settings. There are no presets: to reuse settings, start a new movie from an old one, from the built-in Netflix Ingest model, or from a settings file. A new movie always gets its own copy; changing one movie never changes another.

---

## The "+" button

Click **+** in the tab bar (or **File › New Movie…**, ⌘N). A small window asks what to start from:

- **Blank movie**: the usual first-run settings.
- **Netflix Ingest**: a blank movie with the Netflix Ingest folder settings (`Reports` log folder included).
- **Same settings as** a movie you pick, newest first: copies that movie's settings only. Never its shoot: roll numbering, day, episode, history, catalog, sealed cards, card names, drives. Unit and camera format are kept.
- **From a settings file…**: opens a `.filmcan-movie` file and creates a new movie from it.

Closing the window creates nothing.

## Settings files

**Export Settings…** (right-click a movie tab) saves `‹Movie name›.filmcan-movie`. Importing it always creates a new movie (a name already taken becomes "‹name› 2"), never overwrites one. A file from a newer FilmCan version that this one cannot read is refused with a message. Old preset files are no longer opened: *Presets no longer exist. Create a movie and export its settings instead.*

**From Finder.** Double-click a `.filmcan-movie` file (FilmCan is its default app) and FilmCan opens its main window and creates a new movie from it, already selected. A file that cannot be read shows **Couldn't create the movie** and nothing is created.

## Netflix Ingest on an existing movie

In **Movie settings › Destinations**, **Start from › Netflix Ingest** replaces the movie's folder and naming settings after a confirmation.

---

## Folder and file templates

Organize files with folder structures, renaming, and duplicate handling. In **Movie settings › Destinations**, edit the folders as a tree, or as text with the variables below.

---

## Example

```
Folder: {date}/{movie}
Rename: {source}_{date}
Duplicates: Add counter
```

Result:
```
20260315/Amélie/A001_20260315/
  A001C001.R3D
  A001C002.R3D
```

---

## Variables

**Source / Destination**  
`{source}`, original source name (file or folder)  
`{sourceParent}`, parent folder name of the source  
`{sourceDriveName}`, drive containing the source  
`{destinationDriveName}`, drive containing the destination  
`{destination}`, destination folder name

**Dates / Time**  
`{date}`, `YYYYMMDD`  
`{time}`, `HHmmss`  
`{datetime}`, `YYYYMMDD-HHmmss`  
`{filecreationdate}`, file creation date (`YYYYMMDD`)  
`{filemodifieddate}`, file modified date (`YYYYMMDD`)

**File Info**  
`{filename}`, source filename without extension  
`{ext}`, file extension (includes the dot)

**Movie and shoot**  
`{movie}`, movie name  
`{day}`, shoot day  
`{episode}`, **Episode / Project**  
`{unit}`, **Unit**  
`{cameraFormat}`, **Camera format**

---

## Duplicate Handling

| Option | Behavior |
|--------|----------|
| **Skip** | Keep existing file |
| **Overwrite** | Replace existing file |
| **Add counter** | Add suffix like `_001` |
| **Ask each time** | Shows the list before the copy and asks file by file; **Apply to all** answers the rest |

**Note:** A file FilmCan already copied and listed is not a duplicate: a re-run skips it without asking. See [Hash Lists](./hash-lists.md).

A copy that was changed on the backup drive (a corrected file, for example) and no longer has the length of the clip on the card is treated as a duplicate: your duplicate setting decides. Only a cut-off copy is copied again without asking. **Force re-copy** replaces a changed copy, and so does **Re-verify on resume** when its length is the same: it looks like a damaged copy.

---

## Custom Date

Shooting past midnight? Set a fixed date with [Custom date in names](./smart-date.md), and turn it off again when the shoot day is over.

---

## Related

- [Smart Date](./smart-date.md)
- [Options](./options.md)

<!-- lang:fr -->
# Démarrer un film à partir d'un autre

Un film est le seul type de réglages. Il n'y a plus de présets : pour réutiliser des réglages, créez un film à partir d'un ancien, du modèle Netflix Ingest intégré, ou d'un fichier de réglages. Un nouveau film reçoit toujours sa propre copie ; modifier un film ne change jamais un autre.

---

## Le bouton « + »

Cliquez sur **+** (ou **File › New Movie…**, ⌘N). Une petite fenêtre demande à partir de quoi :

- **Blank movie** : les réglages habituels du premier lancement.
- **Netflix Ingest** : un film vierge avec les réglages de dossiers Netflix Ingest (dossier de journal `Reports` compris).
- **Same settings as** suivi d'un film au choix, le plus récent d'abord : copie les réglages seulement, jamais le tournage (numérotation des rolls, jour, épisode, historique, catalogue, cartes scellées, noms de cartes, disques). Unité et format caméra sont gardés.
- **From a settings file…** : ouvre un fichier `.filmcan-movie`.

Fermer la fenêtre ne crée rien.

## Fichiers de réglages

**Export Settings…** (clic droit sur l'onglet d'un film) enregistre `‹Nom du film›.filmcan-movie`. L'import crée toujours un nouveau film (« ‹nom› 2 » si le nom est pris), sans jamais écraser. Les anciens fichiers de présets ne s'ouvrent plus : *Presets no longer exist. Create a movie and export its settings instead.*

**Depuis le Finder.** Double-cliquez sur un fichier `.filmcan-movie` (FilmCan en est l'application par défaut) : FilmCan ouvre sa fenêtre principale et crée un nouveau film à partir de ce fichier, déjà sélectionné. Un fichier illisible affiche **Couldn't create the movie** et rien n'est créé.

## Netflix Ingest sur un film existant

Dans **Movie settings › Destinations**, **Start from › Netflix Ingest** remplace les réglages de dossiers et de noms du film après confirmation.

---

## Modèles de dossiers et de fichiers

Organisez les fichiers avec des structures de dossiers, renommage et gestion des doublons. Dans **Movie settings › Destinations**, modifiez les dossiers sous forme d'arbre, ou en texte avec les variables ci-dessous.

---

## Exemple

```
Folder: {date}/{movie}
Rename: {source}_{date}
Duplicates: Add counter
```

Résultat:
```
20260315/Amélie/A001_20260315/
  A001C001.R3D
  A001C002.R3D
```

---

## Variables

**Source / Destination**  
`{source}`, nom d'origine original (fichier ou dossier)  
`{sourceParent}`, nom du dossier parent de la source  
`{sourceDriveName}`, disque contenant la source  
`{destinationDriveName}`, disque contenant la destination  
`{destination}`, nom du dossier de destination

**Dates / Heure**  
`{date}`, `YYYYMMDD`  
`{time}`, `HHmmss`  
`{datetime}`, `YYYYMMDD-HHmmss`  
`{filecreationdate}`, date de création du fichier (`YYYYMMDD`)  
`{filemodifieddate}`, date de modification du fichier (`YYYYMMDD`)

**Infos fichier**  
`{filename}`, nom du fichier source sans extension  
`{ext}`, extension du fichier (inclut le point)

**Film et tournage**  
`{movie}`, nom du film  
`{day}`, jour de tournage  
`{episode}`, **Episode / Project**  
`{unit}`, **Unit**  
`{cameraFormat}`, **Camera format**

---

## Gestion des doublons

| Option | Comportement |
|--------|----------|
| **Skip** | Garder le fichier existant |
| **Overwrite** | Remplacer le fichier existant |
| **Add counter** | Ajouter un suffixe comme `_001` |
| **Ask each time** | Montre la liste avant la copie et demande fichier par fichier ; **Apply to all** répond pour le reste |

**Note :** un fichier déjà copié et listé par FilmCan n'est pas un doublon : une relance le saute sans poser de question. Voir [Listes de hachage](./hash-lists.md).

Une copie modifiée sur le disque de sauvegarde (un fichier corrigé, par exemple) et qui n’a plus la longueur du clip de la carte est traitée comme un doublon : votre réglage des doublons décide. Seule une copie tronquée est recopiée sans question. **Force re-copy** remplace une copie modifiée, et **Re-verify on resume** aussi quand sa longueur est la même : elle ressemble à une copie abîmée.

---

## Date personnalisée

Vous tournez après minuit? Fixez une date avec [Custom date in names](./smart-date.md), et coupez-la une fois la journée de tournage finie.

---

## Connexes

- [Smart Date](./smart-date.md)
- [Options](./options.md)

<!-- lang:de -->
# Einen Film aus einem anderen starten

Ein Film ist die einzige Art von Einstellungen. Presets gibt es nicht mehr: Um Einstellungen wiederzuverwenden, starten Sie einen neuen Film aus einem alten, aus dem eingebauten Netflix-Ingest-Modell oder aus einer Einstellungsdatei. Ein neuer Film erhält immer seine eigene Kopie; die Änderung eines Films ändert nie einen anderen.

---

## Die Schaltfläche "+"

Klicken Sie auf **+** (oder **File › New Movie…**, ⌘N). Ein kleines Fenster fragt, womit der Film beginnen soll:

- **Blank movie**: die üblichen Einstellungen des ersten Starts.
- **Netflix Ingest**: ein leerer Film mit den Netflix-Ingest-Ordnereinstellungen (inklusive Log-Ordner `Reports`).
- **Same settings as** mit einem Film Ihrer Wahl, neueste zuerst: kopiert nur die Einstellungen, nie den Dreh (Roll-Nummerierung, Tag, Episode, Verlauf, Katalog, versiegelte Karten, Kartennamen, Laufwerke). Unit und Kameraformat bleiben.
- **From a settings file…**: öffnet eine `.filmcan-movie`-Datei.

Schließen des Fensters legt nichts an.

## Einstellungsdateien

**Export Settings…** (Rechtsklick auf den Film-Tab) speichert `‹Filmname›.filmcan-movie`. Der Import legt immer einen neuen Film an („‹Name› 2", wenn der Name vergeben ist) und überschreibt nie. Alte Preset-Dateien werden nicht mehr geöffnet: *Presets no longer exist. Create a movie and export its settings instead.*

**Aus dem Finder.** Doppelklicken Sie eine `.filmcan-movie`-Datei (FilmCan ist ihre Standard-App): FilmCan öffnet sein Hauptfenster und legt daraus einen neuen Film an, bereits ausgewählt. Eine nicht lesbare Datei zeigt **Couldn't create the movie**, und es wird nichts angelegt.

## Netflix Ingest für einen vorhandenen Film

In **Movie settings › Destinations** ersetzt **Start from › Netflix Ingest** nach einer Bestätigung die Ordner- und Namenseinstellungen des Films.

---

## Ordner- und Dateivorlagen

Organisieren Sie Dateien mit Ordnerstrukturen, Umbenennung und Duplikatbehandlung. Unter **Movie settings › Destinations** bearbeiten Sie die Ordner als Baum oder als Text mit den Variablen unten.

---

## Beispiel

```
Folder: {date}/{movie}
Rename: {source}_{date}
Duplicates: Add counter
```

Ergebnis:
```
20260315/Amélie/A001_20260315/
  A001C001.R3D
  A001C002.R3D
```

---

## Variablen

**Quelle / Ziel**  
`{source}`, Original-Quellname (Datei oder Ordner)  
`{sourceParent}`, Name des übergeordneten Ordners der Quelle  
`{sourceDriveName}`, Laufwerk mit der Quelle  
`{destinationDriveName}`, Laufwerk mit dem Ziel  
`{destination}`, Name des Zielordners

**Daten / Zeit**  
`{date}`, `YYYYMMDD`  
`{time}`, `HHmmss`  
`{datetime}`, `YYYYMMDD-HHmmss`  
`{filecreationdate}`, Dateierstellungsdatum (`YYYYMMDD`)  
`{filemodifieddate}`, Dateiänderungsdatum (`YYYYMMDD`)

**Dateiinfo**  
`{filename}`, Quelldateiname ohne Erweiterung  
`{ext}`, Dateierweiterung (enthält den Punkt)

**Film und Dreh**  
`{movie}`, Name des Films  
`{day}`, Drehtag  
`{episode}`, **Episode / Project**  
`{unit}`, **Unit**  
`{cameraFormat}`, **Camera format**

---

## Duplikatbehandlung

| Option | Verhalten |
|--------|----------|
| **Skip** | Vorhandene Datei beibehalten |
| **Overwrite** | Vorhandene Datei ersetzen |
| **Add counter** | Suffix wie `_001` hinzufügen |
| **Ask each time** | Zeigt vor dem Kopieren die Liste und fragt Datei für Datei; **Apply to all** beantwortet den Rest |

**Hinweis:** Eine Datei, die FilmCan bereits kopiert und gelistet hat, ist kein Duplikat: Ein neuer Lauf überspringt sie ohne Rückfrage. Siehe [Hash-Listen](./hash-lists.md).

Eine Kopie, die auf dem Sicherungslaufwerk geändert wurde (zum Beispiel eine korrigierte Datei), und nicht mehr so lang ist wie der Clip auf der Karte, gilt als Duplikat: Ihre Duplikat-Einstellung entscheidet. Nur eine abgeschnittene Kopie wird ohne Rückfrage neu kopiert. **Force re-copy** ersetzt eine geänderte Kopie, **Re-verify on resume** ebenso, wenn ihre Länge gleich ist: Sie sieht wie eine beschädigte Kopie aus.

---

## Festes Datum

Drehen Sie nach Mitternacht? Legen Sie mit [Custom date in names](./smart-date.md) ein festes Datum fest und schalten Sie es nach dem Drehtag wieder aus.

---

## Verwandte

- [Smart Date](./smart-date.md)
- [Options](./options.md)

<!-- lang:es -->
# Empezar una película desde otra

Una película es el único tipo de ajustes. Ya no hay presets: para reutilizar ajustes, cree una película nueva a partir de una antigua, del modelo Netflix Ingest incluido o de un archivo de ajustes. Una película nueva recibe siempre su propia copia; cambiar una película nunca cambia otra.

---

## El botón "+"

Haga clic en **+** (o **File › New Movie…**, ⌘N). Una ventana pequeña pregunta con qué empezar:

- **Blank movie**: los ajustes habituales del primer inicio.
- **Netflix Ingest**: una película en blanco con los ajustes de carpetas de Netflix Ingest (carpeta de registro `Reports` incluida).
- **Same settings as** con una película a elegir, la más reciente primero: copia solo los ajustes, nunca el rodaje (numeración de rolls, día, episodio, historial, catálogo, tarjetas selladas, nombres de tarjeta, unidades). Se mantienen la unidad y el formato de cámara.
- **From a settings file…**: abre un archivo `.filmcan-movie`.

Cerrar la ventana no crea nada.

## Archivos de ajustes

**Export Settings…** (clic derecho en la pestaña de una película) guarda `‹Nombre›.filmcan-movie`. Importarlo siempre crea una película nueva («‹nombre› 2» si el nombre está tomado) y nunca sobrescribe. Los archivos de presets antiguos ya no se abren: *Presets no longer exist. Create a movie and export its settings instead.*

**Desde el Finder.** Haga doble clic en un archivo `.filmcan-movie` (FilmCan es su aplicación predeterminada): FilmCan abre su ventana principal y crea una película nueva a partir de él, ya seleccionada. Un archivo ilegible muestra **Couldn't create the movie** y no se crea nada.

## Netflix Ingest en una película existente

En **Movie settings › Destinations**, **Start from › Netflix Ingest** reemplaza los ajustes de carpetas y nombres de la película tras una confirmación.

---

## Plantillas de carpetas y archivos

Organice archivos con estructuras de carpetas, cambio de nombre y manejo de duplicados. En **Movie settings › Destinations**, edite las carpetas como árbol, o como texto con las variables de abajo.

---

## Ejemplo

```
Folder: {date}/{movie}
Rename: {source}_{date}
Duplicates: Add counter
```

Resultado:
```
20260315/Amélie/A001_20260315/
  A001C001.R3D
  A001C002.R3D
```

---

## Variables

**Origen / Destino**  
`{source}`, nombre de origen original (archivo o carpeta)  
`{sourceParent}`, nombre de carpeta padre del origen  
`{sourceDriveName}`, unidad que contiene el origen  
`{destinationDriveName}`, unidad que contiene el destino  
`{destination}`, nombre de carpeta de destino

**Fechas / Hora**  
`{date}`, `YYYYMMDD`  
`{time}`, `HHmmss`  
`{datetime}`, `YYYYMMDD-HHmmss`  
`{filecreationdate}`, fecha de creación del archivo (`YYYYMMDD`)  
`{filemodifieddate}`, fecha de modificación del archivo (`YYYYMMDD`)

**Información de archivo**  
`{filename}`, nombre de archivo de origen sin extensión  
`{ext}`, extensión de archivo (incluye el punto)

**Película y rodaje**  
`{movie}`, nombre de la película  
`{day}`, día de rodaje  
`{episode}`, **Episode / Project**  
`{unit}`, **Unit**  
`{cameraFormat}`, **Camera format**

---

## Manejo de duplicados

| Opción | Comportamiento |
|--------|----------|
| **Skip** | Mantener archivo existente |
| **Overwrite** | Reemplazar archivo existente |
| **Add counter** | Agregar sufijo como `_001` |
| **Ask each time** | Muestra la lista antes de copiar y pregunta archivo por archivo; **Apply to all** responde al resto |

**Nota:** Un archivo que FilmCan ya copió y anotó no es un duplicado: una nueva ejecución lo omite sin preguntar. Ver [Listas de hash](./hash-lists.md).

Una copia modificada en el disco de respaldo (un archivo corregido, por ejemplo) y que ya no tiene la longitud del clip de la tarjeta se trata como duplicado: decide su ajuste de duplicados. Solo una copia cortada se vuelve a copiar sin preguntar. **Force re-copy** reemplaza una copia modificada, y **Re-verify on resume** también cuando su longitud es la misma: parece una copia dañada.

---

## Fecha personalizada

¿Está fotografiando después de la medianoche? Fije una fecha con [Custom date in names](./smart-date.md) y desactívela cuando termine la jornada de rodaje.

---

## Relacionado

- [Smart Date](./smart-date.md)
- [Options](./options.md)
