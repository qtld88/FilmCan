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

- `Not enough space on <name>.` … `Needed: <bytes>` `Usable now: <bytes>` … `The backup may fail or be incomplete.`
- `<name> shows <bytes> free, but only <bytes> is usable right now.` (the rest is held by local snapshots or caches)
- `Some destinations may not have enough usable space right now: <names>.`

---

## Copy and Verify Errors

The whole run stops:

- `Not enough space on "<drive>": needs <bytes>, only <bytes> free. Nothing was copied.`: the drive is really too small. When the drives are copied at the same time, this one drive stops the whole run: uncheck it to copy to the others.
- `Cannot write to "<name>". Check the drive is connected and not read-only.`: the drive is full, locked or read-only.
- `Two or more files would be copied to the same place: <names>.` / `Two or more sources resolve to the same destination folder: <names>.`: two files or two cards would land in the same place.
- `The include and exclude patterns leave out every file of <card>. Nothing was copied.`: check **Include**, **Exclude** and **Copy-only patterns** in **Movie settings › Source**.
- `These files would land in the folder where FilmCan keeps its checksum lists: <names>.`: you picked an `ascmhl` folder as the source. Put it inside another folder and pick that one.
- `Another backup is copying into the same folder right now: <folder>. Nothing was copied.`: wait for the other backup to end, then run this one again.
- `The source is already in this destination`: the source and the destination are the same files.
- `The destination "<name>" is inside the source "<name>".`: the destination sits inside the card.
- `Source corruption detected during copy`: a file gave different data when read twice. Copy the card again, with another reader. What was read first is kept beside the other clips, under a name ending in `.filmcan-doubtful`: it may be the good copy. A later verified copy of the clip removes it only when both have the same content; otherwise compare them before you delete one.

One drive fails, the others go on:

- `Drive "<name>" was disconnected`: unplugged or ejected during the copy.
- `Destination is full`: free some space, then run again.
- `Verification mismatch`: the copy read back does not match: run again, only those files are copied.
- `A different file with the same name is already there`: a file that is not from this card has that name; FilmCan left it alone.
- `Source unavailable`: the card was pulled out.
- `Destination stopped responding`: the drive answered nothing for 2 minutes (15 seconds after Stop), without an error: a network drive that lost the network, a stuck enclosure. The other drives go on without it. Reconnect it and run again.
- `I/O error: <details>`: read or write error reported by macOS.
- `I/O error: <file>: could not be created (Permission denied)`: FilmCan is not allowed to write there. In the Finder, select the folder, choose **File › Get Info**, check **Locked** and **Sharing & Permissions**, then run again.
- `I/O error: <file> changed on the source while it was copied.`: something was still writing the file. Nothing is kept under its name; copy it again once it is finished.
- `I/O error: <card> is no longer the same card: another one is mounted in its place`: put the first card back and run again.
- `I/O error: xxhash unavailable`: the app is damaged: download it again.
- `Cancelled by user`: you pressed Stop.

Warnings:

- `Files copied and verified, but the checksum list couldn't be written (<reason>).`: the clips are fine, only their list is unfinished: run again to write it.
- `The card could not be read again after the copy. <N> files kept on this drive but not verified: <names>. Connect the card and run again to check.`: Paranoid only. The copies are there, but nothing proves they are good yet. Do not format the card.

---

## Card Health and Alerts

Shown in History, on the destination card, in notifications and in the PDF report:

- `Failing card <name>`: some reads failed every try, or a file gave different data when read twice. FilmCan never seals this card. Do not format it. Copy it again, with another card reader if you can.
- `Check card <name>`: every read worked in the end, but some needed a retry or took more than 5 seconds. The card is still sealed. The card or the card reader may be the cause: try another reader to find out.
- `Card disconnected <name>`: the card was pulled out during the copy. Reconnect it and run the backup again; the copy resumes. The card is not sealed.
- `The card could not be read a second time for <N> file(s)`: Fast kept the copy because the destination matched the checksum read during the copy, but the card could not be read again to confirm. The file is listed as not re-read (warning). The card is sealed only once a later run, with the card connected, reads it again and it matches. If it then reads differently, a red alert follows.
- `<card>: the card's own ASC MHL history (its ascmhl folder) was not continued: <reason>` (warning): the media was backed up and verified as usual, and the destination's history starts with FilmCan's own hash list. No action needed unless you want the card's history carried over.
- A red alert saying the card's own ASC MHL history records a different checksum than FilmCan read: the card does not match its own history. Treat the card as suspect, copy it again, and check it with another reader.

