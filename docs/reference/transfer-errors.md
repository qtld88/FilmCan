<!-- lang:en -->
# Transfer Errors Reference

This page lists the current user‑facing messages FilmCan emits, based on the app code.

Where messages appear:
- **Validation alerts** before a transfer starts.
- **Destination cards** during/after transfer (`TransferResult.errorMessage`).
- **Warning line** on destination cards (`TransferResult.warningMessage`).
- **History > Check data** alert sheet.

---

## Preflight Validation (Before Transfer)

These are shown as alerts in the Backup Editor:

- `Please add at least one source file or folder`
- `Please add at least one destination folder`
- `Source does not exist: <path>`
- `Permission denied: Cannot read source <name>`
- `Destination is read-only (<format>): <path>`
- `The drive "<name>" is not connected. Connect it, or untick it in Save To.` (destination on an unmounted /Volumes drive; checked first)
- `Cannot create destination folder: <path>\n<error>`
- `Permission denied: Cannot write to <name>`

---

## Preflight Space Warning

When destinations do not have enough space, you’ll see one of:

- `Not enough space on <name>.\n\nNeeded: <bytes>\nAvailable: <bytes>\n\nThe backup may fail or be incomplete.`
- `Not enough space on <count> destinations: <names>.\n\nThe backup may fail or be incomplete on these drives.`

---

## Copy and Verify Errors

These are surfaced as destination card errors:

- `Stopped by user`
- `Cancelled by user`
- `Copy failed.`
- `Verification failed for <N> files`
- `Cannot read source file: <path>`
- `Cannot write to destination: <path>`
- `Copy failed: Failed to read source: <error>`
- `Copy failed: Failed to write destination: <error>`
- `Copy failed: Failed to read file for verification: <error>`
- `Copy failed: xxHash128 unavailable. Ensure libxxhash is bundled.`

Warnings:

- `Hash list could not be written: <error>`
- `Could not remove partial file at <path>: <error>`

---

## Card Health and Alerts

Shown in History, on the destination card, in notifications and in the PDF report:

- `Failing card <name>`: some reads failed every try, or a file gave different data when read twice. FilmCan never seals this card. Do not format it. Copy it again, with another card reader if you can.
- `Worn card <name>`: every read worked in the end, but some needed a retry or took more than 5 seconds. The card is still sealed. Stop using it when you can.
- `Card disconnected <name>`: the card was pulled out during the copy. Reconnect it and run the backup again; the copy resumes. The card is not sealed.
- `The card could not be read a second time for <N> file(s)`: Fast kept the copy because the destination matched the checksum read during the copy, but the card could not be read again to confirm. The file is listed as not re-read (warning). The card is sealed only once a later run, with the card connected, reads it again and it matches. If it then reads differently, a red alert follows.
- `<card>: the card's own ASC MHL history (its ascmhl folder) was not continued: <reason>` (warning): the media was backed up and verified as usual, and the destination's history starts with FilmCan's own hash list. No action needed unless you want the card's history carried over.
- A red alert saying the card's own ASC MHL history records a different checksum than FilmCan read: the card does not match its own history. Treat the card as suspect, copy it again, and check it with another reader.

---

## History > Check Data Messages

- `Failed to read hash list.`
- `Hash list missing for this backup`
- `Hash list not found on disk`
- `Verified <N> file(s). All files match.`
- `Verified <N> file(s). <missing> missing, <mismatched> mismatched.`

<!-- lang:fr -->
# Référence des erreurs de transfert

Cette page répertorie les messages actuels générés par FilmCan auxquels l’utilisateur est confronté, basés sur le code de l’application.

Où les messages apparaissent:
- **Alertes de validation** avant le démarrage d’un transfert.
- **Cartes de destination** pendant/après le transfert (`TransferResult.errorMessage`).
- **Ligne d’avertissement** sur les cartes de destination (`TransferResult.warningMessage`).
- Feuille d’alerte **Historique > Vérifier les données**.

---

## Validation préalable (avant le transfert)

Celles-ci sont affichées sous forme d’alertes dans l’éditeur de backup:

