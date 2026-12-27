<!-- lang:en -->
# Multi-Destination Backups

Back up to multiple destinations for redundancy. The FilmCan Engine reads the
source **once** and writes to every destination together; the **Copy mode**
option chooses how those writes are scheduled.

---

## Copy mode

Set in **Movie settings → Copy & Verify → Copy mode**.

### Automatic *(default)*

FilmCan picks per run: **parallel** when destinations are distinct drives, and
**sequential** when a destination is a network volume or two destinations live on
the same physical volume (parallel writes to one drive thrash it). In sequential
mode, the drives after the first show **Waiting…**.

FilmCan reads from the drive itself whether it is an SSD or a hard drive, and sets
the pace of the copy with it. When a drive does not say, FilmCan asks once above
the destinations: **SSD**, **Hard drive** or **I don’t know**.

### All destinations at once (parallel)

Source is read once and broadcast to every destination in parallel. Throughput
is set by the slowest drive, the others overlap their writes. One read pass per
source regardless of destination count.

### One destination at a time (sequential)

Copy each destination fully before the next. Gentler on a shared bus or hard
drives, but re-reads the source once per destination.

Each destination still gets one sealed ASC-format MHL per source root, and a
failed drive can be repaired without restarting the others.

---

## Setup

1. Add multiple destinations in **Save To** (drag drives or click **Add another destination**)
2. Pick the **Copy mode** in **Movie settings › Copy & Verify** (default **Automatic** is usually right)
3. Drag destinations to reorder

---

## Behavior

