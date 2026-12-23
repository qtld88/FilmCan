# Audit FilmCan, 2026-12-22 : bilan de la nuit du 23 décembre

Branche `qt1/audit-corrections-195dd8`. Rien n'est poussé, rien n'est fusionné dans `main`. Bilan de la nuit à 07:25, complété dans la journée du 23 décembre.

## En bref

| | |
|---|---|
| Constats corrigés | **197 sur 197** : 172 dans la nuit (dont 27 par les branches réunies), puis les 25 que tu as validés le 23 décembre. |
| Joués dans l'app de test | **108** : 107 passent, 1 en partie (NOT-01), 0 en échec |
| Documentation relue (rien à jouer) | 24 |
| Lignes graves pas jouées dans l'app | 4, toutes couvertes par des tests : MOV-04, SET-01, VER-09 (aucun geste ne la provoque), EJC-10 (vrai disque USB). Aucune bloquante. |
| Autres lignes pas jouées (gênes, cosmétiques) | les autres, couvertes par les tests seulement |
| Dernière suite complète | **1 388 tests, 0 échec**, 5 sautés, sur `ea4c800`. Après les trois gênes corrigées ensuite : 1 394 tests, 0 échec, sur `d833cc4`, le dernier commit de code. Vraies données et préférences intactes. |

**Échecs vus dans l'app cette nuit.** Tous corrigés, puis rejoués avec succès.

- QCK-02 : Quick Copy avec un movie sans dossiers réclamait un dossier Camera et bloquait Run. Défaut né de ma correction de la nuit. Corrigé dans `22f8a7e`.
- VER-02 : un disque arraché pendant « Check data » donnait « 3 missing, 1 different », comme si la copie était abîmée. Les fichiers non lus sont maintenant annoncés non lus, aussi dans « Verify data » et dans le PDF recréé avec relecture. Corrigé dans `32e7d1b`.
- PDF-06 : le Catalog affichait les disques branchés comme « not connected », et « Create report from… » n'était pas proposé. Même code sur `main`, donc sans doute le même défaut là-bas (pas essayé). Corrigé dans `328c4f7`, vérifié à l'écran seulement : aucun test automatique ne le couvre.
- WIN-09 (06:35) : après 3 clips ajoutés à une carte copiée, Save To disait encore « 180,2 MB already there ». Corrigé dans `4041174`, rejoué, passe.
- VER-03 : un disque arraché donnait « I/O error » au lieu de « disconnected ». Corrigé, rejoué, passe.
- HIS-12 : une copie refusée affichait « Estimating… » sans dire pourquoi. Corrigé, rejoué, passe.
- PDF-01 : le journal texte disait « SUCCESS » sans nommer les éléments illisibles. Corrigé, rejoué, passe.
- HIS-09 : après une réparation, le disque était listé deux fois dans le Catalog. Corrigé, rejoué, passe.

## Les 25 décisions (23 décembre, dans la journée)

Tu as répondu « tout comme recommandé ». Tout est codé sur la même branche, le commit de chaque constat est dans le tableau. Suite complète sur `ea4c800` : **1 388 tests, 0 échec, 5 sautés**. Vraies données et préférences intactes.

| Constat | Gravité | Correction | Dans l'app |
|---|---|---|---|
| VER-01 | bloquant | `a62f1cb` `ffeeed6` | **passe** |
| ENG-03 | bloquant | `3f47a1d` | **passe** |
| MHL-03 | bloquant | `47c3068` | **passe** |
| MOV-01 | bloquant | `95455be` `6ef8e14` | **passe** |
| VER-09 | grave | `b16fea0` | tests seulement |
| VER-11 | grave | `24c31ae` `04cf77f` | **passe** |
| EJC-10 | grave | `2c9e454` | tests seulement |
| MOV-04 | grave | `771d203` | tests seulement |
| SET-01 | grave | `f0f2632` | tests seulement |
| NOT-05 | grave | `03381a8` | relu |
| VER-14 | gêne | `8f4c162` | **passe** |
| VER-17 | gêne | `e982fe4` | tests seulement |
| DOC-01 | gêne | `65602b6` | **passe** |
| MHL-10 | gêne | `6645dc0` | tests seulement |
| MHL-11 | gêne | `9e0aac8` | **passe** |
| MOV-07 | gêne | `f7d8cae` | **passe** |
| SET-05 | gêne | `f0f2632` | tests seulement |
| SET-06 | gêne | `f0f2632` | tests seulement |
| QCK-18 | gêne | `f0f2632` | tests seulement |
| QCK-08 | gêne | `dbd00c4` | **passe** |
| QCK-09 | gêne | `dbd00c4` | **passe** |
| QCK-11 | gêne | `dbd00c4` | **passe** |
| NOT-13 | gêne | `03381a8` | tests seulement |
| EJC-09 | gêne | `5d3125a` | tests seulement |
| DOC-05 | gêne | `7cd955c` | relu |