- `Please add at least one source file or folder`
- `Please add at least one destination folder`
- `Source does not exist: <path>`
- `Permission denied: Cannot read source <name>`
- `Destination is read-only (<format>): <path>`
- `The drive "<name>" is not connected. Connect it, or untick it in Save To.` (destination on an unmounted /Volumes drive; checked first)
- `Cannot create destination folder: <path>\n<error>`
- `Permission denied: Cannot write to <name>`

---

## Avertissement d’espace préalable

Quand les destinations n’ont pas assez d’espace, vous verrez l’un des messages suivants:

- `Not enough space on <name>.\n\nNeeded: <bytes>\nAvailable: <bytes>\n\nThe backup may fail or be incomplete.`
- `Not enough space on <count> destinations: <names>.\n\nThe backup may fail or be incomplete on these drives.`

---

## Erreurs de copie et de vérification

Celles-ci sont affichées sous forme d’erreurs de carte de destination:

- `Stopped by user`
- `Cancelled by user`
- `Copy failed.`
- `Verification failed for <N> files`
- `Cannot read source file: <path>`
- `Cannot write to destination: <path>`
- `Copy failed: Failed to read source: <error>`
- `Copy failed: Failed to write destination: <error>`
- `Copy failed: Failed to read file for verification: <error>`
- `Copy failed: xxHash128 unavailable. Ensure libxxhash is bundled.`

Avertissements:

- `Hash list could not be written: <error>`
- `Could not remove partial file at <path>: <error>`

---

## Santé de la carte et alertes

Affichés dans l'historique, sur la carte de destination, dans les notifications et dans le rapport PDF :

- `Failing card <nom>` : des lectures ont échoué à chaque essai, ou un fichier a donné des données différentes à deux lectures. FilmCan ne scelle jamais cette carte. Ne la formatez pas. Copiez-la de nouveau, avec un autre lecteur de cartes si possible.
- `Worn card <nom>` : chaque lecture a fini par réussir, mais certaines ont demandé un nouvel essai ou ont duré plus de 5 secondes. La carte est quand même scellée. Cessez de l'utiliser dès que possible.
- `Card disconnected <nom>` : la carte a été retirée pendant la copie. Reconnectez-la et relancez le backup ; la copie reprend. La carte n'est pas scellée.
- `The card could not be read a second time for <N> file(s)` : Fast a gardé la copie car la destination correspondait au checksum lu pendant la copie, mais la carte n'a pas pu être relue pour confirmer. Le fichier est listé comme non relu (avertissement). La carte n'est scellée qu'une fois qu'une sauvegarde suivante, carte branchée, le relit et qu'il correspond. S'il se lit alors différemment, une alerte rouge suit.
- `<card>: the card's own ASC MHL history (its ascmhl folder) was not continued: <raison>` (avertissement) : le média a été sauvegardé et vérifié comme d'habitude, et l'historique de la destination commence avec la liste de hash propre de FilmCan. Aucune action nécessaire, sauf si vous voulez reprendre l'historique de la carte.
- Une alerte rouge indiquant que l'historique ASC MHL propre à la carte enregistre un checksum différent de celui lu par FilmCan : la carte ne correspond pas à son propre historique. Considérez la carte comme suspecte, copiez-la de nouveau et vérifiez-la avec un autre lecteur.

---

## Historique > Messages de vérification des données

- `Failed to read hash list.`
- `Hash list missing for this backup`
- `Hash list not found on disk`
- `Verified <N> file(s). All files match.`
- `Verified <N> file(s). <missing> missing, <mismatched> mismatched.`

<!-- lang:de -->
# Übertragungsfehler-Referenz

Diese Seite listet die aktuellen benutzerorientierten Meldungen auf, die FilmCan basierend auf dem App-Code ausgibt.

Wo die Meldungen angezeigt werden:
- **Validierungswarnungen** vor dem Start einer Übertragung.
- **Zielkarten** während/nach der Übertragung (`TransferResult.errorMessage`).
- **Warnzeile** auf Zielkarten (`TransferResult.warningMessage`).
- Warnblatt **Verlauf > Daten prüfen**.

---

## Vorflight-Validierung (vor der Übertragung)