---

## History > Check Data Messages

- `<N> files checked, all match their checksum.`: no difference.
- `<N> files checked: <n> missing, <n> different.`: files missing or changed on the drive.
- `<N> files could not be read, so not checked. Is <drive> still connected?`: the drive was probably unplugged. Nothing says these files are damaged: connect it and check again.
- `<N> files not checked: another tool listed them with a checksum type FilmCan does not compute.`: check those files with the tool that made the list.
- `The checksum list of <card> could not be read: nothing was checked there.`: the list is damaged.
- `Only <card> was checked. This older entry does not say where the lists of the other cards are.`: an older History entry: check the other cards from the Catalog.
- `This backup did not finish on <drive>: it is incomplete…`: an unfinished backup: run it again to complete it.
- `No checksum list for this backup` / `The checksum list is no longer on the drive`: the button is grey: the list was never written, or it was deleted.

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

- `Not enough space on <name>.` … `Needed: <bytes>` `Usable now: <bytes>` … `The backup may fail or be incomplete.`
- `<name> shows <bytes> free, but only <bytes> is usable right now.` (le reste est retenu par des instantanés locaux ou des caches)
- `Some destinations may not have enough usable space right now: <names>.`

---

## Erreurs de copie et de vérification

Tout le run s'arrête :

- `Not enough space on "<drive>": needs <bytes>, only <bytes> free. Nothing was copied.`: le disque est vraiment trop petit. Quand les disques sont copiés en même temps, ce seul disque arrête tout le run : décochez-le pour copier sur les autres.
- `Cannot write to "<name>". Check the drive is connected and not read-only.`: le disque est plein, verrouillé ou en lecture seule.
- `Two or more files would be copied to the same place: <names>.` / `Two or more sources resolve to the same destination folder: <names>.`: deux fichiers ou deux cartes arriveraient au même endroit.
- `The include and exclude patterns leave out every file of <card>. Nothing was copied.`: vérifiez **Include**, **Exclude** et **Copy-only patterns** dans **Movie settings › Source**.
- `These files would land in the folder where FilmCan keeps its checksum lists: <names>.`: vous avez choisi un dossier `ascmhl` comme source. Mettez-le dans un autre dossier et choisissez celui-là.
- `Another backup is copying into the same folder right now: <folder>. Nothing was copied.`: attendez la fin de l'autre sauvegarde, puis relancez celle-ci.
- `The source is already in this destination`: la source et la destination sont les mêmes fichiers.
- `The destination "<name>" is inside the source "<name>".`: la destination se trouve dans la carte.
- `Source corruption detected during copy`: un fichier a donné des données différentes à deux lectures. Recopiez la carte, avec un autre lecteur. Ce qui a été lu en premier est gardé à côté des autres clips, sous un nom finissant par `.filmcan-doubtful` : c’est peut-être la bonne copie. Une copie vérifiée du clip, plus tard, ne le supprime que si les deux ont le même contenu ; sinon, comparez-les avant d’en effacer un.

Un disque échoue, les autres continuent :

- `Drive "<name>" was disconnected`: débranché ou éjecté pendant la copie.
- `Destination is full`: libérez de la place, puis relancez.
- `Verification mismatch`: la copie relue ne correspond pas : relancez, seuls ces fichiers sont recopiés.
- `A different file with the same name is already there`: un fichier étranger à cette carte porte ce nom ; FilmCan n'y a pas touché.
- `Source unavailable`: la carte a été retirée.
- `Destination stopped responding` : le disque n’a rien répondu pendant 2 minutes (15 secondes après Stop), sans erreur : un disque réseau qui a perdu le réseau, un boîtier bloqué. Les autres disques continuent sans lui. Reconnectez-le et relancez.
- `I/O error: <details>`: erreur de lecture ou d'écriture signalée par macOS.
- `I/O error: <file> changed on the source while it was copied.` : le fichier était encore en cours d’écriture. Rien n’est gardé sous son nom ; recopiez-le une fois terminé.
- `I/O error: <card> is no longer the same card: another one is mounted in its place` : remettez la première carte et relancez.
- `I/O error: xxhash unavailable`: l'app est abîmée : téléchargez-la de nouveau.
- `Cancelled by user`: vous avez cliqué sur Stop.

Avertissements :

