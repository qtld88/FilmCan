<!-- lang:en -->
# Troubleshooting

Quick fixes for common issues.

For detailed error codes, see [Transfer Errors Reference](./reference/transfer-errors.md).

---

## App Won’t Launch

- macOS 15 and later: **System Settings** > **Privacy & Security** > **Open Anyway** (bypass Gatekeeper)
- macOS 13 and 14: right-click > Open (bypass Gatekeeper)
- Re-download the DMG
- Restart your Mac

---

## Permissions

**Can’t access files**  
**System Settings** > **Privacy & Security** > **Files and Folders** > FilmCan, turn on the access that is missing (Removable Volumes for cards and drives), then open FilmCan again. If that does not help, add FilmCan under **Full Disk Access**.

**No notifications**  
**System Settings** > **Notifications** > FilmCan > Enable

**Webhook not working**  
- Check the webhook URL and internet connection
- Verify your endpoint accepts JSON POST requests

---

## Transfer Issues

**Won’t start**  
- Source is mounted and readable
- Destination is writable with free space
- Check safety warnings in the UI

**Error details**  
- During a run, FilmCan shows the failure reason under each destination’s progress bar.  
- After a run, the same reason is stored in Transfer History.

**Stuck or slow**  
- Large files take time (check drive activity)
- Try sequential mode instead of parallel
- Close other disk-intensive apps
- Check cables and drive health

**Incomplete**  
- Check destination has space
- Review the log file at the configured log folder (if logs are enabled)
- Resume or re-run

---

## Sources & Destinations

**Source not detected**  
- Reconnect card reader
- Try another USB port
- Check if mounted: `/Volumes/`

**Destination full**  
- Free up space or use another drive
- Check permissions

**Wrong organization**  
- Verify organization preset settings
- Check Smart Date (Custom date for tokens)

---

## Verification

**Verification failed**
- If using FilmCan Engine with paranoid verify, the failed drive(s) show a **Retry** button under their progress row
- Choose **From sibling** to rebuild the failed drive from a verified neighbor’s MHL (the source card no longer needs to be mounted)
- Choose **From source** if the original card is still mounted and you want a fresh re-copy of just that drive
- For rsync: re-copy the file, run **Disk Utility** > **First Aid**, try another drive
- If re-checking from history passes, this was likely a drive write-cache timing issue, the drive didn’t fully flush before verify ran. If it happens repeatedly on the same drive, check drive health.

**Hash list not found**
- Confirm the destination is mounted, then look where **Checksum list format** puts the list: `<roll>/ascmhl/` with ASC MHL (the default), `<destination>/.filmcan/hashlists/` (hidden) with Simple
- FilmCan Engine writes one MHL per source root (e.g. `CARD_A001.mhl`) aggregating every file
- Re-run the backup to generate a new hash list
- Hash lists are created automatically whenever hash verification is enabled

**"DO NOT UNPLUG" banner stays on**
- Some external/USB drives are flagged as needing a full cache flush before FilmCan trusts the write
- The banner clears once the drive’s verify phase finishes
- If it persists after the run completes, the drive’s cache may not have flushed cleanly, see the os_log warnings in Console.app, filtered to subsystem `com.filmcan.app`

---

## Card Health

**Failing card / Worn card**
- Failing: some reads failed every try or gave different data twice. Do not format the card. Copy it again, with another card reader if you can. FilmCan never seals it.
- Worn: every read worked in the end, but some needed retries or were slow. The backup is fine and the card is sealed. Stop using the card when you can.

**Card disconnected**
- The card was pulled out or lost power during the copy. Reconnect it (try another port or reader) and run the backup again; it resumes where it stopped.

**A red alert about the card's own ASC MHL history**
- The card's history records a different checksum than FilmCan read. The backup is kept, but treat the card as suspect: copy it again, ideally with another reader.

**"The card's own ASC MHL history was not continued" (warning)**
- Your media was backed up and verified normally. FilmCan could not safely carry the card's history over (for example the layout is not "Copy folder contents", or a listed file is missing), so the destination history starts with FilmCan's own hash list. The refused history is kept in the roll's `.filmcan/card-ascmhl-refused/` folder.

