<!-- lang:en -->
# Source Selection

Choose what to copy.

---

## Manual Sources

Drag drives, folders, or files into **Copy From**

Or click **Browse Files...**

---

## Auto-Detect

Automatically add specific drives when connected:

1. Enable **Add camera drives by name** (or **Add sound drives by name** for sound)
2. Add drive/folder names (supports `*` wildcards)

Auto-detected sources are never removed automatically. Sound auto-detect also tags the
matched drives as Sound.

---

## Camera / Sound (Netflix routing)

Each source card has a two-position **Camera / Sound** switch. Click it to change side:

- **Camera**: the card lands in the camera folder (`Camera_Media/` for a Netflix Ingest movie)
- **Sound**: the card lands in the sound folder (`Sound_Media/`)

A card FilmCan recognises as a sound recorder card starts on Sound, any other source on Camera. A choice made by hand stays.
The **Save To** preview updates to show where each source will land. This only changes
the destination folder; it has no effect unless the movie has separate camera
and sound folders (e.g. **Netflix Ingest**).

---

## Card recognition

Movie settings › Source › **Recognize cards by content** (on for a new movie; movies you already had keep their setting).
FilmCan recognises a card from the folders the camera writes: ARRI, RED, Sony, Canon,
Panasonic, Blackmagic, DJI, GoPro. A drive holding only WAV/BWF files is a sound card and is
tagged Sound. Recognised cards get a badge ("Sony card") on their source row and are added to
the sources when they are plugged in. Destinations are never added.

Also recognised: Panasonic P2 cards, Insta360, AVCHD camcorders, and any other card with a
standard `DCIM` folder that holds at least one video file (photo cameras, drones, phones);
those show a plain "Camera card" badge. A `DCIM` card with photos only is not proposed.

A wrong guess is corrected with a right-click on the source: **Camera card**, **Sound card**,
**Not a card** or **Reset recognition**. The correction is remembered per drive
(volume UUID).

Settings › **Recognition** shows what FilmCan has remembered: your corrections (per drive) and
the roll names given to cards (per movie). At the bottom, **Good to know** says in plain
sentences what it looks at and lists every card family it knows. **Forget** removes one entry: a forgotten correction lets
FilmCan guess again, a forgotten roll name gives the card a new one the next time.

See [Roll numbering](./roll-numbering.md) for automatic roll names.

---

## Include / Exclude Patterns

**Include** (copy only these):
```
*.R3D
*.MOV
*.BRAW
```

**Exclude** (skip these):
```
*.tmp
*/Cache/
```

**Copy-only** (copy only these, keep folder structure):
```
*.R3D
*.BRAW
```

**Default excludes**: `.DS_Store`, `.Trashes`, `.Spotlight-V100`, `.fseventsd`, `.DocumentRevisions-V100`, `.TemporaryItems`

- **Exclude** always wins.
- If **Include** is filled in, **Copy-only** is ignored: use one or the other.
- A pattern looks at file names, or at the path inside the card when it contains a `/`. It never looks at the card's own name.
- If the patterns leave out every file of a card, FilmCan stops and says so. Nothing is copied.

---

## Troubleshooting

**Source not appearing**  
Check that it is mounted, then that FilmCan may read it: **System Settings** > **Privacy & Security** > **Files and Folders** > FilmCan

**Wrong files copied**  
Review include/exclude patterns

---

## Related

- [Quick Start](../quickstart.md)
- [Options](./options.md)

<!-- lang:fr -->
# Sélection de la source

Choisissez ce que vous souhaitez copier.

---

## Sources manuelles

Glissez les lecteurs, dossiers ou fichiers dans **Copy From**

Ou cliquez sur **Browse Files...**

---

## Détection automatique

Ajoutez automatiquement des lecteurs spécifiques lorsqu'ils sont connectés:

1. Activez **Add camera drives by name** (ou **Add sound drives by name** pour le son)
2. Ajoutez des noms de lecteur/dossier (supporte les wildcards `*`)

