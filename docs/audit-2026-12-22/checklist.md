# Audit FilmCan, 2026-12-22 : phase 2, checklist de tests

Une ligne par constat du [rapport](report.md). Chaque résultat attendu décrit l'app **corrigée** : la ligne doit échouer sur `main` 29a7c5a et réussir après la correction. Les lignes ISO, qui valident le matériel de test, sont jouées. Côté constats, seul ENG-15 a été vu en échec dans l'app ; les autres restent à jouer.

**Lignes cochées (☑)** : vues réussies dans l'app de test, disques virtuels, pendant la nuit du 23 décembre 2026. Entre parenthèses, le commit de la correction ; l'essai a eu lieu sur ce commit ou un plus récent. Les réserves sont dans [bilan-nuit.md](bilan-nuit.md).

## Compte

| Méthode | Lignes |
|---|---|
| Dans l'app de test, disques virtuels | 159 |
| `[doc]` : relecture de la documentation | 25 |
| `[test]` : test unitaire, aucun geste fiable | 7 |
| `[code]` : recherche dans le code | 1 |
| `[minuit]` : à lancer avant minuit | 1 |
| `[matériel]` : vrai disque ou vrai réseau | 2 |
| `[utilisateur]` : geste à faire par le propriétaire | 2 |
| **Constats** | **197** |

Plus 117 lignes reprises des gates existants, à la fin.

## Règles de l'app de test

**`CFFIXED_USER_HOME` ne suffit pas.** Mesuré le 2026-12-22 : il isole Application Support et Documents, mais les préférences lues et écrites restent celles de `com.filmcan.app`. Les notifications téléphone y sont actives : un test aurait envoyé de vrais messages. L'app de test a donc aussi son propre identifiant, `com.filmcan.app.qa`, posé à la compilation, sans changer le code.

1. `~/FilmCanQA/bin/qa_iso.sh build <worktree>` : build Debug isolé.
2. `qa_iso.sh snap` avant chaque test : préférences (`defaults export com.filmcan.app`) et checksums des vraies données.
3. `qa_iso.sh start <worktree>`, puis `qa_iso.sh run "<nom du movie>"` ou les gestes du test, puis `qa_iso.sh stop`.
   Quick Copy à froid : `qa_iso.sh quick <worktree> <chemin>…`.
4. `qa_iso.sh check` : doit dire `PREFS IDENTICAL` et `DATA IDENTICAL`. Sinon, arrêter tout et le signaler.

À ne jamais faire :
- Lancer soi-même l'app de test par `open`, le Finder, le Dock ou un service : sans le lanceur, elle écrit dans les vraies données. « Quitter et relancer » veut dire `stop` puis `start`.
- Saisir un jeton, un en-tête de webhook ou un secret : le trousseau est commun (`com.filmcan.app` est écrit dans le code).
- Viser ntfy.sh ou une vraie adresse. Utiliser le récepteur local `~/FilmCanQA/bin/qa_hook.py [port] [code]`, sur `http://127.0.0.1:18787`. L'activer, app fermée : `defaults write com.filmcan.app.qa webhookEnabled -bool true` et `… webhookURL http://127.0.0.1:18787/hook`.
- Jouer un test pendant qu'un autre FilmCan tourne : `check` ne prouverait plus rien. Le lanceur refuse ; attendre, ne pas fermer l'autre.
- Toucher à `QACARD`, `QADRIVE`, `QADRIVE2` : ils viennent d'une autre session.

Après `reset` : `qa_iso.sh seed`, qui crée le movie modèle vide « Movie 5 » et coupe la visite guidée. Aucun movie n'est sélectionné au départ : `run` affiche celui qu'on lui nomme avant d'appuyer.

Limites : l'écran doit être déverrouillé (aucune fenêtre ne s'ouvre sinon). macOS n'a demandé aucun accès pour les disques virtuels le 2026-12-23. S'il le demande plus tard, seul le propriétaire peut répondre.

## Matériel de test

`~/FilmCanQA/bin/qa_disks.sh up` crée et monte tout ; `wipe` vide les destinations et retire des cartes le sceau et le marqueur de FilmCan ; `fresh <volume>` recrée un disque à neuf ; `down` démonte.

| Nom dans la liste | Volume | Contenu |
|---|---|---|
| CARTE | `QA_A001`, exFAT | 6 clips de 20 Mo |
| GROSSE | `QA_A002`, exFAT | 5 clips de 1 Go, pour Stop et les pannes |
| SON | `QA_ZOOM`, exFAT | 6 WAV et 8 fichiers de projet |
| NAVETTE | `QA_SHUT`, APFS | `D1/SOUND` et `D2/SOUND`, contenus différents ; dossiers de source à droits ou liens spéciaux |
| BK1, BK2 | `QA_BK1`, `QA_BK2`, APFS 12 Go | vides |
| QA_SMALL | APFS 400 Mo | vide |
| QA_EXF | exFAT 12 Go | vide |

À créer au moment du test : cartes de même nom (« Untitled »), carte de 60 petits clips, dossier de vrais clips vidéo (les clips ci-dessus sont des octets au hasard : pas de vignette), image à deux partitions.

**État de départ de chaque ligne**, sauf mention contraire : `qa_disks.sh wipe`, et `fresh` pour une carte dont un test a changé les clips ; un movie neuf (CARTE vers BK1 et BK2, Fast, « Ask each time », ASC MHL, sans dossiers, sans PDF), `qa_iso.sh movie …` pour le préparer. Tant que ENG-15 n'est pas corrigé, une source qui est un volume entier compte 1 fichier de plus : ne pas y voir un échec d'une autre ligne. « Arracher » = `hdiutil detach -force`.

## À passer avant tout le reste

| ID | Préparation | Action | Résultat attendu | ☐ |
|---|---|---|---|---|
| ISO-1 | Écran déverrouillé. `build`, `snap`, un movie « QA SMOKE ». | `start`, `run`, attendre la fin, `stop`, `check`. | Copie réussie. `history.json` et `catalog.json` sont dans `~/FilmCanQA/iso/home`. `PREFS IDENTICAL`, `DATA IDENTICAL`. | ☑ 2026-12-22 |
| ISO-2 | ISO-1 réussi, PDF activé. | Run, `check`. | Le PDF est dans `Documents` du dossier isolé, rien de neuf dans le vrai `FilmCan Reports`. | ☑ 2026-12-23 |
| ISO-3 | `qa_disks.sh up`, `wipe`, récepteur local activé, movie CARTE vers BK1 et BK2. | `run`, `check`. | Copie réussie sur les deux volumes. Le récepteur local reçoit un message par disque ; ntfy est coupé. | ☑ 2026-12-23 |
| ISO-4 | App fermée. | `quick <worktree> /Volumes/QA_ZOOM`, fermer la fenêtre, `check`. | Seule la fenêtre Quick Copy s'ouvre, SON en source. L'app quitte seule. | ☑ 2026-12-23 |

Joué sur main 29a7c5a, build `com.filmcan.app.qa`. Préférences et données réelles identiques après chaque essai. Le 2026-12-22, une autre session avait ouvert un FilmCan avec la vraie identité, qui a déplacé la fenêtre dans les vraies préférences : d'où le refus du lanceur.

## Constats

### Moteur : copie, Stop, reprise (15)

| ID | Préparation | Action | Résultat attendu | ☐ |
|---|---|---|---|---|
| **ENG-01** (bloquant) | Dossier `QA_BK1/A001` avec 3 clips. Même disque comme destination. Réglage « Skip ». | (a) Fenêtre principale : source `QA_BK1/A001`, destination `QA_BK1`, Run. (b) Quick Copy : même chose. (c) Quick Copy : destination placée dans la source. | Refus avant toute écriture, avec la raison. Aucun succès annoncé, pas de `.filmcan/seal.json` dans la source, aucune ligne « réussie » dans History. | ☑ 2026-12-23 (aa66d04) |
| **ENG-02** (bloquant) | `BK1/<roll>` contient déjà `C0001.MOV` et `C0001_01.MOV`, contenus différents de la carte. « Add counter », style `_01`. Noter les checksums. | (a) Run. (b) Faire échouer BK2, puis « Retry » depuis la carte avec un homonyme étranger sur BK2. | Les fichiers étrangers gardent leur checksum dans les deux cas. Le clip de la carte est sous un nom libre, ou le fichier est annoncé en échec. | ☑ 2026-12-23 (bff12cd) |
| **ENG-03** (bloquant) | Carte de 60 petits clips (5 Mo), Paranoid, BK1 et BK2. Script : arracher la carte dès que le dernier clip a sa taille finale. | (a) Run puis arrachage. (b) Refaire sur un backup déjà vérifié, avec « Force re-copy ». | Aucune copie complète n'est effacée : 60 fichiers sur chaque disque, checksums justes. Le run est en échec et dit quels fichiers n'ont pas été vérifiés ; ils ne sont pas dans la liste comme vérifiés. | ☑ 2026-12-23 (3f47a1d) |
| **ENG-04** (bloquant) | `BK1/<roll>/T1.WAV` étranger. La carte contient `T1.WAV` et `T1_001.WAV`, contenus différents. « Add counter », style `_001`. | Run, puis comparer les checksums. | Trois contenus différents sur BK1 : l'étranger et les deux clips de la carte. Le nombre annoncé est égal au nombre de fichiers présents. | ☑ 2026-12-23 (bec514c) |
| **ENG-05** (grave) | Backup de 6 clips déjà fait. Changer la taille des 6 sur la carte. Verrouiller le 2e sur BK1 (`chflags uchg`). « Overwrite ». | (a) Run. (b) Refaire avec un nom de fichier de 220 octets. | (a) 5 clips copiés sur BK1, 1 en échec et nommé ; BK2 complet. (b) Le fichier au nom long est copié, ou seul en échec. | ☑ 2026-12-23 (89bd665) |
| **ENG-06** (grave) | Deux fichiers seuls `a.mov` et `b.mov` copiés sur BK1. | Ajouter `c.mov` aux sources, Run. Lire la dernière liste dans `ascmhl/`, puis relancer. | La dernière liste cite a, b et c. La relance ne pose aucune question et ne recopie rien. | ☑ 2026-12-23 (813bca1) |
| **ENG-07** (grave) | Carte de 60 petits clips, « Ask each time », Fast. | Stop vers la moitié. Relancer. Refaire avec « Add counter ». | Aucune question sur les fichiers de FilmCan. Aucun double `_001`. La place demandée ne compte pas deux fois ce qui est déjà copié. | ☑ 2026-12-23 (branches réunies) |
| **ENG-08** (grave) | `C0001.MOV` étranger dans le dossier du roll sur BK1. « Add counter ». | Trois runs identiques de suite. | Un seul `C0001_001.MOV`. Runs 2 et 3 : rien n'est recopié. | ☑ 2026-12-23 (2250519) |
| **ENG-09** (grave) | Faire un roll A001 sur NAVETTE avec FilmCan (il a donc un dossier `ascmhl/`). | Copier `NAVETTE/A001` vers BK1, deux fois. « Check data » dans History. | « All files match ». Aucune entrée `ascmhl/` parmi les médias. Le 2e run ne recopie rien. L'historique d'origine est encore lisible. | ☑ 2026-12-23 (branches réunies) |
| **ENG-10** (grave) | Liste « Simple (hidden) ». Arracher BK2 pendant le run, puis le remonter. | « Retry » : ouvrir la feuille, choisir l'autre disque s'il est proposé. | Si l'autre disque est proposé, la réparation réussit et BK2 est complet. Sinon le choix n'apparaît pas. Jamais un choix proposé qui échoue toujours. | ☑ 2026-12-23 (9333f99) |
| ENG-11 (gêne) | GROSSE déjà copiée. « Re-verify on resume » activé. | (a) Run, puis Stop pendant la relecture de la carte. (b) Run normal, Stop pendant la barre verte. | L'arrêt est effectif en 2 s environ. Le run est annoncé arrêté, jamais réussi. | ☐ |
| ENG-12 (gêne) | GROSSE vers BK1 puis BK2, « One destination at a time ». | Stop pendant BK1. | BK2 est marqué « arrêté avant le départ » (ou équivalent) sur sa carte et dans History. Rien ne reste sur « Preparing… ». (même run : NOT-18) | ☑ 2026-12-23 (branches réunies) |
| ENG-13 (gêne) | Dater les clips de la carte à une date passée (`touch -t 202611010900`). | Run, puis `stat` sur les copies. | Les copies ont la date de modification de la source. | ☑ 2026-12-23 (branches réunies) |
| ENG-14 (gêne) | Carte copiée avec « ASC MHL », puis passer à « Simple (hidden) ». | Ajouter un clip, Run. Relancer sans rien changer. | Le 2e run ne pose aucune question et ne recopie pas le clip ajouté. | ☐ |
| ENG-15 (gêne) | CARTE remise à neuf (`qa_disks.sh fresh QA_A001`), récepteur local. | Run, lire le log, le webhook et la liste `.mhl`. | 6 fichiers partout. `.metadata_never_index` n'est ni dans la liste ni dans le dossier du roll sur BK1. | ☑ 2026-12-23 (8f6b747) |

