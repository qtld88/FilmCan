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
