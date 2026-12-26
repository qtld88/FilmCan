<!-- lang:en -->
# FAQ

---

## Basics

**What is FilmCan?**  
Professional backup for camera cards. Copies to multiple drives with optional hash verification.

**Is it free?**  
Yes. GPL-3.0 licensed.

**Supported macOS?**  
13.0 (Ventura) and later.

**Can I copy from the Finder without opening FilmCan?**  
Yes. Select folders, or one loose file, right-click, then **Services → FilmCan Copy** (or drop them on the Dock icon). See [Quick Copy](./features/quick-copy.md).

---

## Compatibility

**Does it work with my camera?**  
It should work with any camera that mounts as storage (RED, ARRI, Sony, Canon, Panasonic, Blackmagic, GoPro, etc.).

**Network drives?**  
Not officially supported. Local drives are recommended.

---

## Verification

**How do I verify backups?**  
Choose **Verification** in **Movie settings › Copy & Verify**. `Fast check` (default) re-reads every destination file from disk and compares it with the hash taken during the copy, then re-reads samples of the card to catch a bad read. `Paranoid` also re-reads the whole source. FilmCan uses xxHash128.

**Can I stop and resume?**  
Yes. Stop is clean (no partial files), and running again looks at each destination on its own: files already backed up there, still present and still the right size are skipped, only the missing ones are copied. See [Stop & Resume](./features/stop.md).

**Hash lists?**  
Yes. One is written for every backup. With Verification Off its files are marked as never checked, so that list does not prove the copy is good. See [Hash Lists](./features/hash-lists.md).

**Does FilmCan keep the original dates?**  
Yes. Each copy gets the creation and modification dates of its source file, and the folders it fills get their source folders' dates. Folders that come only from the movie's folder settings (such as `Camera_Media`) keep today's date. It is best effort: a date that cannot be set never fails a backup.

**What if my card is failing?**  
FilmCan retries a failed read, counts slow reads, and tells you when a card looks worn, failing, or was disconnected, in [Transfer History](./features/transfer-history.md), in notifications and in the [PDF report](./features/backup-report.md). A failing or disconnected card is never sealed. Do not format it: copy it again, with another card reader if you can.

**My card already has an ascmhl folder**  
FilmCan reads it instead of copying it as media. When it can, it continues that history at each destination, so the chain lists the card's generations and FilmCan's own. If it cannot, the backup goes on as usual and a warning says why. See [Hash Lists](./features/hash-lists.md).

**Why no stills for R3D, ARRIRAW or BRAW?**  
macOS cannot decode them. FilmCan makes stills only when the camera maker's free tool is installed on the Mac; without it the report shows a file icon. See [PDF Backup Report](./features/backup-report.md).

---

## Organization

