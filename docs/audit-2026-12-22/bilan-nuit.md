# Audit FilmCan, 2026-12-22 : bilan de la nuit du 23 décembre

Branche `qt1/audit-corrections-195dd8`. Fusionnée dans le `main` local le 23 décembre, rien n'est poussé. Les numéros de commit ont été mis à jour après le retrait des signatures. Bilan de la nuit à 07:25, complété dans la journée du 23 décembre.

## En bref

| | |
|---|---|
| Constats corrigés | **197 sur 197** : 172 dans la nuit (dont 27 par les branches réunies), puis les 25 que tu as validés le 23 décembre. |
| Joués dans l'app de test | **108** : 107 passent, 1 en partie (NOT-01), 0 en échec |
| Documentation relue (rien à jouer) | 24 |
| Lignes graves pas jouées dans l'app | 4, toutes couvertes par des tests : MOV-04, SET-01, VER-09 (aucun geste ne la provoque), EJC-10 (vrai disque USB). Aucune bloquante. |
| Autres lignes pas jouées (gênes, cosmétiques) | les autres, couvertes par les tests seulement |
| Dernière suite complète | **1 388 tests, 0 échec**, 5 sautés, sur `8167750`. Après les trois gênes corrigées ensuite : 1 394 tests, 0 échec, sur `f29079a`, le dernier commit de code. Vraies données et préférences intactes. |

**Échecs vus dans l'app cette nuit.** Tous corrigés, puis rejoués avec succès.

- QCK-02 : Quick Copy avec un movie sans dossiers réclamait un dossier Camera et bloquait Run. Défaut né de ma correction de la nuit. Corrigé dans `c994d2f`.
- VER-02 : un disque arraché pendant « Check data » donnait « 3 missing, 1 different », comme si la copie était abîmée. Les fichiers non lus sont maintenant annoncés non lus, aussi dans « Verify data » et dans le PDF recréé avec relecture. Corrigé dans `19f494a`.
- PDF-06 : le Catalog affichait les disques branchés comme « not connected », et « Create report from… » n'était pas proposé. Même code sur `main`, donc sans doute le même défaut là-bas (pas essayé). Corrigé dans `ed549e7`, vérifié à l'écran seulement : aucun test automatique ne le couvre.
- WIN-09 (06:35) : après 3 clips ajoutés à une carte copiée, Save To disait encore « 180,2 MB already there ». Corrigé dans `b552fc5`, rejoué, passe.
- VER-03 : un disque arraché donnait « I/O error » au lieu de « disconnected ». Corrigé, rejoué, passe.
- HIS-12 : une copie refusée affichait « Estimating… » sans dire pourquoi. Corrigé, rejoué, passe.
- PDF-01 : le journal texte disait « SUCCESS » sans nommer les éléments illisibles. Corrigé, rejoué, passe.
- HIS-09 : après une réparation, le disque était listé deux fois dans le Catalog. Corrigé, rejoué, passe.

## Les 25 décisions (23 décembre, dans la journée)

Tu as répondu « tout comme recommandé ». Tout est codé sur la même branche, le commit de chaque constat est dans le tableau. Suite complète sur `8167750` : **1 388 tests, 0 échec, 5 sautés**. Vraies données et préférences intactes.

