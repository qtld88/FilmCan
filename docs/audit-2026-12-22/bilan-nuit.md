# Audit FilmCan, 2026-12-22 : bilan de la nuit du 23 décembre

Branche `qt1/audit-corrections-195dd8`. Tenu à jour après chaque lot.

## Chrono : même copie avant et après

5 clips de 1 Go, exFAT vers BK1 et BK2, mode Fast, app Debug isolée. De la création du dossier du roll à l'écriture de l'historique.

| Version | Essai 1 | Essai 2 | Essai 3 |
|---|---|---|---|
| `main` 29a7c5a | 13,53 s | 13,89 s | 13,57 s |
| `main`, contrôle rejoué après la branche | 13,93 s | | |
| Branche, avec les trois branches réunies (sondage de la carte compris) | 14,04 s | 14,69 s | 13,98 s |

Médianes : 13,7 s contre 14,0 s, soit **+2 %** (+4 % en moyenne, tirée par un essai lent). À la limite du bruit de mesure. Disques virtuels sur le SSD du Mac, build Debug : à confirmer sur de vrais disques avant une release.

## Lot 0, base

- `main` + `qt1/qa-fixes-2026-12-11` + `qt1/alphareplica-docs` réunies. Conflits du moteur réglés par un agent Opus.
- Règle retenue quand les deux branches se contredisaient : **Stop** laisse finir les contrôles en cours, **Stop Now** les coupe. Trois tests d'`alphareplica` adaptés à cette règle.
- Trois défauts nés de la fusion, corrigés avec elle : un disque en échec recevait « safe and verified » ; avec « Copy folder contents only », la liste d'une carte serait entrée dans le dossier partagé, et ce dossier aurait pris la date de la carte.
- À savoir : après un Stop simple sur une carte déjà jugée mauvaise, les fichiers en attente sont encore relus en entier. Stop Now coupe court.

## Constats corrigés

« Unité » : test écrit avant la correction, vert après. « App » : ligne de la checklist jouée dans l'app de test.

| Constat | Commit | Ce qui marche maintenant | Unité | App |
|---|---|---|---|---|
| WIN-06 | `a6259df` | fix(storage): history and movie settings survive an unreadable movies file | oui | à jouer |
| MOV-10 | `16e88ff` | fix(storage): lost folder settings are rebuilt and the alert stays | oui | à jouer |
| MOV-09 | `fc482fe` | fix(movies): a movie made like another starts without its custom date | oui | à jouer |
| MOV-11 | `2a6783a` | fix(movies): Duplicate gives the copy its own settings record | oui | à jouer |
| WIN-08 | `1e6820a` | fix(sources): a Camera/Sound tag goes with its card, not with the path | oui | à jouer |
| MOV-03 | `b0e4852` | fix(sources): Camera picked by hand wins and the run follows the screen | oui | à jouer |
| MOV-12 | `8514dd2` | fix(sources): the Camera/Sound switch agrees with the card label | oui | à jouer |
| SET-13 | `b73e849` | refactor(settings): drop the unused defaultLogLocation | oui | à jouer |
| SET-10 | `a137290` | fix(settings): the color picker no longer offers an opacity it drops | oui | à jouer |
| SET-11 | `9dc2608` | fix(settings): list every menu shortcut | oui | à jouer |
| SET-12 | `ec3d66b` | fix(settings): the backup count leaves out failed and stopped runs | oui | à jouer |
| SET-03 | `84f1bb5` | fix(settings): say when the keychain refuses a token or headers | oui | à jouer |
| SET-08 | `291a3e0` | fix(secrets): emptied webhook headers stay empty | oui | à jouer |
| SET-02 | `bd63287` | fix(settings): dark windows whatever the Mac's appearance | oui | à jouer |
| NOT-20 | `2538efe` | fix(webhook): a rejected URL is logged without its path | oui | à jouer |
| NOT-15 | `7ce3e92` | fix(notifications): retry a message that did not arrive and show the failure | oui | à jouer |
| NOT-04 | `95089f3` | fix(webhook): warn about an unusable address, add Send a Test | oui | à jouer |

Les constats que les branches fusionnées disent corriger (lot 0) sont encore à jouer dans l'app : EJC-02, ENG-07 09 12 13, HIS-07 08 12 13 16 17 19 20 21, MHL-01 06 13 14, NOT-18, PDF-08 18, QCK-19, VER-03 05 06 16, WIN-11.