Diese werden als Warnungen im Backup-Editor angezeigt:

- `Please add at least one source file or folder`
- `Please add at least one destination folder`
- `Source does not exist: <path>`
- `Permission denied: Cannot read source <name>`
- `Destination is read-only (<format>): <path>`
- `The drive "<name>" is not connected. Connect it, or untick it in Save To.` (destination on an unmounted /Volumes drive; checked first)
- `Cannot create destination folder: <path>\n<error>`
- `Permission denied: Cannot write to <name>`

---

## Vorflight-Speicherwarnung

Wenn Ziele nicht genug Speicherplatz haben, sehen Sie einen der folgenden Meldungen:

- `Not enough space on <name>.\n\nNeeded: <bytes>\nAvailable: <bytes>\n\nThe backup may fail or be incomplete.`
- `Not enough space on <count> destinations: <names>.\n\nThe backup may fail or be incomplete on these drives.`

---

## Kopier- und Verifizierungsfehler

Diese werden als Zielkartenfehler angezeigt:

- `Stopped by user`
- `Cancelled by user`
- `Copy failed.`
- `Verification failed for <N> files`
- `Cannot read source file: <path>`
- `Cannot write to destination: <path>`
- `Copy failed: Failed to read source: <error>`
- `Copy failed: Failed to write destination: <error>`
- `Copy failed: Failed to read file for verification: <error>`
- `Copy failed: xxHash128 unavailable. Ensure libxxhash is bundled.`

Warnungen:

- `Hash list could not be written: <error>`
- `Could not remove partial file at <path>: <error>`

---

## Kartenzustand und Alerts

Angezeigt im Verlauf, auf der Zielkarte, in Benachrichtigungen und im PDF-Bericht:

- `Failing card <Name>`: Einige Lesevorgänge scheiterten bei jedem Versuch, oder eine Datei lieferte beim zweimaligen Lesen unterschiedliche Daten. FilmCan versiegelt diese Karte nie. Formatieren Sie sie nicht. Kopieren Sie sie erneut, wenn möglich mit einem anderen Kartenleser.
- `Worn card <Name>`: Am Ende gelang jeder Lesevorgang, aber einige brauchten einen neuen Versuch oder dauerten über 5 Sekunden. Die Karte wird trotzdem versiegelt. Hören Sie auf, sie zu verwenden, sobald es geht.
- `Card disconnected <Name>`: Die Karte wurde während des Kopierens abgezogen. Verbinden Sie sie wieder und starten Sie das Backup erneut; das Kopieren wird fortgesetzt. Die Karte wird nicht versiegelt.
- `The card could not be read a second time for <N> file(s)`: Fast hat die Kopie behalten, weil das Ziel mit der beim Kopieren gelesenen Prüfsumme übereinstimmte, die Karte aber nicht erneut zur Bestätigung gelesen werden konnte. Die Datei ist als nicht erneut gelesen aufgeführt (Warnung). Die Karte wird erst versiegelt, wenn ein späterer Lauf mit angeschlossener Karte sie erneut liest und sie übereinstimmt. Liest sie sich dann anders, folgt ein roter Alarm.
- `<card>: the card's own ASC MHL history (its ascmhl folder) was not continued: <Grund>` (Warnung): Die Medien wurden wie gewohnt gesichert und verifiziert, und die Historie des Ziels beginnt mit der eigenen Hash-Liste von FilmCan. Keine Aktion nötig, außer Sie möchten die Historie der Karte übernehmen.
- Ein roter Alert, dass die ASC-MHL-Historie der Karte eine andere Prüfsumme verzeichnet, als FilmCan gelesen hat: Die Karte stimmt nicht mit ihrer eigenen Historie überein. Betrachten Sie die Karte als verdächtig, kopieren Sie sie erneut und prüfen Sie sie mit einem anderen Leser.

---

## Verlauf > Daten prüfen Meldungen

- `Failed to read hash list.`
- `Hash list missing for this backup`
- `Hash list not found on disk`
- `Verified <N> file(s). All files match.`
- `Verified <N> file(s). <missing> missing, <mismatched> mismatched.`

