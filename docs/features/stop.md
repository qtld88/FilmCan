<!-- lang:en -->
# Stop & Resume

Stop a backup and continue later without re-copying what's already done.

---

## Stop

- Click **Stop Backup** (or **Stop Backups**): while a backup runs, it takes the place of **Run Now**. It answers after 1.5 seconds, so a double-click on Run Now never stops the backup.
- The stop is clean: the file being written is aborted **before** it's finalized,
  so no half-written file is left at the destination. The button reads *"Stopping…"* until FilmCan is done.
- FilmCan first finishes checking the files it has already copied (*"Checking 12 files before stopping…"*).
- **Stop Now** appears next to it during those checks and skips them. The files not yet checked stay on the drive but are left out of the checksum list. Do not count them as backed up: the next backup checks them.

---

## Resume

- Select the backup and click **Run Now** again.
- Each destination is looked at on its own: files in its checksum list, still
  on the drive **and** still the right size are skipped, only the files it is missing are copied. The progress
  row says how many *"files already here"*. A clip whose date changed on the card is read again before it is skipped.
- A file that was deleted from a destination is re-copied (presence is checked,
  not just the hash list).
- **Force re-copy** (Movie settings › Copy & Verify) ignores all of this and re-copies everything.

If the whole backup is already present when you press Run, no new history card is
created, an **Already backed up** popup appears instead, with a **Verify data**
button (the same hash-list check as History's *Check data*).

With a `{date}` folder template, a copy stopped before midnight goes on in the folder it was
started in, for up to 24 hours, and the result says so. This needs every card of the backup to
have been started that day. Clips shot after a finished copy go in the new day's folder. Otherwise the run uses today's folder, and tells you which card was
copied only in part in the earlier one.

---

## Related

- [Copy Engines](./copy-engines.md)
- [Transfer History](./transfer-history.md)

<!-- lang:fr -->
# Arrêt et reprise

Arrêtez un backup et continuez plus tard sans recopier ce qui est déjà fait.

---

## Arrêt

- Cliquez sur **Stop Backup** (ou **Stop Backups**) : pendant une sauvegarde, il prend la place de **Run Now**. Il réagit après 1,5 seconde, donc un double-clic sur Run Now n'arrête jamais la sauvegarde.
- L'arrêt est propre : le fichier en cours d'écriture est interrompu **avant** d'être finalisé,
  de sorte qu'aucun fichier partiellement écrit n'est laissé à la destination. Le bouton affiche
  *"Stopping…"* jusqu'à ce que FilmCan ait terminé.
- FilmCan finit d'abord de contrôler les fichiers déjà copiés (*"Checking 12 files before stopping…"*).
- **Stop Now** apparaît à côté pendant ces contrôles et les saute. Les fichiers pas encore contrôlés restent sur le disque, mais hors de la liste de sommes de contrôle. Ne les considérez pas comme sauvegardés : la prochaine sauvegarde les contrôle.

---

## Reprise

- Sélectionnez le backup et cliquez à nouveau sur **Run Now**.
- Chaque destination est regardée séparément : les fichiers de sa checksum list, toujours
  sur le disque **et** toujours de la bonne taille sont sautés, seuls ceux qui lui manquent sont copiés. La ligne de progression
  indique combien de *"files already here"*. Un clip dont la date a changé sur la carte est relu avant d'être sauté.
- Un fichier qui a été supprimé d'une destination est re-copié (la présence est vérifiée,
  pas seulement la liste de hash).
- **Force re-copy** (Movie settings › Copy & Verify) ignore tout cela et recopie tout.