| Constat | Gravité | Correction | Dans l'app |
|---|---|---|---|
| VER-01 | bloquant | `a4aa6e0` `2ed198c` | **passe** |
| ENG-03 | bloquant | `c705738` | **passe** |
| MHL-03 | bloquant | `a24188d` | **passe** |
| MOV-01 | bloquant | `2822877` `839e5c8` | **passe** |
| VER-09 | grave | `fda2b51` | tests seulement |
| VER-11 | grave | `c2213d7` `d944293` | **passe** |
| EJC-10 | grave | `85fa523` | tests seulement |
| MOV-04 | grave | `b6bd503` | tests seulement |
| SET-01 | grave | `0e2059e` | tests seulement |
| NOT-05 | grave | `4f02393` | relu |
| VER-14 | gêne | `f42d1b5` | **passe** |
| VER-17 | gêne | `8b80de4` | tests seulement |
| DOC-01 | gêne | `bf407b6` | **passe** |
| MHL-10 | gêne | `ffdb03c` | tests seulement |
| MHL-11 | gêne | `d25c33f` | **passe** |
| MOV-07 | gêne | `ff8a277` | **passe** |
| SET-05 | gêne | `0e2059e` | tests seulement |
| SET-06 | gêne | `0e2059e` | tests seulement |
| QCK-18 | gêne | `0e2059e` | tests seulement |
| QCK-08 | gêne | `0d8f7db` | **passe** |
| QCK-09 | gêne | `0d8f7db` | **passe** |
| QCK-11 | gêne | `0d8f7db` | **passe** |
| NOT-13 | gêne | `4f02393` | tests seulement |
| EJC-09 | gêne | `b098bcb` | tests seulement |
| DOC-05 | gêne | `69b3ab3` | relu |

« tests seulement » : pas joué dans l'app. EJC-10 et EJC-09 demandent un vrai disque USB et un vrai partage réseau.

**Questions de branches.** N° 24 : le sondage de la carte en mode Fast est gardé. N° 25 : rien à reprendre d'`audit-ui-cleanup`, un commit de même contenu (`10338e7`) est déjà dans `main`.

**Défaut trouvé en relisant, corrigé (`8caeaf6`), sérieux.** Une « Force re-copy » arrêtée avant son contrôle laissait l'ancienne liste garantir la nouvelle copie. Une copie abîmée passait pour vérifiée et la carte recevait son sceau. Reproduit par un test, puis corrigé : les fichiers à réécrire sont notés « non vérifiés » sur le disque avant le premier octet. Rejoué dans l'app avec Stop Now : le clip abîmé ensuite est bien recopié.

**Question en trop après une carte arrachée, corrigée (`8167750`).** L'app disait « rebranche la carte et relance pour contrôler », puis demandait quoi faire de fichiers qu'elle avait écrits elle-même. Elle les compare maintenant à la carte, et ne pose la question que s'ils diffèrent. Vu dans l'app.

**Chrono refait sur `8167750`**, même copie que plus bas, en alternant les deux versions, rien d'autre en cours :

| Version | Essai 1 | Essai 2 | Essai 3 | Médiane |
|---|---|---|---|---|
| `main` 1994434 | 13,87 s | 13,83 s | 14,01 s | 13,87 s |
| Branche | 14,04 s | 14,74 s | 13,96 s | 14,04 s |

+1,2 % sur la médiane, moins que l'écart entre deux essais : pas de ralentissement mesurable. Une première paire de mesures a été écartée, une compilation tournait en même temps.