### Moteur : vérification et sceau (18)

| ID | Préparation | Action | Résultat attendu | ☐ |
|---|---|---|---|---|
| **VER-01** (bloquant) | Backup de référence réussi. Remplacer le contenu d'un clip de la carte, même taille, date plus récente. | Relancer en Fast, puis en Paranoid. | Soit le disque contient le nouveau contenu, soit la carte n'est PAS scellée et le clip est signalé. Jamais « Backed up & verified » avec l'ancien contenu. | ☑ 2026-12-23 (ffeeed6) |
| **VER-02** (bloquant) | GROSSE copiée sur BK1. Une autre copie tourne vers BK2. | « Check data » sur BK1, arracher BK1 pendant la lecture. Refaire avec « Verify data » et « Create report… (re-reading every file) ». | FilmCan reste ouvert. Les fichiers non lus sont annoncés illisibles. La copie vers BK2 se termine normalement. | ☑ 2026-12-23 (aa1ca84 32e7d1b 328c4f7) |
| **VER-03** (grave) | GROSSE, Paranoid, BK1 seul. | Arracher BK1 au milieu d'un clip. | Le message dit que BK1 a été perdu. Il ne parle ni de la carte ni de la RAM. | ☑ 2026-12-23 (6603f5c fa9b0ea) |
| **VER-04** (grave) | Source : dossier de 20 clips sur NAVETTE. | Run, et ajouter 10 octets au dernier clip juste après le départ. | Seul ce clip est en échec, il est nommé. Les 19 autres sont sur les deux disques. | ☑ 2026-12-23 (3ecb9d7) |
| **VER-05** (grave) | GROSSE vers BK1 et BK2. | Arracher BK2 quand la barre verte avance. | BK2 : « disconnected » (ou équivalent), sur la carte et dans History. Pas de « mismatch », pas de « did not match ». BK1 réussit. | ☑ 2026-12-23 (branches réunies) |
| **VER-06** (grave) | Un homonyme différent d'un clip sur BK1, « Skip ». | Run, puis lire `ascmhl/` sur BK1. | BK1 est en échec. La liste est marquée partielle et n'est pas dans `ascmhl_chain.xml`. | ☑ 2026-12-23 (branches réunies) |
| **VER-07** (grave) | Rendre `ascmhl_chain.xml` illisible sur BK1 (`chflags uchg` sur un contenu abîmé). | (a) Ajouter un clip, Verification Off, Run, dans la fenêtre principale et dans Quick Copy. (b) Même chose avec un homonyme qui fait échouer BK1. | « safe and verified » n'apparaît nulle part (écran, log, PDF). (a) dit « copied, not verified ». | ☑ 2026-12-23 (58f986b) |
| **VER-08** (grave) | Même préparation que VER-07, vérification Fast. | Ajouter un clip, Run. Lire la fenêtre principale. Retirer le verrou, relancer sans rien changer. | L'avertissement sur la checksum list est visible. Après la relance, `ascmhl_chain.xml` existe et cite la dernière liste. | ☑ 2026-12-23 (7f80c99 0bc907f ce3bd34) |
| **VER-09** (grave) | [test] Pas de geste fiable : il faut une lecture ratée juste après une lecture réussie. Prise `_testForceDestReadHashNil`, fichier identique déjà présent, Skip. | Lancer le test unitaire ajouté. | Le fichier de l'utilisateur existe toujours. La destination est en échec. | ☐ |
| **VER-10** (grave) | Liste « Simple (hidden) », run réussi. | Relancer : « Already backed up », puis « Verify data ». | Tous les fichiers sont relus et justes. Abîmer un octet sur BK1 et recommencer : 1 fichier différent. | ☑ 2026-12-23 (58f986b) |
| **VER-11** (grave) | Dossier source sur NAVETTE avec 2 clips et un lien symbolique vers un autre dossier. | Run. | Le lien est annoncé comme non copié. Le dossier n'est pas scellé sans accord. | ☑ 2026-12-23 (04cf77f) |
| VER-12 (gêne) | Roll sur BK1 avec une liste ASC MHL d'un autre outil, en md5, sur des fichiers intacts. Ajouter un clip avec FilmCan. | « Check data ». | 0 fichier « mismatched ». Les entrées md5 sont dites non contrôlées, ou contrôlées en md5. | ☐ |
| VER-13 (gêne) | Carte montée en lecture seule (`hdiutil attach -readonly`). | Run réussi, puis icône d'éjection. | Un message dit que le sceau n'a pas pu être écrit. L'éjection ne dit pas que le backup n'est pas vérifié. | ☑ 2026-12-23 (ea848bb) |
| VER-14 (gêne) | Backup réussi, carte scellée. Décaler toutes les dates de la carte d'une heure (`touch -A 010000`). | Remonter la carte, lire son badge. Puis décaler un seul fichier de 7 minutes. | Décalage commun d'une heure : « Backed up & verified ». Un seul fichier décalé : « 1 file changed ». | ☑ 2026-12-23 (8f4c162) |
| VER-15 (gêne) | Arracher BK2 pendant le run, le remonter. | « Retry » jusqu'au vert, puis icône d'éjection de la carte. | La carte est scellée. L'éjection ne montre pas d'avertissement. | ☐ |
| VER-16 (gêne) | Récepteur local, webhook activé, Fast. | Un run Fast, un Paranoid, un Off. | `wasVerified` : true, true, false. (même run : HIS-20) | ☑ 2026-12-23 (branches réunies) |
| VER-17 (gêne) | [test] GROSSE copiée sur BK1, puis lue une fois en entier (`cat > /dev/null`). | « Check data » et `iostat` en parallèle, ou test qui contrôle `F_NOCACHE`. | Les octets sont relus depuis le disque, pas depuis la mémoire. | ☐ |
| VER-18 (gêne) | [doc] `copy-engines.md` et `hash-lists.md`, 4 langues. | Relire Fast, Off et la règle de saut. | Fast relit chaque destination. Off écrit une liste jamais contrôlée. Le saut se décide disque par disque. | ☐ |

### Moteur : checksum lists et identité des rolls (15)

| ID | Préparation | Action | Résultat attendu | ☐ |
|---|---|---|---|---|
| **MHL-01** (bloquant) | Roll A001 fait par FilmCan sur NAVETTE, 2 générations. Paranoid. | Copier vers BK1, Stop avant la fin. Changer un octet d'un clip déjà copié mais non vérifié. Relancer. | Le clip abîmé est recopié ou annoncé en échec. Jamais succès avec le clip abîmé. | ☑ 2026-12-23 (branches réunies) |
| **MHL-02** (bloquant) | Deux cartes différentes nommées pareil, X et Y. X déjà sur BK1, Y déjà sur BK2. | Copier X vers BK1 et BK2. Refaire avec « Overwrite ». | Aucun fichier de Y ne change sur BK2. FilmCan pose la question ou crée un dossier à part. Rien de X n'est mêlé à Y. | ☑ 2026-12-23 (f1c93e0) |
| **MHL-03** (bloquant) | Liste Simple, « Copy folder contents only », Verification Off. | Carte A : Run puis Stop. Carte B vers le même dossier, en Fast. Relancer la carte A en Fast. | Les fichiers de A écrits en Off sont encore traités comme non vérifiés : relus ou recopiés, pas sautés comme prouvés. | ☑ 2026-12-23 (47c3068) |
| **MHL-04** (bloquant) | Source sur NAVETTE avec `001.wav` et ` 001.wav` (espace au début). | Run. Ajouter un fichier, Run. « Check data ». | Pas de plantage. Les deux fichiers sont sur le disque et dans la liste. 0 manquant. | ☑ 2026-12-23 (1ccfd06) |
| **MHL-05** (grave) | Deux cartes, CARTE puis GROSSE, un seul run. | Stop pendant GROSSE. Relancer jusqu'au bout. | Les deux rolls ont `ascmhl_chain.xml` avec une génération complète. | ☑ 2026-12-23 (898f3f1 06fe266) |
| **MHL-06** (grave) | Roll A001 sur NAVETTE avec sa génération 1. Garder une copie de son `ascmhl/`. | Copier vers BK1. Lire la chaîne. « Check data ». | La génération 1 d'origine est toujours dans la chaîne. 0 « mismatched ». (même run : ENG-09) | ☑ 2026-12-23 (branches réunies) |
| **MHL-07** (grave) | Liste Simple, dossiers par jour. Même nom de carte sur deux jours, contenus différents. | Copier jour 1, puis jour 2. « Check data » sur le run du jour 1. | Les checksums des deux jours sont sur le disque. « Check data » du jour 1 relit les fichiers du jour 1. | ☑ 2026-12-23 (bbed430 697d394) |
| **MHL-08** (grave) | Liste Simple, run réussi. | « Check data » dans History. | « All files match », 0 manquant. | ☑ 2026-12-23 (1d5b010) |
| **MHL-09** (grave) | Carte X dans `A001`, carte Y de même nom dans `A001-2`. Changer un octet d'un clip de `A001-2`. | Relancer Y : « Already backed up », puis « Verify data ». | 1 fichier différent est annoncé. | ☑ 2026-12-23 (58f986b) |
| **MHL-12** (grave) | Dossiers `x/CARD` et `y/Card` sur NAVETTE, contenus différents. | Un seul run vers BK1. | Deux dossiers, ou un dossier dont la liste cite tous les fichiers. Aucun checksum perdu. | ☑ 2026-12-23 (2051e78) |
| MHL-10 (gêne) | Dossier de 10 000 images de 10 Ko. | Run vers BK1. Noter le temps des 1 000 premiers et des 1 000 derniers fichiers, et les octets écrits par la liste. | Les derniers fichiers vont aussi vite que les premiers (écart de 20 % au plus). La liste écrit moins de 50 Mo au total. | ☐ |
| MHL-11 (gêne) | « Copy folder contents only » vers le même dossier de BK1. Deux sources différentes. | Lancer la fenêtre principale et Quick Copy en même temps. | Soit le 2e run est refusé, soit la chaîne finale cite tous les fichiers des deux runs. | ☑ 2026-12-23 (9e0aac8) |
| MHL-13 (gêne) | Dossier source nommé `ascmhl`, plus un clip seul. | Run vers BK1. | Refus avant toute écriture, avec la raison. | ☑ 2026-12-23 (branches réunies) |
| MHL-14 (gêne) | Verification Off. | Run, puis lire la liste `.mhl`. Comparer avec un run Fast. | La liste du run Off dit que rien n'a été relu. | ☑ 2026-12-23 (branches réunies) |
| MHL-15 (cosmétique) | [doc] `netflix-asc-mhl-requirements.md` section B, `technical-debt.md`. | Comparer chaque phrase au code. | Chaîne, préréglage Netflix et contrôle des noms décrits comme existants. Aucun test disparu cité. | ☐ |