- `Files copied and verified, but the checksum list couldn't be written (<reason>).`: les clips sont bons, seule leur liste est inachevée : relancez pour l'écrire.
- `The card could not be read again after the copy. <N> files kept on this drive but not verified: <names>. Connect the card and run again to check.`: Paranoid seulement. Les copies sont là, mais rien ne prouve encore qu'elles sont bonnes. Ne formatez pas la carte.

---

## Santé de la carte et alertes

Affichés dans l'historique, sur la carte de destination, dans les notifications et dans le rapport PDF :

- `Failing card <nom>` : des lectures ont échoué à chaque essai, ou un fichier a donné des données différentes à deux lectures. FilmCan ne scelle jamais cette carte. Ne la formatez pas. Copiez-la de nouveau, avec un autre lecteur de cartes si possible.
- `Check card <nom>` : chaque lecture a fini par réussir, mais certaines ont demandé un nouvel essai ou ont duré plus de 5 secondes. La carte est quand même scellée. La carte ou le lecteur peut être en cause : essayez un autre lecteur pour le savoir.
- `Card disconnected <nom>` : la carte a été retirée pendant la copie. Reconnectez-la et relancez le backup ; la copie reprend. La carte n'est pas scellée.
- `The card could not be read a second time for <N> file(s)` : Fast a gardé la copie car la destination correspondait au checksum lu pendant la copie, mais la carte n'a pas pu être relue pour confirmer. Le fichier est listé comme non relu (avertissement). La carte n'est scellée qu'une fois qu'une sauvegarde suivante, carte branchée, le relit et qu'il correspond. S'il se lit alors différemment, une alerte rouge suit.
- `<card>: the card's own ASC MHL history (its ascmhl folder) was not continued: <raison>` (avertissement) : le média a été sauvegardé et vérifié comme d'habitude, et l'historique de la destination commence avec la liste de hash propre de FilmCan. Aucune action nécessaire, sauf si vous voulez reprendre l'historique de la carte.
- Une alerte rouge indiquant que l'historique ASC MHL propre à la carte enregistre un checksum différent de celui lu par FilmCan : la carte ne correspond pas à son propre historique. Considérez la carte comme suspecte, copiez-la de nouveau et vérifiez-la avec un autre lecteur.

---

## Historique > Messages de vérification des données

- `<N> files checked, all match their checksum.`: aucune différence.
- `<N> files checked: <n> missing, <n> different.`: fichiers manquants ou modifiés sur le disque.
- `<N> files could not be read, so not checked. Is <drive> still connected?`: le disque a sans doute été débranché. Rien ne dit que ces fichiers sont abîmés : rebranchez-le et recommencez.
- `<N> files not checked: another tool listed them with a checksum type FilmCan does not compute.`: contrôlez ces fichiers avec l'outil qui a fait la liste.
- `The checksum list of <card> could not be read: nothing was checked there.`: la liste est abîmée.
- `Only <card> was checked. This older entry does not say where the lists of the other cards are.`: une ancienne entrée de l'historique : vérifiez les autres cartes depuis le Catalog.
- `This backup did not finish on <drive>: it is incomplete…`: un backup inachevé : relancez-le pour le compléter.
- `No checksum list for this backup` / `The checksum list is no longer on the drive`: le bouton est gris : la liste n'a jamais été écrite, ou elle a été supprimée.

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

- `Not enough space on <name>.` … `Needed: <bytes>` `Usable now: <bytes>` … `The backup may fail or be incomplete.`
- `<name> shows <bytes> free, but only <bytes> is usable right now.` (der Rest wird von lokalen Snapshots oder Caches belegt)
- `Some destinations may not have enough usable space right now: <names>.`

---

## Kopier- und Verifizierungsfehler

Der ganze Lauf stoppt:

