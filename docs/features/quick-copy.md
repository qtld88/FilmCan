<!-- lang:en -->
# Quick Copy (Finder)

Copy files or folders straight from the Finder with the FilmCan engine, without opening the main FilmCan window.

---

## Start a Quick Copy

1. In the Finder, select one or more files or folders.
2. Right-click, then choose **Services → FilmCan Copy**. You can also drop the selection on the FilmCan icon in the Dock.
3. A small window opens. The main FilmCan window does not appear.

If **FilmCan Copy** is missing from the menu, open FilmCan once so macOS registers it. Then check **System Settings → Keyboard → Keyboard Shortcuts → Services → Files and Folders** and tick **FilmCan Copy**.

Each request opens its own window, so two selections run side by side.

Drop a folder together with a `.filmcan-movie` file on the Dock icon: the folder goes to Quick Copy, and the movie file opens in the main window as a new movie.

---

## The setup window

![Quick Copy setup window](../../website/assets/docs/quick-copy-setup.jpg)

The window is about 900 pt wide and has two columns: **Copy From** and **Settings** on the left, **Save To** on the right.

- **Copy From**: your selection. Each row shows the full name and size, then the path. When folders are organized, each row also has a **Camera / Sound** switch (click either side to flip it), pre-filled from the content (an item is Sound when most of its files are audio), and an **x** to remove the source.
- **Save To**: one destination to start. Click **Add destination** for more, or drop folders or drives on the card. Drop files or folders on **Copy From** to add sources. The source is read once and written to every destination. Each destination shows a capacity bar (used, already there, to copy, free, left to right) with a legend.
- **Movie** (in **Settings**): pick one of your movies (the tabs of the main window) or **No movie**. With a movie, the copy appears in that movie's History tab and under its name in the Catalog, and the window loads the movie's own folder settings, project and day, and adds its mounted cards (its own sources and the drives its auto-detect rules match) and its destinations next to the card you opened Quick Copy on. The options of the movie show as chips (for example *Paranoid check*, *Skip existing files*, *Whole folder* or *Contents only*, *ASC MHL*; hover them for details); a movie set to *Ask each time* runs as *Skip*. A change made in this window (folder or contents, Camera/Sound folder name, project, day) is for this copy only and is never written to the movie. Without a movie, the Catalog files the copy under the typed project, or under *Quick Copy*. The movie's **PDF report with thumbnails** switch applies too: with it on, Quick Copy writes the PDF report next to the log; without a movie, no PDF is written. While the window is open, the list follows your drives: a card plugged in is added, an unplugged one leaves. One you remove with **x** stays out until you plug it in again. A destination that is unplugged stays listed as **Not connected**: **Run Now** copies to the other drives and an orange line says so. **Run Now** is blocked only when no destination is connected. A drive that already holds FilmCan backups is not taken for a card; add it with **Add source** if you do want to copy it.
- With **No movie**, the basic options are:
  - **Verification**: Fast (default), Paranoid or Off.
  - **If file exists**: Skip (default), Overwrite or Add counter.
  - **Copy**: the folder (default) or its contents only.
  - **Organization**: None, Date only, or Project + day.
- **Organization** section (when organized): **Project** and **Day** (Day is optional), then a live preview of the folders that will be created, always fully expanded, new ones highlighted. One **Folders on every drive** tree is shown when all destinations get the same folders, otherwise one tree per drive. The top folder and the Camera/Sound folder (`Camera_Media`, `Sound_Media`) have a pencil: click it to rename that folder in place for this copy; the arrow restores the movie's name.

Without a movie, Project and Day are cleaned before use: spaces and characters Netflix prohibits become `_`. With a movie they are written as the main window writes them, so both windows copy to the same folder.

A movie's other settings apply too, and show as chips when they are on: numbered rolls (the copy takes the next number of the movie), its fixed date, **Re-verify on resume**, **Force re-copy** and **Copy mode**.

**Run Now** stays disabled until there is at least one destination that exists, and a Project name when the organization is *Project + day*.

---

## Folder layout