Les sources détectées automatiquement ne sont jamais supprimées automatiquement. La détection automatique de son étiquet également
les lecteurs correspondants comme Son.

---

## Caméra / Son (routage Netflix)

Chaque carte source a un interrupteur **Camera / Sound** à deux positions. Cliquez pour changer de côté :

- **Camera** : la carte va dans le dossier caméra (`Camera_Media/` pour un film Netflix Ingest)
- **Sound** : la carte va dans le dossier son (`Sound_Media/`)

Une carte reconnue comme carte d'enregistreur son démarre sur Sound, toute autre source sur Camera. Un choix fait à la main reste.
L'aperçu **Save To** se met à jour pour montrer où chaque source atterrira. Cela ne change que
le dossier de destination; cela n'a aucun effet si le film n'a pas de dossiers
caméra et son séparés (par exemple **Netflix Ingest**).

---

## Reconnaissance des cartes

Movie settings › Source › **Recognize cards by content** (activé sur un nouveau film ; les films déjà créés gardent leur réglage).
FilmCan reconnaît une carte d'après les dossiers écrits par la caméra : ARRI, RED, Sony, Canon,
Panasonic, Blackmagic, DJI, GoPro. Un disque ne contenant que des fichiers WAV/BWF est une carte son et est
marqué Sound. Les cartes reconnues reçoivent un badge (« Sony card ») sur leur ligne de source et sont ajoutées aux
sources quand elles sont branchées. Les destinations ne sont jamais ajoutées.

Sont aussi reconnues : les cartes Panasonic P2, Insta360, les caméscopes AVCHD, et toute autre carte avec un
dossier `DCIM` standard contenant au moins un fichier vidéo (appareils photo, drones, téléphones) ;
celles-ci portent un simple badge « Camera card ». Une carte `DCIM` qui ne contient que des photos n'est pas proposée.

Une mauvaise détection se corrige par un clic droit sur la source : **Camera card**, **Sound card**,
**Not a card** ou **Reset recognition**. La correction est mémorisée par disque
(UUID du volume).

Voir [Numérotation des rolls](./roll-numbering.md) pour les noms de roll automatiques.

---

## Modèles d'inclusion / exclusion

**Inclure** (copier seulement ceux-ci):
```
*.R3D
*.MOV
*.BRAW
```

**Exclure** (ignorer ceux-ci):
```
*.tmp
*/Cache/
```

**Copie uniquement** (copier seulement ceux-ci, conserver la structure des dossiers):
```
*.R3D
*.BRAW
```

**Exclusions par défaut**: `.DS_Store`, `.Trashes`, `.Spotlight-V100`, `.fseventsd`, `.DocumentRevisions-V100`, `.TemporaryItems`

- **Exclude** l'emporte toujours.
- Si **Include** est rempli, **Copy-only** est ignoré : utilisez l'un ou l'autre.
- Un motif regarde le nom des fichiers, ou le chemin à l'intérieur de la carte s'il contient un `/`. Il ne regarde jamais le nom de la carte.
- Si les motifs écartent tous les fichiers d'une carte, FilmCan s'arrête et le dit. Rien n'est copié.

---

## Dépannage

**Source n'apparaît pas**  
Vérifiez qu'elle est montée, puis que FilmCan peut la lire : **Réglages Système** > **Confidentialité et sécurité** > **Fichiers et dossiers** > FilmCan

**Mauvais fichiers copiés**  
Passez en revue les modèles d'inclusion/exclusion

---

## Connexes

- [Démarrage rapide](../quickstart.md)
- [Options](./options.md)

<!-- lang:de -->
# Quellenauswahl

Wählen Sie aus, was kopiert werden soll.

---

## Manuelle Quellen

Ziehen Sie Laufwerke, Ordner oder Dateien in **Copy From**

Oder klicken Sie auf **Browse Files...**

---

## Automatische Erkennung

Fügen Sie automatisch bestimmte Laufwerke hinzu, wenn sie verbunden sind:

1. Aktivieren Sie **Add camera drives by name** (oder **Add sound drives by name** für Sound)
2. Fügen Sie Laufwerks-/Ordnernamen hinzu (unterstützt `*`-Platzhalter)