- `Not enough space on "<drive>": needs <bytes>, only <bytes> free. Nothing was copied.`: das Laufwerk ist wirklich zu klein. Werden die Laufwerke gleichzeitig kopiert, stoppt dieses eine den ganzen Lauf: Wählen Sie es ab, um auf die anderen zu kopieren.
- `Cannot write to "<name>". Check the drive is connected and not read-only.`: das Laufwerk ist voll, gesperrt oder schreibgeschützt.
- `Two or more files would be copied to the same place: <names>.` / `Two or more sources resolve to the same destination folder: <names>.`: zwei Dateien oder zwei Karten würden am selben Ort landen.
- `The include and exclude patterns leave out every file of <card>. Nothing was copied.`: Prüfen Sie **Include**, **Exclude** und **Copy-only patterns** unter **Movie settings › Source**.
- `These files would land in the folder where FilmCan keeps its checksum lists: <names>.`: Sie haben einen Ordner `ascmhl` als Quelle gewählt. Legen Sie ihn in einen anderen Ordner und wählen Sie diesen.
- `Another backup is copying into the same folder right now: <folder>. Nothing was copied.`: Warten Sie, bis das andere Backup fertig ist, und starten Sie dieses dann erneut.
- `The source is already in this destination`: Quelle und Ziel sind dieselben Dateien.
- `The destination "<name>" is inside the source "<name>".`: das Ziel liegt in der Karte.
- `Source corruption detected during copy`: eine Datei lieferte beim zweiten Lesen andere Daten: Karte erneut kopieren, mit einem anderen Leser. Was zuerst gelesen wurde, bleibt neben den anderen Clips unter einem Namen mit der Endung `.filmcan-doubtful`: Es kann die gute Kopie sein. Eine spätere geprüfte Kopie des Clips entfernt sie nur, wenn beide denselben Inhalt haben; sonst vergleichen Sie beide, bevor Sie eine löschen.

Ein Laufwerk schlägt fehl, die anderen laufen weiter:

- `Drive "<name>" was disconnected`: während des Kopierens abgezogen oder ausgeworfen.
- `Destination is full`: Platz schaffen, dann erneut starten.
- `Verification mismatch`: die zurückgelesene Kopie stimmt nicht: erneut starten, nur diese Dateien werden kopiert.
- `A different file with the same name is already there`: eine Datei, die nicht von dieser Karte stammt, trägt diesen Namen; FilmCan hat sie nicht angetastet.
- `Source unavailable`: die Karte wurde abgezogen.
- `Destination stopped responding`: Das Laufwerk antwortete 2 Minuten lang nicht (15 Sekunden nach Stop), ohne Fehler: ein Netzlaufwerk ohne Netz, ein blockiertes Gehäuse. Die anderen Laufwerke machen ohne es weiter. Schließen Sie es neu an und starten Sie erneut.
- `I/O error: <details>`: von macOS gemeldeter Lese- oder Schreibfehler.
- `I/O error: <file> changed on the source while it was copied.`: An der Datei wurde noch geschrieben. Unter ihrem Namen bleibt nichts; kopieren Sie sie erneut, wenn sie fertig ist.
- `I/O error: <card> is no longer the same card: another one is mounted in its place`: Legen Sie die erste Karte wieder ein und starten Sie erneut.
- `I/O error: xxhash unavailable`: die App ist beschädigt: neu herunterladen.
- `Cancelled by user`: Sie haben Stop gedrückt.

Warnungen:

- `Files copied and verified, but the checksum list couldn't be written (<reason>).`: die Clips sind in Ordnung, nur ihre Liste ist unvollständig: erneut starten, um sie zu schreiben.
- `The card could not be read again after the copy. <N> files kept on this drive but not verified: <names>. Connect the card and run again to check.`: nur bei Paranoid. Die Kopien sind da, aber noch beweist nichts, dass sie gut sind. Formatieren Sie die Karte nicht.

---

## Kartenzustand und Alerts

Angezeigt im Verlauf, auf der Zielkarte, in Benachrichtigungen und im PDF-Bericht:

- `Failing card <Name>`: Einige Lesevorgänge scheiterten bei jedem Versuch, oder eine Datei lieferte beim zweimaligen Lesen unterschiedliche Daten. FilmCan versiegelt diese Karte nie. Formatieren Sie sie nicht. Kopieren Sie sie erneut, wenn möglich mit einem anderen Kartenleser.
- `Check card <Name>`: Am Ende gelang jeder Lesevorgang, aber einige brauchten einen neuen Versuch oder dauerten über 5 Sekunden. Die Karte wird trotzdem versiegelt. Ursache kann die Karte oder der Kartenleser sein: Probieren Sie einen anderen Leser aus.
- `Card disconnected <Name>`: Die Karte wurde während des Kopierens abgezogen. Verbinden Sie sie wieder und starten Sie das Backup erneut; das Kopieren wird fortgesetzt. Die Karte wird nicht versiegelt.
- `The card could not be read a second time for <N> file(s)`: Fast hat die Kopie behalten, weil das Ziel mit der beim Kopieren gelesenen Prüfsumme übereinstimmte, die Karte aber nicht erneut zur Bestätigung gelesen werden konnte. Die Datei ist als nicht erneut gelesen aufgeführt (Warnung). Die Karte wird erst versiegelt, wenn ein späterer Lauf mit angeschlossener Karte sie erneut liest und sie übereinstimmt. Liest sie sich dann anders, folgt ein roter Alarm.
- `<card>: the card's own ASC MHL history (its ascmhl folder) was not continued: <Grund>` (Warnung): Die Medien wurden wie gewohnt gesichert und verifiziert, und die Historie des Ziels beginnt mit der eigenen Hash-Liste von FilmCan. Keine Aktion nötig, außer Sie möchten die Historie der Karte übernehmen.
- Ein roter Alert, dass die ASC-MHL-Historie der Karte eine andere Prüfsumme verzeichnet, als FilmCan gelesen hat: Die Karte stimmt nicht mit ihrer eigenen Historie überein. Betrachten Sie die Karte als verdächtig, kopieren Sie sie erneut und prüfen Sie sie mit einem anderen Leser.