« tests seulement » : pas joué dans l'app. EJC-10 et EJC-09 demandent un vrai disque USB et un vrai partage réseau.

**Questions de branches.** N° 24 : le sondage de la carte en mode Fast est gardé. N° 25 : rien à reprendre d'`audit-ui-cleanup`, un commit de même contenu (`10338e7`) est déjà dans `main`.

**Défaut trouvé en relisant, corrigé (`0ff7aa6`), sérieux.** Une « Force re-copy » arrêtée avant son contrôle laissait l'ancienne liste garantir la nouvelle copie. Une copie abîmée passait pour vérifiée et la carte recevait son sceau. Reproduit par un test, puis corrigé : les fichiers à réécrire sont notés « non vérifiés » sur le disque avant le premier octet. Rejoué dans l'app avec Stop Now : le clip abîmé ensuite est bien recopié.

**Question en trop après une carte arrachée, corrigée (`ea4c800`).** L'app disait « rebranche la carte et relance pour contrôler », puis demandait quoi faire de fichiers qu'elle avait écrits elle-même. Elle les compare maintenant à la carte, et ne pose la question que s'ils diffèrent. Vu dans l'app.

**Chrono refait sur `ea4c800`**, même copie que plus bas, en alternant les deux versions, rien d'autre en cours :

| Version | Essai 1 | Essai 2 | Essai 3 | Médiane |
|---|---|---|---|---|
| `main` 29a7c5a | 13,87 s | 13,83 s | 14,01 s | 13,87 s |
| Branche | 14,04 s | 14,74 s | 13,96 s | 14,04 s |

+1,2 % sur la médiane, moins que l'écart entre deux essais : pas de ralentissement mesurable. Une première paire de mesures a été écartée, une compilation tournait en même temps.

**À savoir.**
- Les listes écrites par FilmCan 1.3.0 et avant n'ont pas de dates : un fichier de même taille y est toujours cru.
- Un fichier isolé écarté par les filtres, à côté d'autres sources, n'est pas signalé (une carte entière l'est).
- Si `not-reread.json` est illisible dans un dossier partagé par plusieurs cartes, le run suivant oublie les fichiers des autres cartes. Lu dans le code, pas reproduit, pas corrigé.

## Trois gênes trouvées en route, corrigées (23 décembre, après-midi)

Hors des 197 constats, corrigées à ta demande. Pour chacune, un test en échec d'abord, puis la correction, puis l'essai dans l'app. Suite complète sur `d833cc4`, le dernier commit de code : **1 394 tests, 0 échec, 5 sautés**.

| Gêne | Correction | Dans l'app |
|---|---|---|
| Questions en trop sur une carte enregistrée sous « A077-2 » | `a16c245` | **passe** : 1er run, la question ; 2e run avec un clip de plus, aucune question, 1 fichier copié et 3 déjà là |
| « 1 drive only » en trop dans le Catalog | `6598cfd` | **passe** : fichier étranger dans le dossier de la carte sur BK2, il n'est pas compté et aucune copie n'est incomplète |
| Quick Copy demande un nom déjà affiché | `d833cc4` | **passe** : dossier Camera sans dossier Sound, Run actif tout de suite |

**À savoir.**
- FilmCan demande encore si un disque contient déjà cette carte sous le nom simple « A077 » : continuer sous « A077-2 » la recopierait en double sur ce disque.
- Un roll déjà affiché « 1 drive only » à tort le reste : la correction vaut pour les runs suivants, elle ne nettoie pas l'ancienne fiche du Catalog.
- Dans Quick Copy, une carte son va dans un dossier « Sound » à côté de « Camera », modifiable dans l'aperçu. La fenêtre principale, elle, la range dans le dossier Camera quand le movie n'a pas de dossier Sound.
- Chrono pas refait : rien ne change dans la copie des fichiers, seul le choix du dossier lit quelques petits fichiers de plus quand une autre carte porte le même nom.

## Résultats partiels : ce qui manque

| Constat | Vu dans l'app | Manque |
|---|---|---|
| NOT-01 | webhook : disque plein pendant la copie, le message de BK1 ne nomme que BK1 et dit « Done » | la même chose par le récepteur ntfy : pas joué exprès, l'app de test lirait ton vrai jeton ntfy dans le trousseau |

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