Automatisch erkannte Quellen werden niemals automatisch entfernt. Die Sound-Auto-Erkennung kennzeichnet auch
die übereinstimmenden Laufwerke als Sound.

---

## Kamera / Sound (Netflix-Routing)

Jede Quellkarte hat einen Umschalter **Camera / Sound** mit zwei Stellungen. Klicken Sie, um die Seite zu wechseln:

- **Camera**: Die Karte landet im Kameraordner (`Camera_Media/` bei einem Netflix-Ingest-Film)
- **Sound**: Die Karte landet im Tonordner (`Sound_Media/`)

Eine als Tonrekorder-Karte erkannte Karte beginnt auf Sound, jede andere Quelle auf Camera. Eine von Hand getroffene Wahl bleibt.
Die **Save To**-Vorschau aktualisiert sich, um zu zeigen, wo jede Quelle landen wird. Dies ändert nur
den Zielordner; es hat nur eine Auswirkung, wenn der Film getrennte Kamera-
und Sound-Ordner hat (z. B. **Netflix Ingest**).

---

## Kartenerkennung

Movie settings › Source › **Recognize cards by content** (bei einem neuen Film an; bereits vorhandene Filme behalten ihre Einstellung).
FilmCan erkennt eine Karte an den Ordnern, die die Kamera schreibt: ARRI, RED, Sony, Canon,
Panasonic, Blackmagic, DJI, GoPro. Ein Laufwerk mit nur WAV/BWF-Dateien ist eine Soundkarte und wird
als Sound markiert. Erkannte Karten erhalten ein Badge („Sony card“) in ihrer Quellzeile und werden den
Quellen hinzugefügt, sobald sie angesteckt werden. Ziele werden nie hinzugefügt.

Ebenfalls erkannt: Panasonic-P2-Karten, Insta360, AVCHD-Camcorder und jede andere Karte mit einem
Standard-`DCIM`-Ordner, der mindestens eine Videodatei enthält (Fotokameras, Drohnen, Telefone);
diese tragen ein einfaches „Camera card“-Badge. Eine `DCIM`-Karte nur mit Fotos wird nicht vorgeschlagen.

Eine falsche Erkennung korrigieren Sie mit einem Rechtsklick auf die Quelle: **Camera card**, **Sound card**,
**Not a card** oder **Reset recognition**. Die Korrektur wird pro Laufwerk
(Volume-UUID) gespeichert.

Siehe [Roll-Nummerierung](./roll-numbering.md) für automatische Roll-Namen.

---

## Ein- und Ausschlussmuster

**Einschließen** (nur diese kopieren):
```
*.R3D
*.MOV
*.BRAW
```

**Ausschließen** (diese überspringen):
```
*.tmp
*/Cache/
```

**Nur kopieren** (nur diese kopieren, Ordnerstruktur beibehalten):
```
*.R3D
*.BRAW
```

**Standardausschlüsse**: `.DS_Store`, `.Trashes`, `.Spotlight-V100`, `.fseventsd`, `.DocumentRevisions-V100`, `.TemporaryItems`

- **Exclude** hat immer Vorrang.
- Ist **Include** ausgefüllt, wird **Copy-only** ignoriert: Verwenden Sie nur eines von beiden.
- Ein Muster prüft den Dateinamen oder, wenn es ein `/` enthält, den Pfad innerhalb der Karte. Den Namen der Karte prüft es nie.
- Schließen die Muster alle Dateien einer Karte aus, stoppt FilmCan und sagt es. Nichts wird kopiert.

---

## Fehlerbehebung

**Quelle wird nicht angezeigt**  
Prüfen Sie, dass sie eingebunden ist und FilmCan sie lesen darf: **Systemeinstellungen** > **Datenschutz & Sicherheit** > **Dateien und Ordner** > FilmCan

**Falsche Dateien kopiert**  
Überprüfen Sie die Ein- und Ausschlussmuster

---

## Verwandte

- [Schnellstart](../quickstart.md)
- [Options](./options.md)

