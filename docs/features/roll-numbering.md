<!-- lang:en -->
# Roll Numbering and Shoot Day

Movie settings › Destinations › **Naming**. Everything here is **off by default**; existing backups
behave exactly as before.

---

## Automatic roll names

With **Number rolls automatically** on, each folder source gets a roll name instead of the
card (volume) name: camera cards `A001, A002, A003…`, sound cards `S001, S002…`. The source row shows the name it will get ("→ A003"), and a line under the settings shows the next camera and sound roll.

- Prefix (1-2 letters), digit count (2 to 4) and start number are set separately for camera and sound (the digit count is shared).
- ARRI and RED cards keep their own reel name (switch off with **Keep the camera's own reel name**).
- **The same card always gets the same roll name.** The assignment is saved before the copy
  starts, so a stopped backup resumes into the same roll folder.
- A reformatted card has a new volume UUID and is treated as a new roll.
- Two cards can never share a roll folder: a name collision still gets a `-2` suffix.
- With duplicates set to **Overwrite**, a card emptied in the camera and used again does not go on in its earlier roll folder: FilmCan saves it in a new one with a `-2` suffix, and the app asks first, with that as the recommended answer. With the other settings it goes on in its folder, where the earlier clips are never replaced without your choice.
- Flat files (not folders) are not numbered.
- **Reset Numbering…** forgets the assignments, after a confirmation. Backups already made keep their folder names.

Roll folders use the assigned name verbatim. The destination rename template no longer applies
to numbered roll folders.

Numbers are stored per backup in `roll-numbering.json` (Application Support/FilmCan), not in the backup
configuration. Retrying a failed destination from History reuses the roll names of the original run.

Known limit: `{source}` in the log file name is still the card's name, not the roll name.

---

## Shoot-day counter

**Advance the shoot day automatically**: `{day}` goes up by one, keeping its width
(`Day01` → `Day02`, `D9` → `D10`), when a new shoot day starts. FilmCan looks at the break since the end
of the last copy, not at midnight:

| Break since the last copy | Shoot day |
|---|---|
| Less than 8 hours | Same day, even past midnight |
| 8 to 12 hours | Next day if the date has changed since the first copy of that shoot day |
| 12 hours or more | Next day |

Example: cards copied at 20:00, 23:30 and 02:00 all go in `Day03`. The next one, at 14:00, opens `Day04`.

- The line under **Run** says when a new shoot day starts.
- Cards already copied keep their day, and copying them again does not count as a new copy.
- A day you change by hand is kept until the next change of day.

The Day field is the
starting value. A Day without trailing digits is left unchanged. The current value is shown
in the **Shoot day** field and next to the movie title.

<!-- lang:fr -->
# Numérotation des rolls et jour de tournage

Movie settings › Destinations › **Naming**. Tout ce qui se trouve ici est **désactivé par défaut** ; les sauvegardes existantes
se comportent exactement comme avant.

---

## Noms de roll automatiques

Avec **Number rolls automatically** activé, chaque source de type dossier reçoit un nom de roll à la place du
nom de la carte (du volume) : `A001, A002, A003…` pour les cartes caméra, `S001, S002…` pour les cartes son. La ligne de la source affiche le nom qu'elle recevra (« → A003 »), et une ligne sous les réglages indique les prochains rolls caméra et son.

- Le préfixe (1 à 2 lettres), le nombre de chiffres (2 à 4) et le numéro de départ se règlent séparément pour la caméra et le son (le nombre de chiffres est commun).
- Les cartes ARRI et RED gardent leur propre nom de bobine (désactivez avec **Keep the camera's own reel name**).
- **La même carte reçoit toujours le même nom de roll.** L'attribution est enregistrée avant le début de la copie,
  donc une sauvegarde arrêtée reprend dans le même dossier de roll.
- Une carte reformatée a un nouvel UUID de volume et est traitée comme un nouveau roll.
- Deux cartes ne peuvent jamais partager un dossier de roll : en cas de collision de nom, un suffixe `-2` est ajouté.
- Avec les doublons réglés sur **Overwrite**, une carte vidée dans la caméra puis réutilisée ne continue pas dans son ancien dossier de roll : FilmCan l’enregistre dans un nouveau avec le suffixe `-2`, et l’application demande d’abord, avec ce choix recommandé. Avec les autres réglages, elle continue dans son dossier, où les anciens clips ne sont jamais remplacés sans votre choix.
- Les fichiers seuls (pas des dossiers) ne sont pas numérotés.
- **Reset Numbering…** oublie les attributions, après confirmation. Les sauvegardes déjà faites gardent leurs noms de dossier.

Les dossiers de roll utilisent le nom attribué tel quel. Le modèle de renommage de destination ne s'applique plus
aux dossiers de roll numérotés.

Les numéros sont stockés par sauvegarde dans `roll-numbering.json` (Application Support/FilmCan), et non dans la configuration
de la sauvegarde. Relancer une destination en échec depuis History réutilise les noms de roll de l'exécution d'origine.

Limite connue : `{source}` dans le nom du journal reste le nom de la carte, pas celui du roll.

---

## Compteur de jour de tournage

**Advance the shoot day automatically** : `{day}` augmente de un en gardant sa largeur
(`Day01` → `Day02`, `D9` → `D10`) quand un nouveau jour de tournage commence. FilmCan regarde le temps écoulé
depuis la fin de la dernière copie, pas minuit :

| Temps depuis la dernière copie | Jour de tournage |
|---|---|
| Moins de 8 heures | Même jour, même après minuit |
| De 8 à 12 heures | Jour suivant si la date a changé depuis la première copie de ce jour de tournage |
| 12 heures ou plus | Jour suivant |

Exemple : les cartes copiées à 20 h, 23 h 30 et 2 h vont toutes dans `Day03`. La suivante, à 14 h, ouvre `Day04`.

- La ligne sous **Run** annonce le début d'un nouveau jour de tournage.
- Les cartes déjà copiées gardent leur jour, et les recopier ne compte pas comme une nouvelle copie.
- Un jour corrigé à la main est gardé jusqu'au prochain changement de jour.

Le champ Day est la
valeur de départ. Un Day sans chiffres à la fin reste inchangé. La valeur actuelle s'affiche
dans le champ **Shoot day** et à côté du titre du film.

<!-- lang:de -->
# Roll-Nummerierung und Drehtag

Movie settings › Destinations › **Naming**. Alles hier ist **standardmäßig aus**; bestehende Sicherungen
verhalten sich exakt wie zuvor.

---

## Automatische Roll-Namen

Ist **Number rolls automatically** eingeschaltet, erhält jede Ordnerquelle einen Roll-Namen statt des
Karten- (Volume-)Namens: Kamerakarten `A001, A002, A003…`, Soundkarten `S001, S002…`. Die Quellzeile zeigt den Namen, den sie erhalten wird („→ A003“), und eine Zeile unter den Einstellungen nennt den nächsten Kamera- und Sound-Roll.

- Präfix (1-2 Buchstaben), Stellenzahl (2 bis 4) und Startnummer werden für Kamera und Sound getrennt eingestellt (die Stellenzahl gilt für beide).
- ARRI- und RED-Karten behalten ihren eigenen Reel-Namen (abschalten mit **Keep the camera's own reel name**).
- **Dieselbe Karte erhält immer denselben Roll-Namen.** Die Zuordnung wird vor Beginn des Kopierens gespeichert,
  daher wird eine gestoppte Sicherung im selben Roll-Ordner fortgesetzt.
- Eine neu formatierte Karte hat eine neue Volume-UUID und wird als neuer Roll behandelt.
- Zwei Karten können nie einen Roll-Ordner teilen: Bei einer Namenskollision wird das Suffix `-2` angehängt.
- Sind Duplikate auf **Overwrite** gestellt, wird eine in der Kamera geleerte und erneut benutzte Karte nicht in ihrem früheren Roll-Ordner fortgesetzt: FilmCan speichert sie in einem neuen mit dem Suffix `-2`, und die App fragt vorher, mit dieser Antwort als Empfehlung. Bei den anderen Einstellungen wird sie in ihrem Ordner fortgesetzt, wo frühere Clips nie ohne Ihre Wahl ersetzt werden.
- Einzelne Dateien (keine Ordner) werden nicht nummeriert.
- **Reset Numbering…** vergisst die Zuordnungen, nach einer Bestätigung. Bereits erstellte Sicherungen behalten ihre Ordnernamen.

Roll-Ordner verwenden den zugewiesenen Namen unverändert. Die Umbenennungsvorlage des Ziels gilt
nicht mehr für nummerierte Roll-Ordner.

Die Nummern werden pro Sicherung in `roll-numbering.json` (Application Support/FilmCan) gespeichert, nicht in der Konfiguration
der Sicherung. Wird ein fehlgeschlagenes Ziel aus History erneut versucht, werden die Roll-Namen des ursprünglichen Durchlaufs wiederverwendet.

Bekannte Einschränkung: `{source}` im Namen der Protokolldatei bleibt der Name der Karte, nicht der des Rolls.

---

## Drehtag-Zähler

**Advance the shoot day automatically**: `{day}` wird um eins erhöht, wobei die Breite erhalten bleibt
(`Day01` → `Day02`, `D9` → `D10`), sobald ein neuer Drehtag beginnt. FilmCan richtet sich nach der Pause seit dem Ende
der letzten Kopie, nicht nach Mitternacht:

| Pause seit der letzten Kopie | Drehtag |
|---|---|
| Weniger als 8 Stunden | Derselbe Tag, auch nach Mitternacht |
| 8 bis 12 Stunden | Nächster Tag, wenn das Datum seit der ersten Kopie dieses Drehtags gewechselt hat |
| 12 Stunden oder mehr | Nächster Tag |

Beispiel: Karten, die um 20:00, 23:30 und 02:00 Uhr kopiert werden, landen alle in `Day03`. Die nächste um 14:00 Uhr beginnt `Day04`.

- Die Zeile unter **Run** kündigt einen neuen Drehtag an.
- Bereits kopierte Karten behalten ihren Tag; sie erneut zu kopieren zählt nicht als neue Kopie.
- Ein von Hand geänderter Tag bleibt bis zum nächsten Tageswechsel erhalten.

Das Feld Day ist der
Startwert. Ein Day ohne abschließende Ziffern bleibt unverändert. Der aktuelle Wert steht
im Feld **Shoot day** und neben dem Filmtitel.

<!-- lang:es -->
# Numeración de rolls y día de rodaje

Movie settings › Destinations › **Naming**. Todo lo de aquí está **desactivado por defecto**; los respaldos existentes
se comportan exactamente como antes.

---

## Nombres de roll automáticos

Con **Number rolls automatically** activado, cada origen de tipo carpeta recibe un nombre de roll en lugar del
nombre de la tarjeta (del volumen): `A001, A002, A003…` para las tarjetas de cámara, `S001, S002…` para las de sonido. La fila del origen muestra el nombre que recibirá («→ A003»), y una línea bajo los ajustes indica los próximos rolls de cámara y sonido.

- El prefijo (1-2 letras), el número de dígitos (2 a 4) y el número inicial se ajustan por separado para cámara y sonido (el número de dígitos es común).
- Las tarjetas ARRI y RED conservan su propio nombre de bobina (se desactiva con **Keep the camera's own reel name**).
- **La misma tarjeta recibe siempre el mismo nombre de roll.** La asignación se guarda antes de empezar la copia,
  así que un respaldo detenido se reanuda en la misma carpeta de roll.
- Una tarjeta reformateada tiene un nuevo UUID de volumen y se trata como un roll nuevo.
- Dos tarjetas nunca pueden compartir carpeta de roll: si hay una colisión de nombre, se añade el sufijo `-2`.
- Con los duplicados en **Overwrite**, una tarjeta vaciada en la cámara y usada de nuevo no continúa en su carpeta de roll anterior: FilmCan la guarda en una nueva con el sufijo `-2`, y la aplicación pregunta antes, con esa respuesta como recomendada. Con los demás ajustes continúa en su carpeta, donde los clips anteriores nunca se reemplazan sin que usted lo elija.
- Los archivos sueltos (no carpetas) no se numeran.
- **Reset Numbering…** olvida las asignaciones, tras una confirmación. Los respaldos ya hechos conservan los nombres de sus carpetas.

Las carpetas de roll usan el nombre asignado tal cual. La plantilla de renombrado del destino ya no se aplica
a las carpetas de roll numeradas.

Los números se guardan por respaldo en `roll-numbering.json` (Application Support/FilmCan), no en la configuración
del respaldo. Reintentar un destino fallido desde History reutiliza los nombres de roll de la ejecución original.

Límite conocido: `{source}` en el nombre del registro sigue siendo el nombre de la tarjeta, no el del roll.

---

## Contador del día de rodaje

**Advance the shoot day automatically**: `{day}` sube una unidad conservando su anchura
(`Day01` → `Day02`, `D9` → `D10`) cuando empieza un nuevo día de rodaje. FilmCan mira la pausa desde el final
de la última copia, no la medianoche:

| Pausa desde la última copia | Día de rodaje |
|---|---|
| Menos de 8 horas | El mismo día, incluso pasada la medianoche |
| De 8 a 12 horas | Día siguiente si la fecha ha cambiado desde la primera copia de ese día de rodaje |
| 12 horas o más | Día siguiente |

Ejemplo: las tarjetas copiadas a las 20:00, 23:30 y 02:00 van todas a `Day03`. La siguiente, a las 14:00, abre `Day04`.

- La línea bajo **Run** avisa cuando empieza un nuevo día de rodaje.
- Las tarjetas ya copiadas conservan su día, y volver a copiarlas no cuenta como una copia nueva.
- Un día corregido a mano se conserva hasta el siguiente cambio de día.

El campo Day es el
valor inicial. Un Day sin dígitos finales queda sin cambios. El valor actual se muestra
en el campo **Shoot day** y junto al título de la película.
