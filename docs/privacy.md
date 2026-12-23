<!-- lang:en -->
# Privacy Policy

FilmCan is a local macOS app. It does not require an account and it does not include analytics, tracking, or advertising SDKs.

## What FilmCan Processes
- File and folder paths you choose as sources and destinations.
- Drive metadata needed to show capacity and availability.
- Optional log files (if enabled) and hash lists generated on successful transfers when hash verification is enabled.
- Local history of transfers you run.

All of this stays on your device.

## What FilmCan Sends Off-Device
By default:
- **Update check**: about once a day, FilmCan reads the list of versions on filmcan.eu. Nothing about your files or drives is sent.

Only if you enable it:
- **Phone notifications**: in QR code mode the messages go through the public server ntfy.sh, on a random channel only you know. In custom mode they go to the server you enter.
- **Webhooks**: a message goes to the address you enter.
- Your notification template sets the text. A webhook also always sends a `fields` block, whatever the template says: movie, card and drive names, number and size of the files, duration, result, and the error or card warning if there is one. Full paths are left out unless you turn them on.

FilmCan does not send files, hashes, or logs to FilmCan servers (there are none).

## What FilmCan Writes on a Card
Two small hidden files at the root of the card, never your clips:
- `.filmcan/seal.json`, once every destination is proven. It is what shows **Backed up & verified** next to the card.
- `.metadata_never_index`, so that macOS does not index an external card or drive during the copy. Turn it off in Settings › General, **Disable Spotlight indexing on backup drives**.

## Storage Locations
FilmCan stores local data such as movie settings and history in its app support folder. Logs and hash lists are stored in the locations you choose (destinations or custom log folders). You can delete movies and history from within the app, and remove the app support folder to clear local settings.

