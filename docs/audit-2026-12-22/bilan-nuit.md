# Audit FilmCan, 2026-12-22 : bilan de la nuit du 23 décembre

Branche `qt1/audit-corrections-195dd8`. Rien n'est poussé, rien n'est fusionné dans `main`. État final au 23 décembre, 07:25.

## En bref

| | |
|---|---|
| Constats corrigés | **172 sur 197**, dont 27 par les branches réunies. Les 25 autres attendent ta décision. |
| Joués dans l'app de test | **96** : 95 passent, 1 passent en partie, 0 en échec |
| Documentation relue (rien à jouer) | 22 |
| Lignes graves ou bloquantes pas encore jouées | aucune |
| Autres lignes pas jouées (gênes, cosmétiques) | 53, couvertes par les tests seulement |
| Dernière suite complète | **1 335 tests, 0 échec**, 5 sautés, à 07:17, sur `328c4f7`, le dernier commit de code. Vraies données et préférences intactes. |

**Échecs vus dans l'app cette nuit.** Tous corrigés, puis rejoués avec succès.

- QCK-02 : Quick Copy avec un movie sans dossiers réclamait un dossier Camera et bloquait Run. Défaut né de ma correction de la nuit. Corrigé dans `22f8a7e`.
- VER-02 : un disque arraché pendant « Check data » donnait « 3 missing, 1 different », comme si la copie était abîmée. Les fichiers non lus sont maintenant annoncés non lus, aussi dans « Verify data » et dans le PDF recréé avec relecture. Corrigé dans `32e7d1b`.
- PDF-06 : le Catalog affichait les disques branchés comme « not connected », et « Create report from… » n'était pas proposé. Même code sur `main`, donc sans doute le même défaut là-bas (pas essayé). Corrigé dans `328c4f7`, vérifié à l'écran seulement : aucun test automatique ne le couvre.
- WIN-09 (06:35) : après 3 clips ajoutés à une carte copiée, Save To disait encore « 180,2 MB already there ». Corrigé dans `4041174`, rejoué, passe.
- VER-03 : un disque arraché donnait « I/O error » au lieu de « disconnected ». Corrigé, rejoué, passe.
- HIS-12 : une copie refusée affichait « Estimating… » sans dire pourquoi. Corrigé, rejoué, passe.
- PDF-01 : le journal texte disait « SUCCESS » sans nommer les éléments illisibles. Corrigé, rejoué, passe.
- HIS-09 : après une réparation, le disque était listé deux fois dans le Catalog. Corrigé, rejoué, passe.

## Défauts nouveaux, pas corrigés

**Questions en trop sur une carte enregistrée sous « A077-2 » (gêne).** Deux cartes différentes portent le même nom. FilmCan recommande de ranger la seconde sous « A077-2 », ce qui est juste. Mais si tu relances cette seconde carte, il pose deux questions : « already copied under another name », puis de nouveau « This is a DIFFERENT card ». Il devrait reconnaître « A077-2 » tout seul. Aucun fichier n'est en danger. Je ne l'ai pas corrigé : ce n'est pas un des 197 constats, et cela touche au choix du dossier de la carte.

**« 1 drive only » en trop dans le Catalog (gêne).** Si le dossier d'un roll contient des fichiers étrangers à la carte sur un des disques (vu après un « Retry » avec « Add counter »), le Catalog les compte comme des fichiers du roll. Il annonce alors « 1 drive only » pour une carte bien vérifiée sur deux disques. L'erreur va dans le sens prudent. Pas corrigé : ce n'est pas un des 197 constats.

## Résultats partiels : ce qui manque

| Constat | Vu dans l'app | Manque |
|---|---|---|
| NOT-01 | webhook : disque plein pendant la copie, le message de BK1 ne nomme que BK1 et dit « Done » | la même chose par le récepteur ntfy : pas joué exprès, l'app de test lirait ton vrai jeton ntfy dans le trousseau |

## À décider ensemble

Les 25 questions sont à la fin de [plan.md](plan.md), chacune avec ma recommandation. Réponds « tout comme recommandé », ou donne les numéros à changer.

Constats concernés : VER-01, ENG-03, VER-09, MHL-03, VER-11, VER-14, VER-17, DOC-01, MHL-10, EJC-10, MOV-01, MOV-04, MOV-07, QCK-09, SET-01, SET-05, QCK-18, SET-06, QCK-08, QCK-11, MHL-11, NOT-05, NOT-13, EJC-09, DOC-05. Plus deux questions de branches : le sondage de la carte en mode Fast (n° 24), et `audit-ui-cleanup` (n° 25).

## Chrono : même copie avant et après