<!-- lang:es -->
# Referencia de errores de transferencia

Esta página enumera los mensajes actuales orientados al usuario que emite FilmCan, basados en el código de la aplicación.

Dónde aparecen los mensajes:
- **Alertas de validación** antes de que comience una transferencia.
- **Tarjetas de destino** durante/después de la transferencia (`TransferResult.errorMessage`).
- **Línea de advertencia** en tarjetas de destino (`TransferResult.warningMessage`).
- Hoja de alerta **Historial > Verificar datos**.

---

## Validación previa (antes de la transferencia)

Se muestran como alertas en el editor de backup:

- `Please add at least one source file or folder`
- `Please add at least one destination folder`
- `Source does not exist: <path>`
- `Permission denied: Cannot read source <name>`
- `Destination is read-only (<format>): <path>`
- `The drive "<name>" is not connected. Connect it, or untick it in Save To.` (destination on an unmounted /Volumes drive; checked first)
- `Cannot create destination folder: <path>\n<error>`
- `Permission denied: Cannot write to <name>`

---

## Advertencia de espacio previo

Cuando los destinos no tienen suficiente espacio, verá uno de:

- `Not enough space on <name>.\n\nNeeded: <bytes>\nAvailable: <bytes>\n\nThe backup may fail or be incomplete.`
- `Not enough space on <count> destinations: <names>.\n\nThe backup may fail or be incomplete on these drives.`

---

## Errores de copia y verificación

Se muestran como errores de tarjeta de destino:

- `Stopped by user`
- `Cancelled by user`
- `Copy failed.`
- `Verification failed for <N> files`
- `Cannot read source file: <path>`
- `Cannot write to destination: <path>`
- `Copy failed: Failed to read source: <error>`
- `Copy failed: Failed to write destination: <error>`
- `Copy failed: Failed to read file for verification: <error>`
- `Copy failed: xxHash128 unavailable. Ensure libxxhash is bundled.`

Advertencias:

- `Hash list could not be written: <error>`
- `Could not remove partial file at <path>: <error>`

---

## Estado de la tarjeta y alertas

Se muestran en el historial, en la tarjeta de destino, en las notificaciones y en el informe PDF:

- `Failing card <nombre>`: algunas lecturas fallaron en cada intento, o un archivo dio datos distintos al leerse dos veces. FilmCan nunca sella esta tarjeta. No la formatee. Cópiela de nuevo, con otro lector de tarjetas si puede.
- `Worn card <nombre>`: todas las lecturas acabaron funcionando, pero algunas necesitaron un reintento o tardaron más de 5 segundos. La tarjeta se sella igualmente. Deje de usarla en cuanto pueda.
- `Card disconnected <nombre>`: la tarjeta se extrajo durante la copia. Vuelva a conectarla y ejecute el backup de nuevo; la copia se reanuda. La tarjeta no se sella.
- `The card could not be read a second time for <N> file(s)`: Fast conservó la copia porque el destino coincidía con el checksum leído durante la copia, pero la tarjeta no se pudo leer de nuevo para confirmarlo. El archivo se lista como no releído (aviso). La tarjeta solo se sella cuando una copia posterior, con la tarjeta conectada, lo vuelve a leer y coincide. Si entonces se lee distinto, sigue una alerta roja.
- `<card>: the card's own ASC MHL history (its ascmhl folder) was not continued: <motivo>` (aviso): los medios se copiaron y verificaron como siempre, y el historial del destino empieza con la lista de hash propia de FilmCan. No hace falta hacer nada, salvo que quiera trasladar el historial de la tarjeta.
- Una alerta roja que indica que el historial ASC MHL propio de la tarjeta registra un checksum distinto del que FilmCan leyó: la tarjeta no coincide con su propio historial. Considere la tarjeta sospechosa, cópiela de nuevo y compruébela con otro lector.

---

## Historial > Mensajes de verificación de datos

- `Failed to read hash list.`
- `Hash list missing for this backup`
- `Hash list not found on disk`
- `Verified <N> file(s). All files match.`
- `Verified <N> file(s). <missing> missing, <mismatched> mismatched.`