## Contact
If you have questions, see [Support](/#support).

<!-- lang:fr -->
# Politique de confidentialité

FilmCan est une application macOS locale. Elle ne nécessite pas de compte et n'inclut pas de kits de suivi analytique, de publicités ou d'outils de traçage.

## Ce que FilmCan traite
- Les chemins de fichiers et de dossiers que vous choisissez comme sources et destinations.
- Les métadonnées du disque nécessaires pour afficher la capacité et la disponibilité.
- Les fichiers journaux optionnels (s'ils sont activés) et les listes de hash générées lors de transferts réussis quand la vérification de hash est activée.
- L'historique local des transferts que vous effectuez.

Tout cela reste sur votre appareil.

## Ce que FilmCan envoie à l'extérieur
Par défaut :
- **Recherche de mise à jour** : environ une fois par jour, FilmCan lit la liste des versions sur filmcan.eu. Rien sur vos fichiers ou vos disques n'est envoyé.

Uniquement si vous l'activez :
- **Notifications sur le téléphone** : en mode QR code, les messages passent par le serveur public ntfy.sh, sur un canal aléatoire que vous seul connaissez. En mode personnalisé, ils vont au serveur que vous indiquez.
- **Webhooks** : un message part à l'adresse que vous indiquez.
- Votre modèle de notification définit le texte. Un webhook envoie aussi toujours un bloc `fields`, quel que soit le modèle : noms du film, de la carte et des disques, nombre et taille des fichiers, durée, résultat, et l'erreur ou l'alerte de carte s'il y en a une. Les chemins complets n'y sont que si vous l'activez.

FilmCan n'envoie pas de fichiers, de hashes ou de journaux aux serveurs FilmCan (il n'y en a aucun).

## Ce que FilmCan écrit sur une carte
Deux petits fichiers cachés à la racine de la carte, jamais vos clips :
- `.filmcan/seal.json`, une fois que chaque destination est prouvée. C'est lui qui affiche **Backed up & verified** à côté de la carte.
- `.metadata_never_index`, pour que macOS n'indexe pas une carte ou un disque externe pendant la copie. À couper dans Settings › General, **Disable Spotlight indexing on backup drives**.

## Emplacements de stockage
FilmCan stocke les données locales telles que les présets et l'historique dans son dossier de support d'application. Les journaux et les listes de hash sont stockés dans les emplacements que vous choisissez (destinations ou dossiers journaux personnalisés). Vous pouvez supprimer les présets et l'historique depuis l'application et supprimer le dossier de support d'application pour effacer les paramètres locaux.

## Contact
Si vous avez des questions, voir [Support](/#support).

<!-- lang:de -->
# Datenschutzrichtlinie

FilmCan ist eine lokale macOS-App. Sie benötigt kein Konto und enthält keine Analyse-, Tracking- oder Werbe-SDKs.

## Was FilmCan verarbeitet
- Datei- und Ordnerpfade, die Sie als Quellen und Ziele wählen.
- Laufwerk-Metadaten, die zur Anzeige von Kapazität und Verfügbarkeit erforderlich sind.
- Optionale Protokolldateien (falls aktiviert) und Hash-Listen, die bei erfolgreichen Übertragungen generiert werden, wenn die Hash-Verifizierung aktiviert ist.
- Lokale Historik der von Ihnen durchgeführten Übertragungen.

All dies bleibt auf Ihrem Gerät.

## Was FilmCan nach außen sendet
Standardmäßig:
- **Suche nach Updates**: Etwa einmal am Tag liest FilmCan die Versionsliste auf filmcan.eu. Über Ihre Dateien oder Laufwerke wird nichts gesendet.

Nur falls Sie dies aktivieren:
- **Benachrichtigungen auf dem Telefon**: Im QR-Code-Modus laufen die Nachrichten über den öffentlichen Server ntfy.sh, auf einem zufälligen Kanal, den nur Sie kennen. Im eigenen Modus gehen sie an den Server, den Sie eintragen.
- **Webhooks**: Eine Nachricht geht an die Adresse, die Sie eintragen.
- Ihre Benachrichtigungsvorlage bestimmt den Text. Ein Webhook sendet unabhängig von der Vorlage immer auch einen Block `fields`: Namen von Film, Karte und Laufwerken, Anzahl und Größe der Dateien, Dauer, Ergebnis sowie Fehler oder Kartenwarnung, falls vorhanden. Vollständige Pfade nur, wenn Sie das einschalten.

FilmCan sendet keine Dateien, Hashes oder Protokolle an FilmCan-Server (es gibt keine).

## Was FilmCan auf eine Karte schreibt
Zwei kleine versteckte Dateien im Stammverzeichnis der Karte, nie Ihre Clips:
- `.filmcan/seal.json`, sobald jedes Ziel nachgewiesen ist. Daraus entsteht **Backed up & verified** neben der Karte.
- `.metadata_never_index`, damit macOS eine externe Karte oder ein Laufwerk während des Kopierens nicht indexiert. Abschaltbar unter Settings › General, **Disable Spotlight indexing on backup drives**.

## Speicherorte
FilmCan speichert lokale Daten wie Voreinstellungen und Historik in seinem App-Supportordner. Protokolle und Hash-Listen werden an den Orten gespeichert, die Sie wählen (Ziele oder benutzerdefinierte Protokollordner). Sie können Voreinstellungen und Historik aus der App löschen und den App-Supportordner entfernen, um lokale Einstellungen zu löschen.

## Kontakt
Wenn Sie Fragen haben, siehe [Support](/#support).

<!-- lang:es -->
# Política de privacidad

FilmCan es una aplicación macOS local. No requiere una cuenta y no incluye SDK de análisis, seguimiento o publicidad.

## Qué procesa FilmCan
- Rutas de archivos y carpetas que elige como origen y destino.
- Metadatos de unidad necesarios para mostrar capacidad y disponibilidad.
- Archivos de registro opcionales (si está habilitado) y listas de hash generadas en transferencias exitosas cuando la verificación de hash está habilitada.
- Historial local de transferencias que realiza.

Todo esto permanece en su dispositivo.

## Qué FilmCan envía fuera del dispositivo
Por defecto:
- **Búsqueda de actualizaciones**: más o menos una vez al día, FilmCan lee la lista de versiones en filmcan.eu. No se envía nada sobre sus archivos o discos.

Solo si lo habilita:
- **Notificaciones en el teléfono**: en el modo de código QR, los mensajes pasan por el servidor público ntfy.sh, en un canal aleatorio que solo usted conoce. En el modo personalizado van al servidor que indique.
- **Webhooks**: se envía un mensaje a la dirección que indique.
- Su plantilla de notificación define el texto. Un webhook envía además siempre un bloque `fields`, diga lo que diga la plantilla: nombres de la película, la tarjeta y los discos, número y tamaño de los archivos, duración, resultado, y el error o aviso de tarjeta si lo hay. Las rutas completas solo si lo activa.

FilmCan no envía archivos, hashes o registros a servidores de FilmCan (no hay ninguno).

## Qué escribe FilmCan en una tarjeta
Dos pequeños archivos ocultos en la raíz de la tarjeta, nunca sus clips:
- `.filmcan/seal.json`, cuando cada destino está probado. Es lo que muestra **Backed up & verified** junto a la tarjeta.
- `.metadata_never_index`, para que macOS no indexe una tarjeta o un disco externo durante la copia. Se desactiva en Settings › General, **Disable Spotlight indexing on backup drives**.

## Ubicaciones de almacenamiento
FilmCan almacena datos locales como presets e historial en su carpeta de soporte de aplicación. Los registros y listas de hash se almacenan en las ubicaciones que elige (destinos o carpetas de registro personalizadas). Puede eliminar presets e historial desde la aplicación y quitar la carpeta de soporte de aplicación para borrar la configuración local.

## Contacto
Si tiene preguntas, consulte [Support](/#support).