---

## Verlauf > Daten prüfen Meldungen

- `<N> files checked, all match their checksum.`: kein Unterschied.
- `<N> files checked: <n> missing, <n> different.`: Dateien fehlen oder wurden auf dem Laufwerk geändert.
- `<N> files could not be read, so not checked. Is <drive> still connected?`: Das Laufwerk wurde wahrscheinlich abgezogen. Nichts deutet darauf hin, dass diese Dateien beschädigt sind: anschließen und erneut prüfen.
- `<N> files not checked: another tool listed them with a checksum type FilmCan does not compute.`: Prüfen Sie diese Dateien mit dem Werkzeug, das die Liste erstellt hat.
- `The checksum list of <card> could not be read: nothing was checked there.`: die Liste ist beschädigt.
- `Only <card> was checked. This older entry does not say where the lists of the other cards are.`: ein älterer Verlaufseintrag: die anderen Karten im Catalog prüfen.
- `This backup did not finish on <drive>: it is incomplete…`: ein unvollständiges Backup: erneut starten, um es zu vervollständigen.
- `No checksum list for this backup` / `The checksum list is no longer on the drive`: die Schaltfläche ist grau: Die Liste wurde nie geschrieben oder sie wurde gelöscht.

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

- `Not enough space on <name>.` … `Needed: <bytes>` `Usable now: <bytes>` … `The backup may fail or be incomplete.`
- `<name> shows <bytes> free, but only <bytes> is usable right now.` (el resto lo retienen instantáneas locales o cachés)
- `Some destinations may not have enough usable space right now: <names>.`

---

## Errores de copia y verificación

Todo el proceso se detiene:

- `Not enough space on "<drive>": needs <bytes>, only <bytes> free. Nothing was copied.`: el disco es realmente demasiado pequeño. Cuando los discos se copian a la vez, este solo disco detiene toda la copia: desmárquelo para copiar en los demás.
- `Cannot write to "<name>". Check the drive is connected and not read-only.`: el disco está lleno, bloqueado o es de solo lectura.
- `Two or more files would be copied to the same place: <names>.` / `Two or more sources resolve to the same destination folder: <names>.`: dos archivos o dos tarjetas acabarían en el mismo sitio.
- `The include and exclude patterns leave out every file of <card>. Nothing was copied.`: revise **Include**, **Exclude** y **Copy-only patterns** en **Movie settings › Source**.
- `These files would land in the folder where FilmCan keeps its checksum lists: <names>.`: ha elegido una carpeta `ascmhl` como origen. Póngala dentro de otra carpeta y elija esa.
- `Another backup is copying into the same folder right now: <folder>. Nothing was copied.`: espere a que termine la otra copia y vuelva a ejecutar esta.
- `The source is already in this destination`: el origen y el destino son los mismos archivos.
- `The destination "<name>" is inside the source "<name>".`: el destino está dentro de la tarjeta.
- `Source corruption detected during copy`: un archivo dio datos distintos al leerse dos veces: copie la tarjeta de nuevo, con otro lector. Lo que se leyó primero se conserva junto a los demás clips, con un nombre terminado en `.filmcan-doubtful`: puede ser la copia buena. Una copia verificada posterior del clip solo lo elimina si ambos tienen el mismo contenido; si no, compárelos antes de borrar uno.

Un disco falla, los demás continúan:

- `Drive "<name>" was disconnected`: desconectado o expulsado durante la copia.
- `Destination is full`: libere espacio y vuelva a ejecutar.
- `Verification mismatch`: la copia releída no coincide: vuelva a ejecutar, solo se copian esos archivos.
- `A different file with the same name is already there`: un archivo ajeno a esta tarjeta tiene ese nombre; FilmCan no lo ha tocado.
- `Source unavailable`: se retiró la tarjeta.
- `Destination stopped responding`: el disco no respondió durante 2 minutos (15 segundos después de Stop), sin error: un disco de red que perdió la red, una caja bloqueada. Los demás discos siguen sin él. Vuelva a conectarlo y ejecute de nuevo.
- `I/O error: <details>`: error de lectura o escritura comunicado por macOS.
- `I/O error: <file> changed on the source while it was copied.`: algo seguía escribiendo el archivo. No se conserva nada con su nombre; cópielo de nuevo cuando esté terminado.
- `I/O error: <card> is no longer the same card: another one is mounted in its place`: vuelva a poner la primera tarjeta y ejecute de nuevo.
- `I/O error: xxhash unavailable`: la app está dañada: descárguela de nuevo.
- `Cancelled by user`: pulsó Stop.

Advertencias:

- `Files copied and verified, but the checksum list couldn't be written (<reason>).`: los clips están bien, solo su lista está sin terminar: vuelva a ejecutar para escribirla.
- `The card could not be read again after the copy. <N> files kept on this drive but not verified: <names>. Connect the card and run again to check.`: solo con Paranoid. Las copias están ahí, pero nada prueba todavía que sean buenas. No formatee la tarjeta.

---

## Estado de la tarjeta y alertas

Se muestran en el historial, en la tarjeta de destino, en las notificaciones y en el informe PDF:

- `Failing card <nombre>`: algunas lecturas fallaron en cada intento, o un archivo dio datos distintos al leerse dos veces. FilmCan nunca sella esta tarjeta. No la formatee. Cópiela de nuevo, con otro lector de tarjetas si puede.
- `Check card <nombre>`: todas las lecturas acabaron funcionando, pero algunas necesitaron un reintento o tardaron más de 5 segundos. La tarjeta se sella igualmente. La causa puede ser la tarjeta o el lector: pruebe otro lector para saberlo.
- `Card disconnected <nombre>`: la tarjeta se extrajo durante la copia. Vuelva a conectarla y ejecute el backup de nuevo; la copia se reanuda. La tarjeta no se sella.
- `The card could not be read a second time for <N> file(s)`: Fast conservó la copia porque el destino coincidía con el checksum leído durante la copia, pero la tarjeta no se pudo leer de nuevo para confirmarlo. El archivo se lista como no releído (aviso). La tarjeta solo se sella cuando una copia posterior, con la tarjeta conectada, lo vuelve a leer y coincide. Si entonces se lee distinto, sigue una alerta roja.
- `<card>: the card's own ASC MHL history (its ascmhl folder) was not continued: <motivo>` (aviso): los medios se copiaron y verificaron como siempre, y el historial del destino empieza con la lista de hash propia de FilmCan. No hace falta hacer nada, salvo que quiera trasladar el historial de la tarjeta.
- Una alerta roja que indica que el historial ASC MHL propio de la tarjeta registra un checksum distinto del que FilmCan leyó: la tarjeta no coincide con su propio historial. Considere la tarjeta sospechosa, cópiela de nuevo y compruébela con otro lector.

---

## Historial > Mensajes de verificación de datos

- `<N> files checked, all match their checksum.`: ninguna diferencia.
- `<N> files checked: <n> missing, <n> different.`: archivos que faltan o han cambiado en el disco.
- `<N> files could not be read, so not checked. Is <drive> still connected?`: seguramente se desconectó el disco. Nada indica que estos archivos estén dañados: conéctelo y vuelva a comprobar.
- `<N> files not checked: another tool listed them with a checksum type FilmCan does not compute.`: compruebe esos archivos con la herramienta que hizo la lista.
- `The checksum list of <card> could not be read: nothing was checked there.`: la lista está dañada.
- `Only <card> was checked. This older entry does not say where the lists of the other cards are.`: una entrada antigua del historial: compruebe las otras tarjetas desde el Catalog.
- `This backup did not finish on <drive>: it is incomplete…`: un backup sin terminar: ejecútelo de nuevo para completarlo.
- `No checksum list for this backup` / `The checksum list is no longer on the drive`: el botón está gris: la lista nunca se escribió, o se borró.
