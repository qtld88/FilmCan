<!-- lang:en -->
# Transfer History

Review past backups and verify data.

---

## Limitations

- History is stored locally on your Mac (not synced).
- Clearing history removes the record of a backup and its **Check data** action. It does not affect resuming: **Run Now** reads what is already done from the checksum list on each destination.

---

## What's Logged

- Time, duration, source, destinations
- Files copied / skipped / failed
- Hash list path (if generated)
- Configuration used

---

## Card health and alerts

Each run also keeps how its card read. A card that needed retries, read slowly or gave different data shows as **Check card** or **Failing card**, and a card pulled out mid-copy as **Card disconnected**, with the same sentence as the notifications. A red alert (for example when a card's own ASC MHL history disagrees with what FilmCan read) is saved with the run and shown in red. See [Transfer Errors](../reference/transfer-errors.md).

---

## Open History

Click the **clock** icon

---

## Actions

**Check Data**  
Compares destination's files against the saved hashes.

**New Movie from These Settings**  
Creates a new movie with the settings of a past run.

**Delete Entry…**  
Remove this history entry.

---

## Filter & Search

- Filter by status (success, failed). A run you stopped shows **STOPPED**, and is listed with the failed ones
- Search by source, destination, or backup name

---

## Retention

FilmCan keeps the last 200 backups of each movie. Change the number in **Settings › General**. You can delete an entry at any time. Deleting history never touches your files.

---

## Related

- [Stop](./stop.md)
- [Hash Lists](./hash-lists.md)
- [Options](./options.md)

<!-- lang:fr -->
# Historique de sauvegarde

Examinez les backups passés et vérifiez les données.

---

## Limitations

- L'historique est stocké localement sur votre Mac (non synchronisé).
- Effacer l'historique supprime la trace d'un backup et son action **Check data**. La reprise n'en dépend pas : **Run Now** lit ce qui est déjà fait dans la checksum list de chaque destination.

---

## Ce qui est enregistré

- Heure, durée, source, destinations
- Fichiers copiés / ignorés / échoués
- Chemin de la liste de hachage (si généré)
- Configuration utilisée

---

## Santé de la carte et alertes

Chaque run garde aussi la façon dont sa carte a été lue. Une carte qui a demandé des essais, lu lentement ou donné des données différentes s'affiche comme **Check card** ou **Failing card**, et une carte retirée en pleine copie comme **Card disconnected**, avec la même phrase que les notifications. Une alerte rouge (par exemple quand l'historique ASC MHL propre à une carte diffère de ce que FilmCan a lu) est enregistrée avec le run et affichée en rouge. Voir [Transfer Errors](../reference/transfer-errors.md).

---

## Ouvrir l'historique

Cliquez sur l'icône **clock**

---

## Actions

**Check Data**  
Compare les fichiers de la destination par rapport aux hachages enregistrés.

**New Movie from These Settings**  
Crée un nouveau film avec les réglages d'une sauvegarde passée.

**Delete Entry…**  
Supprimez cette entrée d'historique.

---

## Filtrer et rechercher

- Filtrer par statut (succès, échoué). Une copie que vous avez arrêtée affiche **STOPPED** et figure avec les échecs
- Rechercher par source, destination ou nom de backup

---

## Rétention

FilmCan garde les 200 dernières sauvegardes de chaque film. Changez ce nombre dans **Settings › General**. Vous pouvez supprimer une entrée à tout moment. Supprimer l'historique ne touche jamais à vos fichiers.

---

## Liens

- [Stop](./stop.md)
- [Hash Lists](./hash-lists.md)
- [Options](./options.md)

<!-- lang:de -->
# Backup-Verlauf

Überprüfen Sie vergangene Backups und verifizieren Sie Daten.

---

## Einschränkungen

- Der Verlauf wird lokal auf Ihrem Mac gespeichert (nicht synchronisiert).
- Das Löschen des Verlaufs entfernt den Eintrag eines Backups und seine Aktion **Check data**. Das Fortsetzen hängt nicht davon ab: **Run Now** liest aus der Prüfsummenliste auf jedem Ziel, was schon erledigt ist.

