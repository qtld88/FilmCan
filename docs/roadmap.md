<!-- lang:en -->
# Roadmap

Where FilmCan is heading. Not a promise of dates, a direction. Order is rough priority, not a schedule.

---

## Shipped

- **Unreleased**, PDF backup report also as CSV and JSON (with Sony camera values and RAW stills), card health checks (retries, slow reads, failing card never sealed), Fast verify spot-check of the card, original file and folder dates kept, a card's own ASC MHL history continued, double-click a `.filmcan-movie` file. Also a full check of the app with 197 fixes, among them: **Stop Now**, a clip whose date changed is read again before it is skipped, files that could not be read are no longer reported as damaged, a notification when FilmCan waits for your answer.
- **1.5.0**, Quick Copy: copy from the Finder (Services menu or Dock drop) with the FilmCan engine, no main window; Catalog of every roll and the drives that hold it; a PDF report per destination; roll numbering; camera card recognition.
- **1.4.2**, integrity and settings fixes: verification re-reads for real, lists without duplicates, free space added up per drive, an unreadable settings file is set aside instead of erased.
- **1.4.1**, same-name card disambiguation (two cards named the same no longer merge), smarter resume vs. new-card detection, faster startup cleanup on full drives.
- **1.4.0**, stable and honest ETA (no more roller-coaster estimates), instant tab switching and options panels.
- **1.3.0**, Netflix Camera/Sound routing (per-source toggle, sound auto-detect, editable folder templates), ASC MHL vs simple hidden hash list, per-destination resume + full-job progress, live per-destination failure surfacing.
- **1.2.x**, Single Swift copy engine (FanOut), rsync engine removed, ASC MHL chain of custody.

---

## Next

### Automatic media classification
Detect **video vs sound clips** by container/extension and route them automatically, so the Camera/Sound switch no longer has to be set by hand on a mixed source. (Sound recorder cards are already recognised.)

### Corrupted-file detection
Go beyond checksum-mismatch: flag clips that are **structurally broken** (truncated, unreadable headers) during or after copy, and surface them per destination.


---

## Want to influence this?