5 clips de 1 Go, exFAT vers BK1 et BK2, mode Fast, app Debug isolée. De la création du dossier du roll à l'écriture de l'historique.

| Version | Essai 1 | Essai 2 | Essai 3 |
|---|---|---|---|
| `main` 29a7c5a | 13,53 s | 13,89 s | 13,57 s |
| `main`, contrôle rejoué après la branche | 13,93 s | | |
| Branche après le lot 0 (sondage de la carte compris) | 14,04 s | 14,69 s | 13,98 s |

Médianes : 13,7 s contre 14,0 s, soit **+2 %**, à la limite du bruit de mesure. Mesure prise avant les corrections du moteur.

Refait sur le dernier commit (`328c4f7`), en alternant les deux versions :

| Version | Essai 1 | Essai 2 | Essai 3 | Médiane |
|---|---|---|---|---|
| `main` 29a7c5a | 13,80 s | 13,92 s | 13,85 s | 13,85 s |
| Branche, dernier commit | 12,94 s | 13,89 s | 14,32 s | 13,89 s |

**Pas de ralentissement mesurable** (+0,3 % sur la médiane, moins que l'écart entre deux essais). Disques virtuels et build Debug : à confirmer sur de vrais disques avant une release.

## Lot 0, base

- `main` + `qt1/qa-fixes-2026-12-11` + `qt1/alphareplica-docs` réunies. Conflits du moteur réglés par un agent Opus.
- Règle retenue quand les deux branches se contredisaient : **Stop** laisse finir les contrôles en cours, **Stop Now** les coupe. Trois tests d'`alphareplica` adaptés à cette règle.
- Trois défauts nés de la fusion, corrigés avec elle : un disque en échec recevait « safe and verified » ; avec « Copy folder contents only », la liste d'une carte serait entrée dans le dossier partagé, et ce dossier aurait pris la date de la carte.
- À savoir : après un Stop simple sur une carte déjà jugée mauvaise, les fichiers en attente sont encore relus en entier. Stop Now coupe court.

## Détail par constat

« Correction » : commit sur cette branche, ou « branches réunies » si le correctif vient de la fusion. Les corrections de code ont leurs tests, verts à leur commit. « Dans l'app » : ce que j'ai vu dans l'app de test sur disques virtuels, parfois sur un commit plus ancien que le dernier.

| Constat | Gravité | Correction | Dans l'app |
|---|---|---|---|
| ENG-01 | bloquant | `aa66d04` | **passe** |
| ENG-02 | bloquant | `bff12cd` | **passe** |
| ENG-04 | bloquant | `bec514c` | **passe** |
| HIS-03 | bloquant | `fbc4a0c` | **passe** |
| MHL-01 | bloquant | branches réunies | **passe** |
| MHL-02 | bloquant | `f1c93e0` | **passe** |
| MHL-04 | bloquant | `1ccfd06` | **passe** |
| VER-02 | bloquant | `aa1ca84` `32e7d1b` `328c4f7` | **passe** |
| EJC-01 | grave | `440b133` | **passe** |
| EJC-02 | grave | branches réunies | **passe** |
| EJC-03 | grave | `ea848bb` | **passe** |
| EJC-04 | grave | `ea848bb` | **passe** |
| ENG-05 | grave | `89bd665` | **passe** |
| ENG-06 | grave | `813bca1` | **passe** |
| ENG-07 | grave | branches réunies | **passe** |
| ENG-08 | grave | `2250519` | **passe** |
| ENG-09 | grave | branches réunies | **passe** |
| ENG-10 | grave | `9333f99` | **passe** |
| HIS-01 | grave | `fd815d1` | **passe** |
| HIS-02 | grave | `fd815d1` | **passe** |
| HIS-04 | grave | branches réunies | **passe** |
| HIS-05 | grave | branches réunies | **passe** |
| HIS-06 | grave | `58f986b` | **passe** |
| HIS-07 | grave | branches réunies | **passe** |
| HIS-08 | grave | branches réunies | **passe** |
| HIS-09 | grave | `58f986b` `ce3bd34` | **passe** |
| HIS-10 | grave | `58f986b` | **passe** |
| HIS-11 | grave | `58f986b` | **passe** |
| MHL-05 | grave | `898f3f1` `06fe266` | **passe** |
| MHL-06 | grave | branches réunies | **passe** |
| MHL-07 | grave | `bbed430` `697d394` | **passe** |
| MHL-08 | grave | `1d5b010` | **passe** |
| MHL-09 | grave | `58f986b` | **passe** |
| MHL-12 | grave | `2051e78` | **passe** |
| MOV-02 | grave | `58f986b` `bfc85d6` | **passe** |
| MOV-03 | grave | `b0e4852` | **passe** |
| MOV-05 | grave | `6db4a3e` | **passe** |
| MOV-11 | grave | `2a6783a` | **passe** |
| MOV-12 | grave | `8514dd2` | **passe** |
| NOT-01 | grave | `dbd19b0` | passe en partie (webhook) |
| NOT-02 | grave | `dbd19b0` `bda2c22` | **passe** |
| NOT-03 | grave | `dbd19b0` | **passe** |
| NOT-04 | grave | `95089f3` | **passe** |
| NOT-06 | grave | `dbd19b0` | test seulement, comme prévu par la checklist |
| PDF-01 | grave | `f02f5e1` `9ef56c4` | **passe** |
| PDF-02 | grave | `26f3e19` `f02f5e1` `286767f` | **passe** |
| PDF-03 | grave | `f02f5e1` | **passe** |
| PDF-04 | grave | `f02f5e1` | **passe** |
| PDF-05 | grave | `f02f5e1` | **passe** |
| PDF-06 | grave | `f02f5e1` `328c4f7` | **passe** |
| QCK-01 | grave | `440b133` | **passe** |
| QCK-02 | grave | `440b133` `22f8a7e` | **passe** |
| QCK-03 | grave | `440b133` | **passe** |
| QCK-04 | grave | `440b133` | **passe** |
| QCK-05 | grave | `440b133` | **passe** |
| VER-03 | grave | `6603f5c` `fa9b0ea` | **passe** |
| VER-04 | grave | `3ecb9d7` | **passe** |
| VER-05 | grave | branches réunies | **passe** |
| VER-06 | grave | branches réunies | **passe** |
| VER-07 | grave | `58f986b` | **passe** |
| VER-08 | grave | `7f80c99` `0bc907f` `ce3bd34` | **passe** |
| VER-10 | grave | `58f986b` | **passe** |
| WIN-01 | grave | `ea848bb` | **passe** |
| WIN-02 | grave | `ea848bb` | **passe** |
| WIN-03 | grave | `ea848bb` | **passe** |
| WIN-04 | grave | `ea848bb` | **passe** |
| WIN-06 | grave | `a6259df` | **passe** |
| WIN-08 | grave | `1e6820a` | **passe** |
| WIN-09 | grave | `ea848bb` `4041174` | **passe** |
| DOC-02 | gêne | `4092208` | relu |
| DOC-04 | gêne | `2750f9c` | relu |
| DOC-06 | gêne | `2750f9c` | relu |
| DOC-07 | gêne | `2750f9c` | relu |
| DOC-08 | gêne | `2750f9c` | relu |
| DOC-09 | gêne | `2750f9c` | relu |
| DOC-10 | gêne | `2750f9c` | relu |
| DOC-11 | gêne | `87f41d3` | relu |
| DOC-12 | gêne | `87f41d3` | relu |
| DOC-13 | gêne | `87f41d3` | relu |
| DOC-14 | gêne | `4092208` | relu |
| DOC-15 | gêne | `4092208` | relu |
| DOC-16 | gêne | `87f41d3` | relu |
| DOC-21 | gêne | `2750f9c` | relu |
| EJC-05 | gêne | `58f986b` `d952ed3` `ea848bb` `b50e655` | pas jouée |
| EJC-06 | gêne | `ea848bb` | pas jouée |
| EJC-07 | gêne | `ea848bb` | pas jouée |
| EJC-08 | gêne | `ea848bb` | pas jouée |
| ENG-11 | gêne | `ed6d67a` | pas jouée |
| ENG-12 | gêne | branches réunies | **passe** |
| ENG-13 | gêne | branches réunies | **passe** |
| ENG-14 | gêne | `6c6b548` `bbcb922` | pas jouée |
| ENG-15 | gêne | `8f6b747` | **passe** |
| HIS-12 | gêne | `8f3bf3f` | **passe** |
| HIS-13 | gêne | branches réunies | **passe** |
| HIS-14 | gêne | `58f986b` | pas jouée |
| HIS-15 | gêne | `58f986b` | **passe** |
| HIS-16 | gêne | branches réunies | **passe** |
| HIS-17 | gêne | branches réunies | pas jouée |
| HIS-18 | gêne | `fd815d1` | pas jouée |
| HIS-19 | gêne | `fa9b0ea` | **passe** |
| HIS-20 | gêne | branches réunies | **passe** |
| MHL-13 | gêne | branches réunies | **passe** |
| MHL-14 | gêne | branches réunies | **passe** |
| MOV-06 | gêne | `bfc85d6` `ea848bb` | **passe** |
| MOV-08 | gêne | `ea848bb` | pas jouée |
| MOV-09 | gêne | `fc482fe` | pas jouée |
| MOV-10 | gêne | `16e88ff` | pas jouée |
| NOT-07 | gêne | `dbd19b0` | pas jouée |
| NOT-08 | gêne | `dbd19b0` | **passe** |
| NOT-09 | gêne | `8f3bf3f` | **passe** |
| NOT-10 | gêne | `dbd19b0` | **passe** |
| NOT-11 | gêne | `dbd19b0` | **passe** |
| NOT-12 | gêne | `440b133` | pas jouée |
| NOT-14 | gêne | `0c1a1d6` | pas jouée |
| NOT-15 | gêne | `7ce3e92` | pas jouée |
| NOT-16 | gêne | `dbd19b0` | **passe** |
| NOT-17 | gêne | `28c5a25` | pas jouée |
| NOT-18 | gêne | branches réunies | **passe** |
| NOT-19 | gêne | `2750f9c` | relu |
| NOT-20 | gêne | `2538efe` | pas jouée |
| PDF-07 | gêne | `f02f5e1` | **passe** |
| PDF-08 | gêne | branches réunies | pas jouée |
| PDF-09 | gêne | `f02f5e1` | pas jouée |
| PDF-10 | gêne | `f02f5e1` | pas jouée |
| PDF-11 | gêne | `f02f5e1` | pas jouée |
| PDF-12 | gêne | `f02f5e1` | pas jouée |
| PDF-13 | gêne | `f02f5e1` | **passe** |
| PDF-14 | gêne | `f02f5e1` | pas jouée |
| PDF-15 | gêne | `f02f5e1` | **passe** |
| PDF-16 | gêne | `26f3e19` `f02f5e1` `286767f` | **passe** |
| QCK-06 | gêne | `440b133` | pas jouée |
| QCK-07 | gêne | `440b133` | pas jouée |
| QCK-10 | gêne | `440b133` | pas jouée |
| QCK-12 | gêne | `440b133` | pas jouée |
| QCK-13 | gêne | `440b133` | pas jouée |
| QCK-14 | gêne | `440b133` | pas jouée |
| QCK-15 | gêne | `440b133` | pas jouée |
| QCK-16 | gêne | `440b133` | pas jouée |
| QCK-17 | gêne | `0c1a1d6` | pas jouée |
| QCK-19 | gêne | branches réunies | pas jouée |
| SET-02 | gêne | `bd63287` `727d298` | **passe** |
| SET-03 | gêne | `84f1bb5` | pas jouée |
| SET-04 | gêne | `f02f5e1` | pas jouée |
| SET-07 | gêne | `0c1a1d6` | pas jouée |
| SET-08 | gêne | `291a3e0` | pas jouée |
| SET-09 | gêne | `0c1a1d6` | pas jouée |
| TST-01 | gêne | `3f7fdec` | **passe** |
| VER-12 | gêne | `bb28300` `bbcb922` | pas jouée |
| VER-13 | gêne | `ea848bb` | **passe** |
| VER-15 | gêne | `58f986b` | pas jouée |
| VER-16 | gêne | branches réunies | **passe** |
| VER-18 | gêne | `2750f9c` | relu |
| WIN-10 | gêne | `ea848bb` | pas jouée |
| WIN-11 | gêne | branches réunies | pas jouée |
| WIN-12 | gêne | `ea848bb` | pas jouée |
| WIN-13 | gêne | `ea848bb` | pas jouée |
| WIN-14 | gêne | `ea848bb` | pas jouée |
| DOC-17 | cosmétique | `87f41d3` | relu |
| DOC-18 | cosmétique | `4092208` | relu |
| DOC-19 | cosmétique | `4092208` | relu |
| DOC-20 | cosmétique | `4092208` | relu |
| HIS-21 | cosmétique | branches réunies | pas jouée |
| MHL-15 | cosmétique | `87f41d3` | relu |
| NOT-21 | cosmétique | `dbd19b0` `bdd6e49` | pas jouée |
| PDF-17 | cosmétique | `58f986b` | pas jouée |
| PDF-18 | cosmétique | branches réunies | **passe** |
| PDF-19 | cosmétique | `58f986b` | pas jouée |
| QCK-20 | cosmétique | branches réunies | relu |
| SET-10 | cosmétique | `a137290` | pas jouée |
| SET-11 | cosmétique | `9dc2608` | **passe** |
| SET-12 | cosmétique | `ec3d66b` | pas jouée |
| SET-13 | cosmétique | `b73e849` | pas jouée |