| Organization | Camera item `A001` | Sound item `ZOOM_F8` |
|--------------|--------------------|----------------------|
| None | `A001/` | `ZOOM_F8/` |
| Date only | `20261014/Camera_Media/A001/` | `20261014/Sound_Media/ZOOM_F8/` |
| Project + day | `20261014_Docu_Truc_itw/Camera_Media/A001/` | `20261014_Docu_Truc_itw/Sound_Media/ZOOM_F8/` |

Each roll gets its own `ascmhl` folder, like a normal backup.

---

## Progress and result

![Quick Copy finished](../../website/assets/docs/quick-copy-done.jpg)

The setup window turns into the progress window. Each destination shows the copy bar (yellow) and the verify bar (green), speed, estimated time and the current file.

- **Stop** stops the copy cleanly, after checking the files already copied. **Stop Now** skips those checks: the files stay on the drive, unchecked, until the next copy checks them. Nothing is deleted. Run Quick Copy again on the same selection and destination: only what is missing is copied.
- When it ends, each destination shows a green check (copied and verified) or a red message explaining the failure. One failing destination does not stop the others.
- Each destination card lists the folders the copy writes to (for example `…/Camera_Media`). Click one to open it in Finder, during or after the copy.
- **Show in Finder** opens the folder that was created.
- **Back to settings** returns to the setup window with the same choices, to copy again or change something.
- If everything was already present, the window says **Already backed up** and nothing is copied.

Closing the window during a copy asks whether to stop it.

---

## When FilmCan closes by itself

If FilmCan was not running and the Quick Copy started it, FilmCan quits when you close the last Quick Copy window. If FilmCan was already open, it stays open. Opening the main window yourself (for example with **Edit in FilmCan**) also keeps it open. So does opening a `.filmcan-movie` file or choosing **File › New Window**. If a PDF report is still being written when the last window closes, FilmCan waits for it before quitting.

---

## Good to know

- Quick Copy has **Stop**, but no Pause.
- Select **one loose file at a time**, or put several files in a folder. Several loose files in the same selection cannot share one hash list yet, so **Run Now** stays disabled.
- With a movie that uses the **Netflix Ingest** folders, a folder name containing prohibited characters blocks **Run Now**. Rename the folder first.
- Quick Copy works like a normal backup: it writes the transfer log, sends notifications, ntfy and webhooks, and saves a history entry. With a movie, it is listed in that movie's History tab; without one, the entry is saved but not listed.

---

## Related

- [Starting a movie from another](./destination-presets.md)
- [Netflix Ingest](./netflix-ingest.md)
- [Options](./options.md)
- [Stop & Resume](./stop.md)
- [Hash Lists](./hash-lists.md)

<!-- lang:fr -->
# Quick Copy (Finder)

Copiez des fichiers ou des dossiers directement depuis le Finder avec le moteur FilmCan, sans ouvrir la fenêtre principale de FilmCan.

---

## Lancer une Quick Copy

1. Dans le Finder, sélectionnez un ou plusieurs fichiers ou dossiers.
2. Clic droit, puis **Services → FilmCan Copy**. Vous pouvez aussi déposer la sélection sur l'icône FilmCan du Dock.
3. Une petite fenêtre s'ouvre. La fenêtre principale de FilmCan n'apparaît pas.

Si **FilmCan Copy** manque dans le menu, ouvrez FilmCan une fois pour que macOS l'enregistre. Vérifiez ensuite dans **Réglages Système → Clavier → Raccourcis clavier → Services → Fichiers et dossiers** et cochez **FilmCan Copy**.

Chaque demande ouvre sa propre fenêtre : deux sélections tournent côte à côte.

Déposez un dossier avec un fichier `.filmcan-movie` sur l'icône du Dock : le dossier va dans Quick Copy, et le fichier film s'ouvre dans la fenêtre principale comme un nouveau film.

---

## La fenêtre de réglage

![Fenêtre de réglage de Quick Copy](../../website/assets/docs/quick-copy-setup.jpg)

La fenêtre fait environ 900 pt de large sur deux colonnes : **Copy From** et **Settings** à gauche, **Save To** à droite.