### Fenêtre principale (12)

| ID | Préparation | Action | Résultat attendu | ☐ |
|---|---|---|---|---|
| **WIN-01** (grave) | Movies A et B prêts à copier, A affiché. | Clic droit sur l'onglet B › « Run Now ». | B s'affiche et sa copie part, ou une question s'affiche. | ☑ 2026-12-23 (ea848bb) |
| **WIN-02** (grave) | A et B enregistrent dans le même dossier de BK1. | Copier A, ouvrir B. Puis lancer A et B ensemble et changer d'onglet. | B ne montre ni barre pleine ni « Complete » avant sa propre copie. Chaque onglet montre son propre run. | ☑ 2026-12-23 (ea848bb) |
| **WIN-03** (grave) | A copie GROSSE vers BK1. B copie un dossier de gros clips vers BK2. | Stop sur B, puis cliquer tout de suite sur le bouton. | « Stopping… » jusqu'à la vraie fin. Pas de 2e copie vers les mêmes dossiers. Un nouveau run de B garde son bouton Stop et ses questions. | ☑ 2026-12-23 (ea848bb) |
| **WIN-04** (grave) | A copie. B utilise Netflix Ingest, source nommée `A 001#`. | Run sur B, « Auto-fix & run ». | Le dossier écrit porte le nom corrigé, sans espace ni `#`. | ☑ 2026-12-23 (ea848bb) |
| **WIN-06** (grave) | Dossier isolé seulement : abîmer `configs.json` et sa copie, garder `history.json` et `presets.json` sains. | Lancer, quitter, relancer, créer un movie. | L'historique et les fiches sont encore là, à l'écran et dans les fichiers. | ☑ 2026-12-23 (a6259df) |
| **WIN-08** (grave) | Deux images nommées pareil : une carte son, une carte caméra. | Ajouter la carte son (Sound), copier, retirer. Ajouter la carte caméra. | La carte caméra est sur Camera et part dans le dossier caméra. | ☑ 2026-12-23 (1e6820a) |
| **WIN-09** (grave) | CARTE copiée, éjectée. Ajouter 3 clips à la carte, la remonter. | Lire Save To sans cliquer « Refresh Drives ». | La taille et le nombre de fichiers sont les nouveaux. L'écran ne dit pas que tout est déjà là. | ☑ 2026-12-23 (ea848bb 4041174) |
| WIN-10 (gêne) | Un run réussi. | Comparer la barre et le schéma de Save To. « Check data », puis changer de source. | La barre et le schéma disent la même chose à chaque étape. | ☐ |
| WIN-11 (gêne) | GROSSE (5 Go) copiée à 80 % sur un disque où il ne reste que 1,5 Go. | Run. | Pas d'alerte « Not enough space » : il ne manque que 1 Go. | ☐ |
| WIN-12 (gêne) | A copie GROSSE. B est déjà complet. | Run sur B. | Le même message « Already backed up » que pour un run seul. | ☐ |
| WIN-13 (gêne) | Movie Netflix, carte au nom interdit. | Run, lire la feuille, puis « Auto-fix & run ». | Le texte dit que seul le nom à l'arrivée change. Le nom de la carte est intact. | ☐ |
| WIN-14 (gêne) | Movie Netflix (logs dans « Reports »), un run fait. Puis logs coupés. | Clic droit sur l'onglet › « Show Logs in Finder ». | Le bon dossier s'ouvre. Logs coupés : menu grisé. | ☐ |

### Movie settings (12)

| ID | Préparation | Action | Résultat attendu | ☐ |
|---|---|---|---|---|
| **MOV-01** (bloquant) | Sources A001 (clips `A001C001.mxf`) et A002 (clips `C0101.MP4`). Include patterns : `A*`. | Run, puis lire l'aide du champ. | A002 est copiée, ou l'écran dit clairement que rien n'a été retenu sur A002. L'aide décrit ce qui se passe vraiment. | ☑ 2026-12-23 (6ef8e14) |
| **MOV-02** (grave) | Movie vierge, « Rename files » `{date}_{filename}`, exclusion `*.THM`. Arracher BK2 pendant le run, le remonter. | Changer le modèle de renommage, puis « Retry » depuis la carte. | BK2 a le même dossier et les mêmes noms que BK1. Aucun `.THM`. | ☑ 2026-12-23 (58f986b bfc85d6) |
| **MOV-03** (grave) | « Add sound drives by name », mot `SOUND`. Carte caméra `SOUNDSTAGE_A`. Dossiers Camera et Sound séparés. | Lire l'interrupteur, le mettre sur Camera, Run. | La carte part dans Camera. L'écran et le run disent la même chose. | ☑ 2026-12-23 (b0e4852) |
| **MOV-04** (grave) | Dossier `{date}_{counter}`, deux cartes. | Run. Lire l'aide. | Deux dossiers numérotés, ou `{counter}` n'est plus proposé pour les dossiers (aide et doc comprises). | ☐ |
| **MOV-05** (grave) | Carte avec `PROXIES/`, `Cache/` et `CLIPS/x.ari`. | Essayer chaque exemple de l'aide : `*/PROXIES/`, `*/Cache/`, `A*/CLIPS/*.ari`. | Chaque exemple affiché dans l'aide fait ce qu'il annonce. | ☑ 2026-12-23 (6db4a3e) |
| **MOV-11** (grave) | Movie « Film A », dossiers `{movie}/{day}/Camera`. | Duplicate. Changer les dossiers de la copie. Lire Film A. Supprimer Film A sans relancer, puis Run sur la copie. | Film A n'a pas changé. La copie garde ses propres dossiers après la suppression. | ☑ 2026-12-23 (2a6783a) |
| **MOV-12** (grave) | SON (6 WAV et 8 fichiers de projet) : (a) déjà dans la liste au lancement, (b) ajoutée par une règle de nom, (c) branchée à neuf. | Lire l'étiquette et l'interrupteur, Run. | Étiquette « Sound recorder card » = interrupteur Sound = dossier Sound, dans les trois cas. Un choix fait à la main reste. | ☑ 2026-12-23 (8514dd2) |
| MOV-06 (gêne) | Dossier `{datetime}`, BK1 et BK2, « One destination at a time ». | Run avec GROSSE. | Le même nom de dossier sur les deux disques. | ☑ 2026-12-23 (bfc85d6 ea848bb) |
| MOV-07 (gêne) | Movies « Amélie », « Été » et « 東京 », dossier `{movie}`. | Run avec chacun. | Chaque movie a son dossier, reconnaissable. Aucune lettre remplacée par `_`. L'aperçu est identique au disque. | ☑ 2026-12-23 (f7d8cae) |
| MOV-08 (gêne) | Carte de 5 Go dont 4,8 Go exclus par un filtre. Destination QA_SMALL. | Lire la taille, Run. | La taille et le nombre de fichiers sont ceux qui seront copiés. Pas d'alerte d'espace. | ☐ |
| MOV-09 (gêne) | Movie avec « Custom date in names » au 1er novembre. | « + » › « Same settings as » ce movie. Refaire par export et « From a settings file… ». | Le nouveau movie n'a pas de date personnalisée. | ☐ |
| MOV-10 (gêne) | Dossier isolé seulement : abîmer `presets.json` et sa copie. | Lancer, quitter, relancer, Run. | L'alerte est encore là au 2e lancement, ou les réglages sont repris. Aucune copie ne part à la racine sans prévenir. | ☐ |

### Réglages (13)

| ID | Préparation | Action | Résultat attendu | ☐ |
|---|---|---|---|---|
| **SET-01** (grave) | Exporter tous les movies. Changer les disques du movie A, supprimer B. | Import… avec ce fichier. | A est signalé comme déjà là. Sans action volontaire sur A, ses réglages actuels restent. B revient. | ☐ |
| SET-02 (gêne) | App de test forcée en clair : `defaults write com.filmcan.app.qa NSRequiresAquaSystemAppearance -bool YES`. | Ouvrir les 6 pages des Réglages, capture de Shortcuts et Notifications. | Tout le texte est lisible, contraste d'au moins 4,5:1. | ☑ 2026-12-23 (bd63287 727d298) |
| SET-03 (gêne) | [test] Trousseau simulé qui refuse l'écriture, puis la lecture. Ne pas toucher au vrai trousseau. | Lancer le test ; relire l'écran avec un état « refusé » forcé. | Le refus est dit sous le champ. « Vide » et « refusé » sont deux états différents. | ☐ |
| SET-04 (gêne) | Copie des rapports vers un dossier de NAVETTE, puis démonter NAVETTE. PDF activé. | Run, puis Réglages › General. | L'écran dit que le dossier est introuvable, et que la copie du rapport a manqué. | ☐ |
| SET-05 (gêne) | Limite d'historique à 5. Movie A avec 1 entrée. | 6 runs du movie B. Baisser la limite à 2. | L'écran dit que la limite vaut pour tous les movies, ou l'entrée de A reste. Baisser la limite annonce combien d'entrées partiront. | ☐ |
| SET-06 (gêne) | Movie numéroté, 3 rolls faits, Catalog rempli. | Exporter « All movies and their history », `qa_iso.sh reset`, importer. | Le prochain roll est le 4e et le Catalog est rempli, ou l'écran a dit avant ce qui n'est pas exporté. | ☐ |
| SET-07 (gêne) | Carte « Untitled » copiée sous `Untitled_01`. | Réglages › Recognition. | Ce nom est dans la liste, ou la page dit où le changer. Elle ne dit pas « None yet ». | ☐ |
| SET-08 (gêne) | [test] Ancien « webhook secret » et des en-têtes, trousseau simulé. | Vider les en-têtes, relancer la migration. | Les en-têtes restent vides. L'ancien secret est effacé. | ☐ |
| SET-09 (gêne) | Thème ARRI (`#015CA5`). | Capture des boutons principaux et des textes en couleur d'accent, mesurer le contraste. | Au moins 4,5:1 partout. | ☐ |
| SET-10 (cosmétique) | Réglages › Appearance. | Ouvrir le sélecteur de couleur. | Pas de curseur d'opacité. | ☐ |
| SET-11 (cosmétique) | Réglages › Shortcuts. | Comparer la page avec les menus de l'app. | ⌘N, ⌥⌘N, ⇧⌘N et ⇧⌘K sont dans la liste. | ☑ 2026-12-23 (9dc2608) |
| SET-12 (cosmétique) | 1 run réussi, 1 en échec, 1 arrêté. | Faire afficher la demande de don (ou lire son calcul dans le test). | Le nombre annoncé est 1. | ☐ |
| SET-13 (cosmétique) | [code] `SettingsView.swift`. | `grep defaultLogLocation`. | Aucune ligne. | ☐ |

### Quick Copy (20)

