<!-- lang:en -->
# Safe Checks

FilmCan validates setup before each backup to prevent avoidable failures.

---

## What’s Checked

- Source exists and is readable
- Destination exists (or can be created) and is writable
- Destination is not read-only
- Free space (pre‑flight warning)
- The log location is checked before the copy

---

## What You’ll See

Warnings for:
- Low disk space. You can continue, but when the drives are copied at the same time, one drive that is really too small stops the whole run before anything is copied: uncheck it to copy to the others
- A log that cannot be written at the destination: FilmCan uses its own log folder instead
- A checksum list that could not be written: the warning comes after the copy. The clips are fine, run again to write the list

Duplicate handling happens during transfer based on your **If a file already exists**.

---

## Card health

While copying, FilmCan also checks how the card reads. A read that fails is retried, and a card that needs retries, reads slowly or gives different data twice is reported as **Check card** or **Failing card**. A card pulled out mid-copy is reported as **Card disconnected**. A failing or disconnected card is never sealed. See [Copy Engine](./copy-engines.md) for the details and [Transfer Errors](../reference/transfer-errors.md) for what to do.

---

## Settings

Source and destination validation always runs.  
Duplicate behavior is set in **Movie settings › Copy & Verify** under **If a file already exists**.

---

## Related

- [Options](./options.md)
- [Multi-Destination](./multi-destination.md)

<!-- lang:fr -->
# Vérifications de sécurité

FilmCan valide la configuration avant chaque backup pour éviter les défaillances évitables.

---

## Ce qui est vérifié

- La source existe et est lisible
- La destination existe (ou peut être créée) et est inscriptible
- La destination n’est pas en lecture seule
- Espace libre (avertissement de pré-vol)
- L’emplacement du journal est contrôlé avant la copie

---

## Ce que vous verrez

Avertissements pour:
- Espace disque faible. Vous pouvez continuer, mais quand les disques sont copiés en même temps, un seul disque vraiment trop petit arrête tout le run avant la première copie : décochez-le pour copier sur les autres
- Un journal impossible à écrire à la destination : FilmCan utilise son propre dossier de journaux
- Une liste de sommes de contrôle qui n’a pas pu être écrite : l’avertissement vient après la copie. Les clips sont bons, relancez pour écrire la liste

La gestion des doublons se fait pendant le transfert en fonction de votre **If a file already exists**.

---

## Santé de la carte

Pendant la copie, FilmCan observe aussi la lecture de la carte. Une lecture qui échoue est retentée, et une carte qui demande des essais, lit lentement ou donne deux fois des données différentes est signalée comme **Check card** ou **Failing card**. Une carte retirée en pleine copie est signalée comme **Card disconnected**. Une carte défaillante ou déconnectée n'est jamais scellée. Voir [Copy Engine](./copy-engines.md) pour le détail et [Transfer Errors](../reference/transfer-errors.md) pour savoir quoi faire.

---

## Paramètres

La validation de la source et de la destination s’exécute toujours.  
Le comportement des doublons est défini dans **Movie settings › Copy & Verify** sous **If a file already exists**.

---

## Connexes

- [Options](./options.md)
- [Multi-Destination](./multi-destination.md)

<!-- lang:de -->
# Sicherheitsprüfungen

FilmCan validiert die Einrichtung vor jedem Backup, um vermeidbare Ausfälle zu verhindern.

---

## Was wird überprüft

- Quelle existiert und ist lesbar
- Ziel existiert (oder kann erstellt werden) und ist beschreibbar
- Ziel ist nicht schreibgeschützt
- Freier Speicherplatz (Vor-Flug-Warnung)
- Der Protokollort wird vor der Kopie geprüft

---

## Was Sie sehen werden

Warnungen für:
- Niedriger Festplattenspeicher. Sie können fortfahren, aber wenn die Laufwerke gleichzeitig kopiert werden, stoppt ein einziges wirklich zu kleines Laufwerk den ganzen Lauf, bevor etwas kopiert wird: Wählen Sie es ab, um auf die anderen zu kopieren
- Ein Protokoll, das am Ziel nicht geschrieben werden kann: FilmCan nutzt stattdessen seinen eigenen Protokollordner
- Eine Prüfsummenliste, die nicht geschrieben werden konnte: Die Warnung kommt nach der Kopie. Die Clips sind in Ordnung, starten Sie erneut, um die Liste zu schreiben

Duplikatbehandlung erfolgt während der Übertragung basierend auf Ihrer **If a file already exists**.

---

## Kartenzustand

Beim Kopieren prüft FilmCan auch, wie sich die Karte lesen lässt. Ein fehlgeschlagener Lesevorgang wird wiederholt, und eine Karte, die Wiederholungen braucht, langsam liest oder zweimal unterschiedliche Daten liefert, wird als **Check card** oder **Failing card** gemeldet. Eine mitten im Kopieren abgezogene Karte wird als **Card disconnected** gemeldet. Eine fehlerhafte oder getrennte Karte wird nie versiegelt. Details siehe [Copy Engine](./copy-engines.md), was zu tun ist siehe [Transfer Errors](../reference/transfer-errors.md).

---

## Einstellungen

Die Validierung von Quelle und Ziel wird immer ausgeführt.  
Das Duplikatverhalten wird in **Movie settings › Copy & Verify** unter **If a file already exists** eingestellt.

---

## Verwandte

- [Options](./options.md)
- [Multi-Destination](./multi-destination.md)

<!-- lang:es -->
# Comprobaciones de seguridad

FilmCan valida la configuración antes de cada backup para evitar fallos evitables.

---

## Lo que se verifica

- El origen existe y es legible
- El destino existe (o se puede crear) y es escribible
- El destino no es de solo lectura
- Espacio libre (advertencia previa al vuelo)
- La ubicación del registro se comprueba antes de la copia

---

## Lo que verá

Advertencias para:
- Espacio en disco bajo. Puede continuar, pero cuando los discos se copian a la vez, un solo disco realmente demasiado pequeño detiene toda la copia antes de empezar: desmárquelo para copiar en los demás
- Un registro que no se puede escribir en el destino: FilmCan usa su propia carpeta de registros
- Una lista de checksums que no se pudo escribir: el aviso llega después de la copia. Los clips están bien, vuelva a ejecutar para escribir la lista

El manejo de duplicados ocurre durante la transferencia según su **If a file already exists**.

---

## Estado de la tarjeta

Durante la copia, FilmCan también comprueba cómo se lee la tarjeta. Una lectura que falla se reintenta, y una tarjeta que necesita reintentos, lee despacio o da datos distintos dos veces se indica como **Check card** o **Failing card**. Una tarjeta extraída en plena copia se indica como **Card disconnected**. Una tarjeta defectuosa o desconectada nunca se sella. Ver [Copy Engine](./copy-engines.md) para los detalles y [Transfer Errors](../reference/transfer-errors.md) para saber qué hacer.

---

## Configuración

La validación de origen y destino siempre se ejecuta.  
El comportamiento de duplicados se establece en **Movie settings › Copy & Verify** bajo **If a file already exists**.

---

## Relacionado

- [Options](./options.md)
- [Multi-Destination](./multi-destination.md)