- **Copy From** : votre sélection. Chaque ligne affiche le nom complet et la taille, puis le chemin. Quand les dossiers sont organisés, chaque ligne a aussi un interrupteur **Camera / Sound** (cliquez sur l'un ou l'autre côté pour le basculer), pré-rempli selon le contenu (un élément est Sound quand la plupart de ses fichiers sont de l'audio), et un **x** pour retirer la source.
- **Save To** : une destination au départ. **Add destination** en ajoute d'autres, tout comme un dossier ou un disque glissé sur la carte. Glisser des fichiers ou dossiers sur **Copy From** ajoute des sources. La source est lue une seule fois et écrite sur chaque destination. Chaque destination affiche une barre de capacité (utilisé, déjà là, à copier, libre, de gauche à droite) avec une légende.
- **Movie** (dans **Settings**) : choisissez l'un de vos films (les onglets de la fenêtre principale) ou **No movie**. Avec un film, la copie apparaît dans l'onglet Historique de ce film et sous son nom dans le Catalogue, et la fenêtre charge les réglages de dossiers, le projet et le jour du film, et ajoute ses cartes branchées (ses sources et les disques que ses règles de détection reconnaissent) et ses destinations à côté de la carte qui a ouvert Quick Copy. Les options du film s'affichent en puces (survolez-les pour le détail) ; un film réglé sur *Ask each time* copie en *Skip*. Sans film, le Catalogue range la copie sous le projet saisi, ou sous *Quick Copy*. L'interrupteur **PDF report with thumbnails** du film s'applique aussi : activé, Quick Copy écrit le rapport PDF à côté du journal ; sans film, pas de PDF. Tant que la fenêtre est ouverte, la liste suit vos disques : une carte branchée s'ajoute, une carte débranchée disparaît. Une carte retirée avec **x** ne revient que si vous la rebranchez. Une destination débranchée reste affichée avec **Not connected** : **Run Now** copie sur les autres disques et une ligne orange le signale. **Run Now** n'est bloqué que si aucune destination n'est branchée. Un disque qui contient déjà des sauvegardes FilmCan n'est pas pris pour une carte ; ajoutez-le avec **Add source** si vous voulez le copier.
- Un changement fait dans cette fenêtre ne vaut que pour cette copie ; il n'est jamais écrit dans le film.
- Avec **No movie**, les options de base sont :
  - **Verification** : Fast (par défaut), Paranoid ou Off.
  - **If file exists** : Skip (par défaut), Overwrite ou Add counter.
  - **Copy** : le dossier (par défaut) ou son contenu seulement.
  - **Organization** : None, Date only ou Project + day.
- Section **Organization** (si les dossiers sont organisés) : **Project** et **Day** (Day est facultatif), puis un aperçu en direct des dossiers qui seront créés, toujours entièrement dépliés, les nouveaux étant mis en évidence. Un seul arbre **Folders on every drive** s'affiche quand toutes les destinations reçoivent les mêmes dossiers, sinon un arbre par disque. Le dossier du haut et le dossier Camera/Sound (`Camera_Media`, `Sound_Media`) ont un crayon : cliquez dessus pour renommer ce dossier sur place pour cette copie ; la flèche rétablit le nom du film.

Sans film, Project et Day sont nettoyés avant usage : les espaces et les caractères interdits par Netflix deviennent `_`. Avec un film, ils sont écrits comme dans la fenêtre principale : les deux fenêtres copient dans le même dossier.

Les autres réglages du film s'appliquent aussi, et s'affichent en puces quand ils sont actifs : rolls numérotés (la copie prend le numéro suivant du film), date fixe, **Re-verify on resume**, **Force re-copy** et **Copy mode**.

**Run Now** reste désactivé tant qu'il n'y a pas au moins une destination existante, et un nom de Project quand l'organisation est *Project + day*.

---

## Structure des dossiers

| Organisation | Élément caméra `A001` | Élément son `ZOOM_F8` |
|--------------|-----------------------|-----------------------|
| None | `A001/` | `ZOOM_F8/` |
| Date only | `20261014/Camera_Media/A001/` | `20261014/Sound_Media/ZOOM_F8/` |
| Project + day | `20261014_Docu_Truc_itw/Camera_Media/A001/` | `20261014_Docu_Truc_itw/Sound_Media/ZOOM_F8/` |

Chaque roll reçoit son propre dossier `ascmhl`, comme dans un backup normal.

---

## Progression et résultat

![Quick Copy terminée](../../website/assets/docs/quick-copy-done.jpg)

La fenêtre de réglage devient la fenêtre de progression. Chaque destination affiche la barre de copie (jaune) et la barre de vérification (verte), la vitesse, le temps restant estimé et le fichier en cours.

- **Stop** arrête la copie proprement, après avoir contrôlé les fichiers déjà copiés. **Stop Now** saute ces contrôles : les fichiers restent sur le disque, non contrôlés, jusqu'à ce que la prochaine copie les contrôle. Rien n'est supprimé. Relancez Quick Copy sur la même sélection et la même destination : seul ce qui manque est copié.
- À la fin, chaque destination affiche une coche verte (copié et vérifié) ou un message rouge qui explique l'échec. Une destination en échec n'arrête pas les autres.
- Chaque carte de destination liste les dossiers où la copie écrit (par exemple `…/Camera_Media`). Cliquez-en un pour l'ouvrir dans le Finder, pendant ou après la copie.
- **Show in Finder** ouvre le dossier créé.
- **Back to settings** revient à la fenêtre de réglage avec les mêmes choix, pour recopier ou modifier.
- Si tout était déjà présent, la fenêtre indique **Already backed up** et rien n'est copié.

Fermer la fenêtre pendant une copie demande s'il faut l'arrêter.

---

## Quand FilmCan se ferme tout seul

Si FilmCan n'était pas ouvert et que Quick Copy l'a lancé, FilmCan se ferme quand vous fermez la dernière fenêtre Quick Copy. Si FilmCan était déjà ouvert, il reste ouvert. Ouvrir vous-même la fenêtre principale (par exemple avec **Edit in FilmCan**) le garde aussi ouvert. Il en va de même quand vous ouvrez un fichier `.filmcan-movie` ou choisissez **File › New Window**. Si un rapport PDF est encore en cours d'écriture à la fermeture de la dernière fenêtre, FilmCan l'attend avant de se fermer.

---

## Bon à savoir

- Quick Copy a **Stop**, mais pas de Pause.
- Sélectionnez **un seul fichier isolé à la fois**, ou mettez plusieurs fichiers dans un dossier. Plusieurs fichiers isolés dans la même sélection ne peuvent pas encore partager une liste de hachage, donc **Run Now** reste désactivé.
- Avec un film qui utilise les dossiers **Netflix Ingest**, un nom de dossier contenant des caractères interdits bloque **Run Now**. Renommez d'abord le dossier.
- Quick Copy fonctionne comme un backup normal : il écrit le journal de transfert, envoie les notifications, ntfy et webhooks, et enregistre une entrée d'historique. Avec un film, elle est listée dans l'onglet Historique de ce film ; sans film, l'entrée est enregistrée mais pas listée.

---

## Connexes

- [Démarrer un film à partir d'un autre](./destination-presets.md)
- [Netflix Ingest](./netflix-ingest.md)
- [Options](./options.md)
- [Arrêt et reprise](./stop.md)
- [Listes de hachage](./hash-lists.md)

<!-- lang:de -->
# Quick Copy (Finder)

Kopieren Sie Dateien oder Ordner direkt aus dem Finder mit der FilmCan-Engine, ohne das FilmCan-Hauptfenster zu öffnen.

---

## Quick Copy starten

1. Wählen Sie im Finder eine oder mehrere Dateien oder Ordner aus.
2. Rechtsklick, dann **Dienste → FilmCan Copy**. Sie können die Auswahl auch auf das FilmCan-Symbol im Dock ziehen.
3. Ein kleines Fenster öffnet sich. Das Hauptfenster von FilmCan erscheint nicht.

Fehlt **FilmCan Copy** im Menü, öffnen Sie FilmCan einmal, damit macOS es registriert. Prüfen Sie dann **Systemeinstellungen → Tastatur → Tastaturkurzbefehle → Dienste → Dateien und Ordner** und aktivieren Sie **FilmCan Copy**.

Jede Anfrage öffnet ein eigenes Fenster, zwei Auswahlen laufen also nebeneinander.

Ziehen Sie einen Ordner zusammen mit einer `.filmcan-movie`-Datei auf das Dock-Symbol: Der Ordner geht an Quick Copy, und die Filmdatei öffnet sich im Hauptfenster als neuer Film.

---

## Das Einrichtungsfenster

![Quick-Copy-Einrichtungsfenster](../../website/assets/docs/quick-copy-setup.jpg)

Das Fenster ist etwa 900 pt breit und hat zwei Spalten: **Copy From** und **Settings** links, **Save To** rechts.

- **Copy From**: Ihre Auswahl. Jede Zeile zeigt den vollen Namen und die Größe, darunter den Pfad. Bei organisierten Ordnern hat jede Zeile außerdem einen **Camera / Sound**-Schalter (auf eine der beiden Seiten klicken, um umzuschalten), der nach dem Inhalt vorbelegt wird (ein Element ist Sound, wenn die meisten Dateien Audio sind), und ein **x** zum Entfernen der Quelle.
- **Save To**: zunächst ein Ziel. **Add destination** fügt weitere hinzu, ebenso ein auf die Karte gezogener Ordner oder ein Laufwerk. Auf **Copy From** gezogene Dateien oder Ordner werden als Quellen hinzugefügt. Die Quelle wird einmal gelesen und auf jedes Ziel geschrieben. Jedes Ziel zeigt einen Kapazitätsbalken (belegt, bereits vorhanden, zu kopieren, frei, von links nach rechts) mit Legende.
- **Movie** (unter **Settings**): wählen Sie einen Ihrer Filme (die Tabs des Hauptfensters) oder **No movie**. Mit einem Film erscheint die Kopie im Verlauf dieses Films und unter seinem Namen im Katalog; das Fenster lädt Ordnereinstellungen, Projekt und Tag des Films und fügt seine angeschlossenen Karten (eigene Quellen und von den Erkennungsregeln gefundene Laufwerke) sowie seine Ziele zur geöffneten Karte hinzu. Die Optionen des Films erscheinen als kleine Schilder (Details beim Überfahren mit der Maus); ein Film mit *Ask each time* kopiert mit *Skip*. Ohne Film legt der Katalog die Kopie unter dem eingegebenen Projekt ab, sonst unter *Quick Copy*. Solange das Fenster offen ist, folgt die Liste Ihren Laufwerken: Eine angeschlossene Karte kommt hinzu, eine getrennte verschwindet. Eine mit **x** entfernte Karte kommt erst nach erneutem Anschließen zurück. Ein getrenntes Ziel bleibt als **Not connected** in der Liste: **Run Now** kopiert auf die anderen Laufwerke, eine orange Zeile weist darauf hin. **Run Now** ist nur gesperrt, wenn kein Ziel angeschlossen ist. Ein Laufwerk mit FilmCan-Backups gilt nicht als Karte; fügen Sie es bei Bedarf mit **Add source** hinzu.
- Eine Änderung in diesem Fenster gilt nur für diese Kopie und wird nie in den Film geschrieben.
- Mit **No movie** gelten die Grundoptionen:
  - **Verification**: Fast (Standard), Paranoid oder Off.
  - **If file exists**: Skip (Standard), Overwrite oder Add counter.
  - **Copy**: der Ordner (Standard) oder nur sein Inhalt.
  - **Organization**: None, Date only oder Project + day.
- Abschnitt **Organization** (bei organisierten Ordnern): **Project** und **Day** (Day ist optional), dann eine Live-Vorschau der Ordner, die angelegt werden, immer vollständig aufgeklappt, neue hervorgehoben. Ein einziger Baum **Folders on every drive** erscheint, wenn alle Ziele dieselben Ordner erhalten, sonst ein Baum pro Laufwerk. Der oberste Ordner und der Camera/Sound-Ordner (`Camera_Media`, `Sound_Media`) haben einen Stift: Ein Klick benennt den Ordner direkt für diese Kopie um; der Pfeil stellt den Namen des Films wieder her.

Ohne Film werden Project und Day vor der Verwendung bereinigt: Leerzeichen und von Netflix verbotene Zeichen werden zu `_`. Mit einem Film werden sie wie im Hauptfenster geschrieben: Beide Fenster kopieren in denselben Ordner.

Auch die übrigen Einstellungen des Films gelten und erscheinen als Chips, wenn sie aktiv sind: nummerierte Rolls (die Kopie nimmt die nächste Nummer des Films), festes Datum, **Re-verify on resume**, **Force re-copy** und **Copy mode**.

**Run Now** bleibt deaktiviert, bis mindestens ein vorhandenes Ziel gewählt ist, und bei der Organisation *Project + day* auch ein Project-Name.

---

## Ordnerstruktur

| Organisation | Kamera-Element `A001` | Sound-Element `ZOOM_F8` |
|--------------|-----------------------|-------------------------|
| None | `A001/` | `ZOOM_F8/` |
| Date only | `20261014/Camera_Media/A001/` | `20261014/Sound_Media/ZOOM_F8/` |
| Project + day | `20261014_Docu_Truc_itw/Camera_Media/A001/` | `20261014_Docu_Truc_itw/Sound_Media/ZOOM_F8/` |

Jeder Roll erhält einen eigenen `ascmhl`-Ordner, wie bei einem normalen Backup.

---

## Fortschritt und Ergebnis

![Quick Copy abgeschlossen](../../website/assets/docs/quick-copy-done.jpg)

Das Einrichtungsfenster wird zum Fortschrittsfenster. Jedes Ziel zeigt den Kopierbalken (gelb) und den Verifizierungsbalken (grün), Geschwindigkeit, geschätzte Restzeit und die aktuelle Datei.

- **Stop** beendet das Kopieren sauber, nachdem die bereits kopierten Dateien geprüft sind. **Stop Now** überspringt diese Prüfungen: Die Dateien bleiben ungeprüft auf dem Laufwerk, bis die nächste Kopie sie prüft. Nichts wird gelöscht. Starten Sie Quick Copy erneut mit derselben Auswahl und demselben Ziel: Es wird nur kopiert, was fehlt.
- Am Ende zeigt jedes Ziel ein grünes Häkchen (kopiert und verifiziert) oder eine rote Meldung mit dem Grund. Ein fehlgeschlagenes Ziel stoppt die anderen nicht.
- Jede Zielkarte listet die Ordner, in die kopiert wird (zum Beispiel `…/Camera_Media`). Ein Klick öffnet ihn im Finder, während oder nach dem Kopieren.
- **Show in Finder** öffnet den erstellten Ordner.
- **Back to settings** kehrt mit denselben Einstellungen zum Einrichtungsfenster zurück, um erneut zu kopieren oder etwas zu ändern.
- War alles bereits vorhanden, meldet das Fenster **Already backed up** und es wird nichts kopiert.

Schließen Sie das Fenster während des Kopierens, wird gefragt, ob gestoppt werden soll.

---

## Wann sich FilmCan selbst beendet

War FilmCan nicht geöffnet und Quick Copy hat es gestartet, beendet sich FilmCan, sobald Sie das letzte Quick-Copy-Fenster schließen. War FilmCan schon geöffnet, bleibt es offen. Öffnen Sie das Hauptfenster selbst (zum Beispiel mit **Edit in FilmCan**), bleibt es ebenfalls offen. Das gilt auch, wenn Sie eine `.filmcan-movie`-Datei öffnen oder **File › New Window** wählen. Wird beim Schließen des letzten Fensters noch ein PDF-Bericht geschrieben, wartet FilmCan darauf, bevor es sich beendet.

---

## Gut zu wissen

- Quick Copy hat **Stop**, aber keine Pause.
- Wählen Sie **jeweils eine einzelne Datei** oder legen Sie mehrere Dateien in einen Ordner. Mehrere einzelne Dateien in einer Auswahl können sich noch keine Hash-Liste teilen, deshalb bleibt **Run Now** deaktiviert.
- Bei einem Film mit den **Netflix Ingest**-Ordnern blockiert ein Ordnername mit verbotenen Zeichen **Run Now**. Benennen Sie den Ordner zuerst um.
- Quick Copy verhält sich wie ein normales Backup: Es schreibt das Übertragungsprotokoll, sendet Benachrichtigungen, ntfy und Webhooks und speichert einen Verlaufseintrag. Mit einem Film erscheint sie im Verlauf dieses Films; ohne Film wird der Eintrag gespeichert, aber nicht aufgelistet.

---

## Verwandte

- [Einen Film aus einem anderen starten](./destination-presets.md)
- [Netflix Ingest](./netflix-ingest.md)
- [Optionen](./options.md)
- [Stop & Resume](./stop.md)
- [Hash-Listen](./hash-lists.md)

<!-- lang:es -->
# Quick Copy (Finder)

Copie archivos o carpetas directamente desde el Finder con el motor de FilmCan, sin abrir la ventana principal de FilmCan.

---

## Iniciar una Quick Copy

1. En el Finder, seleccione uno o varios archivos o carpetas.
2. Clic derecho y luego **Servicios → FilmCan Copy**. También puede arrastrar la selección al icono de FilmCan en el Dock.
3. Se abre una ventana pequeña. La ventana principal de FilmCan no aparece.

Si **FilmCan Copy** no aparece en el menú, abra FilmCan una vez para que macOS lo registre. Después compruebe **Ajustes del Sistema → Teclado → Atajos de teclado → Servicios → Archivos y carpetas** y marque **FilmCan Copy**.

Cada solicitud abre su propia ventana, así que dos selecciones se ejecutan en paralelo.

Arrastre una carpeta junto con un archivo `.filmcan-movie` al icono del Dock: la carpeta va a Quick Copy y el archivo de película se abre en la ventana principal como una película nueva.

---

## La ventana de configuración

![Ventana de configuración de Quick Copy](../../website/assets/docs/quick-copy-setup.jpg)

La ventana mide unos 900 pt de ancho y tiene dos columnas: **Copy From** y **Settings** a la izquierda, **Save To** a la derecha.

- **Copy From**: su selección. Cada fila muestra el nombre completo y el tamaño, y debajo la ruta. Cuando las carpetas se organizan, cada fila tiene además un interruptor **Camera / Sound** (haga clic en cualquiera de los dos lados para cambiarlo), rellenado según el contenido (un elemento es Sound cuando la mayoría de sus archivos son de audio), y una **x** para quitar el origen.
- **Save To**: un destino al principio. **Add destination** añade más, igual que una carpeta o un disco arrastrado a la tarjeta. Arrastrar archivos o carpetas a **Copy From** añade orígenes. El origen se lee una vez y se escribe en cada destino. Cada destino muestra una barra de capacidad (usado, ya presente, por copiar, libre, de izquierda a derecha) con leyenda.
- **Movie** (en **Settings**): elija una de sus películas (las pestañas de la ventana principal) o **No movie**. Con una película, la copia aparece en el Historial de esa película y bajo su nombre en el Catálogo, y la ventana carga los ajustes de carpetas, el proyecto y el día de la película, y añade sus tarjetas conectadas (sus orígenes y las unidades que reconocen sus reglas de detección) y sus destinos junto a la tarjeta con la que se abrió Quick Copy. Las opciones de la película aparecen como etiquetas (pase el ratón para ver el detalle); una película en *Ask each time* copia con *Skip*. Sin película, el Catálogo guarda la copia bajo el proyecto escrito, o bajo *Quick Copy*. Mientras la ventana está abierta, la lista sigue sus discos: una tarjeta conectada se añade y una desconectada desaparece. Una tarjeta quitada con **x** solo vuelve si la conecta de nuevo. Un destino desconectado sigue en la lista como **Not connected**: **Run Now** copia en los demás discos y una línea naranja lo avisa. **Run Now** solo se bloquea si no hay ningún destino conectado. Un disco que ya contiene copias de FilmCan no se toma por una tarjeta; añádalo con **Add source** si quiere copiarlo.
- Un cambio hecho en esta ventana solo vale para esta copia; nunca se escribe en la película.
- Con **No movie**, las opciones básicas son:
  - **Verification**: Fast (por defecto), Paranoid u Off.
  - **If file exists**: Skip (por defecto), Overwrite o Add counter.
  - **Copy**: la carpeta (por defecto) o solo su contenido.
  - **Organization**: None, Date only o Project + day.
- Sección **Organization** (cuando se organiza): **Project** y **Day** (Day es opcional), luego una vista previa en directo de las carpetas que se crearán, siempre desplegadas por completo, con las nuevas resaltadas. Se muestra un solo árbol **Folders on every drive** cuando todos los destinos reciben las mismas carpetas; si no, un árbol por unidad. La carpeta superior y la carpeta Camera/Sound (`Camera_Media`, `Sound_Media`) tienen un lápiz: haga clic para renombrarla en el sitio para esta copia; la flecha restaura el nombre de la película.

Sin película, Project y Day se limpian antes de usarse: los espacios y los caracteres que Netflix prohíbe pasan a `_`. Con una película se escriben como en la ventana principal: las dos ventanas copian en la misma carpeta.

Los demás ajustes de la película también se aplican, y aparecen como etiquetas cuando están activos: rolls numerados (la copia toma el número siguiente de la película), fecha fija, **Re-verify on resume**, **Force re-copy** y **Copy mode**.

**Run Now** permanece desactivado hasta que haya al menos un destino existente, y un nombre de Project cuando la organización es *Project + day*.

---

## Estructura de carpetas

| Organización | Elemento de cámara `A001` | Elemento de sonido `ZOOM_F8` |
|--------------|---------------------------|------------------------------|
| None | `A001/` | `ZOOM_F8/` |
| Date only | `20261014/Camera_Media/A001/` | `20261014/Sound_Media/ZOOM_F8/` |
| Project + day | `20261014_Docu_Truc_itw/Camera_Media/A001/` | `20261014_Docu_Truc_itw/Sound_Media/ZOOM_F8/` |

Cada roll recibe su propia carpeta `ascmhl`, como en un backup normal.

---

## Progreso y resultado

![Quick Copy terminada](../../website/assets/docs/quick-copy-done.jpg)

La ventana de configuración se convierte en la ventana de progreso. Cada destino muestra la barra de copia (amarilla) y la barra de verificación (verde), la velocidad, el tiempo estimado y el archivo actual.

- **Stop** detiene la copia con limpieza, tras comprobar los archivos ya copiados. **Stop Now** omite esas comprobaciones: los archivos se quedan en el disco, sin comprobar, hasta que la próxima copia los compruebe. No se borra nada. Vuelva a ejecutar Quick Copy con la misma selección y el mismo destino: solo se copia lo que falta.
- Al terminar, cada destino muestra una marca verde (copiado y verificado) o un mensaje rojo que explica el fallo. Un destino fallido no detiene a los demás.
- Cada tarjeta de destino lista las carpetas donde se copia (por ejemplo `…/Camera_Media`). Haga clic en una para abrirla en el Finder, durante o después de la copia.
- **Show in Finder** abre la carpeta creada.
- **Back to settings** vuelve a la ventana de ajustes con las mismas opciones, para copiar de nuevo o cambiar algo.
- Si todo ya estaba presente, la ventana indica **Already backed up** y no se copia nada.

Cerrar la ventana durante una copia pregunta si desea detenerla.

---

## Cuándo se cierra FilmCan solo

Si FilmCan no estaba abierto y Quick Copy lo inició, FilmCan se cierra cuando cierra la última ventana de Quick Copy. Si FilmCan ya estaba abierto, sigue abierto. Abrir usted mismo la ventana principal (por ejemplo con **Edit in FilmCan**) también lo mantiene abierto. Lo mismo ocurre al abrir un archivo `.filmcan-movie` o elegir **File › New Window**. Si un informe PDF aún se está escribiendo al cerrar la última ventana, FilmCan lo espera antes de cerrarse.

---

## Conviene saber

- Quick Copy tiene **Stop**, pero no pausa.
- Seleccione **un solo archivo suelto cada vez**, o ponga varios archivos en una carpeta. Varios archivos sueltos en la misma selección todavía no pueden compartir una lista de hash, por eso **Run Now** queda desactivado.
- Con una película que usa las carpetas **Netflix Ingest**, un nombre de carpeta con caracteres prohibidos bloquea **Run Now**. Cambie antes el nombre de la carpeta.
- Quick Copy funciona como un backup normal: escribe el registro de transferencia, envía notificaciones, ntfy y webhooks, y guarda una entrada de historial. Con una película, aparece en el Historial de esa película; sin ella, la entrada se guarda pero no se lista.

---

## Relacionado

- [Empezar una película desde otra](./destination-presets.md)
- [Netflix Ingest](./netflix-ingest.md)
- [Opciones](./options.md)
- [Detener y reanudar](./stop.md)
- [Listas de hash](./hash-lists.md)