---

## Was protokolliert wird

- Zeit, Dauer, Quelle, Ziele
- Kopierte/übersprungene/fehlerhafte Dateien
- Pfad der Hash-Liste (falls generiert)
- Verwendete Konfiguration

---

## Kartenzustand und Alerts

Jeder Lauf speichert auch, wie seine Karte gelesen wurde. Eine Karte, die Wiederholungen brauchte, langsam las oder unterschiedliche Daten lieferte, erscheint als **Check card** oder **Failing card**, eine mitten im Kopieren abgezogene Karte als **Card disconnected**, mit demselben Satz wie in den Benachrichtigungen. Ein roter Alert (zum Beispiel wenn die ASC-MHL-Historie einer Karte von dem abweicht, was FilmCan gelesen hat) wird mit dem Lauf gespeichert und rot angezeigt. Siehe [Transfer Errors](../reference/transfer-errors.md).

---

## Backup-Verlauf öffnen

Klicken Sie auf das Symbol **clock**

---

## Aktionen

**Check Data**  
Vergleichen Sie die Dateien des Ziels mit den gespeicherten Hashes.

**New Movie from These Settings**  
Legt einen neuen Film mit den Einstellungen eines früheren Laufs an.

**Delete Entry…**  
Entfernen Sie diesen Verlaufseintrag.

---

## Filtern und suchen

- Nach Status filtern (erfolg, fehlgeschlagen). Ein von Ihnen gestoppter Durchlauf zeigt **STOPPED** und steht bei den fehlgeschlagenen
- Nach Quelle, Ziel oder Backup-Name suchen

---

## Aufbewahrung

FilmCan behält die letzten 200 Backups jedes Films. Ändern Sie die Zahl unter **Settings › General**. Einträge können jederzeit gelöscht werden. Das Löschen des Verlaufs ändert nie etwas an Ihren Dateien.

---

## Links

- [Stop](./stop.md)
- [Hash Lists](./hash-lists.md)
- [Options](./options.md)

<!-- lang:es -->
# Historial de transferencia

Revise backups anteriores y verifique datos.

---

## Limitaciones

- El historial se almacena localmente en su Mac (no sincronizado).
- Borrar el historial elimina el registro de un respaldo y su acción **Check data**. La reanudación no depende de él: **Run Now** lee lo que ya está hecho en la lista de checksums de cada destino.

---

## Lo que se registra

- Hora, duración, origen, destino
- Archivos copiados/omitidos/fallidos
- Ruta de lista de hash (si se generó)
- Configuración utilizada

---

## Estado de la tarjeta y alertas

Cada ejecución guarda también cómo se leyó su tarjeta. Una tarjeta que necesitó reintentos, leyó despacio o dio datos distintos aparece como **Check card** o **Failing card**, y una tarjeta extraída en plena copia como **Card disconnected**, con la misma frase que las notificaciones. Una alerta roja (por ejemplo cuando el historial ASC MHL propio de una tarjeta no coincide con lo que FilmCan leyó) se guarda con la ejecución y se muestra en rojo. Ver [Transfer Errors](../reference/transfer-errors.md).

---

## Abrir historial

Haga clic en el icono **clock**

---

## Acciones

**Check Data**  
Compara los archivos del destino con los hashes guardados.

**New Movie from These Settings**  
Crea una película nueva con los ajustes de una ejecución anterior.

**Delete Entry…**  
Elimine esta entrada del historial.

---

## Filtrar y buscar

- Filtrar por estado (éxito, fallido). Una copia que usted detuvo muestra **STOPPED** y figura con las fallidas
- Buscar por origen, destino o nombre de backup

---

## Retención

FilmCan conserva las últimas 200 copias de cada película. Cambie el número en **Settings › General**. Puede eliminar una entrada en cualquier momento. Borrar el historial nunca toca sus archivos.

---

## Relacionado

- [Stop](./stop.md)
- [Hash Lists](./hash-lists.md)
- [Options](./options.md)
