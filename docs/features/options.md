<!-- lang:en -->
# Options

Click the sliders icon at the top right: the **Movie settings** panel opens, with four groups (**Copy & Verify**, **Source**, **Destinations**, **Logs & Reports**). Click a group's title to open or close it.

There are no presets: every movie owns its settings. To take one movie's settings to another Mac, right-click the movie's tab › **Export Settings…**. See [Starting a movie from another](./destination-presets.md).

> The copy-engine picker was removed in 1.2.0, the FilmCan Engine handles every
> backup. See [Copy Engines](./copy-engines.md).

---

## Copy & Verify

See [Copy Engines](./copy-engines.md) for engine behavior.

- **Verification**: `Off`, `Fast`, or `Paranoid`. Default for new projects is
  `Fast`. See [Copy Engines](./copy-engines.md#verification-modes).
- **Re-verify on resume**: before skipping a file that is already backed up, reads it again on the card and on every drive, and compares both with the checksum list. A damaged copy is copied again. Off by default.
- **Force re-copy**: re-copies every file even if it's already backed up
  (disables resume skip). Off by default.
- **If a file already exists**: `Skip`, `Overwrite`, `Add counter`, `Ask each time`. See [Duplicate Handling](./destination-presets.md#duplicate-handling).
- **Counter style**: shown only when **If a file already exists** is `Add counter`.
- **Copy mode**: how multiple destinations are written:
  - `Automatic` *(default)*: parallel for SSDs / distinct drives, sequential for a network destination or two destinations on the same physical volume.
  - `All destinations at once`: read the source once, write everywhere together.
  - `One destination at a time`: copy each destination fully before the next (re-reads the source per destination).

---

## Source

See [Source Selection](./source-selection.md) for patterns and auto-detect details.

- **Recognize cards by content**, checkbox.
- **Add camera drives by name** and **Add sound drives by name**, each with its list of names.
- **Copy only today's sound folder**, checkbox.
- **Copy folder contents only**, copies the contents of a source folder without the top-level folder.
- **Copy-only patterns (optional)**. No effect when Include patterns are set.
- **Include patterns (optional)**.
- **Exclude patterns (optional)**.

---

## Destinations

See [Folder and file templates](./destination-presets.md#folder-and-file-templates) for templates and variables.

- **Auto-detect destinations**, toggle.
- **Drive and folder names to detect**, shown when **Auto-detect destinations** is on.
- **Start from**, menu: One day, Several days, Netflix Ingest, Free. It shows the layout in use, or `Custom`.
- **Folder layout**, toggle. Edit the folders as a tree, or as text.
- **Rename only patterns (optional)**, shown when **Rename files** is on.
- **Rename files**, toggle + template field.
- **Naming**: **Shoot day**, **Number rolls automatically**, **Advance the shoot day automatically**. See [Roll Numbering](./roll-numbering.md). **Episode / Project**, **Unit** and **Camera format** fill the matching words of the folder layout.
- **Custom date in names**, toggle + date picker. See [Smart Date](./smart-date.md).

---

## Logs

- **Create log file**, toggle.
- **Log location**, `With backup` or `Custom folder` (when **Create log file** is on).
- **Custom log folder**, shown when **Log location** is `Custom folder`.
- **Log file name**, shown when **Create log file** is on.
- **PDF report with thumbnails**, checkbox. See [Backup Report](./backup-report.md).
- **Checksum list format**, `ASC MHL` or `Simple`. See [Hash Lists](./hash-lists.md).

---

## Move everything to another Mac

1. On the old Mac, open **Settings › General** and click **Export…**. Tick the movies to take.
2. Copy the file to the new Mac, then click **Import…** in the same place.

The movies go with their history and their roll numbers. The Catalog and the PDF reports do not.

A movie already on the new Mac is marked **Already here**. Importing it replaces its settings, cards and drives: untick it to keep them.

To take only one movie's settings, use **Export Settings…** (see [Starting a movie from another](./destination-presets.md)).

---

## Verification & integrity

- **Verification** mode (Off / Fast / Paranoid) is in **Copy & Verify** above.
- **xxHash128** is the checksum algorithm; hash lists are written per source
  root. See [Hash Lists](./hash-lists.md).
- Resume skip and **Force re-copy** are covered in [Copy Engines](./copy-engines.md#resume-re-running-skips-whats-already-there).

> The rsync-only **Transfer refinements** tab was removed in 1.2.0 along with the
> rsync engine.

<!-- lang:fr -->
# Options

Cliquez sur l'icône de curseurs en haut à droite : le panneau **Movie settings** s'ouvre, avec quatre groupes (**Copy & Verify**, **Source**, **Destinations**, **Logs & Reports**). Cliquez sur le titre d'un groupe pour l'ouvrir ou le fermer.

Il n'y a plus de présets : chaque film a ses propres réglages. Pour emporter ceux d'un film sur un autre Mac, clic droit sur l'onglet du film › **Export Settings…**. Voir [Démarrer un film à partir d'un autre](./destination-presets.md).

> Le sélecteur de moteur de copie a été supprimé dans la version 1.2.0, le moteur FilmCan gère chaque
> backup. Voir [Copy Engines](./copy-engines.md).

---

## Copy & Verify

Voir [Copy Engines](./copy-engines.md) pour le comportement du moteur.

- **Verification** : `Off`, `Fast` ou `Paranoid`. La valeur par défaut pour les nouveaux projets est
  `Fast`. Voir [Copy Engines](./copy-engines.md#modes-de-verification).
- **Re-verify on resume** : avant de sauter un fichier déjà sauvegardé, le relit sur la carte et sur chaque disque, et compare les deux à la checksum list. Une copie abîmée est recopiée. Désactivé par défaut.
- **Force re-copy** : copie à nouveau chaque fichier même s'il a déjà été sauvegardé
  (désactive la reprise du saut). Désactivé par défaut.
- **If a file already exists** : `Skip`, `Overwrite`, `Add counter`, `Ask each time`. Voir [Gestion des doublons](./destination-presets.md#gestion-des-doublons).
- **Counter style** : affiché uniquement lorsque **If a file already exists** est `Add counter`.
- **Copy mode** : comment plusieurs destinations sont écrites :
  - `Automatic` *(par défaut)* : parallèle pour les disques SSD/disques distincts, séquentiel pour une destination réseau ou deux destinations sur le même volume physique.
  - `All destinations at once` : lire la source une fois, écrire partout ensemble.
  - `One destination at a time` : copier chaque destination complètement avant la suivante (relit la source par destination).

---

## Source

Voir [Source Selection](./source-selection.md) pour les modèles et les détails de la détection automatique.

- **Recognize cards by content**, case à cocher.
- **Add camera drives by name** et **Add sound drives by name**, chacun avec sa liste de noms.
- **Copy only today's sound folder**, case à cocher.
- **Copy folder contents only**, copie le contenu d'un dossier source sans le dossier de niveau supérieur.
- **Copy-only patterns (optional)**. Sans effet quand des « Include patterns » sont définis.
- **Include patterns (optional)**.
- **Exclude patterns (optional)**.

---

## Destinations

Voir [Modèles de dossiers et de fichiers](./destination-presets.md#modeles-de-dossiers-et-de-fichiers) pour les modèles et les variables.

- **Auto-detect destinations**, bascule.
- **Drive and folder names to detect**, affiché lorsque **Auto-detect destinations** est activé.
- **Start from**, menu : One day, Several days, Netflix Ingest, Free. Il affiche le modèle utilisé, ou `Custom`.
- **Folder layout**, bascule. Modifiez les dossiers sous forme d'arbre, ou en texte.
- **Rename only patterns (optional)**, affiché lorsque **Rename files** est activé.
- **Rename files**, bascule + champ de modèle.
- **Naming** : **Shoot day**, **Number rolls automatically**, **Advance the shoot day automatically**. Voir [Numérotation des rolls](./roll-numbering.md). **Episode / Project**, **Unit** et **Camera format** remplissent les mots correspondants du modèle de dossiers.
- **Custom date in names**, bascule + sélecteur de date. Voir [Smart Date](./smart-date.md).

---

## Journaux

- **Create log file**, bascule.
- **Log location**, `With backup` ou `Custom folder` (lorsque **Create log file** est activé).
- **Custom log folder**, affiché lorsque **Log location** est `Custom folder`.
- **Log file name**, affiché lorsque **Create log file** est activé.
- **PDF report with thumbnails**, case à cocher. Voir [Rapport de sauvegarde](./backup-report.md).
- **Checksum list format**, `ASC MHL` ou `Simple`. Voir [Hash Lists](./hash-lists.md).

---

## Tout passer sur un autre Mac

1. Sur l'ancien Mac, ouvrez **Settings › General** et cliquez sur **Export…**. Cochez les films à emporter.
2. Copiez le fichier sur le nouveau Mac, puis cliquez sur **Import…** au même endroit.

Les films partent avec leur historique et leur numérotation de rolls. Le Catalog et les rapports PDF ne suivent pas.

Un film déjà présent sur le nouveau Mac est marqué **Already here**. L'importer remplace ses réglages, ses cartes et ses disques : décochez-le pour les garder.

Pour n'emporter que les réglages d'un film, utilisez **Export Settings…** (voir [Démarrer un film à partir d'un autre](./destination-presets.md)).

---

## Vérification et intégrité

- Le mode **Verification** (Off/Fast/Paranoid) se trouve dans **Copy & Verify** ci-dessus.
- **xxHash128** est l'algorithme de somme de contrôle; les listes de hachage sont écrites par racine de source.
  Voir [Hash Lists](./hash-lists.md).
- La reprise du saut et **Force re-copy** sont couvertes dans [Copy Engines](./copy-engines.md#reprise-reexecution-ignore-ce-qui-existe-deja).

> L'onglet **Transfer refinements** uniquement pour rsync a été supprimé dans la version 1.2.0 avec le
> moteur rsync.

<!-- lang:de -->
# Optionen

Klicken Sie oben rechts auf das Regler-Symbol: Der Bereich **Movie settings** öffnet sich mit vier Gruppen (**Copy & Verify**, **Source**, **Destinations**, **Logs & Reports**). Ein Klick auf den Titel öffnet oder schließt eine Gruppe.

Es gibt keine Presets mehr: Jeder Film hat seine eigenen Einstellungen. Um die eines Films auf einen anderen Mac mitzunehmen: Rechtsklick auf den Film-Tab › **Export Settings…**. Siehe [Einen Film aus einem anderen starten](./destination-presets.md).

> Die Auswahl des Kopier-Engines wurde in Version 1.2.0 entfernt. Das FilmCan Engine verwaltet jeden
> Backup. Siehe [Copy Engines](./copy-engines.md).

---

## Copy & Verify

Siehe [Copy Engines](./copy-engines.md) für das Engine-Verhalten.

- **Verification** : `Off`, `Fast` oder `Paranoid`. Standard für neue Projekte ist
  `Fast`. Siehe [Copy Engines](./copy-engines.md#verifizierungsmodi).
- **Re-verify on resume**: liest eine bereits gesicherte Datei vor dem Überspringen erneut von der Karte und von jedem Laufwerk und vergleicht beide mit der Prüfsummenliste. Eine beschädigte Kopie wird erneut kopiert. Standardmäßig aus.
- **Force re-copy** : kopiert jede Datei erneut, auch wenn sie bereits gesichert ist
  (deaktiviert die Fortsetzen-Übersprung). Standardmäßig deaktiviert.
- **If a file already exists** : `Skip`, `Overwrite`, `Add counter`, `Ask each time`. Siehe [Duplikatbehandlung](./destination-presets.md#duplikatbehandlung).
- **Counter style** : wird nur angezeigt, wenn **If a file already exists** auf `Add counter` eingestellt ist.
- **Copy mode** : wie mehrere Ziele geschrieben werden :
  - `Automatic` *(Standard)* : parallel für SSDs/unterschiedliche Laufwerke, sequenziell für ein Netzwerkziel oder zwei Ziele auf dem gleichen physischen Volume.
  - `All destinations at once` : Quelle einmal lesen, überall gleichzeitig schreiben.
  - `One destination at a time` : jedes Ziel vollständig kopieren, bevor das nächste kopiert wird (liest die Quelle pro Ziel erneut).

---

## Quelle

Siehe [Source Selection](./source-selection.md) für Muster und Details zur Automatischen Erkennung.

- **Recognize cards by content**, Kontrollkästchen.
- **Add camera drives by name** und **Add sound drives by name**, jeweils mit Namensliste.
- **Copy only today's sound folder**, Kontrollkästchen.
- **Copy folder contents only**, kopiert den Inhalt eines Quellordners ohne den übergeordneten Ordner.
- **Copy-only patterns (optional)**. Ohne Wirkung, wenn Include patterns gesetzt sind.
- **Include patterns (optional)**.
- **Exclude patterns (optional)**.

---

## Ziele

Siehe [Ordner- und Dateivorlagen](./destination-presets.md#ordner-und-dateivorlagen) für Vorlagen und Variablen.

- **Auto-detect destinations**, Umschalter.
- **Drive and folder names to detect**, wird angezeigt, wenn **Auto-detect destinations** aktiviert ist.
- **Start from**, Menü: One day, Several days, Netflix Ingest, Free. Es zeigt die verwendete Vorlage oder `Custom`.
- **Folder layout**, Umschalter. Bearbeiten Sie die Ordner als Baum oder als Text.
- **Rename only patterns (optional)**, wird angezeigt, wenn **Rename files** aktiviert ist.
- **Rename files**, Umschalter + Vorlagenfeld.
- **Naming**: **Shoot day**, **Number rolls automatically**, **Advance the shoot day automatically**. Siehe [Roll-Nummerierung](./roll-numbering.md). **Episode / Project**, **Unit** und **Camera format** füllen die entsprechenden Wörter der Ordnervorlage.
- **Custom date in names**, Umschalter + Datumsauswahl. Siehe [Smart Date](./smart-date.md).

---

## Protokolle

- **Create log file**, Umschalter.
- **Log location**, `With backup` oder `Custom folder` (wenn **Create log file** aktiviert ist).
- **Custom log folder**, wird angezeigt, wenn **Log location** auf `Custom folder` eingestellt ist.
- **Log file name**, wird angezeigt, wenn **Create log file** aktiviert ist.
- **PDF report with thumbnails**, Kontrollkästchen. Siehe [Backup-Bericht](./backup-report.md).
- **Checksum list format**, `ASC MHL` oder `Simple`. Siehe [Hash Lists](./hash-lists.md).

---

## Alles auf einen anderen Mac übertragen

1. Öffnen Sie auf dem alten Mac **Settings › General** und klicken Sie auf **Export…**. Haken Sie die gewünschten Filme an.
2. Kopieren Sie die Datei auf den neuen Mac und klicken Sie dort an derselben Stelle auf **Import…**.

Die Filme kommen mit ihrem Verlauf und ihrer Roll-Nummerierung mit. Der Catalog und die PDF-Berichte nicht.

Ein Film, den es auf dem neuen Mac schon gibt, ist mit **Already here** markiert. Der Import ersetzt seine Einstellungen, Karten und Laufwerke: Entfernen Sie den Haken, um sie zu behalten.

Nur die Einstellungen eines Films übertragen Sie mit **Export Settings…** (siehe [Einen Film aus einem anderen starten](./destination-presets.md)).

---

## Verifizierung und Integrität

- Der **Verification**-Modus (Off/Fast/Paranoid) befindet sich in den **Copy & Verify** oben.
- **xxHash128** ist der Prüfsummen-Algorithmus; Hash-Listen werden pro Quellwurzel geschrieben.
  Siehe [Hash Lists](./hash-lists.md).
- Fortsetzen-Übersprung und **Force re-copy** werden in [Copy Engines](./copy-engines.md#fortsetzen-neuausfuhrung-uberspringt-was-bereits-vorhanden-ist) behandelt.

> Die **Transfer refinements**-Registerkarte nur für rsync wurde in Version 1.2.0 zusammen mit dem
> rsync Engine entfernt.

<!-- lang:es -->
# Opciones

Haga clic en el icono de controles deslizantes, arriba a la derecha: se abre el panel **Movie settings**, con cuatro grupos (**Copy & Verify**, **Source**, **Destinations**, **Logs & Reports**). Haga clic en el título de un grupo para abrirlo o cerrarlo.

Ya no hay presets: cada película tiene sus propios ajustes. Para llevar los de una película a otro Mac, clic derecho en la pestaña de la película › **Export Settings…**. Vea [Empezar una película desde otra](./destination-presets.md).

> El selector de motor de copia se eliminó en la versión 1.2.0, el Motor FilmCan maneja cada
> backup. Ver [Copy Engines](./copy-engines.md).

---

## Copy & Verify

Ver [Copy Engines](./copy-engines.md) para el comportamiento del motor.

- **Verification** : `Off`, `Fast` o `Paranoid`. El valor predeterminado para nuevos proyectos es
  `Fast`. Ver [Copy Engines](./copy-engines.md#modos-de-verificacion).
- **Re-verify on resume**: antes de omitir un archivo ya respaldado, lo relee en la tarjeta y en cada unidad, y compara ambos con la lista de checksums. Una copia dañada se vuelve a copiar. Desactivado por defecto.
- **Force re-copy** : recopian cada archivo incluso si ya ha sido respaldado
  (deshabilita la reanudación de salto). Deshabilitado de forma predeterminada.
- **If a file already exists** : `Skip`, `Overwrite`, `Add counter`, `Ask each time`. Ver [Manejo de duplicados](./destination-presets.md#manejo-de-duplicados).
- **Counter style** : se muestra solo cuando **If a file already exists** es `Add counter`.
- **Copy mode** : cómo se escriben varios destinos :
  - `Automatic` *(predeterminado)* : paralelo para unidades SSD/distintas, secuencial para un destino de red o dos destinos en el mismo volumen físico.
  - `All destinations at once` : lea la fuente una vez, escriba en todas partes juntas.
  - `One destination at a time` : copie cada destino completamente antes del siguiente (relee la fuente por destino).

---

## Origen

Ver [Source Selection](./source-selection.md) para patrones y detalles de detección automática.

- **Recognize cards by content**, casilla.
- **Add camera drives by name** y **Add sound drives by name**, cada una con su lista de nombres.
- **Copy only today's sound folder**, casilla.
- **Copy folder contents only**, copia el contenido de una carpeta de origen sin la carpeta de nivel superior.
- **Copy-only patterns (optional)**. Sin efecto cuando hay Include patterns.
- **Include patterns (optional)**.
- **Exclude patterns (optional)**.

---

## Destinos

Ver [Plantillas de carpetas y archivos](./destination-presets.md#plantillas-de-carpetas-y-archivos) para plantillas y variables.

- **Auto-detect destinations**, alternar.
- **Drive and folder names to detect**, se muestra cuando **Auto-detect destinations** está activado.
- **Start from**, menú: One day, Several days, Netflix Ingest, Free. Muestra el modelo en uso, o `Custom`.
- **Folder layout**, alternar. Edite las carpetas como árbol o como texto.
- **Rename only patterns (optional)**, se muestra cuando **Rename files** está activado.
- **Rename files**, alternar + campo de plantilla.
- **Naming**: **Shoot day**, **Number rolls automatically**, **Advance the shoot day automatically**. Vea [Numeración de rolls](./roll-numbering.md). **Episode / Project**, **Unit** y **Camera format** rellenan las palabras correspondientes de la plantilla de carpetas.
- **Custom date in names**, alternar + selector de fecha. Ver [Smart Date](./smart-date.md).

---

## Registros

- **Create log file**, alternar.
- **Log location**, `With backup` o `Custom folder` (cuando **Create log file** está activado).
- **Custom log folder**, se muestra cuando **Log location** es `Custom folder`.
- **Log file name**, se muestra cuando **Create log file** está activado.
- **PDF report with thumbnails**, casilla. Vea [Informe de copia](./backup-report.md).
- **Checksum list format**, `ASC MHL` o `Simple`. Vea [Hash Lists](./hash-lists.md).

---

## Llevar todo a otro Mac

1. En el Mac antiguo, abra **Settings › General** y haga clic en **Export…**. Marque las películas que quiera llevar.
2. Copie el archivo en el Mac nuevo y haga clic en **Import…** en el mismo sitio.

Las películas viajan con su historial y su numeración de rolls. El Catalog y los informes PDF no.

Una película que ya está en el Mac nuevo aparece con **Already here**. Importarla reemplaza sus ajustes, tarjetas y discos: desmárquela para conservarlos.

Para llevar solo los ajustes de una película, use **Export Settings…** (vea [Empezar una película desde otra](./destination-presets.md)).

---

## Verificación e integridad

- El modo **Verification** (Off/Fast/Paranoid) está en **Copy & Verify** arriba.
- **xxHash128** es el algoritmo de suma de verificación; las listas de hash se escriben por raíz de origen.
  Ver [Hash Lists](./hash-lists.md).
- La reanudación de salto y **Force re-copy** se tratan en [Copy Engines](./copy-engines.md#reanudacion-la-re-ejecucion-omite-lo-que-ya-esta-ahi).

> La pestaña **Transfer refinements** solo para rsync se eliminó en la versión 1.2.0 junto con el
> Motor rsync.
