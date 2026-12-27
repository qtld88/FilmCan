# Essai sur vrai matériel, 2026-12-27

Version testée : branche `qt1/fix-genes`, de `acb2313` à `a3c5931`, build Debug isolée (`com.filmcan.app.qa`).
Preuves : `~/FilmCanQA/materiel-2026-12-27/`.

**État : terminé.** Restent non testés le débranchement à la main et la comparaison de vitesse avec `main`. La coupure du disque dur était un démontage forcé par logiciel.

## Matériel

| Rôle | Volume | Détail |
|---|---|---|
| Carte | `UNTITLED` | SD, exFAT, lecteur interne, 12 fichiers, 26,26 Go |
| SSD | `2FAST` | 2 To, APFS |
| Disque dur | `BKP_EXFAT` et `BKP_HFS` | 2 To, deux partitions |

## Résultats

| Test | Vu | Verdict |
|---|---|---|
| Copie Fast de la carte vers SSD et disque dur, arrêtée à 60 %, puis reprise | reprise des seuls clips manquants, 12 fichiers identiques entre les deux disques (empreintes hors de FilmCan) | réussi |
| Seconde copie de la carte vers le SSD | 14 min 38, 12 fichiers identiques à la première copie | réussi |
| Éjection demandée pendant une copie | refusée avec une explication | réussi |
| Question « SSD ou disque dur » | posée, réponse gardée | réussi |
| Disque dur coupé au milieu de la copie | le SSD finit, le disque dur dit « Reconnect the drive, then run again » | réussi après D2 |
| Réparation depuis le SSD | 6 clips identiques à l'original, disque vert | réussi après D1 |
| Lectures lentes de la carte (9 puis 10 de plus de 5 s) | « Check card », une fois, sur la carte source | réussi après D3 |
| Éjection depuis l'app d'un disque à deux partitions | prévient que les deux partent ensemble, puis les démonte | réussi |
| Carte et SSD avant et après | aucun fichier de l'utilisateur disparu ni changé (taille et date) | réussi |

## Défauts, tous corrigés

| N° | Défaut | Commit |
|---|---|---|
| D1 | Après une réparation réussie, le disque disait encore « did not pass the check. Run again » | `982c3ee` |
| D2 | Un disque débranché pouvait donner un conseil sur les droits du dossier | `a3c5931` |
| D3 | « Worn card » accusait la carte seule, et se répétait sur chaque disque | `a3c5931` |

Des lectures lentes ne disent pas si la carte ou le lecteur est en cause. Il faut un autre lecteur pour le savoir.