| ID | Préparation | Action | Résultat attendu | ☐ |
|---|---|---|---|---|
| **QCK-01** (grave) | Carte « Untitled » avec 5 gros clips, BK1. | Quick Copy, Stop à moitié, fermer. Nouvelle Quick Copy de la même carte, Run. | Le nom proposé est encore `Untitled_01`. Les clips déjà copiés ne le sont pas à nouveau. Un seul dossier. | ☑ 2026-12-23 (440b133) |
| **QCK-02** (grave) | Movie vierge, Paranoid, exclusion `*.THM`, « Add counter », dossiers non touchés. | Quick Copy avec ce movie, lire les puces, Run. | Les puces disent Paranoid et la bonne règle. Aucun `.THM` copié. | ☑ 2026-12-23 (440b133 22f8a7e) |
| **QCK-03** (grave) | Movie avec `{movie}/{day}/Camera`, jour automatique. Amener la fenêtre principale à Day03 (avancer la date du 1er run dans le dossier isolé). | Quick Copy avec ce movie. | « Shoot day » dit Day03 et la carte part dans Day03. | ☑ 2026-12-23 (440b133) |
| **QCK-04** (grave) | GROSSE copiée à 80 % puis Stop. Remplir BK1 pour laisser 1,5 Go. | Nouvelle Quick Copy vers BK1. Puis refaire une fois la carte complète. | Run est possible et finit la copie. Carte complète : « Already backed up », pas de blocage. | ☑ 2026-12-23 (440b133) |
| **QCK-05** (grave) | Movie avec BK1 et BK2. Démonter BK2. | Quick Copy, choisir ce movie. | BK2 est listé comme non connecté, avec l'avertissement, avant Run. | ☑ 2026-12-23 (440b133) |
| QCK-06 (gêne) | (a) Movie « contents only », carte déjà copiée. (b) Fenêtre fermée puis rouverte, disque presque plein. | Lire l'état de la destination. | L'écran dit que le backup est déjà là. Run n'est pas bloqué. | ☐ |
| QCK-07 (gêne) | Movie A vers BK1, movie B vers BK2. | Quick Copy avec A, fermer. Nouvelle fenêtre, choisir B. | Save To ne contient que BK2. | ☐ |
| QCK-08 (gêne) | Movie : liste Simple, numérotation, date personnalisée, « Re-verify on resume », « Force re-copy », « One destination at a time ». | Quick Copy avec ce movie. | Chaque réglage est appliqué, ou la fenêtre nomme ceux qui ne le sont pas. | ☑ 2026-12-23 (dbd00c4) |
| QCK-09 (gêne) | Movie, projet « Docu Truc ». | Copier par la fenêtre principale, puis la même carte par Quick Copy. | Un seul dossier. La 2e copie ne recopie rien. | ☑ 2026-12-23 (dbd00c4) |
| QCK-10 (gêne) | Fenêtre principale sur A. Quick Copy sur B. | « Edit in FilmCan… », passer B en Paranoid, revenir. | La fenêtre principale est sur B. La puce de Quick Copy dit Paranoid, et la copie aussi. | ☐ |
| QCK-11 (gêne) | Movie dont les dossiers utilisent `{day}`. | Quick Copy, laisser « Shoot day » vide. | Le champ, la doc et le bouton Run disent la même chose : facultatif partout, ou obligatoire partout. | ☑ 2026-12-23 (dbd00c4) |
| QCK-12 (gêne) | Sans mise en page. `BK1/QA_A001` vient d'une autre carte de même nom. | Quick Copy, puis « Show in Finder ». | Le Finder montre `QA_A001-2`. Ce nom est écrit dans la fenêtre. | ☐ |
| QCK-13 (gêne) | [minuit] Dossier `{date}`, GROSSE. | Lancer à 23 h 59, lire les liens après minuit, « Show in Finder ». | La date affichée reste celle du départ. Le bon dossier s'ouvre. | ☐ |
| QCK-14 (gêne) | Movie avec PDF. Carte de 60 clips. | ⌘Q dès que les coches vertes apparaissent. | FilmCan demande ou attend. Sceau, log, History et Catalog sont complets au lancement suivant. | ☐ |
| QCK-15 (gêne) | Deux dossiers de BK1 comme destinations. Place pour une copie, pas pour deux. | Lire la fenêtre avant Run. | Le manque de place est annoncé avant Run. | ☐ |
| QCK-16 (gêne) | Dossier source avec un sous-dossier illisible (`chmod 000`). | Quick Copy, continuer sans lui. | La carte finale dit combien d'éléments n'ont pas été copiés. Pas un simple « Copied and verified » vert. | ☐ |
| QCK-17 (gêne) | Carte de WAV marquée « Camera » à la main dans le movie, puis dans Recognition. | Quick Copy avec ce movie. | Le type proposé est Camera. | ☐ |
| QCK-18 (gêne) | Limite d'historique à 5, 5 entrées d'un movie. | 3 Quick Copy sans movie. | Les 5 entrées du movie sont toujours dans History. | ☐ |
| QCK-19 (gêne) | [utilisateur] App fermée, FilmCan de test seul installé. | L'ouvrir depuis le Dock, lancer une Quick Copy avant 10 s, fermer la fenêtre Quick Copy à la fin. | La fenêtre principale reste visible. FilmCan ne quitte pas. | ☐ |
| QCK-20 (cosmétique) | [doc] `quick-copy.md`, 4 langues, et `CLAUDE.md`. | Comparer les points (a) à (d) du constat avec l'écran. | Aucun choix absent de l'écran n'est annoncé. Le gate est dit Q1-Q19. | ☐ |

### History et Catalog (21)

| ID | Préparation | Action | Résultat attendu | ☐ |
|---|---|---|---|---|
| **HIS-03** (bloquant) | Un fichier différent, même nom qu'un clip, sur BK2. « Skip ». Noter son checksum. | Run (BK2 échoue), puis « Retry » depuis BK1, puis depuis la carte. | Le fichier de BK2 garde son checksum. La ligne reste en échec et nomme ce fichier. | ☑ 2026-12-23 (fbc4a0c) |
| **HIS-01** (grave) | CARTE vérifiée sur BK1 et BK2. Ajouter 2 clips. | (a) Copier sur BK1 seul, ouvrir le Catalog. (b) `NAVETTE/D1/SOUND` vers BK1 et BK2, puis `NAVETTE/D2/SOUND` vers BK1 seul, dossiers par jour. | (a) Le roll est annoncé sur un seul disque tant que BK2 n'a pas tout. (b) Deux rolls « SOUND » séparés, le 2e sur un seul disque. | ☑ 2026-12-23 (fd815d1) |
| **HIS-02** (grave) | Dossier source avec un sous-dossier illisible (`chmod 000`), BK1 et BK2. | Run, continuer sans lui, ouvrir le Catalog. | Le roll n'est pas « 2× ✓ ». L'écran dit que des éléments manquent. (même run : PDF-01, NOT-10) | ☑ 2026-12-23 (fd815d1) |
| **HIS-04** (grave) | Même situation que HIS-03, et un run arrêté par Stop. | « Check data » sur BK2. | Le message dit que la copie est incomplète. La croix rouge reste. | ☑ 2026-12-23 (branches réunies) |
| **HIS-05** (grave) | Run réussi vers BK1 et BK2. | « Check data » pour BK1 seulement. | « Checked » cite BK1 seul. BK2 est dans « Not checked » et n'est marqué nulle part. | ☑ 2026-12-23 (branches réunies) |
| **HIS-06** (grave) | Un run avec CARTE, SON et un dossier de NAVETTE vers BK1. Changer un octet d'un fichier du 3e roll sur BK1. | « Check data » pour BK1. | Les 3 rolls sont relus et le fichier abîmé est trouvé, ou le message dit quel roll a été relu. | ☑ 2026-12-23 (58f986b) |
| **HIS-07** (grave) | GROSSE sous le nom « Untitled » vers BK1, Stop après un clip. | Relancer sous le nom « A001 ». | Aucune alerte ne dit que la carte est déjà copiée. | ☑ 2026-12-23 (branches réunies) |
| **HIS-08** (grave) | GROSSE vers BK1. | (a) `kill -9` de l'app à moitié. (b) ⌘Q › « Stop and Quit ». Relancer. | Une ligne « interrompu » (ou équivalent) dans History, dans les deux cas. | ☑ 2026-12-23 (branches réunies) |
| **HIS-09** (grave) | Arracher BK2 pendant le run, le remonter. | « Retry » jusqu'au vert. Lire History et le Catalog. Refaire : run Off relancé en Fast. | Le Catalog compte BK2. History montre la réparation. Le run relancé en Fast devient vérifié. | ☑ 2026-12-23 (58f986b ce3bd34) |
| **HIS-10** (grave) | (a) « Custom folder » pour les logs, BK1 et BK2, BK1 en échec. (b) Nom de log avec `{counter}`, 3 runs. (c) « Custom date in names » et `{datetime}`, 2 runs. | Compter les logs après chaque cas. | (a) 2 logs, dont celui de l'échec. (b) 3 logs. (c) 2 logs. Aucun n'est remplacé. | ☑ 2026-12-23 (58f986b) |
| **HIS-11** (grave) | Run Paranoid, dossiers par jour, une source Sound, liste Simple. | History › « New Movie from These Settings ». | Le nouveau movie a les mêmes réglages, ou une phrase dit lesquels ne sont pas repris. Paranoid ne devient jamais Fast sans le dire. | ☑ 2026-12-23 (58f986b) |
| HIS-12 (gêne) | BK1 libre, QA_SMALL trop petit, parallèle. | GROSSE, Run, « Continue Anyway ». Lire History. | L'erreur est sous QA_SMALL. BK1 est dit non commencé. (même run : NOT-09) | ☑ 2026-12-23 (8f3bf3f) |
| HIS-13 (gêne) | « One destination at a time », BK1 et BK2. | Arracher BK1 pendant sa copie, laisser finir BK2. | BK1 a un bouton « Retry ». | ☑ 2026-12-23 (branches réunies) |
| HIS-14 (gêne) | Deux runs dans History. | Vue « List view », puis l'autre. | Les deux vues ont la date et le même menu. | ☐ |
| HIS-15 (gêne) | Carte de 6 clips dont 2 exclus par un filtre. Premier run. | Lire « already there » dans History. | 0 fichier déjà là. | ☑ 2026-12-23 (58f986b) |
| HIS-16 (gêne) | GROSSE. | Stop à moitié, ouvrir le log. | Le total est la taille prévue (5 Go), pas la taille copiée. | ☑ 2026-12-23 (branches réunies) |
| HIS-17 (gêne) | Arracher BK2 au milieu d'un clip, le remonter. | « Retry » depuis BK1, puis `find -name '.filmcan-*'` sur BK2. | Aucun fichier temporaire. | ☐ |
| HIS-18 (gêne) | CARTE copiée sur BK1 et BK2 en Verification Off. | Lire le bandeau du Catalog. | Il ne dit pas « on one drive only ». Il dit que le roll n'est pas vérifié. | ☐ |
| HIS-19 (gêne) | Arracher BK2 avant la fin du 1er clip. | Lire la ligne de BK2 dans History. | Aucun chemin « Checksum list ». | ☑ 2026-12-23 (fa9b0ea) |
| HIS-20 (gêne) | Récepteur local, webhook activé. | Run Fast réussi. | `wasVerified` vaut true. (même run : VER-16) | ☑ 2026-12-23 (branches réunies) |
| HIS-21 (cosmétique) | CARTE copiée sous le même nom de roll dans les movies A et B. | Run dans un 3e movie. | L'alerte cite ce nom une seule fois. | ☐ |

### Rapports PDF (19)