- Each destination card shows its own progress bar, percent, bytes copied / total, speed, ETA, and verify phase
- A drive that needs extra care to write safely (exFAT, most external drives, network shares) shows an orange banner, **Keep this drive connected until the backup ends**. It stays until the whole run is over: do not unplug the drive before
- Verification of one file overlaps the copy of the next (see [Copy Engines](./copy-engines.md#verify-pipeline))
- If one destination fails, the others continue
- When the run ends with one failed destination and at least one that succeeded, a **Retry** button appears

---

## Repair after a failure

If a drive fails mid-job, you don't have to start over. If another drive succeeded, the failed row has a **Retry** button after the run. Pressing it opens the repair sheet:

- **Source**, if the original source(s) are still mounted, FilmCan re-runs the fan-out engine for that single drive.
- **Sibling: ‹drive›**, FilmCan reads the verified neighbor drive's MHL, copies each listed file to the failed drive, and hash-verifies as it goes. The source card no longer needs to be mounted. This is the cinema set workflow: keep going, fix the drive at lunch.

If every drive failed there is no **Retry**, even with the card connected: press **Run Now** again. Only what is missing is copied.

---

## Drive speed warning

If FilmCan detects that destinations have very different expected throughputs (e.g. one Thunderbolt SSD and one USB-2 HDD), it shows a heads-up, the slow drive will pace the whole job in fan-out mode. The warning is informational; the copy proceeds.

---

## Related

- [Copy Engines](./copy-engines.md)
- [Hash Lists](./hash-lists.md)
- [Stop](./stop.md)
- [Push Notifications](./push-notifications.md)

<!-- lang:fr -->
# Backups vers plusieurs destinations

Sauvegardez vers plusieurs destinations pour la redondance. Le FilmCan Engine lit la
source **une seule fois** et écrit vers toutes les destinations ensemble ; l'option
**Copy mode** choisit comment ces écritures sont programmées.

---

## Copy mode

Défini dans **Movie settings → Copy & Verify → Copy mode**.

### Automatique *(par défaut)*

FilmCan choisit par run : **parallèle** quand les destinations sont des disques distincts, et
**séquentiel** quand une destination est un volume réseau ou que deux destinations se trouvent sur
le même volume physique (les écritures parallèles sur un seul lecteur le surchargent). En mode
séquentiel, les disques suivants affichent **Waiting…**.

FilmCan lit sur le disque lui-même s'il est un SSD ou un disque dur, et règle le rythme de la
copie en conséquence. Quand un disque ne le dit pas, FilmCan pose la question une seule fois
au-dessus des destinations : **SSD**, **Hard drive** ou **I don’t know**.

### Toutes les destinations à la fois (parallèle)

La source est lue une fois et diffusée vers toutes les destinations en parallèle. Le débit
est limité par le lecteur le plus lent, les autres chevauchent leurs écritures. Un seul passage de lecture par
source quel que soit le nombre de destinations.

### Une destination à la fois (séquentiel)

Copier chaque destination complètement avant la suivante. Plus doux pour un bus partagé ou les
disques durs, mais relit la source une fois par destination.

Chaque destination reçoit toujours un MHL au format ASC scellé par racine source, et un
lecteur défaillant peut être réparé sans redémarrer les autres.

---

## Configuration

1. Ajoutez plusieurs destinations dans **Save To** (glissez les lecteurs ou cliquez sur **Add another destination**)
2. Choisissez le **Copy mode** dans **Movie settings › Copy & Verify** (le **Automatique** par défaut est généralement correct)
3. Glissez les destinations pour les réorganiser

---

## Comportement

- Chaque carte de destination affiche sa propre barre de progression, son pourcentage, les octets copiés / total, la vitesse, l'ETA et la phase de vérification
- Un lecteur qui nécessite une attention particulière pour l'écriture sécurisée (exFAT, la plupart des disques externes, partages réseau) affiche une bannière orange, **Keep this drive connected until the backup ends**. Elle reste jusqu'à la fin de toute la sauvegarde : ne débranchez pas le disque avant
- La vérification d'un fichier chevauche la copie du suivant (voir [Copy Engines](./copy-engines.md#pipeline-de-verification))
- Si une destination échoue, les autres continuent
- Quand la sauvegarde se termine avec une destination en échec et au moins une réussie, un bouton **Retry** apparaît

---

## Réparation après un échec

Si un lecteur échoue au milieu du travail, vous n'avez pas besoin de recommencer. Si un autre disque a réussi, la ligne en échec a un bouton **Retry** après la sauvegarde. En appuyant dessus, la feuille de réparation s'ouvre :

- **Source**, si la ou les source(s) d'origine sont toujours montées, FilmCan relance le moteur fan-out pour ce seul lecteur.
- **Sibling: ‹drive›**, FilmCan lit le MHL du lecteur voisin vérifié, copie chaque fichier listé vers le lecteur défaillant et vérifie par hash à mesure que cela avance. La carte source n'a plus besoin d'être montée. C'est le flux de travail du plateau de cinéma : continuez, réparez le lecteur à midi.

Si tous les disques ont échoué, il n'y a pas de **Retry**, même carte branchée : cliquez de nouveau sur **Run Now**. Seul ce qui manque est copié.

---

## Avertissement de vitesse du lecteur

Si FilmCan détecte que les destinations ont des débits attendus très différents (par exemple, un SSD Thunderbolt et un HDD USB-2), il affiche un avertissement, le lecteur lent déterminera le rythme de toute la tâche en mode fan-out. L'avertissement est informatif ; la copie continue.

---

## Connexes

- [Copy Engines](./copy-engines.md)
- [Hash Lists](./hash-lists.md)
- [Stop](./stop.md)
- [Push Notifications](./push-notifications.md)

<!-- lang:de -->
# Backups auf mehreren Zielen

Sichern Sie auf mehrere Ziele für Redundanz. Das FilmCan Engine liest die
Quelle **einmal** und schreibt auf alle Ziele zusammen; die Option **Copy mode**
bestimmt, wie diese Schreibvorgänge geplant werden.

---

## Copy mode

Eingestellt in **Movie settings → Copy & Verify → Copy mode**.

### Automatisch *(Standard)*

FilmCan wählt pro Run: **parallel**, wenn die Ziele unterschiedliche Laufwerke sind, und
**sequenziell**, wenn ein Ziel ein Netzwerk-Volume ist oder zwei Ziele auf demselben
physischen Volume liegen (parallele Schreibvorgänge auf einem Laufwerk überlasten es). Im
sequenziellen Modus zeigen die folgenden Laufwerke **Waiting…**.

FilmCan liest vom Laufwerk selbst, ob es eine SSD oder eine Festplatte ist, und richtet das
Kopiertempo danach. Sagt ein Laufwerk es nicht, fragt FilmCan einmal über den Zielen:
**SSD**, **Hard drive** oder **I don’t know**.

### Alle Ziele gleichzeitig (parallel)

Die Quelle wird einmal gelesen und parallel an alle Ziele übertragen. Der Durchsatz wird
durch das langsamste Laufwerk bestimmt, die anderen überlappen ihre Schreibvorgänge. Ein
Lesepass pro Quelle, unabhängig von der Anzahl der Ziele.

### Ein Ziel nach dem anderen (sequenziell)

Kopieren Sie jedes Ziel vollständig, bevor Sie zum nächsten übergehen. Sanfter für einen
gemeinsamen Bus oder Festplatten, liest aber die Quelle einmal pro Ziel erneut.

Jedes Ziel erhält weiterhin ein versiegeltes ASC-Format-MHL pro Quellwurzel, und ein
ausgefallenes Laufwerk kann repariert werden, ohne die anderen neu zu starten.

---

## Einrichtung

1. Fügen Sie mehrere Ziele in **Save To** hinzu (Laufwerke ziehen oder auf **Add another destination** klicken)
2. Wählen Sie den **Copy mode** in **Movie settings › Copy & Verify** (Standard **Automatisch** ist normalerweise richtig)
3. Ziehen Sie Ziele, um sie neu zu ordnen

---

## Verhalten

- Jede Zielkarte zeigt ihre eigene Fortschrittsleiste, Prozentsatz, kopierte Bytes / Gesamt, Geschwindigkeit, ETA und Verifizierungsphase
- Ein Laufwerk, das besondere Sorgfalt beim sicheren Schreiben erfordert (exFAT, die meisten externen Laufwerke, Netzwerkfreigaben), zeigt ein oranges Banner, **Keep this drive connected until the backup ends**. Es bleibt, bis das ganze Backup beendet ist: Ziehen Sie das Laufwerk nicht vorher ab
- Die Verifizierung einer Datei überlappt die Kopie der nächsten (siehe [Copy Engines](./copy-engines.md#verifizierungs-pipeline))
- Wenn ein Ziel fehlschlägt, fahren die anderen fort
- Endet das Backup mit einem fehlgeschlagenen und mindestens einem erfolgreichen Ziel, erscheint eine **Retry**-Schaltfläche

---

## Reparatur nach einem Fehler

Wenn ein Laufwerk mitten im Job ausfällt, müssen Sie nicht von vorne beginnen. War ein anderes Laufwerk erfolgreich, hat die fehlerhafte Zeile nach dem Backup eine **Retry**-Schaltfläche. Drücken Sie sie, um das Reparaturblatt zu öffnen:

- **Source**, wenn die Original-Quelle(n) noch eingebunden ist/sind, startet FilmCan das Fan-Out-Engine für dieses einzelne Laufwerk erneut.
- **Sibling: ‹drive›**, FilmCan liest die MHL des verifizierten Nachbarlaufwerks, kopiert jede aufgelistete Datei auf das fehlerhafte Laufwerk und verifiziert per Hash. Die Quellkarte muss nicht mehr eingebunden sein. Dies ist der Workflow für Filmsets: weitermachen, Laufwerk bei Mittag reparieren.

Sind alle Laufwerke fehlgeschlagen, gibt es kein **Retry**, auch nicht mit angeschlossener Karte: Klicken Sie erneut auf **Run Now**. Es wird nur kopiert, was fehlt.

---

## Warnung zu Laufwerksgeschwindigkeit

Wenn FilmCan feststellt, dass Ziele sehr unterschiedliche erwartete Durchsätze haben (z. B. eine Thunderbolt-SSD und eine USB-2-Festplatte), zeigt es eine Warnung an, das langsame Laufwerk bestimmt den Rhythmus des gesamten Jobs im Fan-Out-Modus. Die Warnung ist informativ, die Kopie wird fortgesetzt.

---

## Verwandte

- [Copy Engines](./copy-engines.md)
- [Hash Lists](./hash-lists.md)
- [Stop](./stop.md)
- [Push Notifications](./push-notifications.md)

<!-- lang:es -->
# Backups en múltiples destinos

Haga backup a múltiples destinos para redundancia. El FilmCan Engine lee la
fuente **una vez** y escribe en todos los destinos juntos; la opción **Copy mode**
elige cómo se programan esas escrituras.

---

## Copy mode

Establecido en **Movie settings → Copy & Verify → Copy mode**.

### Automático *(predeterminado)*

FilmCan elige por ejecución: **paralelo** cuando los destinos son unidades distintas, y
**secuencial** cuando un destino es un volumen de red o dos destinos residen en
el mismo volumen físico (las escrituras paralelas en una unidad la saturan). En modo
secuencial, las unidades siguientes muestran **Waiting…**.

FilmCan lee en la propia unidad si es un SSD o un disco duro, y ajusta el ritmo de la copia.
Cuando una unidad no lo dice, FilmCan pregunta una sola vez encima de los destinos:
**SSD**, **Hard drive** o **I don’t know**.

### Todos los destinos a la vez (paralelo)

La fuente se lee una vez y se transmite a todos los destinos en paralelo. El rendimiento
está limitado por la unidad más lenta, las otras superponen sus escrituras. Un pase de lectura por
fuente independientemente del número de destinos.

### Un destino a la vez (secuencial)

Copie cada destino completamente antes del siguiente. Más suave en un bus compartido o
discos duros, pero relee la fuente una vez por destino.

Cada destino recibe un MHL en formato ASC sellado por raíz de fuente, y un
disco que falla se puede reparar sin reiniciar los demás.

---

## Configuración

1. Agregue múltiples destinos en **Save To** (arrastre unidades o haga clic en **Add another destination**)
2. Elija el **Copy mode** en **Movie settings › Copy & Verify** (el **Automático** predeterminado suele ser correcto)
3. Arrastre los destinos para reordenarlos

---

## Comportamiento

- Cada tarjeta de destino muestra su propia barra de progreso, porcentaje, bytes copiados / total, velocidad, ETA y fase de verificación
- Una unidad que requiere cuidado especial para escribir de forma segura (exFAT, la mayoría de los discos externos, recursos de red) muestra un aviso naranja, **Keep this drive connected until the backup ends**. Se queda hasta que termina toda la copia: no desconecte el disco antes
- La verificación de un archivo se superpone a la copia del siguiente (ver [Copy Engines](./copy-engines.md#canalizacion-de-verificacion))
- Si un destino falla, los otros continúan
- Cuando la copia termina con un destino fallido y al menos uno correcto, aparece un botón **Retry**

---

## Reparación después de un fallo

Si una unidad falla a mitad del trabajo, no tiene que empezar de nuevo. Si otro disco terminó bien, la fila fallida tiene un botón **Retry** después de la copia. Al presionarlo, se abre la hoja de reparación:

- **Source**, si la(s) fuente(s) original(es) todavía está(n) montada(s), FilmCan reexecuta el motor fan-out para esa unidad individual.
- **Sibling: ‹drive›**, FilmCan lee el MHL de la unidad vecina verificada, copia cada archivo listado a la unidad fallida y verifica por hash a medida que avanza. La tarjeta de fuente ya no necesita estar montada. Este es el flujo de trabajo del set de cine: continúe, repare la unidad al mediodía.

Si han fallado todos los discos no hay **Retry**, ni siquiera con la tarjeta conectada: pulse **Run Now** de nuevo. Solo se copia lo que falta.

---

## Advertencia de velocidad de unidad

Si FilmCan detecta que los destinos tienen rendimientos esperados muy diferentes (por ejemplo, una SSD Thunderbolt y una HDD USB-2), muestra una advertencia, la unidad lenta marcará el ritmo de todo el trabajo en modo fan-out. La advertencia es informativa, la copia continúa.

---

## Relacionado

- [Copy Engines](./copy-engines.md)
- [Hash Lists](./hash-lists.md)
- [Stop](./stop.md)
- [Push Notifications](./push-notifications.md)