Open an issue or start a discussion on [GitHub](https://github.com/qtld88/FilmCan). Real-world camera-card workflows shape what gets built first.

<!-- lang:fr -->
# Feuille de route

Vers où se dirige FilmCan. Pas une promesse de dates, une direction. L'ordre est une priorité approximative, pas un calendrier.

---

## Livré

- **Non publié**, rapport de backup PDF aussi en CSV et JSON (avec les valeurs caméra Sony et les images RAW), contrôle de santé de la carte (nouvelles tentatives, lectures lentes, carte défaillante jamais scellée), contrôle par échantillons de la carte en vérification Fast, dates d'origine des fichiers et dossiers conservées, historique ASC MHL propre à la carte poursuivi, double-clic sur un fichier `.filmcan-movie`. Et une vérification complète de l'app avec 197 corrections, dont : **Stop Now**, un clip dont la date a changé est relu avant d'être sauté, les fichiers illisibles ne sont plus annoncés comme abîmés, une notification quand FilmCan attend votre réponse.
- **1.5.0**, Quick Copy : copie depuis le Finder (menu Services ou dépôt sur le Dock) avec le moteur FilmCan, sans fenêtre principale ; Catalog de chaque roll et des disques qui le contiennent ; un rapport PDF par destination ; numérotation des rolls ; reconnaissance des cartes caméra.
- **1.4.2**, corrections d'intégrité et de réglages : la vérification relit vraiment, listes sans doublons, place libre additionnée par disque, un fichier de réglages illisible est mis de côté au lieu d'être effacé.
- **1.4.1**, désambiguation des cartes de même nom (deux cartes du même nom ne fusionnent plus), détection plus intelligente de la reprise par rapport aux nouvelles cartes, nettoyage de démarrage plus rapide sur les disques pleins.
- **1.4.0**, ETA stable et honnête (pas plus d'estimations en montagnes russes), commutation instantanée des onglets et panneaux d'options.
- **1.3.0**, routage Netflix Camera/Sound (bascule par source, auto-détection du son, modèles de dossier modifiables), ASC MHL par rapport à la liste de hash masquée simple, reprise par destination et progression du travail complet, surfaçage des pannes en direct par destination.
- **1.2.x**, moteur de copie Swift unique (FanOut), moteur rsync supprimé, chaîne de contrôle ASC MHL.

---

## Prochain

### Classification automatique des médias
Détectez les **clips vidéo par rapport aux clips son** par conteneur/extension et les acheminer automatiquement, de sorte que l'interrupteur Camera/Sound n'ait plus à être réglé à la main sur une source mixte. (Les cartes d'enregistreur son sont déjà reconnues.)

### Détection de fichiers corrompus
Allez au-delà de l'erreur de somme de contrôle : marquez les clips **structurellement cassés** (tronqués, en-têtes illisibles) pendant ou après la copie, et surfacez-les par destination.


---

## Voulez-vous influencer cela?

Ouvrez un problème ou commencez une discussion sur [GitHub](https://github.com/qtld88/FilmCan). Les flux de travail réels des cartes de caméra façonnent ce qui est construit en premier.

<!-- lang:de -->
# Roadmap

Wo FilmCan hingeht. Kein Versprechen von Daten, eine Richtung. Die Reihenfolge ist eine ungefähre Priorität, kein Zeitplan.

---

## Versand

- **Unveröffentlicht**, PDF-Backup-Bericht auch als CSV und JSON (mit Sony-Kamerawerten und RAW-Standbildern), Kartenzustandsprüfung (Wiederholungen, langsame Lesevorgänge, defekte Karte wird nie versiegelt), Stichprobenprüfung der Karte bei Fast-Verifizierung, Originaldaten von Dateien und Ordnern bleiben erhalten, der eigene ASC-MHL-Verlauf einer Karte wird fortgesetzt, Doppelklick auf eine `.filmcan-movie`-Datei. Dazu eine vollständige Prüfung der App mit 197 Korrekturen, darunter: **Stop Now**, ein Clip mit geändertem Datum wird vor dem Überspringen erneut gelesen, nicht lesbare Dateien gelten nicht mehr als beschädigt, eine Benachrichtigung, wenn FilmCan auf Ihre Antwort wartet.
- **1.5.0**, Quick Copy: Kopieren aus dem Finder (Dienste-Menü oder Dock) mit der FilmCan-Engine, ohne Hauptfenster; Catalog aller Rolls und der Laufwerke, auf denen sie liegen; ein PDF-Bericht pro Ziel; Roll-Nummerierung; Erkennung von Kamerakarten.
- **1.4.2**, Korrekturen an Integrität und Einstellungen: Die Verifizierung liest wirklich zurück, Listen ohne Duplikate, freier Platz pro Laufwerk summiert, eine unlesbare Einstellungsdatei wird beiseitegelegt statt gelöscht.
- **1.4.1**, Disambiguierung von Karten mit gleichem Namen (zwei Karten mit gleichem Namen werden nicht mehr zusammengeführt), intelligentere Wiederaufnahme- und neue Kartenerkennung, schnellere Bereinigung beim Start auf vollen Laufwerken.
- **1.4.0**, stabile und ehrliche ETA (keine bergauf-bergab-Schätzungen mehr), sofortiger Registerkartenwechsel und Optionsbedienfelder.
- **1.3.0**, Netflix Camera/Sound-Routing (pro-Quellen-Schalter, Sound-Autoerkennung, bearbeitbare Ordnervorlagen), ASC MHL versus einfache versteckte Hash-Liste, pro-Ziel-Wiederaufnahme und vollständiger Job-Fortschritt, Live-Pro-Ziel-Fehlerauftritt.
- **1.2.x**, Single Swift copy engine (FanOut), rsync engine entfernt, ASC MHL chain of custody.

---

## Nächstes

### Automatische Medieneinstufung
Erkennen Sie **Video- versus Tonclips** nach Container/Erweiterung und leiten Sie sie automatisch weiter, damit der Camera/Sound-Umschalter bei gemischten Quellen nicht mehr von Hand gesetzt werden muss. (Tonrekorder-Karten werden bereits erkannt.)

### Beschädigte Dateierkennung
Gehen Sie über eine Checksummen-Nichtübereinstimmung hinaus: kennzeichnen Sie Clips, die **strukturell beschädigt** sind (gekürzt, nicht lesbare Header) während oder nach der Kopie, und zeigen Sie sie pro Ziel an.


---

## Möchten Sie dies beeinflussen?

Öffnen Sie ein Problem oder starten Sie eine Diskussion auf [GitHub](https://github.com/qtld88/FilmCan). Echte Kamerakartenarbeitsabläufe prägen, was zuerst erstellt wird.

<!-- lang:es -->
# Hoja de ruta

Hacia dónde se dirige FilmCan. No es una promesa de fechas, es una dirección. El orden es una prioridad aproximada, no un cronograma.

---

## Enviado

- **Sin publicar**, informe de backup en PDF también en CSV y JSON (con valores de cámara Sony e imágenes RAW), control del estado de la tarjeta (reintentos, lecturas lentas, una tarjeta defectuosa nunca se sella), comprobación por muestras de la tarjeta en la verificación Fast, fechas originales de archivos y carpetas conservadas, se continúa el historial ASC MHL propio de la tarjeta, doble clic en un archivo `.filmcan-movie`. Y una revisión completa de la app con 197 correcciones, entre ellas: **Stop Now**, un clip cuya fecha ha cambiado se relee antes de omitirlo, los archivos que no se pudieron leer ya no se dan por dañados, una notificación cuando FilmCan espera su respuesta.
- **1.5.0**, Quick Copy: copia desde el Finder (menú Servicios o arrastrar al Dock) con el motor de FilmCan, sin ventana principal; Catalog de cada roll y de los discos que lo contienen; un informe PDF por destino; numeración de rolls; reconocimiento de tarjetas de cámara.
- **1.4.2**, correcciones de integridad y ajustes: la verificación relee de verdad, listas sin duplicados, espacio libre sumado por disco, un archivo de ajustes ilegible se aparta en lugar de borrarse.
- **1.4.1**, desambiguación de tarjetas con el mismo nombre (dos tarjetas con el mismo nombre ya no se fusionan), detección de reanudación versus tarjeta nueva más inteligente, limpieza de inicio más rápida en unidades llenas.
- **1.4.0**, ETA estable y honesto (sin más estimaciones de montaña rusa), cambio de pestañas instantáneo y paneles de opciones.
- **1.3.0**, enrutamiento de Netflix Camera/Sound (alternancia por origen, autodetección de sonido, plantillas de carpeta editables), ASC MHL versus lista de hash oculta simple, reanudación por destino y progreso del trabajo completo, surfaceo de falla en directo por destino.
- **1.2.x**, motor de copias Swift único (FanOut), motor rsync eliminado, cadena de custodia ASC MHL.

---

## Próximo

### Clasificación automática de medios
Detecte **clips de video versus clips de sonido** por contenedor/extensión y enrútelos automáticamente, para no tener que ajustar a mano el interruptor Camera/Sound en un origen mixto. (Las tarjetas de grabadora de sonido ya se reconocen.)

### Detección de archivos dañados
Vaya más allá de la falta de coincidencia de suma de verificación: marque clips que estén **estructuralmente rotos** (truncados, encabezados ilegibles) durante o después de la copia, y muéstrelos por destino.


---

## ¿Quiere influir en esto?

Abra un problema o inicie una discusión en [GitHub](https://github.com/qtld88/FilmCan). Los flujos de trabajo reales de tarjetas de cámara dan forma a lo que se construye primero.