| ID | Préparation | Action | Résultat attendu | ☐ |
|---|---|---|---|---|
| **PDF-01** (grave) | Même run que HIS-02, avec PDF et log. | Ouvrir le PDF et le log. | Pas de « Verified ✓ ». Les éléments non copiés sont listés dans les deux. | ☑ 2026-12-23 (f02f5e1 9ef56c4) |
| **PDF-02** (grave) | CARTE déjà copiée. Ajouter SON au movie. PDF activé. | Run, ouvrir les PDF. Puis ajouter BK2 vide à côté de BK1 à jour. | Chaque PDF cite les deux cartes, CARTE avec « already there ». BK1 a aussi son PDF. | ☑ 2026-12-23 (26f3e19 f02f5e1 286767f) |
| **PDF-03** (grave) | Deux cartes « Untitled » rangées dans A001 et A002. | Un run avec PDF pour chacune, ou un run commun. | Les sections s'appellent A001 et A002. | ☑ 2026-12-23 (f02f5e1) |
| **PDF-04** (grave) | Liste Simple, Paranoid, PDF activé. | Run réussi, ouvrir le PDF. | Aucun « not verified ». Le statut dit que tout est vérifié. | ☑ 2026-12-23 (f02f5e1) |
| **PDF-05** (grave) | Destinations `BK1/Master` et `BK1/Safety`, l'une en échec. PDF activé. | Run, ouvrir `Documents/FilmCan Reports` du dossier isolé. | Deux PDF et deux listes, dont celui de l'échec. | ☑ 2026-12-23 (f02f5e1) |
| **PDF-06** (grave) | Roll copié. Supprimer 3 clips, changer la taille de 2, abîmer une liste. | Catalog › « Create report from… ». Lire l'en-tête. | « 3 missing » et « 2 changed size » sont écrits en entier. L'avertissement aussi. | ☑ 2026-12-23 (f02f5e1 328c4f7) |
| PDF-07 (gêne) | (a) BK2 arraché pendant le run. (b) Run arrêté par Stop. PDF activé. | Ouvrir les PDF. | (a) La raison et « N of M files ». (b) « Stopped », pas « Failed ». | ☑ 2026-12-23 (f02f5e1) |
| PDF-08 (gêne) | Run en Verification Off. | Comparer le PDF du run et le rapport recréé. | Les deux disent que les fichiers n'ont jamais été contrôlés. | ☐ |
| PDF-09 (gêne) | Dossier des logs non inscriptible sur BK1 (`chmod 555`). Dossier de rapports absent. | Run avec PDF. | L'écran dit que le PDF ou sa copie n'a pas pu être écrit. | ☐ |
| PDF-10 (gêne) | [test] Écriture du PDF coupée au milieu. À la main : remplir QA_SMALL pour laisser 50 Ko. | Run avec PDF par-dessus un ancien PDF. | L'ancien PDF s'ouvre encore. L'échec est annoncé. Rien de tronqué dans l'archive. | ☐ |
| PDF-11 (gêne) | [test] Lecture d'un clip qui ne répond jamais (faux lecteur). | Créer le rapport. | La main revient en 15 s au plus. Le rapport sort sans cette vignette. Le Catalog n'est plus grisé. | ☐ |
| PDF-12 (gêne) | Dossier de 5 000 images. PDF activé. | Run, noter la mémoire de l'app et le nombre de pages. | Le PDF groupe les images par dossier. La mémoire ne monte pas avec leur nombre. | ☐ |
| PDF-13 (gêne) | « Create log file » coupé, PDF activé. | Run, menu de l'entrée dans History. | « Open report » est là et ouvre le PDF. | ☑ 2026-12-23 (f02f5e1) |
| PDF-14 (gêne) | SON reconnue seulement au lancement (voir MOV-12). PDF activé. | Run, ouvrir le PDF. | La carte est « Sound », comme son dossier. | ☐ |
| PDF-15 (gêne) | Roll renommé, liste Simple, PDF activé. | Run, ouvrir le dossier de rapports du Mac. | La liste `.mhl` du roll est à côté du PDF. | ☑ 2026-12-23 (f02f5e1) |
| PDF-16 (gêne) | Deux cartes avec un clip `C1.mov`. La 1re déjà copiée. | Run avec les deux, ouvrir le PDF. | Le clip de la 1re est « already there », celui de la 2e « Verified this run ». | ☑ 2026-12-23 (26f3e19 f02f5e1 286767f) |
| PDF-17 (cosmétique) | Un run avec log. | Lire « Started » et « Ended ». | Heure locale, la même que dans le nom du log. | ☐ |
| PDF-18 (cosmétique) | Carte d'un seul clip, PDF activé. | Run, ouvrir le PDF. | « 1 file ». | ☑ 2026-12-23 (branches réunies) |
| PDF-19 (cosmétique) | [doc] Aide du log dans l'app et page du rapport PDF, 4 langues. | Comparer avec un run Off. | L'aide n'exige plus Fast ou Paranoid. Les 4 langues ont le bon statut et « Create a report later ». | ☐ |

### Notifications (21)

| ID | Préparation | Action | Résultat attendu | ☐ |
|---|---|---|---|---|
| **NOT-01** (grave) | Récepteur local comme webhook et comme serveur ntfy. BK1 bon, QA_SMALL trop petit en cours de copie. | Run. | Le message de BK1 ne nomme que BK1. « No backup failed » n'apparaît pas. | ☐ |
| **NOT-02** (grave) | Récepteur local. « One destination at a time », « Ask each time », homonyme différent sur BK2. | Run, ne pas toucher l'app. | Un message « réponse attendue » arrive quand la question s'affiche. Refaire avec des fichiers illisibles. | ☑ 2026-12-23 (dbd19b0 bda2c22) |
| **NOT-03** (grave) | Destinations `BK1/Rushes` et `BK2/Rushes`. | Run avec BK2 en échec. | Chaque message nomme son disque. | ☑ 2026-12-23 (dbd19b0) |
| **NOT-04** (grave) | Réglages › Notifications : URL `http://192.168.1.20/x`. Puis récepteur local qui répond 403. | Lire l'écran, bouton d'essai, puis un run. | Avertissement sous le champ pour l'URL. L'échec 403 est visible dans l'app. | ☑ 2026-12-23 (95089f3) |
| **NOT-05** (grave) | [doc] `push-notifications.md`. Récepteur local. | Lire la page. Si Slack ou Discord sont encore promis, comparer le corps envoyé. | Slack et Discord ne sont plus promis, ou le corps contient `text` (Slack) et `content` (Discord). | ☐ |
| **NOT-06** (grave) | [test] Trousseau simulé qui répond après 30 s. Ne pas toucher au vrai trousseau. | Run complet avec jeton. | Le run finit sans attendre le trousseau. History et le Catalog sont écrits. | ☐ |
| NOT-07 (gêne) | Récepteur local, interrupteur « file names only » dans les deux positions. | Un run réussi et un en échec dans chaque position. | Le contenu envoyé change avec l'interrupteur. « File names only » : aucun chemin complet, même dans l'erreur. | ☐ |
| NOT-08 (gêne) | Récepteur local. CARTE et SON dans un run. | Run. | Les deux cartes sont nommées. `{sources}` contient les deux. | ☑ 2026-12-23 (dbd19b0) |
| NOT-09 (gêne) | Même run que HIS-12, récepteur local. | Lire les messages. | Aucun message n'accuse BK1. | ☑ 2026-12-23 (8f3bf3f) |
| NOT-10 (gêne) | Récepteur local. Trois runs : Off, fichiers illisibles ignorés, checksum list non écrite (VER-08). | Lire les messages. | Chaque message dit la réserve. | ☑ 2026-12-23 (dbd19b0) |
| NOT-11 (gêne) | Récepteur local. Backup déjà complet, « Re-verify on resume ». | Relancer. | Un message « already in place » arrive. | ☑ 2026-12-23 (dbd19b0) |
| NOT-12 (gêne) | Récepteur local qui attend 3 s avant de répondre. Quick Copy depuis l'app de test. | Fermer la fenêtre pendant « Finalizing… ». Refaire avec Stop. | Le message arrive entier dans les deux cas. FilmCan quitte en 15 s au plus. | ☐ |
| NOT-13 (gêne) | Récepteur local. README et doc ouverts. | Un run. | Les clés sont `movie`, `source`… sans accolades, comme dans la doc. Le README ne promet que ce qu'un écran permet. | ☐ |
| NOT-14 (gêne) | [utilisateur] Notifications refusées pour l'app de test dans Réglages Système. | « Send a Test ». | L'écran dit que macOS bloque et propose d'ouvrir Réglages Système. | ☐ |
| NOT-15 (gêne) | Récepteur arrêté, puis relancé 10 s plus tard. Puis récepteur qui répond 401. | Un run à chaque fois. | Le 1er message arrive par un nouvel essai. L'échec 401 est visible dans l'app. | ☐ |
| NOT-16 (gêne) | Récepteur local. 4 clips sur 6 déjà copiés. | Run. Puis un run en échec total. | `{files}` et `{bytes}` parlent des mêmes fichiers. | ☑ 2026-12-23 (dbd19b0) |
| NOT-17 (gêne) | Récepteur local, dossier illisible dans la source. | À la question, choisir Annuler. | Le message dit « Cancelled ». Le mot « CancellationError » n'apparaît pas. | ☐ |
| NOT-18 (gêne) | Même run que ENG-12, récepteur local. | Lire les messages. | Chaque disque a un message ou est cité comme arrêté. | ☑ 2026-12-23 (branches réunies) |
| NOT-19 (gêne) | [doc] `privacy.md`, `architecture.md`. | Relire « What FilmCan Sends Off-Device ». | La recherche de mise à jour, ntfy.sh en mode QR et les champs du webhook sont dits. | ☐ |
| NOT-20 (gêne) | Webhook `http://exemple.invalid/SECRET123`. | Un run, puis `log show` filtré sur `SECRET123`. | Aucune ligne. | ☐ |
| NOT-21 (cosmétique) | Récepteur local. | Un échec, puis un Stop. Lire les Réglages, la page téléphone et la doc. | Phrases correctes. Un Stop n'est pas compté comme échec. « Notifications » et « New Channel… » partout. | ☐ |

### Éjection (10)

| ID | Préparation | Action | Résultat attendu | ☐ |
|---|---|---|---|---|
| **EJC-01** (grave) | QA_EXF comme destination, GROSSE. | Run dans la fenêtre principale, puis dans Quick Copy. Regarder du début à la fin. | Le bandeau est là pendant la copie et la vérification, puis disparaît. Son texte est celui des docs. | ☑ 2026-12-23 (440b133) |
| **EJC-02** (grave) | PDF activé, dossier de 60 vrais clips vidéo courts. | (a) Éjecter BK1 dès la notification de fin. (b) Quick Copy : fermer la fenêtre dès la fin. | Le PDF existe et s'ouvre. L'éjection et ⌘Q attendent ou disent pourquoi. | ☑ 2026-12-23 (branches réunies) |
| **EJC-03** (grave) | `NAVETTE/D1` copié et scellé, `NAVETTE/D2` jamais copié. Les deux dans les sources. | Icône d'éjection sur D1, dans la fenêtre principale puis dans Quick Copy. Annuler. | L'avertissement s'affiche et nomme D2. | ☑ 2026-12-23 (ea848bb) |
| **EJC-04** (grave) | A copie GROSSE vers BK1. B copie un dossier de gros clips vers BK2. | « Stop Backup » sur A. | A s'arrête. B finit et réussit. | ☑ 2026-12-23 (ea848bb) |
| **EJC-10** (grave) | [matériel] Vrai disque USB exFAT. Test unitaire en plus : ordre des écritures et `F_FULLFSYNC` final. | Débrancher sans éjecter dès « done », rebrancher. | Tous les clips ont leur nom final, la liste et le sceau sont là. Sinon, la doc dit d'éjecter d'abord. | ☐ |
| EJC-05 (gêne) | GROSSE copiée. Puis « Check data », « Verify data », « Retry », rapport recréé. | Pendant chacun : éjecter dans FilmCan, ⌘Q, `pmset -g assertions`, Run Now. | Éjection grisée, question à ⌘Q, veille bloquée. Run Now ne détruit pas le travail en cours. | ☐ |
| EJC-06 (gêne) | Image avec deux partitions, P1 et P2. P2 est une destination en cours de copie. | Éjecter P1. Refaire sans copie. | Bouton grisé pendant la copie. Sans copie : P2 est nommée et FilmCan demande. | ☐ |
| EJC-07 (gêne) | Carte scellée, puis 2 clips ajoutés : « 2 files changed ». | Run réussi, sans changer d'onglet. | Le badge passe à « Backed up & verified » à la fin du run. | ☐ |
| EJC-08 (gêne) | A copie GROSSE vers BK1. SON, non scellée, est dans les sources de B. | Éjecter SON et laisser l'alerte ouverte jusqu'après la fin de A. | La barre de A avance. L'historique et le sceau de A sont écrits pendant que l'alerte est ouverte. | ☐ |
| EJC-09 (gêne) | [matériel] Un partage réseau monté dans `/Volumes`. | Regarder l'icône, cliquer si elle est là. | Le partage se démonte, ou il n'y a pas d'icône. | ☐ |