<!-- lang:es -->
# Selección de origen

Elija qué copiar.

---

## Orígenes manuales

Arrastre unidades, carpetas o archivos a **Copy From**

O haga clic en **Browse Files...**

---

## Detección automática

Agregue automáticamente unidades específicas cuando se conecten:

1. Habilite **Add camera drives by name** (o **Add sound drives by name** para sonido)
2. Agregue nombres de unidad/carpeta (admite caracteres comodín `*`)

Las orígenes detectadas automáticamente nunca se eliminan automáticamente. La detección automática de sonido también etiqueta
las unidades coincidentes como Sonido.

---

## Cámara / Sonido (enrutamiento Netflix)

Cada tarjeta de origen tiene un interruptor **Camera / Sound** de dos posiciones. Haga clic para cambiar de lado:

- **Camera**: la tarjeta va a la carpeta de cámara (`Camera_Media/` en una película Netflix Ingest)
- **Sound**: la tarjeta va a la carpeta de sonido (`Sound_Media/`)

Una tarjeta reconocida como tarjeta de grabadora de sonido empieza en Sound, cualquier otro origen en Camera. Una elección hecha a mano se mantiene.
La vista previa **Save To** se actualiza para mostrar dónde aterrizará cada origen. Esto solo cambia
la carpeta de destino; no tiene efecto si la película no tiene carpetas separadas de cámara
y de sonido (por ejemplo, **Netflix Ingest**).

---

## Reconocimiento de tarjetas

Movie settings › Source › **Recognize cards by content** (activado en una película nueva; las películas que ya tenía conservan su ajuste).
FilmCan reconoce una tarjeta por las carpetas que escribe la cámara: ARRI, RED, Sony, Canon,
Panasonic, Blackmagic, DJI, GoPro. Una unidad que solo contiene archivos WAV/BWF es una tarjeta de sonido y se
marca como Sound. Las tarjetas reconocidas reciben una insignia («Sony card») en su fila de origen y se añaden a los
orígenes al conectarse. Los destinos nunca se añaden.

También se reconocen: tarjetas Panasonic P2, Insta360, videocámaras AVCHD y cualquier otra tarjeta con una
carpeta `DCIM` estándar que contenga al menos un archivo de vídeo (cámaras de fotos, drones, teléfonos);
estas muestran una insignia simple «Camera card». Una tarjeta `DCIM` solo con fotos no se propone.

Una detección errónea se corrige con clic derecho en el origen: **Camera card**, **Sound card**,
**Not a card** o **Reset recognition**. La corrección se recuerda por unidad
(UUID del volumen).

Consulte [Numeración de rolls](./roll-numbering.md) para los nombres de roll automáticos.

---

## Patrones de inclusión / exclusión

**Incluir** (copiar solo estos):
```
*.R3D
*.MOV
*.BRAW
```

**Excluir** (omitir estos):
```
*.tmp
*/Cache/
```

**Solo copiar** (copiar solo estos, mantener estructura de carpetas):
```
*.R3D
*.BRAW
```

**Exclusiones predeterminadas**: `.DS_Store`, `.Trashes`, `.Spotlight-V100`, `.fseventsd`, `.DocumentRevisions-V100`, `.TemporaryItems`

- **Exclude** siempre manda.
- Si **Include** está relleno, **Copy-only** se ignora: use uno u otro.
- Un patrón mira el nombre de los archivos, o la ruta dentro de la tarjeta si contiene una `/`. Nunca mira el nombre de la tarjeta.
- Si los patrones dejan fuera todos los archivos de una tarjeta, FilmCan se detiene y lo dice. No se copia nada.

---

## Solución de problemas

**El origen no aparece**  
Verifique que está montado y que FilmCan puede leerlo: **Ajustes del Sistema** > **Privacidad y seguridad** > **Archivos y carpetas** > FilmCan

**Archivos incorrectos copiados**  
Revise los patrones de inclusión/exclusión

---

## Relacionado

- [Inicio rápido](../quickstart.md)
- [Options](./options.md)