Si le backup complet est déjà présent quand vous appuyez sur Run, aucune nouvelle carte d'historique n'est
créée, une popup **Already backed up** s'affiche à la place, avec un bouton **Verify data**
(la même vérification de liste de hash que *Check data* de l'historique).

> Caveat : avec un modèle de dossier `{date}`, la reprise sur un *jour différent* recopie
> dans le dossier de ce jour (les fichiers antérieurs ne correspondent pas). Utilisez Force re-copy pour être
> explicite.

---

## Connexes

- [Copy Engines](./copy-engines.md)
- [Transfer History](./transfer-history.md)

<!-- lang:de -->
# Stop & Resume

Stoppen Sie ein backup und setzen Sie es später fort, ohne das Bereits fertige neu zu kopieren.

---

## Stop

- Klicken Sie auf **Stop Backup** (oder **Stop Backups**): Während eines Backups steht die Schaltfläche an der Stelle von **Run Now**. Sie reagiert erst nach 1,5 Sekunden, ein Doppelklick auf Run Now stoppt das Backup also nie.
- Der Stop ist sauber: die Datei, die geschrieben wird, wird **vor** der Finalisierung abgebrochen,
  so dass keine halb geschriebene Datei am Ziel verbleibt. Die Schaltfläche zeigt *"Stopping…"*, bis FilmCan fertig ist.
- FilmCan prüft zuerst die bereits kopierten Dateien zu Ende (*"Checking 12 files before stopping…"*).
- **Stop Now** erscheint während dieser Prüfungen daneben und überspringt sie. Die noch nicht geprüften Dateien bleiben auf dem Laufwerk, stehen aber nicht in der Prüfsummenliste. Betrachten Sie sie nicht als gesichert: Das nächste Backup prüft sie.

---

## Resume

- Wählen Sie das backup aus und klicken Sie erneut auf **Run Now**.
- Jedes Ziel wird einzeln geprüft: Dateien, die in seiner Prüfsummenliste stehen, noch auf dem
  Laufwerk liegen **und** noch die richtige Größe haben, werden übersprungen, nur die fehlenden werden kopiert. Die Fortschrittszeile
  zeigt, wie viele *"files already here"* sind. Ein Clip, dessen Datum sich auf der Karte geändert hat, wird vor dem Überspringen erneut gelesen.
- Eine Datei, die aus einem Ziel gelöscht wurde, wird neu kopiert (das Vorhandensein wird überprüft,
  nicht nur die Hash-Liste).
- **Force re-copy** (Movie settings › Copy & Verify) ignoriert alles dies und kopiert erneut.

Wenn das ganze backup bereits vorhanden ist, wenn Sie auf Run drücken, wird keine neue Historienkarte
erstellt, stattdessen erscheint ein **Already backed up**-Popup mit einer **Verify data**-Schaltfläche
(dieselbe Hash-Listen-Überprüfung wie History's *Check data*).

> Caveat: Mit einer `{date}`-Ordnervorlage führt die Wiederaufnahme an einem *anderen Tag* zu einem Neukopieren
> in den Ordner dieses Tages (frühere Dateien werden nicht abgeglichen). Verwenden Sie Force re-copy, um explizit zu sein.

---

## Verwandte

- [Copy Engines](./copy-engines.md)
- [Transfer History](./transfer-history.md)

<!-- lang:es -->
# Detener y reanudar

Detenga un backup y continúe más tarde sin volver a copiar lo que ya está hecho.

---

## Detener

- Haga clic en **Stop Backup** (o **Stop Backups**): durante una copia, ocupa el lugar de **Run Now**. Responde tras 1,5 segundos, así que un doble clic en Run Now nunca detiene la copia.
- La parada es limpia: el archivo que se está escribiendo se aborta **antes** de finalizarse,
  por lo que no hay ningún archivo parcialmente escrito en el destino. El botón muestra
  *"Stopping…"* hasta que FilmCan ha terminado.
- FilmCan termina primero de comprobar los archivos ya copiados (*"Checking 12 files before stopping…"*).
- **Stop Now** aparece al lado durante esas comprobaciones y las omite. Los archivos aún sin comprobar se quedan en el disco, pero fuera de la lista de checksums. No los dé por respaldados: la próxima copia los comprueba.

---

## Reanudar

- Seleccione el backup y haga clic en **Run Now** nuevamente.
- Cada destino se mira por separado: los archivos que están en su lista de checksums, siguen
  en el disco **y** conservan el tamaño correcto se omiten, solo se copian los que le faltan. La fila de progreso
  dice cuántos *"files already here"* hay. Un clip cuya fecha ha cambiado en la tarjeta se relee antes de omitirlo.
- Un archivo que fue eliminado de un destino se vuelve a copiar (se verifica la presencia,
  no solo la lista de hash).
- **Force re-copy** (Movie settings › Copy & Verify) ignora todo esto y vuelve a copiar todo.

Si el backup completo ya está presente cuando presiona Ejecutar, no se crea ninguna tarjeta de historial nueva,
aparece un popup **Already backed up**, con un botón **Verify data**
(la misma verificación de lista de hash que *Check data* de History).

> Caveat: con una plantilla de carpeta `{date}`, reanudar en un *día diferente* vuelve a copiar
> en la carpeta de ese día (los archivos anteriores no coinciden). Utilice Force re-copy para ser
> explícito.

---

## Relacionado

- [Copy Engines](./copy-engines.md)
- [Transfer History](./transfer-history.md)