### Documentation (20)

| ID | Préparation | Action | Résultat attendu | ☐ |
|---|---|---|---|---|
| DOC-01 (gêne) | Movie settings › Copy & Verify, et `options.md`. | Lire « Re-verify on resume ». Abîmer un clip de BK1 sans changer sa taille, relancer avec l'option. | Le texte dit ce qui est relu (la carte, les copies, ou les deux), et le run fait ce que dit le texte. | ☑ 2026-12-23 (65602b6) |
| DOC-02 (gêne) | [doc] `release.md` et `package_release.sh`. | Suivre la liste à blanc, sans publier. | Le nom du DMG publié est celui de l'appcast. L'étape de commit de `version.json` et `appcast.xml` existe. Les prérequis sont cités. | ☐ |
| DOC-04 (gêne) | [doc] `architecture.md`, `privacy.md`. Une carte copiée. | `ls -A` sur la carte, comparer. | `.filmcan/seal.json` et `.metadata_never_index` sont décrits, avec la façon de couper le second. | ☐ |
| DOC-05 (gêne) | [doc] `safe-checks.md`, `transfer-errors.md`. Même run que HIS-12. | Comparer la page avec ce que fait l'app. | La doc dit que, en parallèle, un disque trop petit arrête tout le run, ou décrit le nouveau comportement. | ☐ |
| DOC-06 (gêne) | [doc] Visite guidée, `transfer-history.md`, `index.md`. | Lire les phrases sur la reprise. | La reprise renvoie à Run Now. Rien ne dit qu'effacer l'historique la fait perdre. | ☐ |
| DOC-07 (gêne) | [doc] `faq.md`, `index.md`, `destination-presets.md`, site en 4 langues. | `grep -i "day boundary"` et traductions. | Seule la date fixe « Custom date in names » est décrite. | ☐ |
| DOC-08 (gêne) | [doc] `troubleshooting.md`, `copy-engines.md`, `smoke-qa-checklist.md`. | Chercher la liste d'un run ASC MHL, puis Simple, en suivant la page. | La liste est trouvée dans les deux cas. | ☐ |
| DOC-09 (gêne) | [doc] README, `faq.md`, `quickstart.md`, site, `qa.md`, aide d'Off. | Comparer chaque phrase avec un run Fast et un run Off. | Fast relit les disques. Off écrit une liste jamais contrôlée. Même texte partout. | ☐ |
| DOC-10 (gêne) | [doc] `installation.md`. | Lire « Optional, remove settings ». | La perte de l'historique et du Catalog est dite avant la commande. | ☐ |
| DOC-11 (gêne) | [doc] Les 14 points du « Détail DOC-11 » du rapport. | Chercher chaque ancien mot dans `docs/` et README. | Aucun ancien mot. Chaque mot cité existe à l'écran. | ☐ |
| DOC-12 (gêne) | [doc] `transfer-errors.md`. | Comparer chaque message avec le code (`grep`). Chercher ceux de VER-03 et HIS-12. | Tous les messages cités existent. Les messages courants sont dans la page. | ☐ |
| DOC-13 (gêne) | [doc] `docs/features/`, README. | Chercher : sceau, éjection, démo, conseil de vitesse, plusieurs fenêtres, « Check for Updates… ». | Chaque fonction a au moins une ligne juste. | ☐ |
| DOC-14 (gêne) | [doc] `smoke-qa-checklist.md`. | Compter les numéros en double. Relire #2, #3, #4, #7, #14, #16. | Chaque numéro est unique. Chaque ligne peut réussir. | ☐ |
| DOC-15 (gêne) | [doc] `CLAUDE.md`, `contributing.md`, `qa.md`. | Suivre les liens vers la checklist. | Une seule checklist de référence, `smoke-qa-checklist.md`. | ☐ |
| DOC-16 (gêne) | [doc] `CLAUDE.md`. | Vérifier chaque fichier, type et nombre cité (`ls`, `grep`). | Tout ce qui est cité existe, au bon endroit. | ☐ |
| DOC-21 (gêne) | [doc] `installation.md`, `faq.md`, `troubleshooting.md`, `source-selection.md`. App de test avec accès refusé (geste du propriétaire). | Suivre la doc pour rendre l'accès. | L'accès revient par « Files and Folders », sans Full Disk Access. | ☐ |
| DOC-17 (cosmétique) | [doc] `technical-debt.md`. | Vérifier les tailles de fichiers, les lignes et les tests « à ajouter ». | Chiffres à jour. Aucun test existant dans « à ajouter ». | ☐ |
| DOC-18 (cosmétique) | [doc] `roadmap.md`, site. | Comparer avec les versions sorties. | Quick Copy et le rapport PDF sont livrés en 1.5.0. 1.4.2 et 1.5.0 sont listées. | ☐ |
| DOC-19 (cosmétique) | [doc] `contributing.md`. | Lire les prérequis. | rsync de Homebrew est cité, avec ce qui manque sans lui. | ☐ |
| DOC-20 (cosmétique) | [doc] `architecture.md`, `CLAUDE.md`, `package_release.sh`. | Suivre chaque renvoi vers `docs/superpowers/specs/`. | Chaque fichier cité est dans git, ou le renvoi n'existe plus. | ☐ |

### Tests (1)

| ID | Préparation | Action | Résultat attendu | ☐ |
|---|---|---|---|---|
| TST-01 (gêne) | Copier d'abord le vrai `Application Support/FilmCan` à part : sans la correction, la suite écrit dedans. Puis `qa_iso.sh snap`. | Lancer toute la suite XCTest, puis `qa_iso.sh check`. | PREFS IDENTICAL et DATA IDENTICAL. | ☑ 2026-12-23 (3f7fdec) |

## Gates existants à rejouer

Repris de `docs/smoke-qa-checklist.md`, texte anglais d'origine. Les coches repartent de zéro, car les corrections touchent ces écrans. Le préfixe évite les numéros en double (DOC-14). À rejouer seulement si un lot corrigé touche la zone. ⚠ : la ligne ne peut pas réussir telle qu'elle est écrite ; la corriger avec DOC-14 avant de la jouer. `~/Documents` et `~/Library/Application Support` désignent ici ceux du dossier isolé.

### Quick Copy (19)

Imposé par : QCK, NOT-12, EJC-02, EJC-03.