**"The card could not be read a second time"**
- Fast kept the copies because they match the checksum read during the copy, but the card could not be read again to confirm. Run the backup again with the card connected: the card is sealed once those files read the same.

---

## Still Stuck?

- [FAQ](./faq.md)
- [Transfer Errors Reference](./reference/transfer-errors.md)
- [Report a bug](https://github.com/qtld88/FilmCan/issues)

<!-- lang:fr -->
# Dépannage

Correctifs rapides pour les problèmes courants.

Pour les codes d’erreur détaillés, voir [Référence des erreurs de transfert](./reference/transfer-errors.md).

---

## L’application ne démarre pas

- macOS 15 et versions ultérieures : **System Settings** > **Privacy & Security** > **Open Anyway** (contourner Gatekeeper)
- macOS 13 et 14 : clic droit > Ouvrir (contourner Gatekeeper)
- Retéléchargez le DMG
- Redémarrez votre Mac

---

## Permissions

**Impossible d’accéder aux fichiers**  
**Réglages Système** > **Confidentialité et sécurité** > **Fichiers et dossiers** > FilmCan, activez l'accès qui manque (Volumes amovibles pour les cartes et les disques), puis rouvrez FilmCan. Si cela ne suffit pas, ajoutez FilmCan dans **Accès complet au disque**.

**Pas de notifications**  
**System Settings** > **Notifications** > FilmCan > Activer

**Le webhook ne fonctionne pas**  
- Vérifiez l’URL du webhook et la connexion internet
- Vérifiez que votre endpoint accepte les demandes JSON POST

---

## Problèmes de transfert

**Ne démarre pas**  
- La source est montée et lisible
- La destination est accessible en écriture avec de l’espace libre
- Vérifiez les avertissements de sécurité dans l’interface

**Détails des erreurs**  
- Pendant une exécution, FilmCan affiche la raison de l’échec sous la barre de progression de chaque destination.  
- Après une exécution, la même raison est stockée dans l’historique des transferts.

**Bloqué ou lent**  
- Les fichiers volumineux prennent du temps (vérifiez l’activité du disque)
- Essayez le mode séquentiel au lieu du mode parallèle
- Fermez les autres applications gourmandes en disque
- Vérifiez les câbles et la santé du disque

**Incomplète**  
- Vérifiez que la destination a de l’espace
- Consultez le fichier journal dans le dossier journal configuré (si les journaux sont activés)
- Reprenez ou réexécutez

---

## Sources et destinations

**Source non détectée**  
- Reconnectez le lecteur de carte
- Essayez un autre port USB
- Vérifiez si elle est montée: `/Volumes/`

**Destination pleine**  
- Libérez de l’espace ou utilisez un autre disque
- Vérifiez les permissions

**Organisation erronée**  
- Vérifiez les paramètres du préset d’organisation
- Vérifiez Smart Date (Date personnalisée pour les tokens)

---

## Vérification

**Vérification échouée**
- Si vous utilisez FilmCan Engine avec vérification paranoïaque, le ou les disques défaillants affichent un bouton **Retry** sous leur ligne de progression
- Choisissez **From sibling** pour reconstruire le disque défaillant à partir du MHL d’un voisin vérifié (la carte source n’a plus besoin d’être montée)
- Choisissez **From source** si la carte d’origine est toujours montée et que vous souhaitez une re-copie fraîche de ce disque uniquement
- Pour rsync: re-copiez le fichier, exécutez **Disk Utility** > **First Aid**, essayez un autre disque
- Si la re-vérification depuis l’historique réussit, c’était probablement un problème de timing du cache d’écriture du disque, le disque ne s’était pas complètement vidé avant que la vérification ne s’exécute. Si cela se reproduit régulièrement sur le même disque, vérifiez la santé du disque.

**Liste de hachage non trouvée**
- Confirmez que la destination est montée, puis regardez là où **Checksum list format** range la liste : `<roll>/ascmhl/` avec ASC MHL (par défaut), `<destination>/.filmcan/hashlists/` (caché) avec Simple
- FilmCan Engine écrit un MHL par racine de source (par exemple `CARD_A001.mhl`) en agrégeant chaque fichier
- Re-exécutez le backup pour générer une nouvelle liste de hachage
- Les listes de hachage sont créées automatiquement chaque fois que la vérification de hachage est activée

**La bannière "DO NOT UNPLUG" reste affichée**
- Certains disques externes/USB sont signalés comme ayant besoin d’un vidage complet du cache avant que FilmCan ne fasse confiance à l’écriture
- La bannière s’efface une fois la phase de vérification du disque terminée
- Si elle persiste après la fin de l’exécution, le cache du disque n’a peut-être pas été vidé correctement. Consultez les avertissements os_log dans Console.app, filtrés par le sous-système `com.filmcan.app`

---

## Santé de la carte

**Failing card / Worn card**
- Failing : des lectures ont échoué à chaque essai ou donné deux fois des données différentes. Ne formatez pas la carte. Copiez-la de nouveau, avec un autre lecteur si possible. FilmCan ne la scelle jamais.
- Worn : chaque lecture a fini par réussir, mais certaines ont demandé des essais ou étaient lentes. Le backup est bon et la carte est scellée. Cessez d'utiliser la carte dès que possible.

**Card disconnected**
- La carte a été retirée ou a perdu l'alimentation pendant la copie. Reconnectez-la (essayez un autre port ou lecteur) et relancez le backup ; il reprend là où il s'est arrêté.

**Une alerte rouge sur l'historique ASC MHL propre à la carte**
- L'historique de la carte enregistre un checksum différent de celui lu par FilmCan. Le backup est conservé, mais considérez la carte comme suspecte : copiez-la de nouveau, idéalement avec un autre lecteur.

**« The card's own ASC MHL history was not continued » (avertissement)**
- Vos médias ont été sauvegardés et vérifiés normalement. FilmCan n'a pas pu reprendre l'historique de la carte en toute sécurité (par exemple l'organisation n'est pas « Copy folder contents », ou un fichier listé manque), donc l'historique de la destination commence avec la liste de hash propre de FilmCan. L'historique refusé est gardé dans le dossier `.filmcan/card-ascmhl-refused/` du rouleau.

**« The card could not be read a second time »**
- Fast a gardé les copies car elles correspondent au checksum lu pendant la copie, mais la carte n'a pas pu être relue pour confirmer. Relancez le backup avec la carte connectée : la carte est scellée une fois que ces fichiers se relisent à l'identique.

---

## Toujours bloqué?

- [FAQ](./faq.md)
- [Référence des erreurs de transfert](./reference/transfer-errors.md)
- [Signaler un bug](https://github.com/qtld88/FilmCan/issues)

<!-- lang:de -->
# Fehlerbehebung

Schnelle Behebungen für häufige Probleme.

Detaillierte Fehlercodes finden Sie unter [Übertragungsfehler-Referenz](./reference/transfer-errors.md).

---

## App startet nicht

- macOS 15 und neuer: **System Settings** > **Privacy & Security** > **Open Anyway** (Gatekeeper umgehen)
- macOS 13 und 14: Rechtsklick > Öffnen (Gatekeeper umgehen)
- DMG erneut herunterladen
- Mac neu starten

---

## Berechtigungen

**Auf Dateien kann nicht zugegriffen werden**  
**Systemeinstellungen** > **Datenschutz & Sicherheit** > **Dateien und Ordner** > FilmCan, den fehlenden Zugriff einschalten (Wechselmedien für Karten und Laufwerke), dann FilmCan neu öffnen. Hilft das nicht, fügen Sie FilmCan unter **Festplattenvollzugriff** hinzu.

**Keine Benachrichtigungen**  
**System Settings** > **Notifications** > FilmCan > Aktivieren

**Webhook funktioniert nicht**  
- Überprüfen Sie die Webhook-URL und die Internetverbindung
- Stellen Sie sicher, dass Ihr Endpunkt JSON POST-Anfragen akzeptiert

---

## Übertragungsprobleme

**Startet nicht**  
- Quelle ist angehängt und lesbar
- Ziel ist schreibbar mit freiem Speicher
- Überprüfen Sie Sicherheitswarnungen in der Benutzeroberfläche

**Fehlerdetails**  
- Während einer Ausführung zeigt FilmCan den Ausfallgrund unter der Fortschrittsleiste jedes Ziels an.  
- Nach einer Ausführung wird der gleiche Grund im Übertragungsverlauf gespeichert.

**Stecken geblieben oder langsam**  
- Große Dateien brauchen Zeit (Laufwerkaktivität prüfen)
- Versuchen Sie den sequenziellen Modus statt des parallelen Modus
- Schließen Sie andere speicherintensive Anwendungen
- Überprüfen Sie Kabel und Laufwerkgesundheit

**Unvollständig**  
- Überprüfen Sie, ob das Ziel Platz hat
- Überprüfen Sie die Protokolldatei im konfigurierten Protokollordner (falls Protokolle aktiviert sind)
- Fortsetzen oder erneut ausführen

---

## Quellen und Ziele

**Quelle nicht erkannt**  
- Kartenlesen erneut anschließen
- Versuchen Sie einen anderen USB-Anschluss
- Überprüfen Sie, ob angehängt: `/Volumes/`

**Ziel voll**  
- Speicherplatz freigeben oder ein anderes Laufwerk verwenden
- Überprüfen Sie Berechtigungen

**Falsche Organisation**  
- Überprüfen Sie die Voreinstellungen der Organisation
- Überprüfen Sie Smart Date (Benutzerdatum für Tokens)

---

## Verifizierung

**Verifizierung fehlgeschlagen**
- Wenn Sie die FilmCan Engine mit paranoider Verifizierung verwenden, zeigen die fehlgeschlagenen Laufwerke eine **Retry**-Schaltfläche unter ihrer Fortschrittsreihe an
- Wählen Sie **From sibling**, um das fehlgeschlagene Laufwerk aus dem MHL eines verifizierten Nachbarn neu zu erstellen (die Quellkarte muss nicht mehr angehängt sein)
- Wählen Sie **From source**, wenn die ursprüngliche Karte noch angehängt ist und Sie eine frische Neukopie nur für dieses Laufwerk möchten
- Für rsync: Datei erneut kopieren, **Disk Utility** > **First Aid** ausführen, ein anderes Laufwerk versuchen
- Wenn die Neuüberprüfung aus dem Verlauf erfolgreich ist, war dies wahrscheinlich ein Timing-Problem beim Schreib-Cache des Laufwerks, das Laufwerk wurde nicht vollständig geleert, bevor die Verifizierung ausgeführt wurde. Wenn dies wiederholt auf dem gleichen Laufwerk passiert, überprüfen Sie die Laufwerkgesundheit.

**Hash-Liste nicht gefunden**
- Prüfen Sie, dass das Ziel angeschlossen ist, und suchen Sie die Liste dort, wo **Checksum list format** sie ablegt: `<roll>/ascmhl/` bei ASC MHL (Standard), `<destination>/.filmcan/hashlists/` (verborgen) bei Simple
- FilmCan Engine schreibt ein MHL pro Quelle Root (z.B. `CARD_A001.mhl`), das alle Dateien zusammenfasst
- Führen Sie das backup erneut aus, um eine neue Hash-Liste zu generieren
- Hash-Listen werden automatisch erstellt, wenn eine Hash-Verifizierung aktiviert ist

**Banner "DO NOT UNPLUG" bleibt aktiv**
- Einige externe/USB-Laufwerke sind gekennzeichnet, da sie einen vollständigen Cache-Flush benötigen, bevor FilmCan den Schreibvorgang vertraut
- Das Banner wird gelöscht, wenn die Verifizierungsphase des Laufwerks beendet ist
- Wenn es nach Abschluss der Ausführung bestehen bleibt, wurde der Cache des Laufwerks möglicherweise nicht ordnungsgemäß geleert. Sehen Sie sich die os_log-Warnungen in Console.app an, gefiltert nach dem Subsystem `com.filmcan.app`

---

## Kartenzustand

**Failing card / Worn card**
- Failing: Einige Lesevorgänge scheiterten bei jedem Versuch oder lieferten zweimal unterschiedliche Daten. Formatieren Sie die Karte nicht. Kopieren Sie sie erneut, wenn möglich mit einem anderen Kartenleser. FilmCan versiegelt sie nie.
- Worn: Am Ende gelang jeder Lesevorgang, aber einige brauchten Wiederholungen oder waren langsam. Das Backup ist in Ordnung und die Karte wird versiegelt. Hören Sie auf, die Karte zu verwenden, sobald es geht.

**Card disconnected**
- Die Karte wurde während des Kopierens abgezogen oder verlor die Stromversorgung. Verbinden Sie sie wieder (versuchen Sie einen anderen Port oder Leser) und starten Sie das Backup erneut; es wird dort fortgesetzt, wo es stoppte.

**Ein roter Alert zur ASC-MHL-Historie der Karte**
- Die Historie der Karte verzeichnet eine andere Prüfsumme, als FilmCan gelesen hat. Das Backup bleibt erhalten, aber betrachten Sie die Karte als verdächtig: Kopieren Sie sie erneut, am besten mit einem anderen Leser.

**„The card's own ASC MHL history was not continued“ (Warnung)**
- Ihre Medien wurden normal gesichert und verifiziert. FilmCan konnte die Historie der Karte nicht sicher übernehmen (zum Beispiel ist das Layout nicht „Copy folder contents“, oder eine aufgeführte Datei fehlt), daher beginnt die Historie des Ziels mit der eigenen Hash-Liste von FilmCan. Die abgelehnte Historie liegt im Ordner `.filmcan/card-ascmhl-refused/` der Rolle.

**„The card could not be read a second time“**
- Fast hat die Kopien behalten, weil sie mit der beim Kopieren gelesenen Prüfsumme übereinstimmen, die Karte aber nicht erneut zur Bestätigung gelesen werden konnte. Starten Sie das Backup mit angeschlossener Karte erneut: Die Karte wird versiegelt, sobald sich diese Dateien gleich lesen.

---

## Immer noch festgefahren?

- [FAQ](./faq.md)
- [Übertragungsfehler-Referenz](./reference/transfer-errors.md)
- [Fehler melden](https://github.com/qtld88/FilmCan/issues)

<!-- lang:es -->
# Solución de problemas

Correcciones rápidas para problemas comunes.

Para códigos de error detallados, consulte [Referencia de errores de transferencia](./reference/transfer-errors.md).

---

## La aplicación no se inicia

- macOS 15 y posteriores: **System Settings** > **Privacy & Security** > **Open Anyway** (omitir Gatekeeper)
- macOS 13 y 14: clic derecho > Abrir (omitir Gatekeeper)
- Descargue nuevamente el DMG
- Reinicie su Mac

---

## Permisos

**No se puede acceder a los archivos**  
**Ajustes del Sistema** > **Privacidad y seguridad** > **Archivos y carpetas** > FilmCan, active el acceso que falta (Volúmenes extraíbles para tarjetas y discos) y vuelva a abrir FilmCan. Si no basta, añada FilmCan en **Acceso total al disco**.

**Sin notificaciones**  
**System Settings** > **Notifications** > FilmCan > Habilitar

**El webhook no funciona**  
- Compruebe la URL del webhook y la conexión a Internet
- Verifique que su endpoint acepte solicitudes POST JSON

---

## Problemas de transferencia

**No comienza**  
- El origen está montado y es legible
- El destino es escribible con espacio libre
- Compruebe las advertencias de seguridad en la interfaz

**Detalles del error**  
- Durante una ejecución, FilmCan muestra el motivo del fallo debajo de la barra de progreso de cada destino.  
- Después de una ejecución, el mismo motivo se almacena en el historial de transferencias.

**Atascado o lento**  
- Los archivos grandes toman tiempo (compruebe la actividad del disco)
- Intente el modo secuencial en lugar del modo paralelo
- Cierre otras aplicaciones que usen muchos recursos de disco
- Compruebe los cables y la salud del disco

**Incompleta**  
- Compruebe que el destino tiene espacio
- Revise el archivo de registro en la carpeta de registro configurada (si los registros están habilitados)
- Reanude o vuelva a ejecutar

---

## Orígenes y destinos

**Origen no detectado**  
- Reconecte el lector de tarjetas
- Intente otro puerto USB
- Compruebe si está montado: `/Volumes/`

**Destino lleno**  
- Libere espacio o use otra unidad
- Compruebe los permisos

**Organización incorrecta**  
- Verifique la configuración del preset de organización
- Compruebe Smart Date (Fecha personalizada para tokens)

---

## Verificación

**Verificación fallida**
- Si utiliza FilmCan Engine con verificación paranoica, las unidades fallidas muestran un botón **Retry** debajo de su fila de progreso
- Elija **From sibling** para reconstruir la unidad fallida a partir del MHL de un vecino verificado (la tarjeta de origen ya no necesita estar montada)
- Elija **From source** si la tarjeta original aún está montada y desea una re-copia fresca solo para esa unidad
- Para rsync: re-copie el archivo, ejecute **Disk Utility** > **First Aid**, intente otra unidad
- Si la reverificación desde el historial pasa, probablemente fue un problema de sincronización del cache de escritura de la unidad, la unidad no se vaciaba completamente antes de que se ejecutara la verificación. Si ocurre repetidamente en la misma unidad, compruebe la salud de la unidad.

**Lista de hash no encontrada**
- Confirme que el destino está montado y busque la lista donde la guarda **Checksum list format**: `<roll>/ascmhl/` con ASC MHL (por defecto), `<destination>/.filmcan/hashlists/` (oculto) con Simple
- FilmCan Engine escribe un MHL por raíz de origen (por ejemplo, `CARD_A001.mhl`) agregando cada archivo
- Re-ejecute el backup para generar una nueva lista de hash
- Las listas de hash se crean automáticamente siempre que la verificación de hash está habilitada

**La pancarta "DO NOT UNPLUG" permanece activa**
- Algunas unidades externas/USB están marcadas como necesitando un vaciado completo del cache antes de que FilmCan confíe en la escritura
- La pancarta se borra una vez que se completa la fase de verificación de la unidad
- Si persiste después de que se complete la ejecución, es posible que el cache de la unidad no se haya vaciado correctamente. Consulte las advertencias os_log en Console.app, filtradas al subsistema `com.filmcan.app`

---

## Estado de la tarjeta

**Failing card / Worn card**
- Failing: algunas lecturas fallaron en cada intento o dieron dos veces datos distintos. No formatee la tarjeta. Cópiela de nuevo, con otro lector si puede. FilmCan nunca la sella.
- Worn: todas las lecturas acabaron funcionando, pero algunas necesitaron reintentos o fueron lentas. El backup está bien y la tarjeta se sella. Deje de usar la tarjeta en cuanto pueda.

**Card disconnected**
- La tarjeta se extrajo o perdió la alimentación durante la copia. Vuelva a conectarla (pruebe otro puerto o lector) y ejecute el backup de nuevo; se reanuda donde se detuvo.

**Una alerta roja sobre el historial ASC MHL propio de la tarjeta**
- El historial de la tarjeta registra un checksum distinto del que FilmCan leyó. El backup se conserva, pero considere la tarjeta sospechosa: cópiela de nuevo, idealmente con otro lector.

**«The card's own ASC MHL history was not continued» (aviso)**
- Sus medios se copiaron y verificaron con normalidad. FilmCan no pudo trasladar con seguridad el historial de la tarjeta (por ejemplo, la disposición no es «Copy folder contents», o falta un archivo listado), así que el historial del destino empieza con la lista de hash propia de FilmCan. El historial rechazado se guarda en la carpeta `.filmcan/card-ascmhl-refused/` del rollo.

**«The card could not be read a second time»**
- Fast conservó las copias porque coinciden con el checksum leído durante la copia, pero la tarjeta no se pudo leer de nuevo para confirmarlo. Ejecute el backup de nuevo con la tarjeta conectada: la tarjeta se sella cuando esos archivos se leen igual.

---

¿Aún atascado?

- [FAQ](./faq.md)
- [Referencia de errores de transferencia](./reference/transfer-errors.md)
- [Reportar un problema](https://github.com/qtld88/FilmCan/issues)