**Organize by date?**  
Yes, with a [folder template](./features/destination-presets.md#folder-and-file-templates).

**Shoot past midnight?**  
With the [shoot-day counter](./features/roll-numbering.md#shoot-day-counter), a night shoot stays on its day past midnight. If your folders use the date, set a fixed one with [Custom date in names](./features/smart-date.md), and turn it off again when the shoot day is over.

---

## Technical

**Which copy engine?**  
The FilmCan Engine handles every backup. (rsync was retired from the UI in 1.2.0.) See [Copy Engines](./features/copy-engines.md).

**Config location?**  
`~/Library/Application Support/FilmCan/configs.json`  
`~/Library/Application Support/FilmCan/presets.json`  
`~/Library/Application Support/FilmCan/history.json`

**Will I lose data if I reinstall or upgrade?**  
No, not in normal reinstall/upgrade flows. FilmCan keeps movies, their settings, and history in `~/Library/Application Support/FilmCan/`, outside the app bundle.  
If you use cleanup tools that remove Application Support, data can be deleted.

**Does it upload anything?**  
No file uploads. Transfers stay local; optional notifications (ntfy/webhook) only send status metadata.

---

## Troubleshooting

**Can't access files**  
Turn the access back on, then open FilmCan again:  
**System Settings** > **Privacy & Security** > **Files and Folders** > FilmCan

**Slow or failed backup**  
See [Troubleshooting](./troubleshooting.md).

**Report a bug**  
See [Report a bug](https://github.com/qtld88/FilmCan/issues) for bug reporting.

---

## See Also

- [Quick Start](./quickstart.md)
- [Troubleshooting](./troubleshooting.md)
- [Support](/#support)

<!-- lang:fr -->
# FAQ

---

## Bases

**Qu'est-ce que FilmCan?**  
Backup professionnel pour cartes de caméra. Copie vers plusieurs disques avec vérification de hachage facultative.

**Est-ce gratuit?**  
Oui. Sous licence GPL-3.0.

**macOS pris en charge?**  
13.0 (Ventura) et versions ultérieures.

**Puis-je copier depuis le Finder sans ouvrir FilmCan?**  
Oui. Sélectionnez des dossiers, ou un seul fichier isolé, clic droit, puis **Services → FilmCan Copy** (ou déposez-les sur l'icône du Dock). Voir [Quick Copy](./features/quick-copy.md).

---

## Compatibilité

**Fonctionne-t-il avec ma caméra?**  
Il devrait fonctionner avec toute caméra qui se monte comme stockage (RED, ARRI, Sony, Canon, Panasonic, Blackmagic, GoPro, etc.).

**Disques réseau?**  
Non officiellement pris en charge. Les disques locaux sont recommandés.

---

## Vérification

**Comment vérifier les backups?**  
Choisissez **Verification** dans **Movie settings › Copy & Verify**. `Fast check` (par défaut) relit chaque fichier de destination sur le disque et le compare au hachage calculé pendant la copie, puis relit des échantillons de la carte pour repérer une mauvaise lecture. `Paranoid` relit aussi toute la source. FilmCan utilise xxHash128.

**Puis-je arrêter et reprendre?**  
Oui. L'arrêt est propre (pas de fichiers partiels), et relancer regarde chaque destination séparément : les fichiers déjà sauvegardés dessus, toujours présents et toujours de la bonne taille sont sautés, seuls ceux qui manquent sont copiés. Voir [Arrêt et reprise](./features/stop.md).

**Listes de hachage?**  
Oui. Une liste est écrite à chaque sauvegarde. Avec Verification sur Off, ses fichiers sont marqués comme jamais contrôlés : cette liste ne prouve pas que la copie est bonne. Voir [Listes de hachage](./features/hash-lists.md).

**FilmCan garde-t-il les dates d'origine?**  
Oui. Chaque copie reçoit les dates de création et de modification de son fichier source, et les dossiers remplis reçoivent celles des dossiers sources. Les dossiers qui viennent seulement des réglages du film (comme `Camera_Media`) gardent la date du jour. C'est au mieux : une date impossible à poser n'échoue jamais un backup.

**Et si ma carte est défaillante?**  
FilmCan relance une lecture qui échoue, compte les lectures lentes et signale une carte usée, défaillante ou débranchée, dans l'[historique des transferts](./features/transfer-history.md), les notifications et le [rapport PDF](./features/backup-report.md). Une carte défaillante ou débranchée n'est jamais scellée. Ne la formatez pas : recopiez-la, avec un autre lecteur de cartes si possible.

**Ma carte contient déjà un dossier ascmhl**  
FilmCan le lit au lieu de le copier comme un média. Quand c'est possible, il poursuit cet historique sur chaque destination : la chaîne liste les générations de la carte puis celles de FilmCan. Sinon, le backup continue normalement et un avertissement explique pourquoi. Voir [Listes de hachage](./features/hash-lists.md).

**Pourquoi pas de vignettes pour R3D, ARRIRAW ou BRAW?**  
macOS ne sait pas les décoder. FilmCan ne fait des vignettes que si l'outil gratuit du fabricant de la caméra est installé sur le Mac; sinon le rapport affiche une icône de fichier. Voir [Rapport de sauvegarde PDF](./features/backup-report.md).

---

## Organisation

**Organiser par date?**  
Oui, avec un [modèle de dossiers](./features/destination-presets.md#modeles-de-dossiers-et-de-fichiers).

**Tournage après minuit?**  
Fixez une date avec [Custom date in names](./features/smart-date.md), et coupez-la une fois la journée de tournage finie.

---

## Technique

**Quel moteur de copie?**  
Le moteur FilmCan gère tous les backups. (rsync a été retiré de l'interface utilisateur dans la version 1.2.0.) Voir [Moteurs de copie](./features/copy-engines.md).

**Emplacement de la configuration?**  
`~/Library/Application Support/FilmCan/configs.json`  
`~/Library/Application Support/FilmCan/presets.json`  
`~/Library/Application Support/FilmCan/history.json`

**Vais-je perdre les données si je réinstalle ou mets à jour?**  
Non, pas lors de flux de réinstallation/mise à jour normaux. FilmCan conserve les films, leurs réglages et l'historique dans `~/Library/Application Support/FilmCan/`, en dehors du bundle d'application.  
Si vous utilisez des outils de nettoyage qui suppriment Application Support, les données peuvent être supprimées.

**Télécharge-t-elle quelque chose?**  
Pas de téléchargements de fichiers. Les transferts restent locaux; les notifications facultatives (ntfy/webhook) n'envoient que des métadonnées d'état.

---

## Dépannage

**Impossible d'accéder aux fichiers**  
Réactivez l'accès, puis rouvrez FilmCan :  
**Réglages Système** > **Confidentialité et sécurité** > **Fichiers et dossiers** > FilmCan

**Backup lent ou échoué**  
Voir [Dépannage](./troubleshooting.md).

**Signaler un bug**  
Voir [Signaler un bug](https://github.com/qtld88/FilmCan/issues) pour le signalement des bugs.

---

## Voir aussi

- [Démarrage rapide](./quickstart.md)
- [Dépannage](./troubleshooting.md)
- [Support](/#support)

<!-- lang:de -->
# Häufig gestellte Fragen

---

## Grundlagen

**Was ist FilmCan?**  
Professionelle Sicherung für Speicherkarten. Kopiert auf mehrere Laufwerke mit optionaler Hash-Verifizierung.

**Ist es kostenlos?**  
Ja. Unter GPL-3.0 lizenziert.

**Unterstütztes macOS?**  
13.0 (Ventura) und später.

**Kann ich aus dem Finder kopieren, ohne FilmCan zu öffnen?**  
Ja. Wählen Sie Ordner oder eine einzelne Datei aus, Rechtsklick, dann **Dienste → FilmCan Copy** (oder ziehen Sie sie auf das Dock-Symbol). Siehe [Quick Copy](./features/quick-copy.md).

---

## Kompatibilität

**Funktioniert es mit meiner Kamera?**  
Es sollte mit jeder Kamera funktionieren, die als Speicher angehängt wird (RED, ARRI, Sony, Canon, Panasonic, Blackmagic, GoPro, etc.).

**Netzlaufwerke?**  
Nicht offiziell unterstützt. Lokale Laufwerke werden empfohlen.

---

## Verifizierung

**Wie überprüfe ich Backups?**  
Wählen Sie **Verification** in **Movie settings › Copy & Verify**. `Fast check` (Standard) liest jede Zieldatei erneut von der Festplatte und vergleicht sie mit dem beim Kopieren berechneten Hash, dann liest es Stichproben der Karte erneut, um einen fehlerhaften Lesevorgang zu erkennen. `Paranoid` liest zusätzlich die gesamte Quelle erneut. FilmCan verwendet xxHash128.

**Kann ich anhalten und fortsetzen?**  
Ja. Der Stopp ist sauber (keine Teildateien), und beim erneuten Ausführen wird jedes Ziel einzeln geprüft: Dateien, die dort bereits gesichert und noch in der richtigen Größe vorhanden sind, werden übersprungen, nur die fehlenden werden kopiert. Siehe [Stop & Resume](./features/stop.md).

**Hash-Listen?**  
Ja. Bei jedem Backup wird eine geschrieben. Mit Verification auf Off sind ihre Dateien als nie geprüft markiert: Diese Liste beweist nicht, dass die Kopie gut ist. Siehe [Hash-Listen](./features/hash-lists.md).

**Behält FilmCan die Originaldaten?**  
Ja. Jede Kopie erhält das Erstellungs- und Änderungsdatum ihrer Quelldatei, und die befüllten Ordner erhalten das Datum der Quellordner. Ordner, die nur aus den Ordnereinstellungen des Films stammen (etwa `Camera_Media`), behalten das heutige Datum. Das geschieht nach bestem Bemühen: Ein Datum, das sich nicht setzen lässt, lässt nie eine Sicherung scheitern.

**Was, wenn meine Karte defekt ist?**  
FilmCan wiederholt einen fehlgeschlagenen Lesevorgang, zählt langsame Lesevorgänge und meldet, wenn eine Karte abgenutzt oder defekt aussieht oder getrennt wurde: im [Übertragungsverlauf](./features/transfer-history.md), in den Benachrichtigungen und im [PDF-Bericht](./features/backup-report.md). Eine defekte oder getrennte Karte wird nie versiegelt. Formatieren Sie sie nicht: Kopieren Sie sie erneut, wenn möglich mit einem anderen Kartenleser.

**Meine Karte hat schon einen ascmhl-Ordner**  
FilmCan liest ihn, statt ihn als Medium zu kopieren. Wenn es geht, setzt es diesen Verlauf auf jedem Ziel fort, sodass die Kette die Generationen der Karte und die von FilmCan auflistet. Wenn nicht, läuft die Sicherung normal weiter und eine Warnung nennt den Grund. Siehe [Hash-Listen](./features/hash-lists.md).

**Warum keine Vorschaubilder für R3D, ARRIRAW oder BRAW?**  
macOS kann sie nicht dekodieren. FilmCan erstellt Vorschaubilder nur, wenn das kostenlose Werkzeug des Kameraherstellers auf dem Mac installiert ist; sonst zeigt der Bericht ein Dateisymbol. Siehe [PDF-Sicherungsbericht](./features/backup-report.md).

---

## Organisation

**Nach Datum organisieren?**  
Ja, mit einer [Ordnervorlage](./features/destination-presets.md#ordner-und-dateivorlagen).

**Nach Mitternacht drehen?**  
Legen Sie mit [Custom date in names](./features/smart-date.md) ein festes Datum fest und schalten Sie es nach dem Drehtag wieder aus.

---

## Technisch

**Welcher Kopiermechanismus?**  
Die FilmCan Engine verwaltet jede Sicherung. (rsync wurde in Version 1.2.0 aus der Benutzeroberfläche entfernt.) Siehe [Kopiermechanismen](./features/copy-engines.md).

**Konfigurationsort?**  
`~/Library/Application Support/FilmCan/configs.json`  
`~/Library/Application Support/FilmCan/presets.json`  
`~/Library/Application Support/FilmCan/history.json`

**Verliere ich Daten, wenn ich neu installiere oder aktualisiere?**  
Nein, nicht bei normalen Neuinstallations-/Aktualisierungsflüssen. FilmCan speichert Filme, ihre Einstellungen und den Verlauf in `~/Library/Application Support/FilmCan/`, außerhalb des App-Bundles.  
Wenn Sie Bereinigungstools verwenden, die Application Support entfernen, können Daten gelöscht werden.

**Lädt sie etwas hoch?**  
Keine Datei-Uploads. Transfers bleiben lokal; optionale Benachrichtigungen (ntfy/webhook) senden nur Statusmetadaten.

---

## Fehlerbehebung

**Auf Dateien kann nicht zugegriffen werden**  
Schalten Sie den Zugriff wieder ein und öffnen Sie FilmCan neu:  
**Systemeinstellungen** > **Datenschutz & Sicherheit** > **Dateien und Ordner** > FilmCan

**Langsame oder fehlgeschlagene Sicherung**  
Siehe [Fehlerbehebung](./troubleshooting.md).

**Fehler melden**  
Siehe [Fehler melden](https://github.com/qtld88/FilmCan/issues) für die Fehlerberichterstattung.

---

## Siehe auch

- [Schnellstart](./quickstart.md)
- [Fehlerbehebung](./troubleshooting.md)
- [Unterstützung](/#support)

<!-- lang:es -->
# Preguntas frecuentes

---

## Conceptos básicos

¿Qué es FilmCan?
Copia de seguridad profesional para tarjetas de cámara. Copia a múltiples unidades con verificación de hash opcional.

¿Es gratis?
Sí. Licencia GPL-3.0.

¿macOS compatible?
13.0 (Ventura) y posterior.

¿Puedo copiar desde el Finder sin abrir FilmCan?
Sí. Seleccione carpetas, o un solo archivo suelto, clic derecho y luego Servicios → FilmCan Copy (o suéltelos en el icono del Dock). Consulte [Quick Copy](./features/quick-copy.md).

---

## Compatibilidad

¿Funciona con mi cámara?
Debería funcionar con cualquier cámara que se monte como almacenamiento (RED, ARRI, Sony, Canon, Panasonic, Blackmagic, GoPro, etc.).

¿Unidades de red?
No oficialmente compatible. Se recomiendan las unidades locales.

---

## Verificación

¿Cómo verifico las copias de seguridad?
Elija **Verification** en **Movie settings › Copy & Verify**. `Fast check` (predeterminado) relee cada archivo de destino del disco y lo compara con el hash calculado durante la copia, y luego relee muestras de la tarjeta para detectar una mala lectura. `Paranoid` relee además todo el origen. FilmCan utiliza xxHash128.

¿Puedo detener y reanudar?
Sí. La parada es limpia (sin archivos parciales), y al volver a ejecutar se mira cada destino por separado: los archivos ya respaldados en él, aún presentes y con el tamaño correcto, se omiten, solo se copian los que faltan. Ver [Detener y reanudar](./features/stop.md).

¿Listas de hash?
Sí. Se escribe una en cada copia. Con Verification en Off, sus archivos quedan marcados como nunca comprobados: esa lista no prueba que la copia sea buena. Ver [Listas de hash](./features/hash-lists.md).

**¿FilmCan conserva las fechas originales?**  
Sí. Cada copia recibe las fechas de creación y modificación de su archivo de origen, y las carpetas que rellena reciben las de las carpetas de origen. Las carpetas que solo vienen de los ajustes de la película (como `Camera_Media`) conservan la fecha de hoy. Es un esfuerzo razonable: una fecha que no se puede fijar nunca hace fallar un respaldo.

**¿Y si mi tarjeta está fallando?**  
FilmCan reintenta una lectura fallida, cuenta las lecturas lentas e indica cuándo una tarjeta parece desgastada, defectuosa o se desconectó, en el [Historial de transferencias](./features/transfer-history.md), en las notificaciones y en el [informe PDF](./features/backup-report.md). Una tarjeta defectuosa o desconectada nunca se sella. No la formatee: cópiela de nuevo, con otro lector de tarjetas si puede.

**Mi tarjeta ya tiene una carpeta ascmhl**  
FilmCan la lee en lugar de copiarla como medio. Cuando puede, continúa ese historial en cada destino, de modo que la cadena lista las generaciones de la tarjeta y las de FilmCan. Si no puede, el respaldo sigue con normalidad y un aviso explica el motivo. Ver [Listas de hash](./features/hash-lists.md).

**¿Por qué no hay miniaturas para R3D, ARRIRAW o BRAW?**  
macOS no puede decodificarlos. FilmCan solo crea miniaturas si la herramienta gratuita del fabricante de la cámara está instalada en el Mac; si no, el informe muestra un icono de archivo. Ver [Informe de respaldo en PDF](./features/backup-report.md).

---

## Organización

¿Organizar por fecha?
Sí, con una [plantilla de carpetas](./features/destination-presets.md#plantillas-de-carpetas-y-archivos).

¿Grabar después de la medianoche?
Fije una fecha con [Custom date in names](./features/smart-date.md) y desactívela cuando termine la jornada de rodaje.

---

## Técnico

¿Cuál es el motor de copia?
El motor FilmCan maneja cada backup. (rsync se retiró de la interfaz de usuario en 1.2.0.) Ver [Motores de copia](./features/copy-engines.md).

¿Ubicación de la configuración?
`~/Library/Application Support/FilmCan/configs.json`
`~/Library/Application Support/FilmCan/presets.json`
`~/Library/Application Support/FilmCan/history.json`

¿Perderé datos si reinstalo o actualizo?
No, no en flujos normales de reinstalación/actualización. FilmCan mantiene las películas, sus ajustes y el historial en `~/Library/Application Support/FilmCan/`, fuera del paquete de la aplicación.
Si utiliza herramientas de limpieza que eliminen Application Support, los datos pueden ser eliminados.

¿Carga algo?
Sin cargas de archivos. Las transferencias se mantienen locales; las notificaciones opcionales (ntfy/webhook) solo envían metadatos de estado.

---

## Solución de problemas

¿No se puede acceder a los archivos?
Vuelva a activar el acceso y abra FilmCan de nuevo:  
**Ajustes del Sistema** > **Privacidad y seguridad** > **Archivos y carpetas** > FilmCan

¿Copia de seguridad lenta o fallida?
Ver [Solución de problemas](./troubleshooting.md).

¿Reportar un error?
Ver [Reportar un error](https://github.com/qtld88/FilmCan/issues) para informar de errores.

---

## Ver también

- [Inicio rápido](./quickstart.md)
- [Solución de problemas](./troubleshooting.md)
- [Soporte](/#support)