| ID | Préparation | Action | Résultat attendu | ☐ |
|---|---|---|---|---|
| QC-Q1 | [utilisateur] lancement par le Finder ou le Dock, app de test impossible. | Quit FilmCan. Finder: right-click a **folder** → Services → **FilmCan Copy**. | Quick Copy window opens; no main window (≤ 1 s flash tolerated); Dock icon visible. | ☐ |
| QC-Q2 | Démarrage par `qa_iso.sh quick`, à la place du Finder ou du Dock (même appel, `QuickCopyCoordinator.open(paths:)`). | Same with a **single file**, then with a **mounted card**. | Window opens; Camera/Sound pre-filled sensibly; Run works. | ☐ |
| QC-Q3 | Démarrage par `qa_iso.sh quick`, à la place du Finder ou du Dock (même appel, `QuickCopyCoordinator.open(paths:)`). | Quit FilmCan. Drop a folder on the **Dock icon**. | Same window; no second main window. | ☐ |
| QC-Q4 | — | Two destinations, Project + day, Camera + Sound items, Run. | `YYYYMMDD_Project_Day/Camera_Media/<roll>` and `/Sound_Media/<roll>` on both, `ascmhl/` per roll, copy+verify bars move, both cards ✓. | ☐ |
| QC-Q5 | Démarrage par `qa_iso.sh quick`, à la place du Finder ou du Dock (même appel, `QuickCopyCoordinator.open(paths:)`). | **Show in Finder**, then **Close**. | Finder reveals the day folder; FilmCan quits (launched for quick copy). | ☐ |
| QC-Q6 | — | With the main app open and a normal backup running, start a quick copy. | Both run; closing the quick copy does NOT quit FilmCan. | ☐ |
| QC-Q7 | — | Start a quick copy, **Stop**, run it again to the same destination. | Second run resumes and copies only what is missing. (Stop, not Pause — Pause does not exist in Quick Copy) | ☐ |
| QC-Q8 | — | During a quick copy press ⌘Q; and close the window. | Quit alert / "Stop the copy?" alert; Continue keeps copying. | ☐ |
| QC-Q9 | — | After a completed quick copy. | macOS notification (and ntfy if configured) received; entry present in `history.json`. | ☐ |
| QC-Q10 | — | Pick a movie whose duplicate policy is `Ask each time`. | The chips show *Skip existing files* (tooltip explains the mapping); no prompt appears. | ☐ |
| QC-Q11 | Démarrage par `qa_iso.sh quick`, à la place du Finder ou du Dock (même appel, `QuickCopyCoordinator.open(paths:)`). | After a Services-launched quick copy, quit, then open FilmCan normally. | Main window opens at its usual size/position (not the Quick Copy window's frame); no Quick Copy window. | ☐ |
| QC-Q12 | — | Close the main window, click the Dock icon (no quick copy involved). | Exactly one main window reopens, as before this feature. | ☐ |
| QC-Q13 | — | Quick Copy window → "Edit in FilmCan…" with the main window closed/hidden. | Main window appears; closing the quick copy afterwards does NOT quit FilmCan. | ☐ |
| QC-Q14 | — | Pick a movie using the Netflix Ingest folders, source folder named with a prohibited character (e.g. `A001 (copy)`). | Run disabled with a message naming the characters. | ☐ |
| QC-Q15 | — | File › New Window (⌥⌘N), then ⌘B in the front window. | A second main window opens; only ONE backup starts (front window's film). | ☐ |
| QC-Q16 | — | File › New Quick Copy Window (⇧⌘N) right after launching FilmCan normally. | Empty Quick Copy window; main window stays visible; closing it does NOT quit FilmCan. | ☐ |
| QC-Q17 | — | Eject icon next to a source/destination (main window card and Quick Copy row), no copy running. | Drive ejects; unsealed card asks first; Quick Copy drops every row on that drive. | ☐ |
| QC-Q18 | — | During a copy: eject icon, context-menu Eject, and Finder's eject button on the card and on the backup drive. | App icons greyed (tooltip says why); Finder refuses ("in use"). After the run ends, Finder ejects normally. | ☐ |
| QC-Q19 | — | Quick Copy settings card. | No Preset row and no "Save as preset" panel. The Movie picker lists "No movie" first. | ☐ |

### Matrice moteur (20)

Imposé par : ENG, VER, MHL, HIS-08, HIS-09, EJC-01, EJC-10.

| ID | Préparation | Action | Résultat attendu | ☐ |
|---|---|---|---|---|
| TM-1 | flat 5 GB MOV → SSD-A, SSD-B, paranoid | Single file → 2× SSD | Both green checkmarks, MHL on each, no `.filmcan-*` orphans, throughput ≈ slowest dest write speed | ☐ |
| TM-2 | ⚠ balise `<sealed/>` jamais écrite. mounted card root → SSD-A, SSD-B, paranoid | Card directory → 2× SSD | Recursive tree mirrored under `<dest>/<cardName>/`, one MHL per source root with full file list, sealed `<sealed/>` tag | ☐ |
| TM-3 | ⚠ bandeau absent (EJC-01) et autre texte. mounted card root → SSD-A, HDD-exFAT, paranoid | Card directory → SSD + exFAT HDD | "DO NOT UNPLUG" banner visible while HDD active, both complete, HDD throughput visibly lower | ☐ |
| TM-4 | ⚠ trois clips isolés sont refusés. 3 separate clips + 1 card dir → SSD-A, SSD-B, paranoid | Multi-source job | Aggregate bytes counter monotonic (no rewinds), per-dest tile shows correct file N/M, all sources land at correct dest paths | ☐ |
| TM-5 | card dir → SSD-A, SSD-B, fast | Fast mode | Both finish faster than paranoid run; tiles show sealed checkmark (fast also stream-verifies) | ☐ |
| TM-6 | flat 20 GB clip → SSD-A, SSD-B, paranoid | Cancel mid-copy | Stop button kills both writers cleanly; no orphans in dest dirs; partial MHL shows `<filmcan:partial reason="…"/>` | ☐ |
| TM-7 | ⚠ c'est une alerte avec « Continue Anyway ». flat 100 GB clip → SSD with 50 GB free, paranoid | Insufficient free space | Pre-flight blocks the job with red "Not enough space" message; no temp files created | ☐ |
| TM-8 | card dir → SSD-A (good), SSD-B (unplug at 50%), paranoid | One dest fails mid-copy | SSD-A completes & verifies; SSD-B shows ✗ + Retry button; `FailedDestRetryPanel` mounts; pressing Retry opens `RetryRepairSheet` | ☐ |
| TM-9 | continuation of #8 (re-plug SSD-B) → —, paranoid | Repair from sibling | Choose "From sibling"; all SSD-B files copied + hash-verified from SSD-A; row flips to green checkmark; MHL on SSD-B matches SSD-A | ☐ |
| TM-10 | continuation of #8 (SD card still mounted) → —, paranoid | Repair from source | Choose "From source"; SSD-B re-copied from source card with full paranoid re-read; row flips green | ☐ |
| TM-11 | card dir → SSD-A, SSD-B, paranoid | Source unplugged mid-job | Both dests report I/O failure with clear reason text; no half-written final files (only sealed `.filmcan-*` orphans, cleaned on next run) | ☐ |
| TM-12 | flat 5 GB → SSD-A (unplug after copy, before fsync), paranoid | Dest unplugged at finalize | Failure surfaced; nothing reported as `success`; MHL marked partial | ☐ |
| TM-13 | [matériel]. flat 10 GB → exFAT HDD → HDD-exFAT, paranoid + `F_FULLFSYNC` required | Power-loss simulation | After hard reboot mid-copy: no half-written final filenames; only `.filmcan-*` orphans (which the next run cleans) | ☐ |
| TM-14 | ⚠ aucun écran n'active v2 (NOT-13). any small job, v1 then v2 → SSD-A, SSD-B, fast | Webhook v1 + v2 | v1: one ntfy / webhook per dest. v2 (`webhookTemplateFormatVersion = 2`): single aggregated event with both dest summaries | ☐ |
| TM-15 | flat 50 GB → SSD-A, SSD-B, paranoid | App relaunch mid-job | Force-quit FilmCan during copy. Relaunch. Next run cleans `.filmcan-*` orphans from dests | ☐ |
| TM-16 | ⚠ la liste est écrite en Off (DOC-09). card dir → SSD-A, SSD-B, off | Off verify mode | Copy completes; tiles reach 100% + Complete; **no MHL written** on either dest | ☐ |
| TM-17 | re-run of #2 (unchanged) → SSD-A, SSD-B, fast | Resume skip | **No new history card** — "Already backed up" popup; "Verify data" matches all files | ☐ |
| TM-18 | #2 source + one new clip added → SSD-A, SSD-B, fast | Resume — partial | Only the new clip copies; row reads "Resuming — N files already backed up…"; a history card is added | ☐ |
| TM-19 | #2, delete one file from SSD-B → SSD-A, SSD-B, fast | Resume — deleted file | Only the deleted file is re-copied to SSD-B (presence check, not just MHL) | ☐ |
| TM-20 | #2 with Force re-copy ON → SSD-A, SSD-B, fast | Force re-copy | Every file re-copied; nothing skipped | ☐ |

### Fenêtre principale (7)

Imposé par : WIN, MOV-08, QCK-03.

| ID | Préparation | Action | Résultat attendu | ☐ |
|---|---|---|---|---|
| MN-M2 | — | Click `›`, then `‹`. | The day changes in the stepper and in the Save To folder preview, in one click. Movie settings › Destinations › Naming › Shoot day shows the same day. | ☐ |
| MN-M3 | — | Turn on the automatic day counter, click `›`. | The "Shoot day" field in Movie settings › Destinations › Naming changes at once; the next calendar day's first backup advances from it. | ☐ |
| MN-M6 | — | 3 cards, 2 drives. | Everything fits without scrolling at 1280 × 800; the flow links between the columns are where they were. | ☐ |
| MN-M7 | — | Look under "Run Now" with no card, then no drive, then both, then after a completed backup. | "Add a card or a folder to copy", "Add a drive to save to", "N folders will be created" (one drive) or "N folders per drive will be created" (several drives getting the same folders), "Folders already exist: only missing files are copied". The button is not clipped. | ☐ |
| MN-M8 | — | A whole card as source, then a subfolder of a card. | The card shows no path line (hover its name: tooltip with the path). The subfolder still shows its path. | ☐ |
| MN-M10 | — | After a completed backup, same cards and drives still plugged. | Save To shows one folded line "Folders already on every drive"; clicking it opens the tree. | ☐ |
| MN-M12 | — | Start a backup. | The stepper (day text and both arrows) is visibly greyed during the copy and comes back after it; subtitle says "Backup in progress". | ☐ |

### Movie settings (9)

Imposé par : MOV-02, MOV-09, MOV-11, SET-01, QCK-02, HIS-11.

| ID | Préparation | Action | Résultat attendu | ☐ |
|---|---|---|---|---|
| MV-S2 | — | Run a backup of an existing movie with an existing card. | Same folders and files as with the previous build (resume finds everything). | ☐ |
| MV-S3 | — | In movie A, change the folder template. Open movie B. | B's template and folder preview are unchanged. | ☐ |
| MV-S4c | — | Export Settings… (right-click on a tab, or the movie settings), then "+" › From a settings file… on a test copy. | A new movie (never an overwrite) with the same folder settings, no drives, no day, no episode carried over; a name already taken gets " 2". An old presets file shows "Presets no longer exist. Create a movie and export its settings instead." | ☐ |
| MV-S4d | — | Update with your current settings (keep a copy of `configs.json` and `presets.json` first), then back up with each movie. | Each movie copies to the same folders and files as before the update. | ☐ |
| MV-S9 | — | "+" › "Like <movie>". | A new movie with the same options, no cards, no drives, empty shoot day and episode. Unit and camera format are kept. | ☐ |
| MV-S10 | — | Movie "Citizen K" with template `CITIZENK/{day}`; create a movie like it and rename it "Citizen L". | The new movie's template starts with `{movie}`; the preview shows `Citizen L/…`. The old movie still writes to `CITIZENK/…`. | ☐ |
| MV-S12 | — | Delete a movie, quit, open `presets.json`. | No record with that movie's `ownerFilmId` remains. | ☐ |
| MV-S13 | — | Quick Copy: pick a movie, then another, then No movie. | There is no Preset row and no Save as preset panel. The movie's folder settings, project and day load; No movie goes back to the basic options. Nothing is written to the movie. | ☐ |
| MV-S15 | — | Export a movie, delete it, import it back. | Same preset name, same folder preview as before the export. | ☐ |

### Dossiers (7)

Imposé par : MOV-04, MOV-06, MOV-07, QCK-06, WIN-10.

| ID | Préparation | Action | Résultat attendu | ☐ |
|---|---|---|---|---|
| FL-T2 | — | Click "Several days". | Tree: Movie name › Shoot day › Camera ("Cards go here") and Sound ("Sound goes here"). The folder preview in Save To shows the movie's name and the day. The text field below shows `{movie}/{day}/Camera`. | ☐ |
| FL-T3 | — | "…" on "Camera" › Rename, type RUSHES, Return. | The tree, the text field and the preview all show RUSHES. | ☐ |
| FL-T7 | — | Type `ARRI/{sourceDriveName}/CARD_{source}` in the text field. | The tree is replaced by one sentence saying the layout is edited as text; the preview still follows the text. | ☐ |
| FL-T8 | — | A movie using Netflix Ingest. | The tree shows the Netflix layout; an edit in the tree changes the Camera folder / Sound folder fields above, and the reverse. | ☐ |
| FL-T9 | — | An existing movie with its own layout, untouched. | Same folder preview and same folders written as before this build. | ☐ |
| FL-T10 | — | Folder preview (Save To and Quick Copy) with a card never copied, then after its backup. | Folders to be created carry a small "new" mark; after the backup the mark is gone. Files and "contents of…" lines never carry it. | ☐ |
| FL-T14 | ⚠ contraire à MOV-07 : après correction, le dossier garde un nom lisible (`Café` ou `Cafe`). | Rename a folder in the tree to `Café`. | The folder is named `Caf` everywhere (tree, text, preview): the name a backup would write. | ☐ |

### Réglages et panneau (5)

Imposé par : SET, WIN-03, EJC-04, MOV-05.

| ID | Préparation | Action | Résultat attendu | ☐ |
|---|---|---|---|---|
| SL-L4 | — | Open all four groups, at 1280 × 800 and in a full-screen window. | Every setting that was in the Options card is there; every switch and menu on the right of a row stays inside the panel, nothing clipped or past the edge. Quit and relaunch: the same groups are open. | ☐ |
| SL-L10 | — | Open Settings (Cmd+,). | A sidebar with General, Appearance, Notifications, Recognition, Shortcuts, About; the window title is the page name. Reopen Settings: the last page is selected. | ☐ |
| SL-L11 | — | Read the labels in Copy & Verify, Destinations and Logs & Reports. | "Paranoid (re-reads card and drives)", "If a file already exists", "Checksum list format", "Folder layout", "Rename files", "Custom date in names". | ☐ |
| SL-L13 | — | Double-click Run Now. | It becomes "Stop Backup" ("Stop Backups" with several destinations). The double-click never stops the run: Stop answers after 1.5 s. A click on it then stops cleanly and shows "Stopping…". | ☐ |
| SL-L12 | — | Run a backup; open its log and history entry. | They say "backup", "checksum list" and "checksum mismatch"; the word "hash" does not appear in a message. | ☐ |

### Recognition (5)

Imposé par : SET-07, MOV-03, MOV-12, WIN-08.

| ID | Préparation | Action | Résultat attendu | ☐ |
|---|---|---|---|---|
| RG-R1 | — | Open Settings (Cmd+,), click Recognition. | Three groups: your corrections, roll names, then "Good to know" (how a card is recognized, cards it knows), both closed. Nothing clipped, sentences wrap once opened. | ☐ |
| RG-R3 | ⚠ le menu dit « Not a card ». | Plug a card, right-click it in Copy From › "Not a camera card". Go back to Settings › Recognition. | The drive is listed by name with "Not a card" and today's date. | ☐ |
| RG-R4 | — | Click Forget on that line. Go back to the main window. | The line is gone; the card is proposed again in Copy From (detection on). | ☐ |
| RG-R6 | — | With roll numbering on, run a backup, open the page. | The movie is listed with its card count and last backup date; opening it shows the roll name and the drive. | ☐ |
| RG-R7 | — | Forget one roll name, plug the same card again in that movie. | The card gets a new roll name, higher than every name used so far (its old name is not reused); other cards keep theirs. | ☐ |

### Familles de cartes (7)

Imposé par : MOV-12, QCK-17.

| ID | Préparation | Action | Résultat attendu | ☐ |
|---|---|---|---|---|
| CF-C1 | [matériel]. | Plug a photo camera, drone or phone card with a `DCIM` folder holding video. | Added to Copy From, badge "Camera card", tagged Camera. | ☐ |
| CF-C2 | — | Plug a `DCIM` card holding photos only. | Not added, no badge. | ☐ |
| CF-C3 | [matériel]. | Plug an Insta360 card. | Badge "Insta360 card". | ☐ |
| CF-C4 | [matériel]. | Plug an AVCHD camcorder card (`PRIVATE/AVCHD` or `AVCHD` at the root). | Badge "AVCHD card". A Panasonic card with `PANA_GRP` still says "Panasonic card"; a Sony card with `M4ROOT` still says "Sony card". | ☐ |
| CF-C5 | [matériel]. | Plug a Panasonic P2 card. | Badge "Panasonic card". | ☐ |
| CF-C6 | [matériel]. | Plug ARRI, RED, Sony, Canon, Blackmagic, GoPro, DJI and sound recorder cards you have. | Same badge as before this build. | ☐ |
| CF-C7 | ⚠ le menu dit « Not a card ». | Plug a backup drive that happens to have a `DCIM` folder with video at its root. | It is proposed as a camera card (expected). Right-click › "Not a camera card": it leaves and does not come back. | ☐ |

### Premier lancement (5)

Imposé par : QCK-01, QCK-02, PDF, MOV-12.

| ID | Préparation | Action | Résultat attendu | ☐ |
|---|---|---|---|---|
| FD-F3 | — | Plug a camera card. Click "+" to create a new movie. | The card appears in Copy From by itself, tagged Camera (a sound recorder card: Sound). | ☐ |
| FD-F4 | — | In the new movie: Movie settings › Source and › Logs & Reports. | "Recognize cards by content" is on; "PDF report with thumbnails" is on. | ☐ |
| FD-F6 | — | New movie, one real card, one drive, run the backup. Time it. Switch the PDF report off, wipe the destination folder, run again, time it. | A `_report.pdf` sits next to the log after the first run. Note the time difference (thumbnail extraction). | ☐ |
| FD-F7 | ⚠ le choix s'appelle « No movie ». Démarrage par `qa_iso.sh quick`, à la place du Finder ou du Dock (même appel, `QuickCopyCoordinator.open(paths:)`). | Finder › right-click a folder › Services › FilmCan Copy. Run it once with Movie = a movie whose « PDF report with thumbnails » is on, once with Movie = None. | With the movie: a PDF report is written next to the log, as in the main window. With None: no PDF. | ☐ |
| FD-F8 | — | Back up a card named « Untitled » (roll folder proposed: `Untitled_01`). Eject it, plug in another card also named « Untitled ». | The new card sits in the same source slot and its Roll folder reads `Untitled_02`, not empty. Plug the first card back: it shows `Untitled_01` again. | ☐ |

### Téléphone (11)

Imposé par : NOT, SET-03.

| ID | Préparation | Action | Résultat attendu | ☐ |
|---|---|---|---|---|
| PH-P1 | **commande à lancer sur `com.filmcan.app.qa`**, jamais sur `com.filmcan.app`. | Fresh preferences (`defaults delete com.filmcan.app.qa ntfyURL; defaults delete com.filmcan.app.qa ntfyUseCustomServer; defaults delete com.filmcan.app.qa phonePushTopic`). Settings › Notifications. | One switch "Send notifications to my phone", off. "Advanced" is folded. No QR code yet. | ☐ |
| PH-P2 | — | Turn the switch on. | A QR code appears, with the server (`https://ntfy.sh`) above a channel name starting with `filmcan-`. | ☐ |
| PH-P3 | [utilisateur] vrai téléphone. | Scan the code with a phone that does not have ntfy. | The FilmCan page opens in the phone's language, shows the same channel name, and offers the right store. | ☐ |
| PH-P4 | [utilisateur] vrai téléphone. | Install ntfy, subscribe (button "Open in ntfy", else copy and paste the name). Click "Send a Test" in FilmCan. | The phone receives "FilmCan test". From P2 to here: under 2 minutes. Note whether "Open in ntfy" worked on iPhone and on Android. | ☐ |
| PH-P5 | [utilisateur] vrai téléphone. | Run a small backup. | The phone receives the end-of-backup message. | ☐ |
| PH-P6 | [utilisateur] vrai téléphone. | Click "New Channel…", confirm. Send a test. | The code and the name change; the phone no longer receives until it scans again. | ☐ |
| PH-P7 | [utilisateur] vrai téléphone. | Quit and relaunch FilmCan (and, when possible, install an update over it). | Same code, notifications still arrive, nothing to redo. | ☐ |
| PH-P8 | [utilisateur] vrai téléphone. | A Mac where a Topic URL (and token) was already configured before this build. Open Settings › Notifications. | "Own ntfy server" is open, "Use my own ntfy server or topic" is on, the URL and token are intact, no QR code. A backup notifies the same topic as before. | ☐ |
| PH-P9 | — | In "Own ntfy server", switch "Use my own ntfy server or topic" off, then on again. | Off: the QR code appears. On: the own URL is used again, still filled in. | ☐ |
| PH-P10 | **commande à lancer sur `com.filmcan.app.qa`**, jamais sur `com.filmcan.app`. | `defaults write com.filmcan.app.qa ntfyEnabled -bool true` with no Topic URL and no `phonePushTopic`. Open Settings › Notifications. | No QR code yet, a "Create my QR code" button instead; nothing was sent anywhere. Clicking it shows the code. | ☐ |
| PH-P11 | — | Open `https://www.filmcan.eu/phone/` without anything after `#`. | The page asks to scan the code again; no error. | ☐ |

### Copies des rapports (8)

Imposé par : PDF-05, PDF-09, PDF-15, SET-04, EJC-02.

| ID | Préparation | Action | Résultat attendu | ☐ |
|---|---|---|---|---|
| RC-R1 | — | Settings › General. | A "PDF reports" section: switch on, path `~/Documents/FilmCan Reports`. | ☐ |
| RC-R2 | — | A movie with "PDF report with thumbnails" on, shoot day set (e.g. Day02), two drives. Run a backup. Wait for the report (a few seconds after the end). | `~/Documents/FilmCan Reports/<movie>/Day02/<drive A>/` and `/<drive B>/` each hold the PDF and one `.mhl` per roll. macOS may ask once for access to Documents. | ☐ |
| RC-R3 | — | Eject both drives. Open the PDF from that folder. | It opens, with thumbnails. | ☐ |
| RC-R4 | — | A movie with no shoot day. Run a backup. | The day folder is today's date (`2026-11-11`). | ☐ |
| RC-R5 | — | A movie with the PDF report off. Run a backup. | Nothing new in `FilmCan Reports`. | ☐ |
| RC-R6 | — | "Choose…" another folder, run a backup. Then "Reset". | Copies go to the chosen folder; after Reset the path is back to Documents. | ☐ |
| RC-R7 | — | Switch "Keep a copy of every report on this Mac" off, run a backup. | No copy is made; the report on the drive is still written. | ☐ |
| RC-R8 | — | Compare the destination drive before and after this build for the same backup. | Same folders and files on the drive. | ☐ |

### Rapport recréé (9)

Imposé par : PDF-04, PDF-06, PDF-08, PDF-11, VER-02.

| ID | Préparation | Action | Résultat attendu | ☐ |
|---|---|---|---|---|
| RA-G1 | — | Back up a card with the PDF report switched off. Open the Catalog, right-click the roll. | "Create report from <drive>" and the same with "re-reading every file (slow)", one pair per connected drive. | ☐ |
| RA-G2 | — | Choose "Create report from <drive>". | A line "Creating the report for…" shows, then Finder opens on `<roll>_report_recreated.pdf` in the reports folder on the Mac. | ☐ |
| RA-G3 | — | Open the PDF. | Thumbnails, sizes, checksums. Under the title: backed-up date, "Report created after the backup, on …". Status reads "Checksums from the backup's list. Files were not re-read". No "Verified". | ☐ |
| RA-G4 | — | On the drive, delete one clip and add a text file to the roll; create the report again. | The deleted clip is under "missing from the drive"; the text file reads "Not in the checksum list"; status is red. | ☐ |
| RA-G5 | — | Choose the "re-reading every file (slow)" entry on an intact roll. | Status: "Re-checked: N of N listed files match the checksum list" in green. Slower. | ☐ |
| RA-G6 | — | Eject the drive, right-click the roll. | One greyed entry asking to connect a drive that holds the roll. | ☐ |
| RA-G7 | — | Rename the drive in Finder, right-click the roll, create the report. | Works: the drive is found although its name changed. | ☐ |
| RA-G8 | — | Look at the roll folder on the drive after G2–G5. | Nothing added on the drive. | ☐ |
| RA-G9 | — | A movie set to the simple hidden checksum list: back up, then create the report. | Report without checksums; status says there is no ASC MHL checksum list. | ☐ |

### Démo (5)

Imposé par : WIN-03, EJC-04, HIS-08, NOT.

| ID | Préparation | Action | Résultat attendu | ☐ |
|---|---|---|---|---|
| DM-D3 | — | Start the backup. | A real copy runs for a few seconds on both drives: yellow bar, then green check bar, both to 100 %. | ☐ |
| DM-D5 | — | Open History and the Catalog. | The demo run and its two rolls are there, under "Demo". | ☐ |
| DM-D6 | — | Click "Stop the demo". | The Demo tab is gone, as are its history entries and catalog rolls. `~/Library/Application Support/FilmCan/Demo` no longer exists. Other movies are untouched. | ☐ |
| DM-D7 | — | With phone notifications configured, run the demo backup. | No message on the phone, no webhook call; the Mac's own notification may show. | ☐ |
| DM-D10 | — | Start a copy of another movie, then start the demo copy while it runs. | "Stop the demo" stays greyed while the demo copies, even after the other movie has finished. | ☐ |

## Contrôles après chaque copie réussie

- `find /Volumes/<disque> -name ".filmcan-*"` ne rend rien.
- Une checksum list par roll, dans `<roll>/ascmhl/` (ASC MHL) ou `.filmcan/hashlists/` (Simple).
- `xxh128sum` de deux ou trois fichiers égal à la valeur de la liste.
- Corrections du moteur : même copie chronométrée sur `main` et sur la branche, trois fois chacune. Pas plus lente, aucune vérification en moins.

## Avant une release

Le gate G1-G8 de `smoke-qa-checklist.md` (« RELEASE GATE ») reste à faire, sur du vrai matériel. Cette liste ne le remplace pas. TM-13 (coupure de courant), CF, PH-P3, PH-P4 et les lignes `[matériel]` demandent aussi de vrais appareils.