**À savoir.**
- Les listes écrites par FilmCan 1.3.0 et avant n'ont pas de dates : un fichier de même taille y est toujours cru.
- Un fichier isolé écarté par les filtres, à côté d'autres sources, n'est pas signalé (une carte entière l'est).
- Si `not-reread.json` est illisible dans un dossier partagé par plusieurs cartes, le run suivant oublie les fichiers des autres cartes. Lu dans le code, pas reproduit, pas corrigé.

## Trois gênes trouvées en route, corrigées (23 décembre, après-midi)

Hors des 197 constats, corrigées à ta demande. Pour chacune, un test en échec d'abord, puis la correction, puis l'essai dans l'app. Suite complète sur `f29079a`, le dernier commit de code : **1 394 tests, 0 échec, 5 sautés**.

| Gêne | Correction | Dans l'app |
|---|---|---|
| Questions en trop sur une carte enregistrée sous « A077-2 » | `41c0873` | **passe** : 1er run, la question ; 2e run avec un clip de plus, aucune question, 1 fichier copié et 3 déjà là |
| « 1 drive only » en trop dans le Catalog | `53e8e79` | **passe** : fichier étranger dans le dossier de la carte sur BK2, il n'est pas compté et aucune copie n'est incomplète |
| Quick Copy demande un nom déjà affiché | `f29079a` | **passe** : dossier Camera sans dossier Sound, Run actif tout de suite |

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
| `main` 1994434 | 13,53 s | 13,89 s | 13,57 s |
| `main`, contrôle rejoué après la branche | 13,93 s | | |
| Branche après le lot 0 (sondage de la carte compris) | 14,04 s | 14,69 s | 13,98 s |

Médianes : 13,7 s contre 14,0 s, soit **+2 %**, à la limite du bruit de mesure. Mesure prise avant les corrections du moteur.

Refait sur le dernier commit (`ed549e7`), en alternant les deux versions :

| Version | Essai 1 | Essai 2 | Essai 3 | Médiane |
|---|---|---|---|---|
| `main` 1994434 | 13,80 s | 13,92 s | 13,85 s | 13,85 s |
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
| ENG-01 | bloquant | `af1f0ae` | **passe** |
| ENG-02 | bloquant | `2d86205` | **passe** |
| ENG-04 | bloquant | `414283d` | **passe** |
| HIS-03 | bloquant | `42fbca5` | **passe** |
| MHL-01 | bloquant | branches réunies | **passe** |
| MHL-02 | bloquant | `91c4a28` | **passe** |
| MHL-04 | bloquant | `8abddc2` | **passe** |
| VER-02 | bloquant | `1b65f5b` `19f494a` `ed549e7` | **passe** |
| EJC-01 | grave | `22c19f2` | **passe** |
| EJC-02 | grave | branches réunies | **passe** |
| EJC-03 | grave | `06f19ae` | **passe** |
| EJC-04 | grave | `06f19ae` | **passe** |
| ENG-05 | grave | `612a23d` | **passe** |
| ENG-06 | grave | `91d909d` | **passe** |
| ENG-07 | grave | branches réunies | **passe** |
| ENG-08 | grave | `6d8f5d2` | **passe** |
| ENG-09 | grave | branches réunies | **passe** |
| ENG-10 | grave | `73defe3` | **passe** |
| HIS-01 | grave | `9821497` | **passe** |
| HIS-02 | grave | `9821497` | **passe** |
| HIS-04 | grave | branches réunies | **passe** |
| HIS-05 | grave | branches réunies | **passe** |
| HIS-06 | grave | `3c07626` | **passe** |
| HIS-07 | grave | branches réunies | **passe** |
| HIS-08 | grave | branches réunies | **passe** |
| HIS-09 | grave | `3c07626` `64b50e5` | **passe** |
| HIS-10 | grave | `3c07626` | **passe** |
| HIS-11 | grave | `3c07626` | **passe** |
| MHL-05 | grave | `2a3f243` `87d4943` | **passe** |
| MHL-06 | grave | branches réunies | **passe** |
| MHL-07 | grave | `3a88efb` `c63aa8d` | **passe** |
| MHL-08 | grave | `07d9a86` | **passe** |
| MHL-09 | grave | `3c07626` | **passe** |
| MHL-12 | grave | `06876b2` | **passe** |
| MOV-02 | grave | `3c07626` `25b820c` | **passe** |
| MOV-03 | grave | `2c5d7ca` | **passe** |
| MOV-05 | grave | `3fa70f7` | **passe** |
| MOV-11 | grave | `cc1ce1d` | **passe** |
| MOV-12 | grave | `e15e60f` | **passe** |
| NOT-01 | grave | `50e6590` | passe en partie (webhook) |
| NOT-02 | grave | `50e6590` `a66c55c` | **passe** |
| NOT-03 | grave | `50e6590` | **passe** |
| NOT-04 | grave | `98a2d83` | **passe** |
| NOT-06 | grave | `50e6590` | test seulement, comme prévu par la checklist |
| PDF-01 | grave | `ebc3689` `60e05d9` | **passe** |
| PDF-02 | grave | `e12a193` `ebc3689` `46660a9` | **passe** |
| PDF-03 | grave | `ebc3689` | **passe** |
| PDF-04 | grave | `ebc3689` | **passe** |
| PDF-05 | grave | `ebc3689` | **passe** |
| PDF-06 | grave | `ebc3689` `ed549e7` | **passe** |
| QCK-01 | grave | `22c19f2` | **passe** |
| QCK-02 | grave | `22c19f2` `c994d2f` | **passe** |
| QCK-03 | grave | `22c19f2` | **passe** |
| QCK-04 | grave | `22c19f2` | **passe** |
| QCK-05 | grave | `22c19f2` | **passe** |
| VER-03 | grave | `a5e854a` `a53f9bf` | **passe** |
| VER-04 | grave | `4988300` | **passe** |
| VER-05 | grave | branches réunies | **passe** |
| VER-06 | grave | branches réunies | **passe** |
| VER-07 | grave | `3c07626` | **passe** |
| VER-08 | grave | `26dfe7b` `be8fdc7` `64b50e5` | **passe** |
| VER-10 | grave | `3c07626` | **passe** |
| WIN-01 | grave | `06f19ae` | **passe** |
| WIN-02 | grave | `06f19ae` | **passe** |
| WIN-03 | grave | `06f19ae` | **passe** |
| WIN-04 | grave | `06f19ae` | **passe** |
| WIN-06 | grave | `37b7a7b` | **passe** |
| WIN-08 | grave | `a69d6f8` | **passe** |
| WIN-09 | grave | `06f19ae` `b552fc5` | **passe** |
| DOC-02 | gêne | `f69c61b` | relu |
| DOC-04 | gêne | `381e9dc` | relu |
| DOC-06 | gêne | `381e9dc` | relu |
| DOC-07 | gêne | `381e9dc` | relu |
| DOC-08 | gêne | `381e9dc` | relu |
| DOC-09 | gêne | `381e9dc` | relu |
| DOC-10 | gêne | `381e9dc` | relu |
| DOC-11 | gêne | `4b0f599` | relu |
| DOC-12 | gêne | `4b0f599` | relu |
| DOC-13 | gêne | `4b0f599` | relu |
| DOC-14 | gêne | `f69c61b` | relu |
| DOC-15 | gêne | `f69c61b` | relu |
| DOC-16 | gêne | `4b0f599` | relu |
| DOC-21 | gêne | `381e9dc` | relu |
| EJC-05 | gêne | `3c07626` `5c8c163` `06f19ae` `871cd25` | pas jouée |
| EJC-06 | gêne | `06f19ae` | pas jouée |
| EJC-07 | gêne | `06f19ae` | pas jouée |
| EJC-08 | gêne | `06f19ae` | pas jouée |
| ENG-11 | gêne | `9a8b363` | pas jouée |
| ENG-12 | gêne | branches réunies | **passe** |
| ENG-13 | gêne | branches réunies | **passe** |
| ENG-14 | gêne | `0be88a0` `e598dd4` | pas jouée |
| ENG-15 | gêne | `35b1df2` | **passe** |
| HIS-12 | gêne | `6404ae6` | **passe** |
| HIS-13 | gêne | branches réunies | **passe** |
| HIS-14 | gêne | `3c07626` | pas jouée |
| HIS-15 | gêne | `3c07626` | **passe** |
| HIS-16 | gêne | branches réunies | **passe** |
| HIS-17 | gêne | branches réunies | pas jouée |
| HIS-18 | gêne | `9821497` | pas jouée |
| HIS-19 | gêne | `a53f9bf` | **passe** |
| HIS-20 | gêne | branches réunies | **passe** |
| MHL-13 | gêne | branches réunies | **passe** |
| MHL-14 | gêne | branches réunies | **passe** |
| MOV-06 | gêne | `25b820c` `06f19ae` | **passe** |
| MOV-08 | gêne | `06f19ae` | pas jouée |
| MOV-09 | gêne | `ec68066` | pas jouée |
| MOV-10 | gêne | `b0ab98a` | pas jouée |
| NOT-07 | gêne | `50e6590` | pas jouée |
| NOT-08 | gêne | `50e6590` | **passe** |
| NOT-09 | gêne | `6404ae6` | **passe** |
| NOT-10 | gêne | `50e6590` | **passe** |
| NOT-11 | gêne | `50e6590` | **passe** |
| NOT-12 | gêne | `22c19f2` | pas jouée |
| NOT-14 | gêne | `caabb27` | pas jouée |
| NOT-15 | gêne | `d754f24` | pas jouée |
| NOT-16 | gêne | `50e6590` | **passe** |
| NOT-17 | gêne | `fca8086` | pas jouée |
| NOT-18 | gêne | branches réunies | **passe** |
| NOT-19 | gêne | `381e9dc` | relu |
| NOT-20 | gêne | `b30332b` | pas jouée |
| PDF-07 | gêne | `ebc3689` | **passe** |
| PDF-08 | gêne | branches réunies | pas jouée |
| PDF-09 | gêne | `ebc3689` | pas jouée |
| PDF-10 | gêne | `ebc3689` | pas jouée |
| PDF-11 | gêne | `ebc3689` | pas jouée |
| PDF-12 | gêne | `ebc3689` | pas jouée |
| PDF-13 | gêne | `ebc3689` | **passe** |
| PDF-14 | gêne | `ebc3689` | pas jouée |
| PDF-15 | gêne | `ebc3689` | **passe** |
| PDF-16 | gêne | `e12a193` `ebc3689` `46660a9` | **passe** |
| QCK-06 | gêne | `22c19f2` | pas jouée |
| QCK-07 | gêne | `22c19f2` | pas jouée |
| QCK-10 | gêne | `22c19f2` | pas jouée |
| QCK-12 | gêne | `22c19f2` | pas jouée |
| QCK-13 | gêne | `22c19f2` | pas jouée |
| QCK-14 | gêne | `22c19f2` | pas jouée |
| QCK-15 | gêne | `22c19f2` | pas jouée |
| QCK-16 | gêne | `22c19f2` | pas jouée |
| QCK-17 | gêne | `caabb27` | pas jouée |
| QCK-19 | gêne | branches réunies | pas jouée |
| SET-02 | gêne | `87d6ab5` `998364b` | **passe** |
| SET-03 | gêne | `36f91ee` | pas jouée |
| SET-04 | gêne | `ebc3689` | pas jouée |
| SET-07 | gêne | `caabb27` | pas jouée |
| SET-08 | gêne | `0a91f6c` | pas jouée |
| SET-09 | gêne | `caabb27` | pas jouée |
| TST-01 | gêne | `342eff9` | **passe** |
| VER-12 | gêne | `535eded` `e598dd4` | pas jouée |
| VER-13 | gêne | `06f19ae` | **passe** |
| VER-15 | gêne | `3c07626` | pas jouée |
| VER-16 | gêne | branches réunies | **passe** |
| VER-18 | gêne | `381e9dc` | relu |
| WIN-10 | gêne | `06f19ae` | pas jouée |
| WIN-11 | gêne | branches réunies | pas jouée |
| WIN-12 | gêne | `06f19ae` | pas jouée |
| WIN-13 | gêne | `06f19ae` | pas jouée |
| WIN-14 | gêne | `06f19ae` | pas jouée |
| DOC-17 | cosmétique | `4b0f599` | relu |
| DOC-18 | cosmétique | `f69c61b` | relu |
| DOC-19 | cosmétique | `f69c61b` | relu |
| DOC-20 | cosmétique | `f69c61b` | relu |
| HIS-21 | cosmétique | branches réunies | pas jouée |
| MHL-15 | cosmétique | `4b0f599` | relu |
| NOT-21 | cosmétique | `50e6590` `ffd6f1f` | pas jouée |
| PDF-17 | cosmétique | `3c07626` | pas jouée |
| PDF-18 | cosmétique | branches réunies | **passe** |
| PDF-19 | cosmétique | `3c07626` | pas jouée |
| QCK-20 | cosmétique | branches réunies | relu |
| SET-10 | cosmétique | `40e9cd6` | pas jouée |
| SET-11 | cosmétique | `b71a1a5` | **passe** |
| SET-12 | cosmétique | `ee706c1` | pas jouée |
| SET-13 | cosmétique | `6820cb1` | pas jouée |
