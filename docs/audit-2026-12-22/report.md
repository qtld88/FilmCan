# Audit FilmCan, 2026-12-22 : phase 1

Arbre audité : `main` 1994434. Lecture seule : aucun code modifié. Chemins relatifs à `FilmCan/Sources` sauf mention contraire.

## Résultat

| Gravité | Constats |
|---|---|
| bloquant | 12 |
| grave | 67 |
| gêne | 103 |
| cosmétique | 15 |
| **Total** | **197** |

| Zone | bloquant | grave | gêne | cosmétique |
|---|---|---|---|---|
| Moteur : copie, Stop, reprise (ENG) | 4 | 6 | 5 | 0 |
| Moteur : vérification et sceau (VER) | 2 | 9 | 7 | 0 |
| Moteur : checksum lists et identité des rolls (MHL) | 4 | 6 | 4 | 1 |
| Fenêtre principale (WIN) | 0 | 7 | 5 | 0 |
| Movie settings (MOV) | 1 | 6 | 5 | 0 |
| Réglages (SET) | 0 | 1 | 8 | 4 |
| Quick Copy (QCK) | 0 | 5 | 14 | 1 |
| History et Catalog (HIS) | 1 | 10 | 9 | 1 |
| Rapports PDF (PDF) | 0 | 6 | 10 | 3 |
| Notifications (NOT) | 0 | 6 | 14 | 1 |
| Éjection (EJC) | 0 | 5 | 5 | 0 |
| Documentation (DOC) | 0 | 0 | 16 | 4 |
| Tests (TST) | 0 | 0 | 1 | 0 |

## Les 10 plus graves

1. **ENG-01** : Destination qui contient la source : avec « Skip », chaque fichier est comparé à lui-même. Succès annoncé, rien de copié.
2. **MHL-02** : Deux cartes du même nom : seul le premier disque est contrôlé. Sur le second, les cartes se mélangent, un clip peut être remplacé ou annoncé vérifié à tort.
3. **ENG-04** : « Add counter » peut prendre le nom d'un autre clip de la carte : 2 clips annoncés, 1 seul sur le disque.
4. **ENG-02** : « Add counter » avec un style sans `001` : un fichier existant est écrasé.
5. **ENG-03** : Paranoid, carte illisible à la relecture : les bonnes copies sont effacées de tous les disques.
6. **HIS-03** : « Retry » depuis l'autre disque remplace un fichier différent que l'utilisateur avait gardé.
7. **VER-01** : Clip changé sans changer de taille : pas recopié, mais compté comme vérifié, et la carte est scellée.
8. **MOV-01** : « Include patterns » : `A*` ne vise pas les cartes mais les fichiers. Une carte entière peut être oubliée sans message.
9. **MHL-01** : Copie depuis une navette qui porte déjà ses listes, Stop, relance : un clip abîmé est annoncé vérifié. Corrigé sur `qt1/alphareplica-top5`, pas dans `main`.
10. **VER-02** : « Check data » ou « Verify data » : une erreur de lecture fait planter l'app.

Les deux autres bloquants demandent des conditions très rares : MHL-03 (liste Simple, « contents only » et run Off interrompu) et MHL-04 (deux noms identiques à un espace près, plantage).

## Méthode et vérification

- Un agent par zone, lecture seule. L'agent principal a relu dans le code chaque constat bloquant ou grave.
- Colonne « vérif » : `reproduit` = rejoué par l'agent principal avec le moteur de `main` recompilé, sur des fichiers temporaires ; `relu` = chemin de code relu ; `probable` = une étape n'est pas prouvée ; `agent seul` = gêne ou cosmétique, non relu un par un.
- Panne de lecture simulée pour ENG-03 par le crochet de test du projet.
- Gravités corrigées par l'agent principal : HIS-01, HIS-02 et PDF-01 (bloquant → grave), VER-12 et NOT-07 (grave → gêne).
- Doublons retirés : WIN-05 (= MOV-11), WIN-07 (= MOV-12, défaut connu « Sound recorder card »), DOC-03 (= WIN-13).
- Suite de tests sur `main` : 895 tests, 2 ignorés, 0 échec.
- ENG-15 a été trouvé le 2026-12-23, en essayant l'app de test. Aucun autre constat n'a été vérifié à l'écran ni sur du vrai matériel : c'est l'objet de la checklist et du gate G1-G8.

## Correctifs qui attendent sur une branche

Bloquants et graves déjà corrigés, en tout ou partie, hors de `main` :

| ID | Branche |
|---|---|
| ENG-07 | corrigé sur `qt1/qa-fixes-2026-12-11` 59dd68e et `qt1/qa-c2-engine` 2dd9407, sauf avec leur bouton « Stop Now » |
| ENG-09 | corrigé sur `qt1/alphareplica-top5` 03a90ac, c4bd389, 5f172f9 |
| VER-03 | corrigé sur qt1/qa-fixes-2026-12-11 1531aba |
| VER-05 | corrigé sur qt1/qa-fixes-2026-12-11 040a974 + 0966f7a ; sur qt1/qa-c2-engine 2b97c3d (historique) |
| VER-06 | corrigé sur qt1/qa-fixes-2026-12-11 040a974 et qt1/qa-c2-engine 2b97c3d |
| VER-07 | échec : corrigé sur qt1/qa-fixes-2026-12-11 040a974 et qt1/qa-c2-engine 2b97c3d ; cas Off : aucun |
| MHL-01 | corrigé sur `qt1/alphareplica-top5` 03a90ac, complété par c4bd389 et 94977b0 (lu, non joué) |
| MHL-06 | corrigé sur `qt1/alphareplica-top5` 03a90ac et suite (92472e4, 785a955, d0b0dfe, 9bb0fcc) |
| HIS-07 | corrigé sur `qt1/qa-fixes-2026-12-11` 682d6d6 |
| HIS-08 | corrigé sur `qt1/qa-fixes-2026-12-11` 5c73470 |
| PDF-06 | avertissement : corrigé sur qt1/alphareplica-top5 7997745 ; statut : aucun |
| EJC-01 | corrigé sur qt1/qa-fixes-2026-12-11 a398b24 et qt1/qa-c2-engine df208dc ; renommé `DriveFlushBanner` et checklist corrigée par d2488ad (fenêtre principale seulement, rien pour Quick Copy) |
| EJC-02 | corrigé sur qt1/alphareplica-top5 a679312 (`ReportJobs`, test `ReportJobsTests`) |

Attention avant de fusionner `qa-fixes` ou `qa-c2-engine` : selon l'agent MHL, 040a974 et 2b97c3d élargissent MHL-05 (non rejoué).

## Tous les constats

### Bloquant (12)

| ID | zone | gravité | fichier:ligne | ce qui se passe | ce qui devrait se passer | preuve | confiance | branche | vérif |
|---|---|---|---|---|---|---|---|---|---|
| ENG-01 | Copie / Quick Copy | bloquant | Services/FanOutCopier.swift:1218-1229, 2024-2045 ; ViewModels/BackupEditorViewModel.swift:1123-1133 ; QuickCopy/QuickCopyFormModel.swift:576-590 | Si la source est un dossier posé dans la destination (`/Volumes/BACKUP1/A001` vers `/Volumes/BACKUP1`), le chemin d'arrivée est le fichier source lui-même. Avec Skip (réglage par défaut de Quick Copy), chaque fichier est comparé à lui-même, « gardé », annoncé copié et vérifié, puis la source est scellée. Aucune copie n'a été faite. | Refuser avant toute écriture une destination où un fichier planifié retombe sur sa propre source (et, dans Quick Copy, une destination égale à la source ou placée dedans). | Exécuté (S01) : `success=true copied=1 proven=1`, un seul fichier sur le disque. Chemin lu en entier ; aucune garde dans le moteur ni dans Quick Copy ; la garde de la fenêtre principale ne couvre que « destination = source » et « destination dans la source » | prouvé | aucun | reproduit |
| ENG-02 | Doublons | bloquant | Services/DestWriter.swift:230-244 ; Services/RepairCoordinator.swift:191 ; Views/BackupEditor/Options/BasicOptionsView.swift:213 | « Add counter » (« Preserves both versions ») écrase un fichier existant quand le style de compteur ne contient pas `001`. Le nom essayé ne change jamais : après 999 essais, le code rend un nom DÉJÀ PRIS, et `rename(2)` remplace le fichier. « Retry from source » passe toujours un style vide, donc écrase l'homonyme lui-même. | Ne jamais rendre un nom existant : ajouter un numéro si le style n'a pas de compteur, et échouer en conflit si aucun nom libre. Passer le vrai style à la réparation. | Exécuté dans le vrai moteur (S02) : fichier étranger écrasé avec le style `_01` et avec le style vide, `success=true`. Un style sans `001` est un usage réel : `-v1` a été utilisé dans le test de l'audit précédent (report.md:314). Fonction seule : style `""` → `C0001.MOV` (existe déjà) ; style `-copy` → `C0001-copy.MOV` (existe déjà). Script : `audit/eng/probe.swift` | prouvé | aucun (présent sur les 4 branches) | reproduit |
| ENG-03 | Vérification / carte arrachée | bloquant | Services/FanOutCopier.swift:2369-2376, 1095-1111 | En Paranoid, si la carte est retirée ou tombe en panne après la copie d'un fichier, FilmCan EFFACE sur tous les disques les copies complètes en attente de vérification (jusqu'à 64 fichiers d'avance sur SSD). Si la carte est morte, ces copies étaient les dernières. Avec « Force re-copy », ce sont des sauvegardes déjà vérifiées qui viennent d'être remplacées puis effacées. | Une source illisible ne dit rien de mauvais sur la copie : garder le fichier, ne pas le lister comme vérifié, le dire. | Exécuté (S03) : copies absentes des deux disques ; sauvegarde vérifiée absente après « Force re-copy ». Test existant qui confirme l'effacement (`_testNilSourceRereadFileNames`) | prouvé | aucun : l'effacement existe sur les 4 branches. bf85947 / 8625ca5 (mise de côté) exclut les pannes de la source ; 204fa7f ne traite que Fast | reproduit |
| ENG-04 | Doublons | bloquant | Services/DestWriter.swift:161-166, 230-244 ; Services/FanOutCopier.swift:1436-1455, 2014-2015 | « Add counter » donne à un clip un nom que la carte utilise aussi pour un AUTRE clip. Exemple : `T1.WAV` devient `T1_001.WAV`, puis le vrai `T1_001.WAV` de la carte l'écrase. Le run annonce 2 fichiers copiés et vérifiés ; il n'y en a qu'un sur le disque. | Le compteur doit aussi éviter les noms prévus par ce run, pas seulement ceux déjà sur le disque. | Exécuté (S05) : `success=true copied=2 proven=2`, « card T1 present: false » | prouvé | aucun (`findUnusedPath` identique sur les 4 branches) | reproduit |
| VER-01 | Sceau / reprise | bloquant | Services/FanOutCopier.swift:1135-1138, 1139, 1156, 1187, 1263-1265 ; ViewModels/TransferViewModel.swift:284-291 ; Services/CardSealService.swift:99-116 | Un fichier de la carte modifié sans changer de taille n'est pas recopié à la relance (seule la taille est comparée), mais il compte comme « prouvé » : la carte est re-scellée « Backed up & verified » alors que le disque garde l'ancien contenu. Le badge disait pourtant « 1 file changed since backup » juste avant. | Date différente de celle de la liste = fichier non prouvé : le relire sur la carte (comme le font déjà les rolls « contents only »), ou au minimum ne pas sceller. | Chemin lu en entier ; `samesize.sh` : une retouche d'en-tête garde la taille et change la date | prouvé | aucun | reproduit |
| VER-02 | Check data / Verify data | bloquant | Utilities/Hashing.swift:16-21 ; appelants Utilities/HashListVerifier.swift:48, Services/ReportRecreation.swift:163, Services/RepairCoordinator.swift:103 ; Views/TransferHistoryView.swift:570-574, 596-597 | Une erreur de lecture (secteur abîmé, disque débranché) pendant « Check data », « Verify data », la recréation d'un rapport ou une réparation fait planter FilmCan. Rien n'empêche « Check data » pendant une copie : la copie en cours meurt avec l'app. | Compter le fichier comme illisible et continuer, comme le moteur (`read(upToCount:)`, qui renvoie une erreur normale). | `readdata.swift` (EBADF) et `eisdir.swift` (EISDIR) : l'ancienne API lève `NSFileHandleOperationException`, le programme s'arrête (134) ; la nouvelle renvoie une erreur | prouvé | aucun | relu |
| MHL-01 | Reprise / `ascmhl/` venu de la source | bloquant | Utilities/FileEnumerator.swift:38-46 ; Services/FanOutCopier.swift:738-747, 1123-1187 ; Services/ASCMHLChain.swift:109-116 | La source porte déjà un dossier `ascmhl/` (navette faite par FilmCan ou un autre outil). FilmCan le copie comme un média. Après un Stop, la relance lit la liste de la NAVETTE comme si c'était celle du disque d'arrivée : les fichiers jamais vérifiés sont sautés et comptés « prouvés », même en Paranoid. | Une liste venue de la source ne prouve rien sur la copie. Seules les listes écrites par FilmCan pour ce disque comptent. | Script S2b : un fichier non vérifié puis abîmé sur le disque ; relance Paranoid → `success=true`, tout prouvé, le fichier est différent de la source | prouvé | corrigé sur `qt1/alphareplica-top5` 03a90ac, complété par c4bd389 et 94977b0 (lu, non joué) | reproduit |
| MHL-02 | Identité des rolls, plusieurs disques | bloquant | Services/FanOutCopier.swift:515-526, 554-575 ; saut : 1123-1139, 1187 | Seul le PREMIER disque qui a déjà un roll de ce nom est regardé. S'il contient la même carte, FilmCan reprend partout sans question, même si le disque 2 a une AUTRE carte du même nom. Les deux cartes se mélangent sur le disque 2. Clip de même nom et même taille : non copié, annoncé vérifié. Réglage Overwrite : le clip de l'autre carte est remplacé. | Regarder chaque disque. Si un seul contient une autre carte, poser la question ou créer « A001-2 ». | Scripts S4 et S16 (« même taille = vérifié » vient de VER-01 ; le défaut propre à cette ligne est le disque 2 jamais regardé). Dans l'ordre inverse des disques, la question est posée : le résultat dépend de l'ordre | prouvé | aucun | reproduit |
| MHL-03 | Registre « non vérifié » | bloquant | Services/FanOutCopier.swift:1770-1786 | Très rare. Des fichiers écrits en Verification Off perdent leur marque « non vérifié » quand une AUTRE carte est copiée ensuite dans le même dossier. Ils comptent alors comme vérifiés. Il faut réunir : liste Simple, « Copy folder contents only », run Off interrompu. | Ne lever la marque générale que si toutes les listes du dossier ont été relues. | Script S17 : registre vide après la carte B ; la carte A repasse en Paranoid « prouvée » avec un fichier abîmé | prouvé | aucun | reproduit |
| MHL-04 | Lecture des listes | bloquant | Services/ASCMHLReader.swift:101 ; Services/ASCMHLWriter.swift:57 ; Services/SimpleMHLWriter.swift:33 | Très rare. Le lecteur enlève les espaces au début et à la fin des noms. Si la carte contient « 001.wav » et « ␣001.wav », les deux deviennent le même nom et FilmCan PLANTE au run suivant qui ajoute un fichier à ce roll. Avec un seul nom de ce type (ou un fichier d'icône macOS `Icon␍`), « Check data » annonce un fichier manquant qui est bien là. | Lire le nom exactement comme il est écrit ; ne jamais planter sur un nom en double. | Script S11 : `Fatal error: Duplicate values for key: '001.wav'` ; 3 fichiers sur 4 annoncés manquants | prouvé (ASC MHL) ; la liste Simple n'enlève pas les espaces | aucun | reproduit |
| MOV-01 | Source › Include patterns | bloquant | Views/BackupEditor/Options/SourceOptionsView.swift:276-283 ; Utilities/FileEnumerator.swift:201-203, 210-216 ; Services/FanOutCopier.swift:922, 945 | L'aide dit « `A*` includes A001, A002 » (dossiers de cartes). Le moteur ne compare que le nom de chaque FICHIER. Une carte A002 dont les clips s'appellent `C0001.MP4` n'est pas copiée du tout. S'il y a une autre carte dans le run, celui-ci réussit sans rien dire et History cite les deux cartes. | Filtrer aussi sur le nom de la carte, ou corriger l'aide ; dans tous les cas, signaler une carte dont aucun fichier n'est retenu. | Chemin lu + script `audit/mov/main.swift` : `A*` refuse `PRIVATE/M4ROOT/CLIP/C0001.MP4` | prouvé | aucun | relu |
| HIS-03 | Retry (réparation) | bloquant | Services/RepairCoordinator.swift:102-119 ; Services/SiblingDestSource.swift:103-108 ; Views/DestinationListView.swift:66-69, 690-693 | Un disque échoue parce qu'un fichier DIFFÉRENT du même nom y est déjà et que l'utilisateur a choisi de le garder (Skip). « Retry » depuis l'autre disque écrase ce fichier sans rien demander, puis passe la carte au vert. | Ne jamais remplacer un fichier différent déjà présent : ligne en échec, comme le code le fait déjà pour « Copy folder contents only ». | Chemin lu en entier ; contraire à la règle « Never overwrite without consent » (CLAUDE.md:62) | prouvé | aucun | reproduit |

### Grave (67)

| ID | zone | gravité | fichier:ligne | ce qui se passe | ce qui devrait se passer | preuve | confiance | branche | vérif |
|---|---|---|---|---|---|---|---|---|---|
| ENG-05 | Copie | grave | Services/FanOutCopier.swift:1539-1545, 1485-1489, 1903-1914, 2046-2056 ; Services/DestWriter.swift:74-87, 225-227 | UN fichier impossible à écrire (fichier verrouillé dans le Finder, sous-dossier sans droit d'écriture, nom de plus de 209 octets) fait abandonner le disque entier : les fichiers suivants ne sont pas copiés. Relancer bute au même endroit, donc la carte ne passe jamais. | Compter ce fichier en échec, continuer avec les autres, et ne condamner le disque que s'il est plein, débranché ou en lecture seule. | Exécuté : nom long, 0 clip sur 10 sur les DEUX disques, deux runs de suite (S08) ; un fichier verrouillé avec Overwrite, arrêt au 2e clip sur 6 (S08c) ; un sous-dossier en lecture seule, 0 clip sur 12 (S21) | prouvé | aucun (même code sur les 4 branches). Même cause que VER-04, autre déclencheur | reproduit |
| ENG-06 | Reprise / checksum list | grave | Services/FanOutCopier.swift:1380-1392 (appel 1383) | Fichiers seuls (pas un dossier) : ajouter un fichier à une sauvegarde existante écrit une nouvelle liste qui ne contient QUE ce fichier. Les anciens en sortent. Le run suivant les traite comme des inconnus : question « fichier existant » pour chacun (Ask) ou recopie complète pour comparer (Skip). Même effet si on copie un fichier seul dans un dossier rempli en « contents only » : la liste de la carte entière est remplacée. | Garder dans la nouvelle liste tout fichier déjà listé et toujours présent. | Exécuté (S17) : liste `a, b` → ajout de `c` → liste `c` seule → le run suivant demande pour `a` et `b`. S09 : liste de 4 clips remplacée par 1 fichier | prouvé | aucun (même ligne sur les 4 branches) | reproduit |
| ENG-07 | Stop / reprise | grave | Services/FanOutCopier.swift:2269-2276, 1696-1697, 1436-1455, 1342-1348 | Après Stop, les fichiers déjà copiés mais pas encore vérifiés (jusqu'à 64 sur SSD) restent sur le disque sous leur nom final, sans être dans la liste. Au run suivant, FilmCan ne reconnaît pas ses propres fichiers : il demande quoi en faire. « Add counter » crée des doubles. Leur place est aussi comptée une 2e fois dans le contrôle d'espace, qui peut refuser la reprise. | Reprendre sans question, comme le promet la doc (stop.md « Resume », copy-engines.md:54-57). | Exécuté (S12) : Stop, puis question sur 2 fichiers sur 8 ; « Add counter » → 10 fichiers au lieu de 8. Refus d'espace : lu, pas exécuté | prouvé | corrigé sur `qt1/qa-fixes-2026-12-11` 59dd68e et `qt1/qa-c2-engine` 2dd9407, sauf avec leur bouton « Stop Now » | reproduit |
| ENG-08 | Reprise / doublons | grave | Services/FanOutCopier.swift:1123-1125, 1713-1719, 2099-2101 | Avec « Add counter », un clip renommé `C1_001.MOV` est inscrit sous ce nom. La reprise cherche `C1.MOV`, ne le trouve pas et recopie le clip à CHAQUE run : `C1_002`, `C1_003`… Chaque run annonce un succès. | Reconnaître le clip déjà copié sous son nom à compteur et le sauter. | Exécuté (S10) : 3 runs de la même carte → 3 copies du même clip | prouvé | aucun | reproduit |
| ENG-09 | Checksum list | grave | Utilities/FileEnumerator.swift:77-122 (aucune exclusion de `ascmhl/`) ; Services/FanOutCopier.swift:809-811 ; Services/ASCMHLChain.swift:122 | Source qui a déjà un dossier `ascmhl/` (disque navette, roll déjà sauvegardé) : ce dossier est copié comme un média, à l'endroit où FilmCan écrit le sien. Les deux historiques se mélangent, la liste contient `ascmhl_chain.xml`, que FilmCan modifie ensuite. « Check data » annonce alors 1 fichier différent sur une copie saine, un maillon disparaît de la chaîne, et chaque run recopie des fichiers de liste. | Ne pas copier `ascmhl/` comme un média ; continuer l'historique ou le garder à part. | Exécuté (S11) : `mismatched 1 of 7` sur une copie saine ; chaîne finale 1, 2, 3, 5 (le 4 manque) | prouvé | corrigé sur `qt1/alphareplica-top5` 03a90ac, c4bd389, 5f172f9 | reproduit |
| ENG-10 | Réparation | grave | Services/RepairCoordinator.swift:50-57, 70, 79-81 ; Views/FailedDestRetryPanel.swift:18, 60-62 | Avec la liste « Simple (hidden) », « Retry » depuis l'autre disque échoue toujours : la réparation ne sait lire que l'ASC MHL et prend `.filmcan` pour le dossier du roll. Le bouton est pourtant proposé. Si la carte est déjà effacée, l'autre choix du panneau (« From source ») n'est plus possible. | Lire aussi la liste simple, ou ne pas proposer ce choix. | Exécuté (S15) : résultat `(".filmcan", success: false)`, aucun fichier copié. Autre cause que la ligne 69 de l'audit précédent (dossier à plat, corrigée) | prouvé | aucun | reproduit |
| VER-03 | Verdict / disque perdu | grave | Services/FanOutCopier.swift:2174, 2176, 2308, 2353, 2389-2390, 1566-1568, 303-304 | Paranoid, un seul disque (ou tous perdus ensemble) : si le disque lâche au milieu d'un gros fichier, FilmCan annonce « Source corruption detected during copy — RAM or source drive issue » et cite un fichier de la carte. La carte va bien. | Dire que le disque a été perdu ; ne pas vérifier un fichier qu'aucun disque n'a reçu. | Chemin lu en entier ; vu dans l'app selon le message du commit (smoke T21) | prouvé | corrigé sur qt1/qa-fixes-2026-12-11 1531aba | reproduit |
| VER-04 | Carte modifiée pendant la copie | grave | Services/DestWriter.swift:143-147 ; Services/FanOutCopier.swift:2046-2055, 1539-1545, 1485-1489 | Si UN fichier change de taille entre l'inventaire et sa copie (fichier encore en écriture, journal), tous les disques sont déclarés morts et tous les fichiers suivants ne sont pas copiés. | Échec de ce fichier seul, comme pour une erreur de lecture de la source ; les autres fichiers sont copiés. | Chemin lu en entier : seule l'erreur de lecture source est exemptée (`sourceReadError == nil`) | prouvé | aucun | relu |
| VER-05 | Verdict / disque perdu | grave | Services/FanOutCopier.swift:2486-2489, 2498-2502, 2518, 115-117 ; Models/DestStatus.swift:29, 41 | Un disque débranché pendant la vérification est annoncé « Verification mismatch », avec le conseil « copy the files that did not match ». Cette cause efface aussi l'erreur d'écriture réelle dans l'historique. | « Drive X was disconnected » ; « mismatch » seulement quand un hash lu diffère. | Chemin lu en entier : hash absent et hash différent donnent le même `.verify` | prouvé | corrigé sur qt1/qa-fixes-2026-12-11 040a974 + 0966f7a ; sur qt1/qa-c2-engine 2b97c3d (historique) | relu |
| VER-06 | Checksum list | grave | Services/FanOutCopier.swift:1608-1615 | Une destination en échec (fichier manquant, conflit, hash différent) reçoit quand même une génération ASC MHL complète et inscrite dans la chaîne. Rien dans la liste ne dit qu'il manque des fichiers. | Génération partielle hors chaîne, comme après un Stop. | Seul `wasCancelled` mène à `finalizeAsPartial` | prouvé | corrigé sur qt1/qa-fixes-2026-12-11 040a974 et qt1/qa-c2-engine 2b97c3d | relu |
| VER-07 | Verdict / texte | grave | Services/HistoryRecorder.swift:112-118 ; ViewModels/TransferViewModel.swift:1014 ; Services/FanOutCopier.swift:1616-1624 ; Utilities/BackupLogWriter.swift:223 ; Models/BackupReport.swift:166 ; QuickCopy/QuickCopyViews.swift:658-659 | Si la checksum list ne peut pas être fermée, FilmCan écrit « Your footage is safe and verified » même quand la destination a échoué (log, PDF) ou quand la vérification est sur Off (log, PDF, Quick Copy). | Cette phrase seulement pour une destination réussie ET vérifiée ; en Off : « copied, not verified ». | Aucun test de `success` ni de `verifyMode` sur le chemin | prouvé | échec : corrigé sur qt1/qa-fixes-2026-12-11 040a974 et qt1/qa-c2-engine 2b97c3d ; cas Off : aucun | relu |
| VER-08 | Checksum list | grave | Views/DestinationListView.swift:309-310, 464-465, 837 ; Services/FanOutCopier.swift:1307-1311, 1366 ; Services/HistoryRecorder.swift:114-117 | (a) Dans la fenêtre principale, l'avertissement « checksum list couldn't be written » ne s'affiche jamais. (b) Le remède qu'il donne, « Re-run the backup… to regenerate it », ne fait rien quand la liste existe hors chaîne : tout est déjà là, le moteur sort avant de fermer la liste et affiche « Already backed up ». | Afficher l'avertissement ; à la relance, refermer une liste complète restée hors chaîne. | Chemin lu en entier | prouvé | aucun | relu |
| VER-09 | Suppression | grave | Services/FanOutCopier.swift:2493-2503, 2297-2302 (garde présente à 2374 et 2392) | Skip + fichier identique déjà présent, donc gardé : si la relecture suivante échoue, FilmCan supprime ce fichier qu'il n'a pas écrit. | Garder tout fichier non écrit par ce run (`wroteFileThisRun`), comme pour la corruption de source. | Garde absente à ces deux endroits ; intention écrite en commentaire (2367-2368) et dans le test `test_sourceCorruption_keepsPreexistingIdenticalAdoptedFile` | prouvé | aucun (la quarantaine, bf85947 sur qt1/qa-fixes-2026-12-11 et 8625ca5 sur qt1/qa-c2-engine, renomme aussi ce fichier) | reproduit |
| VER-10 | Verify data | grave | ViewModels/TransferViewModel.swift:952-959 ; Views/Components/AlreadyBackedUpSheet.swift:58-60 | Avec la liste « Simple (hidden) », « Verify data » répond toujours « No checksum list found for this backup — nothing could be checked ». La liste existe, et le moteur vient de s'en servir pour ne rien recopier. | Lire aussi `<dest>/.filmcan/hashlists/<roll>.mhl`. | Seul `ascmhl/` est lu | prouvé | aucun | relu |
| VER-11 | Fichiers non copiés | grave | Utilities/FileEnumerator.swift:84-86 ; Services/CardSealService.swift:101-103 | Un lien symbolique dans un dossier source est sauté sans rien dire ; le run réussit et le dossier est scellé « Backed up & verified ». Jamais sur une carte caméra, possible sur un dossier de travail. | Le lister avec les éléments non copiés (même question que pour les illisibles, pas de sceau). | `continue` sans ajout à `unreadable` ; docs/architecture.md:115 dit au contraire que FilmCan « must follow symbolic links » | prouvé | aucun | relu |
| MHL-05 | Chaîne ASC MHL après un Stop | grave | Services/FanOutCopier.swift:1595-1615, 1308-1311, 1363 | Backup de plusieurs cartes, Stop pendant la 2e. La 1re, déjà complète, reçoit une liste « partielle » sans `ascmhl_chain.xml`. La relance ne copie rien pour elle, donc sa liste n'est JAMAIS fermée. L'app dit que tout est complet, mais la livraison ASC MHL est invalide pour cette carte. | Fermer la liste d'un roll complet, au Stop ou à la relance suivante. | Script S1 : après 2 relances réussies, A001 n'a toujours pas de chaîne et porte encore `filmcan:partial`. L'outil de référence lève `NoMHLChainException` dans ce cas | prouvé | aucun | reproduit |
| MHL-06 | Historique ASC MHL de la source | grave | Utilities/FileEnumerator.swift:38-46 ; Services/ASCMHLWriter.swift:30, 85 ; Services/ASCMHLChain.swift:133-146 | Copie navette → RAID d'un roll qui a son `ascmhl/`. FilmCan efface de la chaîne copiée la génération 1 d'origine et met la sienne à la place. Il liste aussi `ascmhl_chain.xml` comme un média, puis le modifie : « Check data » annonce ensuite « 1 mismatched » sur une copie saine, à chaque fois. | Continuer l'historique de la source (génération 2), sans lister les fichiers de `ascmhl/`. | Script S2 : chaîne = une seule entrée, la nôtre ; vérification : 5 fichiers, 1 faux | prouvé | corrigé sur `qt1/alphareplica-top5` 03a90ac et suite (92472e4, 785a955, d0b0dfe, 9bb0fcc) | reproduit |
| MHL-07 | Liste Simple, dossiers datés | grave | Services/SimpleMHLWriter.swift:19-24, 71-84 ; Services/FanOutCopier.swift:755-761, 1380-1392 | La liste Simple se range par nom de carte seul (`.filmcan/hashlists/A001.mhl`). Avec un dossier par jour, ou Camera et Sound de même nom, la carte du jour 2 REMPLACE la liste du jour 1. Les checksums du jour 1 sont perdus sans message. | Une liste par roll, jamais remplacée par celle d'un autre dossier. | Script S6 : après le jour 2, la liste ne contient que les fichiers du jour 2 ; ceux du jour 1 sont toujours sur le disque | prouvé | aucun | reproduit |
| MHL-08 | Liste Simple, « Check data » | grave | Utilities/HashListVerifier.swift:20-23, 43-47 ; Services/FanOutCopier.swift:1713-1714 ; Views/TransferHistoryView.swift:597 | Avec la liste Simple, « Check data » cherche les fichiers à la racine du disque et non dans le dossier de la carte. Il annonce TOUS les fichiers manquants sur une copie saine. | Chercher dans le dossier du roll. | Script S5 : 3 fichiers copiés et vérifiés → « total 3, missing 3 ». La doc (`docs/features/hash-lists.md`) promet le même comportement que l'ASC MHL. Complète VER-10, qui couvre « Verify data » | prouvé | aucun | reproduit |
| MHL-09 | « Verify data » d'une carte renommée « -2 » | grave | ViewModels/TransferViewModel.swift:333-343, 912-930 ; Services/FanOutCopier.swift:474-482, 533-581 | Une carte rangée dans « A001-2 » (car A001 était à une autre carte) est relancée. « Already backed up » s'affiche ; « Verify data » relit A001, donc L'AUTRE carte, et répond « all match ». | Relire le dossier réellement utilisé par le run (`DestResult.rollFolders` le connaît déjà). | Chemin lu en entier : `plannedRootNames` dit lui-même « before any cross-run "-N" decision » | prouvé (lu, non joué) | aucun | relu |
| MHL-12 | Noms qui ne diffèrent que par la casse | grave | Services/FanOutCopier.swift:455-472 ; Services/SourceCollisionValidator.swift:9-14 | Deux cartes « CARD » et « Card » dans un run tombent dans le même dossier. Les deux listes ont aussi le même nom de fichier pour le disque : la 2e ÉCRASE la 1re. Les checksums d'une carte sont perdus et le run dit « réussi ». Rare. | Les traiter comme un même nom (« CARD-2 »), comme pour les fichiers. | Script S15 : 2 fichiers copiés, une seule liste sur le disque, elle n'en cite qu'un | prouvé | aucun | reproduit |
| WIN-01 | Onglet movie, menu « Run Now » | grave | Views/BackupListView.swift:35-43 ; Views/BackupEditorView.swift:275-279 ; Utilities/MainWindowTarget.swift:26-29, 52 | Clic droit > « Run Now » sur un onglet NON sélectionné : l'onglet s'ouvre, mais aucune copie ne part et rien ne le dit. | La copie part (ou une question s'affiche). | Script : l'éditeur neuf reçoit l'ordre avant de connaître sa fenêtre (`hostWindow set: false`) ; la garde répond alors non. | prouvé (ordre des événements rejoué dans une maquette, pas dans l'app) | aucun | probable |
| WIN-02 | Cartes Save To, autre movie | grave | DLV:303-309, 458-463 ; Views/BackupEditor/BackupEditorView+Overview.swift:135-136 ; ViewModels/TransferViewModel+Presentation.swift:30, 53-57 | Deux movies vers le même dossier de disque : après la copie de A, l'onglet B montre sur ce disque la barre 100 % et « Complete » de A, alors que B n'a rien copié. Si B copie en même temps que A, B montre la progression et le verdict de A. Ceux de B ne sont pas affichés. | Chaque onglet montre seulement son propre run. | Lecture : aucune comparaison avec `activeConfigId` pour ces lignes ; elle existe pourtant pour le panneau Retry (DLV:691) et la barre de capacité (DLV:804). | prouvé | aucun | relu |
| WIN-03 | Stop puis Run Now, deux copies en parallèle | grave | TVM:1333-1339, 481-496, 523-528, 650-653 | Stop sur le 2e movie : le bouton redevient tout de suite « Run Now », alors que l'arrêt n'est pas fini. Un nouveau Run lance une 2e copie vers les mêmes dossiers. Quand la 1re finit, elle efface la 2e du suivi : plus de Stop, et ses questions ne s'affichent jamais (copie bloquée). | Rester sur « Stopping… » jusqu'à la vraie fin ; retirer du suivi seulement le run qui finit. | Lecture ; `finishConcurrentTransfer` retire par id de movie sans comparer le worker. | prouvé pour le suivi ; probable pour l'écriture en double (dépend de la durée de l'arrêt, voir ENG-11) | aucun | relu |
| WIN-04 | Netflix « Auto-fix & run » | grave | TVM:107-109, 481-491 ; Views/BackupEditor/BackupEditorView+Actions.swift:186-191 | Si un autre movie copie déjà, les noms corrigés sont perdus : les rolls partent avec les noms interdits. | Les noms corrigés servent aussi à une copie en parallèle. | Lecture : `startConcurrentTransfer(config:)` ne reçoit pas `rollNameFallbacks`. | prouvé | aucun | relu |
| WIN-06 | Réglages illisibles, 2e lancement | grave | Services/ConfigurationStorage.swift:228-236, 337-347, 350-354 | `configs.json` et sa copie illisibles : le 1er lancement les met de côté et dit « quit FilmCan ». Au lancement suivant, FilmCan se croit neuf : `history.json` et `presets.json`, sains, ne sont pas lus, puis sont écrasés par du vide. | Lire l'historique et les fiches même sans `configs.json`. | Lecture ; les tests existants s'arrêtent au 1er lancement. | prouvé | aucun | relu |
| WIN-08 | Camera / Sound, carte au même nom | grave | BEV:38-50, 86-91, 492-497 ; TVM:812 | Le choix Sound est gardé par chemin et jamais effacé. Une carte son « NO NAME », puis une carte caméra « NO NAME » : la caméra est rangée dans Sound, avec un numéro de roll son si la numérotation est active. L'interrupteur montre Sound, sans alerte. | Oublier le choix quand la source est retirée ou que la carte change. | Lecture : ni le retrait ni l'arrivée d'une autre carte ne touche `sourceMediaKinds`. | prouvé | aucun | relu |
| WIN-09 | Barre de capacité (défaut connu b) | grave | Views/BackupEditorView.swift:221-222, 292-294 ; Views/BackupEditor/BackupEditorView+Actions.swift:175-178 ; DLV:185-189, 804-806 | Le cas « changement de mise en page » est corrigé (DLV:183-189). Il reste : carte copiée, éjectée, remplie de nouveaux clips, remise. La taille n'est pas relue : la fenêtre dit toujours « already there », avec l'ancienne taille et l'ancien nombre de fichiers. | Relire la taille quand une carte est remontée. | Lecture : l'événement de montage passe `includePreview: false` ; `holdsBackup` compare donc l'ancienne taille à elle-même. | prouvé | aucun | relu |
| MOV-02 | Retry depuis la carte | grave | Services/HistoryRecorder.swift:78-88 ; ViewModels/TransferViewModel.swift:754-769, 1373-1399 | La réparation relit les réglages ACTUELS du movie, pas ceux du run. Un movie sans fiche (movie vierge) n'a même aucun réglage : renommage, filtres et date personnalisée sont ignorés. Les fichiers partent dans un autre dossier, et la destination passe au vert alors que le dossier du run reste incomplet. | Garder le préréglage exact du run et s'en servir pour réparer. | Chemin lu en entier | prouvé | aucun | relu |
| MOV-03 | Camera / Sound | grave | ViewModels/BackupEditorViewModel.swift:486-506 ; ViewModels/TransferViewModel.swift:809-825 ; Utilities/SourceFilterMatching.swift:5-14 ; Utilities/FilmDriveDetector.swift:156-164 | « Add sound drives by name » actif avec le mot `SOUND` : une carte caméra `SOUNDSTAGE_A` est affichée Camera, mais le run la range en Sound. Remettre Camera à la main ne change rien : ce choix est enregistré comme « pas de choix ». | Le choix de l'utilisateur gagne, et l'écran montre le type que le run utilisera. | Chemin lu : l'écran compare le nom exact, le run cherche le mot dans le nom | prouvé | aucun | relu |
| MOV-04 | Naming, `{counter}` | grave | Services/FanOutCopier.swift:601-603 ; Views/BackupEditor/Options/OrganizationEditorModel.swift:194 ; docs/features/destination-presets.md:39-48, 73 | `{counter}` vaut toujours `000`. L'aide et la doc promettent 001, 002, 003. L'aperçu montre bien `000`. Avec `{date}_{counter}`, deux cartes dans un run sont refusées (« resolve to the same destination folder »). | Un vrai compteur, ou retirer ce mot de l'aide et de la doc. | Seule valeur passée par le moteur : `counter: 0` | prouvé | aucun | relu |
| MOV-05 | Source › exemples de filtres | grave | Views/BackupEditor/Options/SourceOptionsView.swift:253, 309-310 ; Utilities/FileEnumerator.swift:210-226 | Des exemples donnés par l'aide ne marchent pas. `*/PROXIES/` et `*/Cache/` n'excluent rien. `A*/CLIPS/*.ari` (Copy-only) ne retient rien sur la carte A001, car le chemin commence APRÈS le nom de la carte. | Un motif qui finit par `/` vise tout le dossier ; exemples justes. | Script `audit/mov/main.swift` sur la fonction du code | prouvé | aucun | relu |
| MOV-11 | Onglet › Duplicate | grave | Views/BackupListView.swift:44-52 ; ViewModels/BackupEditorViewModel.swift:1027-1052, 1178-1183 ; ViewModels/TransferViewModel.swift:715-738 ; Services/ConfigurationStorage.swift:149-153 | « Duplicate » ne copie pas la fiche de réglages : les deux movies partagent la même jusqu'au prochain lancement. Changer dossiers, renommage, filtres ou date dans la copie les change aussi dans l'original, sans le dire. Supprimer l'original efface la fiche : la copie range alors les cartes à la racine du disque. | Donner sa propre fiche à la copie, comme « Same settings as ». | Chemin lu ; la séparation n'est faite qu'au chargement et à l'import (ConfigurationStorage.swift:300, 499) | prouvé | aucun | relu |
| MOV-12 | Camera / Sound, défaut connu (a) | grave | ViewModels/BackupEditorViewModel.swift:492-498 et refreshAutoDetectedCards (« if sources.contains(path) … continue ») ; QuickCopy/MediaKindGuesser.swift:14-34 ; Services/CameraCardDetector.swift (soundRecorder = « WAV files and no video ») | L'étiquette « Sound recorder card » vient de CameraCardDetector, l'interrupteur vient de MediaKindGuesser (plus de la moitié de fichiers audio) ou de rien. Carte déjà dans la liste, ajoutée par une règle de nom, ou avec beaucoup de fichiers de projet : l'étiquette dit Sound, l'interrupteur reste Camera, et le son est rangé avec les images. | Une seule détection pour l'étiquette et l'interrupteur, appliquée aussi à une carte déjà listée, sauf choix de l'utilisateur (voir MOV-03). | Lu par l'agent principal | prouvé (lecture), cas exact vu à l'écran le 2026-12 non rejoué | aucun | relu |
| SET-01 | General › Import | grave | Services/ConfigurationStorage.swift:456-477 ; Views/SettingsView.swift:680, 709-731 | Importer un export remplace sans le dire les movies déjà présents (même identifiant) : disques, cartes, dossiers, vérification reviennent à l'état du fichier. Tout est coché d'office, rien ne signale les movies déjà là, pas d'annulation. | Marquer « already here, will be replaced », ne pas les cocher d'office, ou demander confirmation. | Chemin lu en entier ; test sous le tableau | prouvé | aucun | relu |
| QCK-01 | Reprise, carte « Untitled » | grave | FormModel:94-98, 100-109 ; Session:154-159 ; Services/GenericRollNameScanner.swift:5-21 ; Models/GenericCardName.swift (nextNumberedName) | Carte au nom courant (Untitled, NO NAME, DJI, CANON…) : Stop, on ferme, puis nouvelle Quick Copy de la même carte vers le même disque. Le nom proposé passe de `Untitled_01` à `Untitled_02` : la carte est recopiée en entier dans un autre dossier. | Retrouver la carte (`roll.json`) et reprendre dans `Untitled_01`, comme promis par la doc et par l'alerte de fermeture. | Chaîne lue + script `scratchpad/qck/generic.swift` : `_01` puis `_02` | prouvé | aucun | relu |
| QCK-02 | Movie sans fiche de réglages | grave | FormModel:248-252, 367-382, 445-458, 493-507 ; Models/FilmsOnly.swift:84-86 ; Views/BackupEditor/Options/OrganizationEditorModel.swift:95-98 | Un movie vierge n'a pas de fiche tant que sa mise en page des dossiers n'est pas modifiée. Quick Copy ne lit que cette fiche : il ignore donc la vérification Paranoid, les exclusions, le renommage, la règle des doublons, « contents only » et le log réglés dans le movie. Il part en Fast, Skip, sans filtre. | Lire les réglages du movie lui-même quand il n'a pas de fiche, comme la fenêtre principale. | Chaîne lue ; la fenêtre principale a ce repli (TransferViewModel.swift:728-751), pas Quick Copy | prouvé | aucun | relu |
| QCK-03 | Jour de tournage | grave | FormModel:190-191 ; ViewModels/TransferViewModel.swift:780-787 ; ViewModels/BackupEditorViewModel.swift:601-607 | Avec le jour automatique, le jour courant est gardé hors du movie. Quick Copy remplit « Shoot day » avec la valeur de départ : au 3e jour, la fenêtre principale dit Day03, Quick Copy range la carte dans Day01. | Pré-remplir avec le même calcul que la fenêtre principale (`effectiveShootDay`). | Seuls `BackupEditorViewModel` et `TransferViewModel` lisent `currentDay` | prouvé | aucun | relu |
| QCK-04 | Blocage « Not enough space » | grave | Session:288-299 ; FormModel:597-606 ; Views:477 ; moteur : Services/FanOutCopier.swift:1247-1253, 1329-1348 | Run est bloqué si la carte ENTIÈRE dépasse la place libre, même si presque tout est déjà sur le disque. Reprise après Stop impossible ; carte déjà sauvegardée, nouvelle fenêtre : bloquée au lieu de « Already backed up ». Les fichiers exclus par le movie comptent aussi. Aucun moyen de passer outre. | Ne compter que ce qui manque, ou laisser décider le moteur, qui le fait déjà. La fenêtre principale avertit et laisse continuer. | Chaîne lue des deux côtés | prouvé | aucun (les correctifs d'espace des branches ne touchent pas Quick Copy) | relu |
| QCK-05 | Disque du movie absent à l'ouverture | grave | Utilities/FilmDriveDetector.swift:27 ; Session:62-63, 171-180 ; FormModel:520-533 | Movie avec 2 disques de sauvegarde, un seul branché : le second n'est pas listé et rien ne le dit. La copie part sur un seul disque. L'avertissement orange n'existe que si le disque a disparu APRÈS l'ouverture. | Lister le disque manquant « Not connected », avec la ligne orange, comme le dit la doc. | Le chemin absent est filtré avant d'arriver au formulaire, donc `missingDestinations` est vide | prouvé | aucun | relu |
| HIS-01 | Catalog | grave (agent : bloquant) | Models/MediaCatalog.swift:52-54, 118-142 ; Services/MediaCatalogStore.swift:104-123 | Une carte vérifiée sur A et B reçoit de nouveaux clips, puis est recopiée sur A seul. Le Catalog garde la copie B « vérifiée » et affiche « 2× ✓ » vert, alors que les nouveaux clips sont sur un seul disque. Même résultat pour deux dossiers différents de même nom pris sur le même disque source. | Une copie ne compte que pour les fichiers qu'elle a prouvés. Le roll redevient « 1 drive only » tant que B n'a pas tout. | Script : `safe(drives: 2)` dans les deux cas ; la recherche du nouveau clip répond « A, B » | prouvé | aucun | relu |
| HIS-02 | Catalog | grave (agent : bloquant) | Services/MediaCatalogStore.swift:162-166 ; Services/FanOutCopier.swift:912-935 ; à comparer à Services/CardSealService.swift:99-104 | Des éléments de la carte sont illisibles et l'utilisateur continue sans eux : le Catalog marque quand même la copie « vérifiée » et affiche « 2× ✓ ». Le sceau, lui, refuse ce cas. | Comme le sceau : jamais « vérifié » quand `ignoredUnreadable` n'est pas vide pour cette carte. | Chemin lu en entier | prouvé | aucun | relu |
| HIS-04 | History › Check data | grave | Views/TransferHistoryView.swift:597-617, 829-837 ; Utilities/HashListVerifier.swift:40-54 ; Services/FanOutCopier.swift:1692-1697 | Sur une destination ÉCHOUÉE ou arrêtée, « Check data » ne relit que les fichiers présents dans la liste. Il annonce « Verified 49 file(s). All files match. » et la croix rouge du disque devient une coche verte, alors que des fichiers manquent. | Dire que la copie est incomplète et garder la croix rouge tant que le résultat enregistré est un échec. | Chemin lu en entier | prouvé | aucun | relu |
| HIS-05 | History › Check data | grave | Views/TransferHistoryView.swift:613-616, 653-660, 1172-1180 | « Check data for A » affiche « Checked: A, B » : tous les disques du run qui ont une liste sont cités, même ceux qui n'ont pas été relus. B est aussi noté comme portant la sauvegarde dans la fenêtre principale. | Ne citer et ne marquer que le disque relu ; B va dans « Not checked ». | Chemin lu en entier | prouvé | aucun | relu |
| HIS-06 | History › Check data | grave | Services/FanOutCopier.swift:118 ; ViewModels/TransferViewModel.swift:1020 ; Models/TransferHistoryEntry.swift:228 ; Views/TransferHistoryView.swift:919-922 | Un run de plusieurs cartes écrit une liste par carte, mais History n'en garde qu'une. « Check data » ne relit que la première carte et annonce « All files match » pour le disque. | Garder toutes les listes (`mhlPaths`) et toutes les relire, ou dire quelle carte a été relue. | Chemin lu en entier | prouvé | aucun | relu |
| HIS-07 | Catalog / avant copie | grave | Models/MediaCatalog.swift:184 ; Utilities/EarlierCopyWarning.swift:18-25 | Après un run échoué ou arrêté, l'alerte d'avant copie dit que la carte est « already copied as “Y” on B », alors que B ne contient qu'une partie des fichiers. | Seules les copies vérifiées comptent (décision du propriétaire du 2026-12-11, dans le commit). | Script : le message sort avec une copie `verified: false` | prouvé | corrigé sur `qt1/qa-fixes-2026-12-11` 682d6d6 | relu |
| HIS-08 | History | grave | ViewModels/TransferViewModel.swift:353-365 ; App/FilmCanApp.swift:253-257 | Un run coupé par un plantage, une coupure de courant ou « Stop and Quit » ne laisse aucune trace dans History ni dans le Catalog. La dernière ligne visible reste le succès précédent. | Une ligne « interrompu » au prochain lancement. | L'écriture n'a lieu qu'à la fin du run ; aucun journal dans `main` | prouvé (plantage) ; probable (« Stop and Quit » : l'app sort sans attendre la fin du run) | corrigé sur `qt1/qa-fixes-2026-12-11` 5c73470 | relu |
| HIS-09 | Catalog / History | grave | ViewModels/TransferViewModel.swift:328-343, 1361-1425 | Après un « Retry » réussi, le Catalog reste à « 1 drive only » et History reste « FAILED ». Relancer ne corrige rien : tout est déjà là, donc rien n'est enregistré. Même blocage pour un 1er run en Verification Off relancé en Fast, ou un roll retiré par « Forget ». | Enregistrer la réparation, et mettre le Catalog à jour aussi quand rien n'a été copié. | Chemin lu en entier ; `MediaCatalogStore.record` n'a qu'un appelant (:362) | prouvé | aucun (4f01296 ne touche que la carte et le disque à l'écran) | relu |
| HIS-10 | Logs | grave | Utilities/BackupLogWriter.swift:83-104, 244-246 ; Utilities/LogFileNamer.swift:48 ; Utilities/LogFolderNamer.swift:50 ; Views/BackupEditor/Options/LogsOptionsView.swift:103 | Un log en remplace un autre sans prévenir dans trois cas : dossier de logs commun avec 2 disques (même nom à la seconde près) ; nom avec `{counter}`, annoncé « 001, 002, 003… » mais toujours 001 ; « Custom date in names » activé (`{datetime}` figé). Le log d'un disque échoué peut disparaître sous celui du disque réussi. | Ne jamais remplacer un log existant : ajouter un numéro. | Script : `run_001.log` deux fois ; même nom pour A et B | prouvé | aucun | relu |
| HIS-11 | History › New Movie from These Settings | grave | Views/TransferHistoryView.swift:1207-1229 ; Models/EngineOptions.swift:18 ; Models/TransferHistoryEntry.swift:78-95 | Le nouveau movie perd le mode de vérification (Paranoid devient Fast sans le dire), les dossiers et le renommage, les étiquettes Camera/Sound et le type de liste. La copie part dans une autre arborescence, moins vérifiée. | Reprendre ces réglages (`runContext` en contient déjà une partie) ou dire ce qui n'est pas repris. | Chemin lu en entier | prouvé | aucun | relu |
| PDF-01 | Verdict du PDF | grave (agent : bloquant) | Models/BackupReport.swift:149-151, 165-166 ; ViewModels/TransferViewModel.swift:1005-1028 ; Services/FanOutCopier.swift:912-935 | Des éléments de la carte sont illisibles et l'utilisateur continue sans eux : le PDF affiche « Verified ✓ » en vert et ne dit pas qu'il en manque. Le log dit « SUCCESS » sans réserve. | Jamais « Verified ✓ » dans ce cas ; lister les éléments non copiés dans le PDF et le log. | Exécuté (P1) : dossier illisible ignoré → « Verified ✓ — 1 verified this run ». Même famille : HIS-02, NOT-10, QCK-16 | prouvé | aucun | relu |
| PDF-02 | Contenu du PDF | grave | Services/FanOutCopier.swift:71-74 (documenté Models/DestResult.swift, `rollFolders`) ; Models/BackupReport.swift:134-141 ; ViewModels/TransferViewModel.swift:386 | Une carte dont tous les fichiers étaient déjà là, ou dont aucun n'a pu être écrit, est absente du PDF, sans mention. Un disque déjà à jour (ou en échec dès le premier fichier) n'a aucun PDF. | Lister toutes les cartes du run, avec « already there » ou « not copied ». | Exécuté (P2) : A001 déjà là + B001 copiée → le PDF ne montre que B001, « Verified ✓ » | prouvé | aucun | relu |
| PDF-03 | Nom du roll | grave | Models/BackupReport.swift:142 ; à comparer à Services/MediaCatalogStore.swift:146 | Le PDF titre chaque roll avec le nom de la CARTE, pas avec le nom donné au roll. Deux cartes « Untitled » rangées dans A001 et A002 donnent deux sections « Untitled ». Le dossier réel n'est écrit nulle part. | Le nom du dossier du roll, comme le Catalog et le rapport recréé. | Exécuté (P3) : titres « Untitled » et « Untitled », dossiers A001 et A002 | prouvé | aucun | relu |
| PDF-04 | Liste « Simple (hidden) » | grave | Models/BackupReport.swift:197, 239-244 ; Services/ReportRecreation.swift:60-67 | Avec la liste Simple, chaque fichier vérifié est marqué « Copied, not verified: Not in the checksum list », et l'en-tête dit « Not everything is verified ». Les deux sont faux. | Dire « Verified this run », sans checksum si l'on ne veut pas citer cette liste. La doc annonce seulement des checksums vides. | Exécuté (P4) : run Paranoid réussi, 1 fichier prouvé par le moteur → « 1 copied, not verified » | prouvé | aucun | relu |
| PDF-05 | Archive sur le Mac | grave | Services/ReportArchive.swift:93-98, 123-133, 147-150 | Deux destinations sur le même volume (`RAID/A` et `RAID/B`), ou deux disques de même nom, partagent un seul dossier d'archive. Le log a le même nom à la seconde près : le 2e PDF et sa liste REMPLACENT ceux du 1er. | Un dossier par destination, ou un numéro ; ne jamais remplacer le rapport d'une autre destination. | Exécuté (P7) : 2 PDF écrits, 1 seul dans l'archive. Disques homonymes : même code, non exécuté. Avec un dossier de logs commun, les PDF d'origine s'écrasent aussi (même cause que HIS-10) | prouvé | aucun | relu |
| PDF-06 | En-tête, texte coupé | grave | Services/BackupReportWriter.swift:150, 242-245 ; Models/BackupReport.swift:101-119, 172-185 | La ligne de statut tient sur une ligne et est coupée AU MILIEU. Rapport recréé : « Files wer…in the list, 1 checksum list could not be read » ; « 3 missing, 2 changed size » a disparu. L'avertissement est coupé de la même façon. | Passer à la ligne, ne jamais couper un compte de problèmes. | Exécuté (P8, `rec.pdf`, `mixed.pdf`). La couleur rouge et la liste des manquants restent ; le compte « changed size » n'est écrit nulle part ailleurs en résumé | prouvé | avertissement : corrigé sur qt1/alphareplica-top5 7997745 ; statut : aucun | relu |
| NOT-01 | Message téléphone / webhook | grave | ViewModels/TransferViewModel.swift:13 ; Services/NotificationSummaryBuilder.swift:71-73, 86, 94 | Deux disques, SSD_A réussit, SSD_B échoue. Le message de SSD_A dit : « A001's backup to "SSD_A" and "SSD_B" for Film : Done. » puis « No backup failed. » C'est faux. | Le titre ne nomme que le disque concerné ; pas de phrase sur l'ensemble du run. | Script A, modèles par défaut | prouvé | aucun | relu |
| NOT-02 | Question en attente | grave | ViewModels/TransferViewModel.swift:683-704, 237-264 | Doublon, fichiers illisibles ou identité de roll : la copie attend une réponse sans bannière, son, rebond du Dock, téléphone ni webhook. En copie séquentielle, la question peut arriver des heures après Run. | Prévenir sur les canaux actifs qu'une réponse est attendue. | Chemin lu ; aucun `requestUserAttention`/`NSSound` dans Sources | prouvé | aucun | relu |
| NOT-03 | Nom du disque dans les messages | grave | Services/NotificationSummaryBuilder.swift:56, 16 ; Services/NotificationDispatcher.swift:59, 106 | Destinations `/Volumes/SSD_A/Rushes` et `/Volumes/SSD_B/Rushes` : les messages disent « Rushes » pour les deux. On ne sait pas quel disque a échoué. | Nommer le disque (et le dossier si besoin). | Script A | prouvé | aucun | relu |
| NOT-04 | Webhook | grave | Services/WebhookService.swift:187-190, 203-207 ; Views/SettingsView.swift:430-463 | URL en `http://` hors localhost (ex. serveur du réseau local), refus 4xx, délai dépassé : rien n'arrive et aucun écran ne le dit. Pas de bouton de test. L'écran n'annonce pas la règle https. | Avertir sous le champ, bouton « Send a Test » comme pour ntfy, dernier échec visible. | Lu ; `test_webhook_validatesHttpsOnly` confirme le refus | prouvé | aucun | relu |
| NOT-05 | Doc webhook | grave | docs/features/push-notifications.md, section Webhook ; Services/NotificationDispatcher.swift:142-146 | La doc annonce Discord et Slack. FilmCan envoie `title`/`message`/`fields`, sans `text` (Slack) ni `content`/`embeds` (Discord) : message refusé, sans trace visible (NOT-04). | Retirer Slack et Discord de la doc, ou envoyer leur format. | Payload lu ; docs Slack (`no_text`) et Discord (au moins un de content, embeds, components, file, poll). Non envoyé. | probable (refus lu dans leurs docs, pas essayé) | aucun | probable |
| NOT-06 | Jeton ntfy / en-têtes webhook après mise à jour | grave | Services/NotificationDispatcher.swift:72, 90, 124, 138 ; ViewModels/TransferViewModel.swift:366, 398 | Après une mise à jour, si Settings n'a pas été ouvert, le trousseau est lu pour la première fois à la FIN de la copie. La fenêtre macOS bloque l'envoi et la fin du run jusqu'à une réponse. | Lire le jeton au lancement ou au clic Run ; ne jamais faire dépendre la fin du run d'une fenêtre. | Chemin lu + mesures de docs/release.md | probable (blocage déduit, pas rejoué) | aucun | probable |
| EJC-01 | Bandeau NE PAS DÉBRANCHER | grave | Models/DestProgress.swift:18 ; Views/Components/ExFATBanner.swift:8 ; Views/DestinationListView.swift:67 | Le bandeau ne s'affiche jamais. Les docs le promettent (docs/features/multi-destination.md:49, netflix-ingest.md:110, troubleshooting.md:89, smoke-qa-checklist.md:156 et 271), avec un texte « DO NOT UNPLUG » absent du code. Quick Copy n'a pas de bandeau du tout. | Bandeau visible pendant la copie et la vérification sur un disque externe ou exFAT ; même texte dans les docs. | `requiresFullFsync` vaut `false` par défaut et aucune ligne ne le met à `true` | prouvé | corrigé sur qt1/qa-fixes-2026-12-11 a398b24 et qt1/qa-c2-engine df208dc ; renommé `DriveFlushBanner` et checklist corrigée par d2488ad (fenêtre principale seulement, rien pour Quick Copy) | relu |
| EJC-02 | Bail / rapport PDF | grave | ViewModels/TransferViewModel.swift:385-393, bail rendu par le `defer` de 142 ; App/FilmCanApp.swift:237-244 ; QuickCopy/QuickCopyCoordinator.swift:145-158 | Le PDF est fabriqué sur la destination APRÈS la notification de fin, une fois le bail rendu. Disque retiré ou app quittée à ce moment : pas de PDF, pas de copie sur le Mac, aucun message. | Garder le bail et la garde de Quit jusqu'à la fin du rapport. | Chemin lu en entier | prouvé | corrigé sur qt1/alphareplica-top5 a679312 (`ReportJobs`, test `ReportJobsTests`) | relu |
| EJC-03 | Avertissement à l'éjection | grave | Views/SourceListView.swift:171-172, 561-571 ; Utilities/VolumesInUse.swift:120-122 ; Utilities/DriveEjector.swift:50, 60 ; QuickCopy/QuickCopyViews.swift:272 | L'avertissement « This card isn't backed up and verified » ne regarde qu'UN dossier : la première source du disque (fenêtre principale) ou la ligne cliquée (Quick Copy). L'éjection, elle, emporte tout le disque. Premier dossier scellé, deuxième jamais copié : aucun avertissement. | Contrôler toutes les sources listées sur ce disque, et avertir si une seule n'est pas scellée. | Chemin lu en entier | prouvé | aucun | relu |
| EJC-04 | Stop (trouvé en lisant le bail, zone fenêtre principale) | grave | ViewModels/TransferViewModel.swift:1328-1331, 1305-1317, 1282-1284 ; Views/BackupEditor/BackupEditorView+Options.swift:410 | Deux movies copient en même temps. Stop sur celui lancé en premier arrête aussi la copie de l'autre. | Stop n'arrête que le movie affiché. L'arrêt de tout est réservé à Quit. | `cancelAll(for:)` appelle le `cancelAll()` de l'app entière quand le movie est le run principal | prouvé | aucun : `cancelAll(for:)` appelle encore l'arrêt global sur les 4 branches (8ff48a6 et 59dd68e changent l'attente de fin, pas ce point) | relu |
| EJC-10 | Fin annoncée / cache du disque | grave | Services/DestWriter.swift:194-220 ; Services/ASCMHLWriter.swift:153 ; Services/ASCMHLChain.swift:146 ; Services/CardSealService.swift:44 ; docs/architecture.md:100 | `F_FULLFSYNC` est fait sur chaque fichier AVANT son renommage. Rien ne force ensuite sur le disque les derniers renommages, la checksum list et le sceau. Débranché sans éjecter juste après « done », un disque peut garder le dernier clip sous son nom temporaire, ou perdre la liste. La doc promet « Drive cache flushed before claiming success ». | Un seul `F_FULLFSYNC` par disque après la dernière écriture, ou une doc qui dit d'éjecter d'abord. | Recherche de tous les flush du code. Étape supposée : le temps que macOS garde ces écritures en mémoire. La correction touche Fast | probable | aucun | probable |

### Gêne (103)

| ID | zone | gravité | fichier:ligne | ce qui se passe | ce qui devrait se passer | preuve | confiance | branche | vérif |
|---|---|---|---|---|---|---|---|---|---|
| ENG-11 | Stop | gêne | Services/FanOutCopier.swift:1247-1261, 1117, 1141, 1179, 2719-2769 | Stop n'interrompt pas une relecture. (a) « Re-verify on resume » relit toute la carte avant de copier : Stop attend la fin, et le run peut finir en « succès ». (b) Pendant la vérification, Stop attend la fin du fichier en cours. | Tester Stop entre deux blocs de lecture. | Exécuté (S18) : même durée avec et sans Stop, `success=true`. (b) lu | prouvé | (b) corrigé par « Stop Now » sur 59dd68e / 2dd9407 ; (a) aucun | agent seul |
| ENG-12 | Stop / copie disque après disque | gêne | ViewModels/TransferViewModel.swift:237-238, 295 | « Stop Backups » pendant le premier disque sort de la boucle : les disques en attente n'ont aucun résultat, ni sur leur carte (reste à « Preparing… ») ni dans History. | Les marquer « arrêté avant le départ ». | Boucle lue ; l'affichage bloqué vient du message du commit, pas revu à l'écran | probable | corrigé sur `qt1/qa-fixes-2026-12-11` 8ff48a6 | agent seul |
| ENG-13 | Copie | gêne | Services/DestWriter.swift:68-102, 193-228 (aucune pose de date dans `Sources`) | Les copies portent la date du jour, pas celle du tournage. Le tri par date (Finder, montage) est perdu ; la date de modification ne reste que dans la liste ASC MHL. | Reprendre les dates de la source. | Exécuté (S16) : source du 2020-09-13, copie datée du 2026-12-22 (création et modification) | prouvé | corrigé sur `qt1/alphareplica-top5` a96bd48 | agent seul |
| ENG-14 | Reprise / checksum list | gêne | Services/FanOutCopier.swift:747-762 | Passer de « ASC MHL » à « Simple » sur un film déjà copié : la nouvelle liste est écrite mais jamais relue, car l'ancienne passe avant. Les clips ajoutés depuis sont redemandés à chaque run. | Lire les deux listes. | Exécuté (S15) : le 3e run redemande `C2.MOV`, déjà copié et vérifié | prouvé | aucun | agent seul |
| ENG-15 | Marqueur Spotlight | gêne | ViewModels/TransferViewModel.swift:203-209 ; Utilities/FileEnumerator.swift:37-44 ; Services/PreviewCalculator.swift:77-84 ; Models/DefaultExcludes.swift:4-11 | Au départ d'un run, FilmCan pose `.metadata_never_index` à la racine de la carte, puis le copie comme un clip. Une carte de 6 clips donne « 7 files » dans le log et le webhook, et une entrée de 0 octet dans la checksum list. | Le marqueur est ignoré partout, comme `.filmcan`. | Essai dans l'app de test le 2026-12-23 : carte virtuelle de 6 clips, « Files: 7 transferred », `.metadata_never_index` dans la liste ASC MHL et sur les deux disques. | prouvé | aucun | reproduit dans l'app |
| VER-12 | Check data | gêne (agent : grave) | Utilities/HashListVerifier.swift:51, 59-60 | Une liste qui contient des entrées md5, xxh64 ou C4 d'un autre outil (FilmCan les conserve) : « Check data » les compare à un xxh128 et annonce « N mismatched » sur des fichiers intacts. Cas rare. | Ne pas compter ces entrées comme fausses : « not checked (other algorithm) ». | L'algorithme lu (ASCMHLReader.swift:109-113) est perdu à la conversion ; FilmCan le garde ailleurs (ASCMHLWriter.swift:141-148) | prouvé | aucun | agent seul |
| VER-13 | Sceau | gêne | ViewModels/TransferViewModel.swift:557-559 ; Utilities/VolumesInUse.swift:120-126 | Carte SD verrouillée : le sceau ne peut pas être écrit et seul le journal de debug le dit. À l'éjection : « FilmCan hasn't verified a complete backup of this card », ce qui est faux. | Dire que le sceau n'a pas pu être écrit (carte en lecture seule). | Chemin lu | prouvé | aucun | agent seul |
| VER-14 | Sceau | gêne | Services/CardSealService.swift:68-83 (tolérance présente dans Models/CardFingerprint.swift:56-76) | Après un changement d'heure ou de fuseau, une carte FAT32/exFAT scellée affiche « N files changed since backup » pour tous ses fichiers. | Accepter un même décalage d'heures entières pour toute la carte, comme le Catalog. | Comparaison exacte ; étape supposée : le décalage des dates par macOS, affirmé dans CLAUDE.md, non testé | probable | aucun | agent seul |
| VER-15 | Sceau / réparation | gêne | ViewModels/TransferViewModel.swift:1361-1425, seul appel du sceau à 285 | Après une réparation réussie du disque en échec, la carte n'est jamais scellée : l'éjection dit « isn't backed up and verified ». Il faut relancer le run. | Sceller si la réparation complète la preuve. | Aucun appel dans la réparation | prouvé | aucun | agent seul |
| VER-16 | Webhook | gêne | ViewModels/TransferViewModel.swift:1021 ; Services/CustomCopierService.swift:142 ; Services/NotificationDispatcher.swift:112 | En Fast (mode par défaut), le webhook envoie `wasVerified: false` alors que chaque fichier a été relu et comparé. Aucun écran ne lit cette valeur. | `true` pour Fast et Paranoid. | Chemin lu ; seul lecteur : le webhook. Doublon de HIS-20 | prouvé | corrigé sur qt1/qa-fixes-2026-12-11 d44f7e3 | agent seul |
| VER-17 | Check data | gêne | Utilities/Hashing.swift:10-17 | « Check data » et « Verify data » n'évitent pas le cache : un fichier lu peu avant par une autre app peut être contrôlé en mémoire, pas sur le disque. Le moteur, lui, l'évite. | Poser `F_NOCACHE` avant la lecture. | Aucun `F_NOCACHE` dans la fonction ; étape supposée : le fichier est encore en cache au moment du contrôle | probable | aucun | agent seul |
| VER-18 | Docs | gêne | docs/features/copy-engines.md:46-47, 55 (fr 164-165, 173 ; de 281-282, 290 ; es 399-400, 408) ; docs/features/hash-lists.md:50-51 (fr 145 ; de 239 ; es 333) | La doc dit : Fast « no re-read » ; Off « no hashing » ; saut si le fichier est dans la liste de CHAQUE destination ; pas d'entrée de liste en Off. Tout est faux. | Fast relit chaque destination ; Off calcule un hash et l'écrit dans la liste ; le saut se décide disque par disque. | FanOutCopier.swift:2407-2427, 1882 et 1713, 1122-1189 | prouvé | aucun | agent seul |
| MHL-10 | Temps d'écriture de la liste | gêne | Models/Constants.swift:18 ; Services/ASCMHLWriter.swift:69, 109-153 ; Services/SimpleMHLWriter.swift:45 ; Services/FanOutCopier.swift:1696-1716 | La liste ENTIÈRE est réécrite tous les 5 fichiers, dans la file de vérification. Le coût explose sur les suites d'images (ARRIRAW `.ari`, CinemaDNG) : 10 000 images ≈ 2 min et 2,4 Go écrits par disque ; 50 000 ≈ 47 min et 59 Go par disque. | Espacer les sauvegardes de la liste (temps ou taille), pas un nombre fixe de fichiers. | Script W8 : une écriture = 114 ms à 10 000 entrées, 570 ms à 50 000 ; total calculé, pas chronométré. Script S19, moteur complet : 1 000 fichiers 1,8 s, 2 000 fichiers 6,5 s. Le commentaire :1706-1712 croit le problème réglé | prouvé (coût par écriture) ; probable (durée totale) | aucun | agent seul |
| MHL-11 | Deux runs vers le même dossier | gêne | Services/ASCMHLWriter.swift:30-32 ; Services/ASCMHLChain.swift:133-134 | Deux copies en même temps dans un dossier partagé (« contents only » ou fichier seul, par exemple Quick Copy et la fenêtre principale) prennent le même numéro. Une des deux listes sort de la chaîne, et la génération suivante oublie ses fichiers. | Choisir le numéro au moment de fermer la liste, ou refuser le 2e run. | Script S13 (moteur). Côté app, aucune garde vue : `VolumesInUse` ne sert qu'à l'éjection | prouvé (moteur) ; probable (accès depuis l'app) | aucun | agent seul |
| MHL-13 | Source nommée `ascmhl` + fichier seul | gêne | Services/FanOutCopier.swift:1218-1229 | Un dossier source nommé `ascmhl` choisi à côté d'un clip seul arrive dans le dossier où FilmCan tient ses listes. Le `ascmhl_chain.xml` copié est remplacé ou renommé. | Refuser avant toute écriture. | Script S14 | prouvé | corrigé sur `qt1/qa-fixes-2026-12-11` 3546b82 | agent seul |
| MHL-14 | Liste d'un run Off | gêne | Services/ASCMHLWriter.swift:122-150 ; Services/FanOutCopier.swift:1713-1720 | La liste d'un run Verification Off est identique à celle d'un run vérifié. Un labo ne peut pas savoir que rien n'a été relu ; seul un fichier caché de FilmCan le dit. | Une mention dans la liste. | Script S18 | prouvé | corrigé sur `qt1/qa-fixes-2026-12-11` 2dc77f5 | agent seul |
| WIN-10 | Schéma source → disques | gêne | Views/BackupEditor/BackupEditorView+Overview.swift:168-176, 379-402 ; Views/TransferHistoryView.swift:613-616 | Le schéma et la barre se contredisent. Après une copie, la barre dit « already there » et le schéma « to copy ». Après « Check data », le schéma garde « déjà là » même si les sources ou les dossiers changent. | La même règle aux deux endroits. | Lecture : le schéma n'utilise ni `holdsBackup` ni le contrôle des dossiers. | prouvé | en partie sur qa-fixes e398bd9 (compte ce que le Catalog montre sur le disque ; le cas « Check data » reste) | agent seul |
| WIN-11 | Alerte « Not enough space » avant Run | gêne | Views/BackupEditor/BackupEditorView+Actions.swift:194-203 ; Utilities/DestinationSpaceCheck.swift:49-52 | Reprise sur un disque presque plein : l'alerte compte la carte entière, même si presque tout est déjà copié. « Continue » reste possible. Équivalent de QCK-04, sans blocage. | Compter seulement ce qui manque. | Lecture : besoin = `previewInfo.totalBytes` × nombre de dossiers. | prouvé | corrigé sur qa-fixes d4d3407, 0ee2b60, cef77b0, 1b9cc59 ; en partie sur qa-c2 3cb4ca9, 5d01eaa | agent seul |
| WIN-12 | « Already backed up », copie en parallèle | gêne | TVM:328-343, 498-529 ; Views/BackupEditorView.swift:171 | Un 2e movie déjà complet est lancé pendant une autre copie : il finit sans fenêtre, sans ligne d'historique, sans message. | La même fenêtre que pour un run seul. | Lecture : `alreadyBackedUp` est posé sur le worker ; la feuille lit le modèle principal. | prouvé | aucun | agent seul |
| WIN-13 | Feuille « Netflix naming issues » | gêne | Views/Sheets/NetflixValidationSheet.swift:35 ; Views/BackupEditor/BackupEditorView+Actions.swift:11-17 | Le texte dit que Auto-fix renomme les dossiers source sur le disque. C'est faux : la carte n'est pas touchée. L'utilisateur peut refuser par peur. | Dire que seul le nom à l'arrivée change. | Lecture. | prouvé | aucun | agent seul |
| WIN-14 | Onglet movie, « Show Logs in Finder » | gêne | Views/BackupListView.swift:360-371 ; Models/OrganizationPreset.swift:145 | Movie Netflix : le dossier de logs est « Reports », un chemin relatif. Le menu l'ouvre tel quel, donc rien ne s'ouvre. Rien non plus si les logs sont coupés ; le menu n'est pas grisé. | Ouvrir le vrai dossier, sinon griser le menu. | Lecture : l'écriture des logs passe par la destination (BackupLogWriter.swift:26-33), pas ce menu. | prouvé | aucun | agent seul |
| MOV-06 | Copie disque après disque | gêne | ViewModels/TransferViewModel.swift:237-264 ; Services/FanOutCopier.swift:939 | Chaque disque prend l'heure de début de sa propre passe. Si minuit passe entre deux disques, `{date}` donne deux dossiers différents ; avec `{time}` ou `{datetime}`, c'est à chaque run. Les disques ne sont plus rangés pareil. | Une seule date pour tout le run. | Chemin lu | prouvé | aucun | agent seul |
| MOV-07 | Noms avec accents | gêne | Utilities/OrganizationTemplate.swift:177-183, 235-243, 251-263, 284-297 | Dans les dossiers, chaque lettre accentuée devient `_` : « Amélie » donne `Am_lie`, « Été » donne `t`. Un nom sans lettre latine disparaît : le dossier du movie n'est pas créé. L'aperçu montre le vrai résultat. | Garder les lettres accentuées, ou les remplacer par la lettre simple. | Script `audit/mov/main.swift` | prouvé | aucun | agent seul |
| MOV-08 | « Files to copy » | gêne | Views/BackupEditor/BackupEditorView+Overview.swift:270-282 ; Services/PreviewCalculator.swift:19-40 ; BackupEditorView+Actions.swift:194-203 | Taille, nombre de fichiers et alerte d'espace comptent toute la carte, même les fichiers exclus par les filtres. Fausse alerte « Not enough space » possible (on peut continuer). Même famille que QCK-04. | Compter ce qui sera copié. | Aucun filtre n'est passé au calcul | prouvé | aucun | agent seul |
| MOV-09 | New movie › Same settings as | gêne | Models/FilmPresetOwnership.swift:155-181 ; Models/FilmsOnly.swift:104-116, 178-191 ; Views/Components/NewMovieChoice.swift:44 | « Custom date in names » est copiée avec sa date. Le nouveau movie range ses cartes à la date de l'ancien tournage. Pareil par un fichier `.filmcan-movie`. Une ligne en haut du movie le montre. | Repartir sans date personnalisée, comme pour le jour et l'épisode. | Champs remis à zéro relus un à un | prouvé | aucun | agent seul |
| MOV-10 | Réglages illisibles au démarrage | gêne | Services/ConfigurationStorage.swift:257-274, 336-355 ; ViewModels/TransferViewModel.swift:715-738 | Rare. Si `presets.json` et sa copie sont illisibles, l'alerte n'existe qu'au premier lancement. Au suivant, plus aucun message : dossiers, noms et filtres des movies sont vides et une copie part à la racine du disque. | Garder l'alerte, ou reprendre la copie de ces réglages déjà présente dans chaque movie. | Chemin lu | prouvé | aucun | agent seul |
| SET-02 | Toute la fenêtre, Mac en mode clair | gêne | Views/SettingsView.swift:91-93, 469, 486, 837 ; Views/FilmCanTheme.swift:16, 53-58 ; QuickCopy/QuickCopyCoordinator.swift:92 | Seul Quick Copy force le sombre. Mac en mode clair : les Réglages sont clairs, mais les raccourcis (page Shortcuts) et les titres « Title » / « Text » (Notifications) gardent la couleur de texte presque blanche. Contraste d'environ 1,1:1 : illisibles. | Fenêtre toujours sombre (choix du propriétaire, HIG-COL-04), comme Quick Copy. | Aucun autre `NSAppearance`, `colorScheme` ni `NSRequiresAquaSystemAppearance` dans Sources ; contraste de `#F4F2EE` sur blanc calculé : 1,12. À confirmer par une capture en mode clair. | probable (rendu non vu) | aucun | agent seul |
| SET-03 | Notifications, trousseau | gêne | Views/SettingsView.swift:94-104, 323-325 ; Services/KeychainStore.swift:10-41 ; Services/NotificationDispatcher.swift:124, 138 | Le résultat de l'enregistrement est ignoré, et une lecture refusée rend un champ vide, comme si rien n'avait été saisi. Si l'enregistrement échoue, « Send a Test » marche (il utilise le champ), mais l'envoi réel lit le trousseau et part sans jeton. | Dire sous le champ que le trousseau a refusé ; distinguer « vide » et « refusé ». | Code lu : `set` rend un Bool jamais lu, `get` rend `nil` pour toute erreur. Test : magasin injectable dont `set` échoue. | prouvé pour l'absence de message ; échec réel du trousseau non provoqué | aucun | agent seul |
| SET-04 | General › PDF reports | gêne | Services/ReportArchive.swift:116-121, 144-150 ; Views/Settings/ReportArchiveSettingsSection.swift:15-29, 50-57 | Dossier choisi sur un disque débranché : aucune copie des rapports n'est faite et rien ne le dit (journal seulement). L'écran montre le chemin comme valide. Si le dossier parent manque aussi, « Show in Finder » n'a rien à ouvrir. | Dire « folder not found » dans les Réglages et signaler la copie manquée. | Script `set_archive.swift` : créer un dossier sous un `/Volumes/X` absent échoue (permission) ; résultat de `archive` ignoré (ViewModels/TransferViewModel.swift:390) | prouvé | aucun | agent seul |
| SET-05 | General › Backups to keep in History | gêne | Services/ConfigurationStorage.swift:503-507, 487-491 ; Views/SettingsView.swift:612-624 | La limite est commune à tous les movies, l'écran ne le dit pas : un movie très actif efface l'historique d'un autre. Un import aussi. Baisser le nombre n'efface rien tout de suite : la coupe se fait sans question au backup suivant. Voir aussi QCK-18. | Écrire « for all movies together », et prévenir combien d'entrées partiront. | Lu : `prefix(retentionLimit)` sur la liste globale. Test : `retentionLimit: 2`, une entrée de B puis deux de A, B n'a plus rien. | prouvé | aucun | agent seul |
| SET-06 | General › Export | gêne | Services/ConfigurationStorage.swift:104-111, 414-419 ; Services/RollNumberer.swift:86-91 ; Views/SettingsView.swift:638 | « All movies and their history » n'emporte ni les numéros de rolls déjà donnés (`roll-numbering.json`), ni le Catalog. Sur un nouveau Mac, la numérotation d'un movie repart à son premier numéro et le Catalog est vide, sans avertissement. | Les exporter, ou dire qu'ils ne le sont pas. | Lu : quatre champs dans l'export, aucun ne vient de `RollNumberingStore` ni de `MediaCatalogStore` | prouvé | aucun | agent seul |
| SET-07 | Recognition › Roll names it remembers | gêne | Views/RecognitionSettingsView.swift:39-43, 118-121 ; Models/BackupConfiguration.swift (`genericRollNames`) ; docs/features/source-selection.md:59 | Les noms donnés aux cartes génériques (`Untitled_01`) sont mémorisés dans le movie, mais absents de cette page. Elle peut dire « None yet » alors qu'un nom est retenu. | Les lister aussi, ou dire où les changer. | Lu : la page ne lit que `RollNumberingStore.allStates` | prouvé | aucun | agent seul |
| SET-08 | Notifications › Custom headers | gêne | Services/SecretsMigration.swift:53-60, 44 | Très rare. Installation ancienne avec un « webhook secret » ET des en-têtes : l'ancien secret reste au trousseau. Si l'utilisateur vide les en-têtes, le secret revient dans `Authorization` au lancement suivant et repart vers le webhook. | Des en-têtes vidés restent vides ; supprimer l'ancien secret. | Lu : la garde ne teste que « en-têtes vides ». Test : `webhookSecret` = X, `webhookHeaders` = "", appeler `moveWebhookSecretIntoHeaders`, les en-têtes contiennent X. | prouvé | aucun | agent seul |
| SET-09 | Appearance › ARRI | gêne | Views/FilmCanTheme.swift:11, 150-155, 62-67 | Avec le thème ARRI (`#015CA5`), le texte noir des boutons principaux est à 3,1:1, et l'accent employé comme texte sur une carte à 2,1:1. Sous le seuil de 4,5:1 que le code vise ailleurs (lignes 88-96). | Texte clair sur accent foncé, et une nuance lisible pour le texte. | Contrastes calculés | prouvé | aucun | agent seul |
| QCK-06 | « N MB to copy » après copie (défaut connu b) | gêne | Models/FolderTreeBuilder.swift:127-130 ; Models/MainScreenSummary.swift:103-105 ; Session:303-307, 45 | Cas de base corrigé par `3eb9058`. Il reste deux cas : (a) « contents only » : la ligne « contents of X » est toujours marquée nouvelle, donc `holdsBackup` rend toujours faux ; (b) nouvelle fenêtre : le souvenir de la copie ne vit que dans la fenêtre. Sur un disque presque plein, Run est alors bloqué (QCK-04). | (a) ne pas compter la ligne `.contents` ; (b) s'appuyer sur ce que le disque contient. | Chaîne lue | prouvé | aucun | agent seul |
| QCK-07 | Changement de movie | gêne | Session:62-69, 339 ; FormModel:174-177, 208-213 | Les disques du movie A sont mémorisés comme « dernières destinations ». À la fenêtre suivante ils comptent comme choisis par l'utilisateur : passer au movie B les laisse dans Save To, et les rushes de B partent aussi sur les disques de A. Visible dans la liste, mais contraire à la règle écrite. | Ne mémoriser que les disques ajoutés à la main, ou rattacher au movie ceux qui lui appartiennent. | `addNewlyOffered` n'inscrit pas un disque déjà listé dans `filmAddedDestinations` | prouvé | aucun | agent seul |
| QCK-08 | Réglages du movie non repris, sans le dire | gêne | FormModel:393, 461-464, 482-514 ; ViewModels/BackupEditorViewModel.swift:255-258, 1027-1052 ; Models/OrganizationPreset.swift:58 | Même avec une fiche, Quick Copy ignore : la liste « Simple » (la puce dit toujours ASC MHL, car le choix n'est jamais écrit dans la fiche), la numérotation des rolls, la date personnalisée, « Re-verify on resume », « Force re-copy » et « un disque après l'autre ». | Reprendre ces réglages, ou dire dans la fenêtre lesquels ne s'appliquent pas. | `updateSelectedPresetFromCurrent` n'écrit pas `hashListStyle` ; aucun autre écrivain. Date ignorée : voulu par `test_runPreset_storedUseCustomDateIgnoredWithoutPickedDate`, mais non affiché | prouvé | aucun | agent seul |
| QCK-09 | Nom de projet avec espace | gêne | FormModel:147-161, 488-489 ; Utilities/OrganizationTemplate.swift:284-298 | Projet « Docu Truc » : la fenêtre principale écrit `…_Docu Truc_…`, Quick Copy `…_Docu_Truc_…`. Deux dossiers pour le même jour, et une carte déjà copiée par l'un est recopiée par l'autre. | Même nettoyage pour un même movie. | Espace autorisé d'un côté, remplacé de l'autre | prouvé | aucun | agent seul |
| QCK-10 | « Edit in FilmCan » | gêne | Session:60, 64 (seules affectations) ; Coordinator:208-216 | Le bouton ouvre la fenêtre principale sur le movie affiché là-bas, pas sur celui choisi ici. Et les changements faits n'arrivent jamais dans la fenêtre Quick Copy ouverte : puces et copie gardent les anciens réglages. | Sélectionner le bon movie et relire les réglages au retour ou à Run. | Aucune écoute du stockage dans `Session` | prouvé | aucun | agent seul |
| QCK-11 | « Shoot day (optional) » | gêne | FormModel:581, 561 ; Views:430 ; docs/features/quick-copy.md:34, 38 | Le champ et la doc disent « facultatif », mais Run reste bloqué : « Fill in Shoot day to continue. » | Choisir : facultatif, ou obligatoire partout. | `test_blockers` et `test_blocker_dayOnlyWhenTheLayoutUsesIt` fixent le blocage | prouvé | aucun | agent seul |
| QCK-12 | « Show in Finder » | gêne | FormModel:683-691 ; Views:699-711 ; Services/FanOutCopier.swift:554-579 | Sans mise en page, si `A001` existe déjà pour une autre carte, le moteur écrit dans `A001-2`. « Show in Finder » montre `A001`, donc l'AUTRE carte. Le nom réel n'apparaît nulle part dans la fenêtre. | Utiliser le dossier rendu par le résultat (`rollFolders`). | Chemin recalculé depuis le formulaire, jamais lu dans le résultat | prouvé | aucun | agent seul |
| QCK-13 | Copie qui passe minuit | gêne | Session:78-80 ; Views:619, 708 ; Services/FanOutCopier.swift:939 | La date de l'aperçu change à minuit même pendant la copie. Les liens de dossier montrent la date du lendemain, qui n'existe pas ; « Show in Finder » ouvre le haut du disque. La copie elle-même est bien rangée. | Garder la date du départ jusqu'à « Back to settings ». | `form.today = day` sans contrôle de la phase | prouvé | aucun | agent seul |
| QCK-14 | ⌘Q pendant « Finalizing… » | gêne | Session:190-197 ; Coordinator:39 ; App/FilmCanApp.swift:237-244 | Dès que tous les résultats sont là, la copie ne compte plus comme en cours. ⌘Q quitte alors sans question, avant la fin du sceau, du log, de History et du Catalog. Fenêtre de temps courte, plus longue si le trousseau attend (NOT-06). | Le contrôle de Quit doit regarder `phase == .running`, comme le fait déjà `reap()` (Coordinator:146-148). | Ordre lu : résultats (TransferViewModel.swift:272), puis sceau (284), log (347), historique (354) | prouvé | aucun | agent seul |
| QCK-15 | Deux destinations sur le même disque | gêne | FormModel:597-606 ; ViewModels/TransferViewModel.swift:216-225 | Chaque dossier est comparé seul à la place libre. Place pour une copie mais pas deux : rien n'avertit. Le moteur copie l'un après l'autre ; le second échoue seulement à la fin du premier. Pas de perte. | Additionner par disque, comme `DestinationSpaceCheck`. | Chaîne lue ; passes séparées, donc `spaceShortfall` ne voit qu'un dossier à la fois | prouvé | aucun | agent seul |
| QCK-16 | Fichiers illisibles ignorés | gêne | Views:648-660 ; ViewModels/TransferViewModel.swift:1005-1028 | L'utilisateur continue sans les fichiers illisibles : la carte finale dit « Copied and verified », en vert, sans rappeler qu'il en manque. Même famille que HIS-02 et NOT-10. | Dire « N items could not be read and were not copied ». | Seul avertissement transmis : liste non fermée | prouvé | aucun | agent seul |
| QCK-17 | Camera / Sound d'une carte ouverte depuis le Finder | gêne | FormModel:74-83, 214-218 ; MediaKindGuesser.swift:12-32 | Le type vient du seul comptage des fichiers. Le choix déjà fait pour cette carte dans le movie (`sourceMediaKinds`) ou dans Recognition (`CardRoleOverrides`) est ignoré, alors qu'il est suivi si le movie ajoute la carte lui-même. | Appliquer d'abord les choix enregistrés. | La carte déjà listée est sautée par `overlapsItem` | prouvé | aucun | agent seul |
| QCK-18 | Historique sans movie | gêne | Services/ConfigurationStorage.swift:503-507 ; Views/TransferHistoryView.swift:389 | La limite (200 par défaut) est commune. Une Quick Copy sans movie prend une place sans jamais être affichée, et pousse dehors de vraies entrées des movies. | Limite par movie, ou ne pas compter ces entrées. | Chaîne lue | prouvé | aucun | agent seul |
| QCK-19 | Lancement dans les 10 s | gêne | Coordinator:53-58, 208-209 | L'utilisateur ouvre lui-même la fenêtre principale juste après le démarrage, puis lance une Quick Copy avant 10 s : la fenêtre principale est cachée et FilmCan quitte à la fin. | Une app prise en main ne doit plus être traitée comme lancée pour Quick Copy. | Le drapeau remis à faux peut repasser à vrai | prouvé | corrigé sur qt1/alphareplica-top5 f56e991, 1524f4f | agent seul |
| HIS-12 | History | gêne | ViewModels/TransferViewModel.swift:1180-1197, 270 | Quand le moteur refuse de partir (B plein ou non inscriptible), l'échec est rangé sous le premier disque, A. B n'apparaît pas. | L'erreur sous le disque en cause, « Not started » pour les autres. | Chemin lu en entier | prouvé | corrigé sur `qt1/qa-fixes-2026-12-11` a398b24 (complété par 5f14378) et `qt1/qa-c2-engine` df208dc | agent seul |
| HIS-13 | Retry | gêne | Views/DestinationListView.swift:722-729 ; Services/CustomCopierService.swift:74 | En copie disque après disque, chaque passe a sa propre heure : le panneau ne voit que le dernier disque, donc aucun bouton « Retry ». | Regrouper toutes les passes du run. | Chemin lu en entier. Contournement : Run Now reprend. | prouvé | corrigé sur `qt1/qa-fixes-2026-12-11` 5f14378 et `qt1/qa-c2-engine` d527e78 | agent seul |
| HIS-14 | History | gêne | Views/TransferHistoryView.swift:6, 118-121, 441-462 (menus : 283-305) | La vue par défaut (« List view ») n'a ni date, ni menu : Check data, Open report, New Movie et Delete Entry n'existent qu'en décochant la case. | Date et même menu dans les deux vues. | Lu | prouvé | aucun | agent seul |
| HIS-15 | History (bulle d'aide) | gêne | Services/HistoryRecorder.swift:58-62 ; Models/TransferResultSummary.swift:62-63 | « N already there » = fichiers visibles de la carte moins fichiers copiés : les fichiers exclus par un filtre ou illisibles sont donc annoncés « déjà là ». | Utiliser `filesSkipped` du moteur. | Chemin lu en entier | prouvé | aucun | agent seul |
| HIS-16 | Logs | gêne | ViewModels/TransferViewModel.swift:1017 ; Utilities/BackupLogWriter.swift:231 | Le log d'un run arrêté dit « Bytes: 5 GB of 5 GB » : le total est la quantité copiée. | Le total prévu. | Lu | prouvé | corrigé sur `qt1/qa-fixes-2026-12-11` a398b24 et `qt1/qa-c2-engine` df208dc | agent seul |
| HIS-17 | Retry | gêne | Services/RepairCoordinator.swift:27-45 | Une réparation depuis l'autre disque laisse les fichiers temporaires `.filmcan-*` du run interrompu (323 Mo relevés le 2026-12-11). | Les nettoyer, comme le fait un run normal. | Lu ; mesure citée dans le commit | prouvé | corrigé sur `qt1/qa-fixes-2026-12-11` e0b52f7 | agent seul |
| HIS-18 | Catalog | gêne | Views/CatalogView.swift:107-108 ; Models/MediaCatalog.swift:223-226 | Le bandeau orange dit « on one drive only » aussi pour des rolls présents sur 2 disques mais copiés en Verification Off. | Compter à part les rolls « Not verified ». | Lu | prouvé | aucun | agent seul |
| HIS-19 | History / DestResult | gêne | ViewModels/TransferViewModel.swift:1020 ; Services/FanOutCopier.swift:2090, 2106 ; Views/DestResultRow.swift:40-41 | Une destination dont aucun fichier n'a passé la vérification garde le chemin d'une liste jamais écrite, affiché « Checksum list: … ». | Pas de chemin si le fichier n'existe pas. | Lu | prouvé | corrigé sur `qt1/qa-fixes-2026-12-11` 6ba5f0a | agent seul |
| HIS-20 | Webhook | gêne | ViewModels/TransferViewModel.swift:1021 ; Services/NotificationDispatcher.swift:112 | Le webhook envoie `wasVerified: false` pour une copie Fast réussie, que le Catalog et le sceau comptent comme vérifiée. | Vrai dès que la vérification n'est pas Off. | Lu | prouvé | corrigé sur `qt1/qa-fixes-2026-12-11` d44f7e3 | agent seul |
| PDF-07 | Rapport d'un run en échec | gêne | Models/BackupReport.swift:157-168, 183 ; Services/FanOutCopier.swift:2299-2300, 2496-2502 | Le PDF dit « Failed » sans la raison (`errorMessage` n'est pas repris) ni la liste des fichiers manquants. Un fichier effacé après une vérification ratée est simplement absent. Un Stop est aussi annoncé « Failed ». | Raison de l'échec, « N of M files », et « Stopped » pour un Stop. | Exécuté (P5) : raison connue du moteur, absente du statut ; reste lu | prouvé | aucun | agent seul |
| PDF-08 | Rapport recréé, Verification Off | gêne | Services/ReportRecreation.swift:95-133 ; à comparer à Models/BackupReport.swift:199, 230-231 | Un roll copié avec Verification Off : le rapport d'origine refuse le checksum et écrit « never checked ». Le rapport recréé montre le checksum sans cette réserve. | Même règle dans les deux (lire `UnverifiedLedger`). | Lu : aucun usage de `UnverifiedLedger` dans ReportRecreation | prouvé | corrigé sur qt1/alphareplica-top5 (diff de `ReportRecreation.swift`) | agent seul |
| PDF-09 | Échec d'écriture du PDF | gêne | ViewModels/TransferViewModel.swift:385-393 ; Services/BackupReportWriter.swift:428-431 ; Services/ReportArchive.swift:118-120, 134-137 | PDF impossible à écrire, ou copie sur le Mac refusée (accès à Documents refusé, dossier choisi absent) : seul le journal de debug le dit. | Une ligne dans History ou Settings. | Lu. Le Catalog, lui, affiche l'échec (CatalogView.swift:237) | prouvé | aucun | agent seul |
| PDF-10 | Disque plein | gêne | Services/BackupReportWriter.swift:329-330, 421-427 | Si l'écriture est coupée (disque plein), le dessin ne signale rien. Le PDF tronqué est mis en place, remplace l'ancien et part dans l'archive comme un succès. | Rouvrir le fichier avant de le mettre en place. | Exécuté (T3) : écriture limitée à 20 000 octets → aucune erreur, fichier illisible. Limite de taille utilisée à la place d'un vrai disque plein | probable (vrai disque plein non testé) | aucun | agent seul |
| PDF-11 | Garde de 10 s | gêne | Services/BackupReportWriter.swift:23-34 | La garde attend quand même la fin de la lecture bloquée. Un clip ou un disque qui ne répond plus bloque le rapport ; dans le Catalog, « Creating the report for… » reste affiché et les entrées restent grisées. | Rendre la main après 10 s. | Exécuté (T1) : travail de 25 s sourd à l'annulation → retour après 26 s. Supposé : AVFoundation ne s'annule pas sur une lecture bloquée | probable | aucun : même fonction sur qt1/alphareplica-top5 | agent seul |
| PDF-12 | Suites d'images (CinemaDNG, `.ari`) | gêne | Models/BackupReport.swift:40-45 ; Services/BackupReportWriter.swift:392-421 | Chaque image a sa vignette et sa ligne de 76 points, toutes gardées en mémoire. | Une ligne par dossier d'images. | Exécuté (T2) avec des JPEG : 1500 images → 167 pages, +380 Mo. Par calcul, 30 000 images : environ 3 300 pages et 7 Go | probable (30 000 images extrapolées) | `.ari`/`.arx` : corrigé sur qt1/alphareplica-top5 a679312 ; DNG : aucun | agent seul |
| PDF-13 | Log coupé, « Open report » | gêne | Views/TransferHistoryView.swift:908 (`reportButtons`) ; Services/BackupReportWriter.swift:345-358 | « Create log file » coupé : le PDF existe, mais History n'a jamais « Open report ». La doc promet l'entrée « when the PDF exists ». | Enregistrer le chemin du PDF dans l'historique. | Lu : `guard let log = r.logFilePath`. Complète HIS-14 | prouvé | aucun | agent seul |
| PDF-14 | Camera / Sound | gêne | Models/BackupReport.swift:144 ; ViewModels/TransferViewModel.swift:282, 365, 381-390, 809-825 | Une carte son reconnue seulement au lancement est rangée en Sound, mais le PDF écrit « Camera ». | Utiliser les types réels du run, comme le Catalog (:365). | Lu : le rapport reçoit `activeConfig`, pas `effectiveKinds` | prouvé | aucun | agent seul |
| PDF-15 | Archive, liste Simple | gêne | Services/ReportArchive.swift:78-85 | Roll renommé + liste Simple : la liste est cherchée sous le nom de la carte, donc jamais copiée sur le Mac. | Chercher sous le nom du roll. | Exécuté (P4) : `B007.mhl` sur le disque, archive vide | prouvé | aucun | agent seul |
| PDF-16 | Statut par fichier | gêne | Models/BackupReport.swift:137, 243-244 | Deux cartes ont un clip de même chemin (`C1.mov`) : celui de la carte reprise est dit « Verified this run » alors qu'il vient d'un backup précédent. | Suivre les fichiers copiés par carte. | Exécuté (P6) : 3 « verified this run » pour 2 copiés | prouvé | aucun | agent seul |
| NOT-07 | Interrupteur « Include full file paths » | gêne (agent : grave) | Views/SettingsView.swift:453-455 ; Services/NotificationDispatcher.swift:12, 107, 142-146 | Activé, il ne change rien : lu seulement en v2, qu'aucun écran n'active. Désactivé (« file names only »), un échec envoie quand même le chemin complet de la source. | L'interrupteur agit en v1, et le masquage couvre le texte d'erreur. | Lu ; `webhookTemplateFormatVersion` vaut 1, aucun écran ne l'écrit | prouvé | aucun | agent seul |
| NOT-08 | Run de plusieurs cartes | gêne | ViewModels/TransferViewModel.swift:367, 373 ; Services/NotificationSummaryBuilder.swift:85 | Seule la première carte est nommée, avec les octets et fichiers de toutes. `{sources}` (« Quoted list of sources ») n'en contient qu'une. | Lister toutes les cartes. | Lu + script A | prouvé | aucun | agent seul |
| NOT-09 | Échec avant copie ou corruption source, copie parallèle | gêne | ViewModels/TransferViewModel.swift:270, 1179-1197 | Un seul message pour N disques ; il nomme le premier même si la cause est le deuxième : « failed to back up to SSD_A … Not enough space on "SSD_B" ». | Un message par disque, ou un message pour le run. | Lu | prouvé | aucun | agent seul |
| NOT-10 | Succès avec réserve | gêne | Services/NotificationSummaryBuilder.swift:71-73 | Verification Off, fichiers illisibles ignorés, liste de contrôle non écrite (`warningMessage`) : même texte « Done. No backup failed. » qu'une copie vérifiée. | Une ligne qui dit la réserve. | Lu + script A (`warningMessage` jamais lu) | prouvé | aucun (l'état de la carte seulement : alphareplica-top5 353e2f1) | agent seul |
| NOT-11 | Tout déjà en place | gêne | ViewModels/TransferViewModel.swift:328-344 | Aucune notification sur aucun canal, même après un long re-contrôle. L'utilisateur absent ne sait pas que c'est fini. | Envoyer « already in place », texte qui existe déjà. | Lu | prouvé | aucun | agent seul |
| NOT-12 | Quick Copy, quitter automatique | gêne | QuickCopy/QuickCopyCoordinator.swift:118-119, 145-157 ; QuickCopy/QuickCopySession.swift:197 | Fenêtre fermée pendant « Finalizing… » ou par Stop : FilmCan quitte dès que l'envoi est lancé, sans l'attendre. Message téléphone/webhook perdu. | Attendre les envois (délai borné) avant de quitter. | Script B : sortie à 0 ms = 0/10 reçus, 5 ms = 9/10, 20 ms = 10/10, en http local ; https distant demande plus de temps | probable (délai réel de l'app non mesuré) | aucun | agent seul |
| NOT-13 | Format du webhook | gêne | Services/NotificationSummaryBuilder.swift:89-101 ; Services/NotificationDispatcher.swift:145 ; README.md:33 | Les clés envoyées sont `"{movie}"`, `"{source}"`… ; la doc montre `"movie"`, `"source"`. README annonce des webhooks agrégés (v2) qu'aucun écran n'active. | Clés comme dans la doc ; v2 accessible ou retirée du README. | Script A (JSON imprimé) | prouvé | aucun | agent seul |
| NOT-14 | Permission macOS refusée | gêne | Services/NotificationService.swift:92-93 ; Views/SettingsView.swift:340-349 | Interrupteurs actifs, « Send a Test » ne fait rien et ne dit rien. | Dire que macOS bloque, avec un lien vers Réglages Système. | Lu ; aucune vue ne lit l'autorisation | prouvé | aucun | agent seul |
| NOT-15 | Envoi ntfy après une copie | gêne | Services/WebhookService.swift:158, 168-182 ; Services/NotificationDispatcher.swift:125-131 | Hors ligne, 401/403 (jeton perdu), 429 : un seul essai de 15 s, échec écrit seulement dans le journal système. | Un réessai et une trace visible (Settings ou History). La doc prévient seulement du serveur hors ligne. | Lu (`completion` non fourni) | prouvé | aucun | agent seul |
| NOT-16 | Chiffres du message | gêne | ViewModels/TransferViewModel.swift:841-851, 1017 | Reprise : `{files}` compte aussi les fichiers déjà là, `{bytes}` seulement ceux copiés. Échec : les octets sont ceux copiés, ou ceux de la première carte entière si rien n'a été copié. | Une seule base pour les deux chiffres. | Lu | prouvé | aucun | agent seul |
| NOT-17 | Refus à la question « fichiers illisibles » | gêne | Services/FanOutCopier.swift:914 ; Services/NotificationSummaryBuilder.swift:53 | Message « Failed. … (Swift.CancellationError error 1.) » au lieu d'une annulation. | « Cancelled by user. » | Lu + script A | prouvé | aucun | agent seul |
| NOT-18 | Stop Backups en copie séquentielle | gêne | ViewModels/TransferViewModel.swift:238 | Les disques en attente n'ont ni résultat ni message. | Un résultat « Cancelled » par disque. | Lu | prouvé | corrigé sur qt1/qa-fixes-2026-12-11 8ff48a6 | agent seul |
| NOT-19 | Confidentialité | gêne | docs/privacy.md, « What FilmCan Sends Off-Device » ; Info.plist:43-50 ; docs/architecture.md:4 | La doc dit : rien ne sort sauf ntfy/webhook activés, contenu défini par le modèle. Or la recherche de mise à jour est active d'office (toutes les 24 h, filmcan.eu), le mode QR passe par ntfy.sh, et le webhook ajoute `fields` quel que soit le modèle. | Dire ces trois points. | Lu ; requête Sparkle non observée | prouvé | aucun | agent seul |
| NOT-20 | Secret dans le journal | gêne | Services/WebhookService.swift:188 ; Utilities/DebugLog.swift:26 | Une URL de webhook refusée est écrite en entier, en clair, dans le journal macOS ; elle peut contenir un secret. ntfy est déjà masqué (ligne 152). | Utiliser `logSafe`. | Lu | prouvé | aucun | agent seul |
| EJC-05 | Bail, veille, Quit hors d'un run | gêne | ViewModels/TransferViewModel.swift:1361-1397, 899-901 ; Views/TransferHistoryView.swift:596-597 ; Views/CatalogView.swift:230-231 ; App/FilmCanApp.swift:237-244 ; Services/FanOutCopier.swift:887 | Réparation d'un disque, « Verify data », « Check data », rapport recréé et PDF ne prennent aucun bail. Sauf la réparation depuis la carte, ils n'empêchent pas non plus la veille : une relecture d'une heure s'arrête quand le Mac s'endort. ⌘Q pendant une réparation quitte sans demander. Run Now reste actif pendant une réparation, et son nettoyage peut supprimer le fichier temporaire de la réparation. | Même bail, même anti-veille et même question à Quit que pour un run. | Un seul `VolumesInUse.acquire` (TransferViewModel.swift:140) et un seul `PowerAssertion.acquire` (FanOutCopier.swift:887) dans le code ; `SiblingDestSource.swift:67` n'enregistre pas son temporaire auprès d'`OrphanCleaner` | prouvé | aucun (le PDF seul est couvert par a679312) | agent seul |
| EJC-06 | Éjection dans l'app | gêne | Utilities/DriveEjector.swift:50, 60 ; Utilities/VolumesInUse.swift:117 | Éjecter une partition démonte aussi toutes les autres partitions du même disque, sans le dire. Le contrôle « en cours d'utilisation » ne regarde que la partition cliquée. | Nommer les autres volumes et demander, comme le Finder ; bouton gris si l'un d'eux est utilisé. | `kDADiskUnmountOptionWhole` sur le disque entier. Étape non testée : ce qui reste monté si une seule partition refuse | prouvé (démontage du tout), probable (démontage à moitié) | aucun | agent seul |
| EJC-07 | Badge du sceau | gêne | Views/SourceListView.swift:614-616 | Le badge est lu une seule fois par chemin. Après un run réussi, « Backed up & verified » n'apparaît pas. Pire, « 12 files changed since backup » reste affiché alors que la carte vient d'être scellée, jusqu'au changement d'onglet ou au rebranchement. | Relire le sceau à la fin du run. | `.task(id: sourcePath)`. Le rafraîchissement des disques remplace les données sans vider le cache (BackupEditorView+Actions.swift:165-184 ; `invalidate` n'est appelé nulle part), donc la ligne n'est pas reconstruite. À confirmer à l'écran | probable | aucun | agent seul |
| EJC-08 | Alerte d'éjection | gêne | Utilities/VolumesInUse.swift:129 ; Views/Components/EjectButton.swift:20 | Une copie tourne sur d'autres disques et l'utilisateur éjecte une carte non scellée. Tant que l'alerte « Eject anyway? » est ouverte, tout le travail du fil principal attend. Les barres des autres copies se figent ; un run qui se termine ne scelle pas, n'écrit pas l'historique, ne prévient pas, et une copie séquentielle ne passe pas au disque suivant. | Alerte en feuille (`beginSheetModal`), sans bloquer. | Script /private/tmp/claude-501/s/584246802259/scratchpad/audit/ejc_modal.swift : boucle imbriquée ouverte depuis une tâche `@MainActor` → l'autre tâche `@MainActor` n'a tourné qu'à la fermeture, 2,0 s plus tard ; depuis un événement normal, elle tourne tout de suite. Fait avec `RunLoop.run`, pas avec une vraie `NSAlert` | probable | aucun | agent seul |
| EJC-09 | Volume réseau | gêne | Views/Components/EjectButton.swift:16 ; Utilities/DriveEjector.swift:48-54 | Un NAS monté dans /Volumes montre l'icône d'éjection, mais elle échoue toujours : « Couldn't identify the drive for this path. » | Démonter le partage, ou ne pas montrer l'icône. | Script /private/tmp/claude-501/s/584246802259/scratchpad/audit/ejc_probe2.swift : pour un volume marqué réseau (autofs), `DADiskCopyWholeDisk` rend nil, donc `.diskLookupFailed`. Pas de partage SMB branché pour le confirmer | probable | aucun | agent seul |
| DOC-01 | Aide dans l'app, « Re-verify on resume » | gêne | Sources/Views/BackupEditor/Options/BasicOptionsView.swift:225-226 ; Sources/Services/FanOutCopier.swift:1114-1119, 1169-1173 | Le sous-titre dit « Re-reads files already backed up before skipping them ». Seule la CARTE est relue. La copie déjà sur le disque n'est contrôlée que par sa taille. La phrase est ambiguë : on peut croire ses copies recontrôlées. Le détail (i) dit bien « source ». L'option est absente de docs/features/options.md. | Dire « Re-reads the card, not the drives », ou relire aussi les copies. | Code relu : la branche compare le hash de la source à la liste ; la destination n'est relue que si le registre `unverified.json` la cite (:1174-1185) | prouvé | aucun | agent seul |
| DOC-02 | Publication | gêne | docs/release.md:175-183 ; FilmCan/scripts/package_release.sh:110-112, 151-153 ; website/main.js:14-26 | Suivre la liste donne une mise à jour cassée. (a) Étape 7 : elle publie `FilmCan.dmg`, alors que l'appcast et le bouton du site pointent sur `FilmCan-<version>-universal.dmg` : lien mort. (b) Le script modifie `website/version.json` et `website/appcast.xml` APRÈS le push de l'étape 3 ; aucune étape ne dit de les committer. (c) Ligne 10 « self-contained » : il faut l'outil Sparkle `sign_update` et sa clé (script:125-134) et deux rsync Homebrew (project.yml:85-92), sinon arrêt. | Publier le DMG versionné, puis committer et pousser les deux fichiers du site une fois la release en ligne. | Script, site et doc relus. La 1.5.0 a été faite correctement (commit 42b6763) : c'est la doc qui manque | prouvé | aucun | agent seul |
| DOC-04 | Ce que FilmCan écrit sur la carte | gêne | docs/architecture.md:64 ; Sources/Utilities/NetflixNameValidator.swift:38-39 ; docs/privacy.md:21-22 | Les docs techniques disent que FilmCan n'écrit sur la carte que `.filmcan/seal.json`. Il y laisse aussi `.metadata_never_index`, par défaut. Aucune doc utilisateur ne parle de ces deux fichiers, ni du badge « Backed up & verified ». Seule une ligne de Réglages › General cite le second. | Dire les deux fichiers, à quoi ils servent, comment couper le second. | TransferViewModel.swift:205-209 (sources + destinations) ; SpotlightIndexing.swift:16-18 (actif sans réglage) ; grep des docs : 0 résultat | prouvé | aucun | agent seul |
| DOC-05 | Manque de place | gêne | docs/features/safe-checks.md:22 ; docs/reference/transfer-errors.md:33-34 ; Sources/Views/BackupEditor/BackupEditorView+Actions.swift:221-227 | Doc : « Low disk space (you can still continue) ». App : la copie « may fail or be incomplete on these drives ». Si un seul disque est vraiment trop petit, « Continue Anyway » arrête tout le run avant la première copie, même pour les bons disques (copie en parallèle). | Dire : décocher le disque trop petit, sinon rien n'est copié. | FanOutCopier.swift:1342-1348 (erreur levée pour le run entier) ; QuickCopyFormModel.swift:595 le dit aussi | prouvé | aucun | agent seul |
| DOC-06 | History, « resume » | gêne | Sources/Views/QuickTourView.swift:325 ; docs/features/transfer-history.md:11 ; docs/features/index.md:19 | La visite et la doc disent qu'History « lets you resume stopped backups » : aucun bouton ne le fait. La doc ajoute qu'effacer l'historique fait perdre la reprise : faux, elle lit la liste sur le disque. | Renvoyer à Run Now ; retirer la fausse limite. | `resumeBackup` (TransferHistoryView.swift:1195) n'est appelé nulle part ; `clearHistory` (ConfigurationStorage.swift:512-520) ne touche que l'historique ; reprise : FanOutCopier.swift:1122-1127 | prouvé | aucun | agent seul |
| DOC-07 | Smart Date | gêne | docs/faq.md:51 ; docs/features/index.md:9 ; docs/features/destination-presets.md:93 ; website-src/i18n/en.json:58 (de/es :58, fr :53) | Promet un « custom day boundary » pour les tournages après minuit. Il n'existe pas : le seul réglage est une date fixe, « Custom date in names », à changer à la main. | Décrire la date fixe et rappeler de l'éteindre. | NamingOptionsSection.swift:151-172 ; aucun réglage d'heure de bascule dans Sources | prouvé | aucun | agent seul |
| DOC-08 | Emplacement de la checksum list | gêne | docs/troubleshooting.md:84 (185, 286, 387) ; docs/features/copy-engines.md:29-30 (148, 265, 383) ; docs/smoke-qa-checklist.md:262 | Envoie chercher la liste dans `<disque>/.filmcan/hashlists/`. Par défaut elle est dans `<roll>/ascmhl/`. L'utilisateur conclut qu'elle manque. | Donner les deux lieux, selon « Checksum list format ». | docs/features/hash-lists.md:58-70 et HashListStyle.swift:5-8 | prouvé | aucun | agent seul |
| DOC-09 | Fast et Off mal décrits (suite de VER-18) | gêne | README.md:22 ; docs/faq.md:35 ; docs/quickstart.md:51 ; website-src/i18n/en.json:85 ; docs/smoke-qa-checklist.md:169 ; docs/qa.md:17 ; BasicOptionsView.swift:28, 30 | README, FAQ et site : Fast ne contrôle que le hash « during the copy ». Il relit chaque disque. L'aide d'Off, la ligne 16 de la checklist et qa.md disent « no hashing », « no MHL written » : la liste est écrite. La ligne 16 ne peut donc pas passer. Même famille : saut « every destination » dans docs/faq.md:38, docs/features/stop.md:19, site faq.a4. | Mêmes phrases que le menu : « re-reads drives ». Off : liste écrite, jamais contrôlée. | VER-18 ; FanOutCopier.swift:1700-1716 (écriture dans tous les modes) ; saut par disque :1121-1189 | prouvé | ligne 16 corrigée sur `qt1/qa-fixes-2026-12-11` b569dfc ; le reste : aucun | agent seul |
| DOC-10 | Désinstaller | gêne | docs/installation.md:44-47 | « Optional, remove settings » : `rm -rf …/FilmCan` efface aussi l'historique et le Catalog, donc la mémoire de quel disque contient quel roll. | Le dire avant la commande. | docs/architecture.md:64 ; docs/features/catalog.md:15 | prouvé | aucun | agent seul |
| DOC-11 | Mots et fonctions disparus | gêne | voir « Détail DOC-11 » | Les docs citent des boutons, menus et options qui n'existent plus. | Reprendre les mots de l'écran. | Chaque ligne comparée au code | prouvé | aucun | agent seul |
| DOC-12 | Messages d'erreur | gêne | docs/reference/transfer-errors.md:40-66 | La page dit lister les messages « based on the app code ». La plupart des messages de copie n'existent plus (`Copy failed: …`, `Cannot read source file`, `Verification failed for <N> files`, `Hash list could not be written`…). Chercher son message n'y donne rien. Les vrais (« Source read failed… », « Source corruption detected… », « Not enough space on… ») manquent. | Refaire la liste depuis le code. | Recherche de chaque texte dans Sources : 0 résultat ; vrais textes FanOutCopier.swift:298-321 | prouvé | aucun | agent seul |
| DOC-13 | Fonctions non décrites | gêne | docs/features/ ; README.md | Rien pour l'utilisateur sur : sceau de carte et badge, éjection et son refus pendant une copie, démo « Try with made-up cards », conseil de vitesse, plusieurs fenêtres, « Check for Updates… ». docs/installation.md:35-37 ne connaît que le DMG à la main. | Une courte page ou ligne par fonction. | grep des docs utilisateur et du site : 0 résultat | prouvé | aucun | agent seul |
| DOC-14 | docs/smoke-qa-checklist.md | gêne | voir « Détail DOC-14 » | Lignes impossibles ou contraires au code, et numéros en double : G1-G8 et R1-R8 désignent chacun deux tests. « Le gate G1-G8 » est donc ambigu. | Reprendre la version de qa-fixes. | Relu ligne à ligne, doublons comptés par script | prouvé | en grande partie corrigé sur `qt1/qa-fixes-2026-12-11` (5ec38a9, 20eae56) | agent seul |
| DOC-15 | docs/qa.md | gêne | CLAUDE.md:41 ; docs/contributing.md:34 ; docs/qa.md:3, 53-57, 71-72, 126 | Checklist périmée (« Duplicate policy », « Options tabs », renommage de la carte, Off sans liste) mais toujours donnée comme référence. | Renvoyer à smoke-qa-checklist.md seulement. | Relu ; qa-fixes écrit « do not run it » | prouvé | qa.md et CLAUDE.md:41 corrigés sur `qt1/qa-fixes-2026-12-11` 5ec38a9 ; contributing.md : aucun | agent seul |
| DOC-16 | CLAUDE.md | gêne | CLAUDE.md:19-29, 40, 50, 51, 119, 120 | Faux : « No shared scheme » (il est suivi par git) ; « No CI » (deux workflows) ; 98 fichiers / ~830 tests (104 / 895) ; `MainView` et `SettingsView` dans App/ (ils sont dans Views/) ; `TaskState`, `TaskResult`, `HistoryEntry`, `HashListGenerator` inexistants ; données dans `~/Application Support` (c'est `~/Library/Application Support/FilmCan`) ; `FailedDestRetryPanel` (Views/) et `ExFATBanner` (Views/Components/ExFATBanner.swift) mal situés. Gate Q1-Q14 : QCK-20. | Corriger : les sessions s'y fient. | `git ls-files`, `ls .github/workflows`, comptages | prouvé | « No shared scheme » corrigé sur `qt1/audit-ui-cleanup` 6ef9848 ; ses comptes de tests (99 / 828) et son « No CI on main » sont déjà faux ici. `ExFATBanner` corrigé sur `qt1/qa-fixes-2026-12-11` (d2488ad, renommé `DriveFlushBanner`). Le reste : aucun | agent seul |
| DOC-21 | Autorisations macOS | gêne | docs/installation.md:24-31 ; docs/faq.md:76-78 ; docs/troubleshooting.md:21-22 ; docs/features/source-selection.md:98 | Seul remède donné : « Full Disk Access », « read cards and write to drives ». L'app demande en fait un accès plus étroit, par fenêtre macOS : volumes amovibles, réseau, Documents, Bureau, Téléchargements. Celui qui a refusé la fenêtre n'est pas envoyé au bon réglage. | Décrire ces fenêtres et « Files and Folders » ; garder Full Disk Access en dernier recours. | Info.plist:33-42 ; aucun texte ni code de Sources ne parle de Full Disk Access | probable (parcours de refus non testé) | aucun | agent seul |
| TST-01 | tests | gêne | FilmCan/Tests/OrganizationEditorModelTests.swift:8, MainScreenSummaryTests.swift:172, SpeedAdviceTests.swift:65 ; Sources/ViewModels/BackupEditorViewModel.swift:27 | Lancer la suite écrit dans les vraies données : un réglage de test s'ajoute à `presets.json` (4 → 5 entrées) et `lastSourcePath` est remplacé par un dossier temporaire. `configs.json` et `history.json` sont réécrits (même contenu, autre ordre). | Aucun test n'écrit hors d'un dossier temporaire. | Copie avant / comparaison après la suite. Sans `storage:`, `BackupEditorViewModel` prend `AppState.shared.storage`. Le lien exact entre chaque écriture et chaque test n'est pas isolé. | prouvé (écriture) / probable (tests en cause) | aucun | agent seul |

### Cosmétique (15)

| ID | zone | gravité | fichier:ligne | ce qui se passe | ce qui devrait se passer | preuve | confiance | branche | vérif |
|---|---|---|---|---|---|---|---|---|---|
| MHL-15 | Docs | cosmétique | docs/reference/netflix-asc-mhl-requirements.md, section B ; docs/technical-debt.md:71-73 | La doc de référence dit encore que FilmCan n'écrit pas d'ASC MHL, pas de chaîne, pas de préréglage Netflix, pas de contrôle des noms : tout existe. La dette cite un défaut corrigé et un test qui n'existe plus. | Mettre à jour. | Relu ; le test présent s'appelle `..._oneGenerationListsBoth` (Tests/QuickCopyIntegrationTests.swift:127) | prouvé | aucun | agent seul |
| SET-10 | Appearance › couleurs | cosmétique | Views/SettingsView.swift:236 ; Views/ColorHex (`toHexString`) | Le sélecteur propose une opacité, mais elle est perdue : seul le code à 6 chiffres est gardé. | `supportsOpacity: false`. | Lu : opacité permise par défaut, `toHexString` n'écrit que R, V, B | prouvé | aucun | agent seul |
| SET-11 | Shortcuts | cosmétique | Views/SettingsView.swift:813-822 ; App/FilmCanApp.swift:31, 46, 153, 158 | Quatre raccourcis existants manquent : New Movie ⌘N, New Window ⌥⌘N, New Quick Copy Window ⇧⌘N, Catalog ⇧⌘K. | Liste complète. | Comparaison ligne à ligne avec `commands` | prouvé | aucun | agent seul |
| SET-12 | About et fenêtre de don | cosmétique | Views/DonationPromptView.swift:42 ; Services/ConfigurationStorage.swift:503-509 ; Services/HistoryRecorder.swift:90 | « You have completed N backups » compte aussi les échecs et les arrêts. | Compter les réussites. | Lu : le compteur monte à chaque entrée d'historique, sans test de `success` | prouvé | aucun | agent seul |
| SET-13 | Préférence morte | cosmétique | Views/SettingsView.swift:6 | `defaultLogLocation` est déclarée, sans contrôle ni lecteur. | La retirer. | Seule occurrence dans Sources | prouvé | aucun | agent seul |
| QCK-20 | Doc et gate | cosmétique | docs/features/quick-copy.md:28, 31, 38, 121-126, 215-219, 309-313 ; CLAUDE.md:110 | (a) « Ask each time » annoncé sans movie, absent du menu (Views:404) ; (b) une « date » modifiable annoncée, aucun champ (`pickedDate` jamais écrit par la fenêtre) ; (c) fr/de/es parlent encore du préset du movie et de « None » ; (d) CLAUDE.md dit gate Q1-Q14, il va à Q19. | Mettre à jour. | Relu | prouvé | aucun | agent seul |
| HIS-21 | Catalog / avant copie | cosmétique | Utilities/EarlierCopyWarning.swift:17-26 | Une carte déjà copiée dans deux movies sous le même nom est citée deux fois dans l'alerte. | Une ligne par nom. | Lu | prouvé | corrigé sur `qt1/qa-fixes-2026-12-11` b310a3d | agent seul |
| PDF-17 | Log texte | cosmétique | Utilities/BackupLogWriter.swift:226-227 | Début et fin sont en heure UTC (« 13:54:09 +0000 ») alors que le nom du log et le PDF sont en heure locale (14:54). | Heure locale. | Exécuté (P7) | prouvé | aucun | agent seul |
| PDF-18 | Texte | cosmétique | Services/BackupReportWriter.swift:254 | « 1 files ». | « 1 file ». | Exécuté (P8) | prouvé | corrigé sur qt1/qa-fixes-2026-12-11 16f34ab et qt1/qa-c2-engine dfdda3e | agent seul |
| PDF-19 | Aide et doc | cosmétique | Views/BackupEditor/Options/LogsOptionsView.swift, `logInfo` ; Utilities/BackupLogWriter.swift:112-115 ; docs/features (page rapport PDF) | L'aide dit que la liste des fichiers du log exige Fast ou Paranoid : elle vient du moteur, dans tous les modes. La doc FR/DE/ES décrit l'ancien statut « Copied, not verified » et n'a pas la section « Create a report later ». | Mettre à jour. | Lu | prouvé | non vérifié | agent seul |
| NOT-21 | Textes | cosmétique | Services/NotificationSummaryBuilder.swift:62, 76, 83 ; Views/SettingsView.swift:532 ; website/phone/index.html ; docs/features/push-notifications.md | « has been failed to back up to » ; un Stop dit « 1 destination(s) failed. 1 cancelled by user. » ; `{destination}` décrit « First destination name » ; page téléphone et doc citent « Settings › Push » et « New code », l'écran dit « Notifications » et « New Channel… ». | Textes justes et noms de l'écran. | Lu + script A | prouvé | aucun | agent seul |
| DOC-17 | docs/technical-debt.md | cosmétique | :27-73, 82-90 | Tailles périmées : FanOutCopier 2 771 lignes (doc 2 181), DestinationListView 1 393 (1 326), BackupEditorViewModel 1 184 (1 167). Le minuteur de 6 s n'est plus dans MainView.swift:54 mais dans DriveListTicker. Des tests « à ajouter » existent (OrganizationTemplateTokenTests, reprise). Liste des fichiers isolés et test disparu : MHL-15. | Mettre à jour. | `wc -l`, code relu | prouvé | aucun | agent seul |
| DOC-18 | Roadmap et site | cosmétique | docs/roadmap.md:10, 20-27 ; website-src/i18n/en.json:60 | Quick Copy « Unreleased » et rapport PDF « in progress » : livrés en 1.5.0. Tri automatique Camera/Sound « Next » : déjà présent en partie. 1.4.2 et 1.5.0 absentes. Site : rapport « Set per preset ». | Mettre à jour. | website/appcast.xml, version 1.5.0 | prouvé | aucun | agent seul |
| DOC-19 | Compiler le projet | cosmétique | docs/contributing.md:25-31 | Ne dit pas qu'il faut rsync de Homebrew. Sans lui, un build Debug passe mais n'embarque pas `libxxhash`. | Ajouter ce prérequis. | project.yml:40-95 ; docs/technical-debt.md, point 7 | probable (effet à l'exécution sans libxxhash non testé) | aucun | agent seul |
| DOC-20 | Lien absent du dépôt | cosmétique | docs/architecture.md:93 ; CLAUDE.md:102 ; FilmCan/scripts/package_release.sh:130 | Les specs citées dans `docs/superpowers/specs/` ne sont pas dans le dépôt (dossier ignoré par git). Le message d'erreur du script de release y renvoie. | Les suivre dans git ou retirer le renvoi. | `ls docs/superpowers/specs` : un seul autre fichier ; .gitignore:37 | prouvé | aucun | agent seul |

## Scénarios et tests proposés

Textes des agents, repris tels quels.

### Moteur : copie, Stop, reprise (ENG)

#### ENG-01
Scénario (Quick Copy, réglages par défaut) :
1. Une première Quick Copy va vers `/Volumes/BACKUP1`. Ce disque est mémorisé (`lastDestinationsKey`, QuickCopySession.swift:62-63) et revient d'office dans la fenêtre suivante.
2. Clic droit sur un dossier posé en haut de BACKUP1, `/Volumes/BACKUP1/A001` (dossier copié au Finder ou par un autre outil), pour le copier aussi sur BACKUP2. L'utilisateur ajoute BACKUP2 et lance.
3. Résultat annoncé : 2 destinations réussies et vérifiées. En réalité BACKUP1 ne contient que l'original. S'il n'y avait que BACKUP1, il y a zéro copie et un « succès ».
4. L'utilisateur efface l'original « puisqu'il est sur deux disques ».

Chaîne : `organization = .none` et `duplicatePolicy = .skip` par défaut (QuickCopyFormModel.swift:51, 55) → `blocker` ne compare jamais sources et destinations (:576-590), `addDestinations` non plus (QuickCopySession.swift:213-219) → `resolveDestFilePath` rend `<dest>/A001/<relPath>` = la source (FanOutCopier.swift:637-639) → `TargetPathValidator` ne compare que les cibles entre elles, pas cible et source (:1218-1229) → `ConflictScanner` voit un fichier existant non listé, décision Skip (:1436-1455) → `finalize` lève `SkippedDueToConflict` (DestWriter.swift:151-158) → hash de la « cible » = hash de la source, `adoptedExisting = true`, `filesTransferred: 1` (:2031-2045, 2103-2115) → preuve ajoutée (:1576-1582) → `CardSealService.shouldSeal` vrai → sceau écrit sur la source (TransferViewModel.swift:534-561) et copie comptée au Catalog.

Garde existante qui limite le cas : un dossier déjà fait par FilmCan porte `.filmcan/roll.json`, donc la question « même carte ou autre carte » s'affiche (FanOutCopier.swift:554-575). Un dossier fait au Finder n'a rien. Dans la fenêtre principale, `validate()` laisse passer « source dans la destination » (BackupEditorViewModel.swift:1123-1133) ; la politique par défaut y est Ask, donc une question s'affiche, mais répondre Skip mène au même faux succès. Avec Overwrite, le fichier temporaire est renommé par-dessus l'original : une relecture ratée ensuite efface l'original (:2493-2503).

Second cas, Quick Copy seulement : destination = la carte elle-même ou un dossier de la carte. Bloqué dans la fenêtre principale (:1123-1134), rien dans Quick Copy : la carte reçoit une copie d'elle-même.

Test : `OverwriteSafetyTests.test_sourceInsideDestination_isRefused` — créer `dest/A001/clip.bin`, lancer `FanOutCopier` avec `sources: [dest/A001]`, `destinations: [dest]`, `duplicatePolicy: .skip`, sans preset. Attendu : `run()` lève une erreur avant écriture. Aujourd'hui : `results[0].success == true`, `filesTransferred == 1`, `verifiedSourcePaths` contient le clip. Même test pour `QuickCopyFormModel.blocker`.

#### ENG-02
Cas A, réglage : Movie settings › If file exists = Add counter, Counter style = `_01` (champ libre, aucune validation, BasicOptionsView.swift:213 ; même champ dans la question « doublon », DuplicatePromptSheet.swift:115-118).
1. Le disque a déjà un `C0001.MOV` étranger. Premier run : la copie devient `C0001_01.MOV`. Correct.
2. Deuxième conflit sur le même nom (deuxième carte vers le même dossier en « contents only », ou simple relance, voir ENG-08) : `replacingOccurrences(of: "001")` ne change rien, le candidat reste `C0001_01.MOV`, la boucle sort à 1000 avec ce nom pris (DestWriter.swift:234-243), `flushCloseAndRename` l'écrase (:216-222). Le clip de la première carte est perdu, sans message.

Cas B, « Retry › From source » : `repairFromSource` appelle `runCopyFanOut(... duplicatePolicy: <celle du film>, duplicateCounterTemplate: "", duplicateResolver: nil ...)` (RepairCoordinator.swift:184-200). Avec Add counter, la décision de conflit n'a pas de style propre, donc `decision?.counterTemplate ?? config.duplicateCounterTemplate` = `""` (FanOutCopier.swift:2022). `findUnusedPath` rend le nom d'origine : le fichier étranger que « Add counter » devait protéger est écrasé.

Tests : `OverwriteSafetyTests.test_increment_templateWithoutCounter_neverOverwrites` (dest contient `clip.bin` et `clip_01.bin` différents, politique `.increment`, style `_01` ; attendu : les deux fichiers intacts) et `RepairFailedDestTests.test_repairFromSource_increment_keepsForeignFile` (dest contient un `clip.bin` étranger, `RepairCoordinator.repairFromSource(duplicatePolicy: .increment)` ; attendu : contenu étranger intact).

#### ENG-03
Scénario 1 : Paranoid, carte vers deux SSD. La copie a 30 fichiers d'avance sur la vérification (file de 64, Constants.swift:98-101 ; 1 sur HDD et exFAT). Le lecteur lâche ou l'utilisateur retire la carte dès que la barre de copie est pleine. Pour chacun des 30 fichiers, `rereadHash` de la source échoue → `sourceHashFromDisk = nil` (FanOutCopier.swift:2351-2359) → `removeItem` sur CHAQUE destination (:2373-2376), sans relire la copie. Or chaque copie avait le bon nombre d'octets et le même hash que le flux lu sur la carte (:2297-2302). Carte remise : seul du temps est perdu. Carte morte : les rushes sont perdus alors qu'ils étaient sur deux disques.

Scénario 2 : film déjà sauvegardé et vérifié, « Force re-copy » en Paranoid, carte retirée. `forceRecopy` renvoie toutes les destinations (:1095-1111) ; même taille, donc aucun conflit ; `rename` remplace l'ancien bon fichier (décision absente = overwrite, :2014-2015) ; la relecture source échoue ; le fichier est effacé. Le disque avait une sauvegarde vérifiée, il ne l'a plus.

Le choix « ne pas faire confiance » est voulu (commentaire :2370-2372). C'est l'effacement qui détruit : le fichier absent du manifeste suffit pour qu'il ne soit pas cru. Décision du propriétaire nécessaire (la vérification change), recommandation : garder le fichier non listé.

Test : dans `FanOutCopierReadFailureTests`, avec `_testNilSourceRereadFileNames = ["clip.bin"]`, `verifyMode: .paranoid` : attendu `dest/.../clip.bin` existe toujours et `success == false`, clip absent du manifeste. Variante `forceRecopy: true` avec une sauvegarde préalable.

#### ENG-04
Scénario : le disque a déjà un `T1.WAV` étranger dans le dossier du roll. La carte contient `T1.WAV` et `T1_001.WAV`. Cas courant : la source est un disque navette lui-même rempli avec « Add counter ». Politique « Add counter », style par défaut `_001`.
1. `ConflictScanner` tourne une seule fois, avant la copie. `T1.WAV` est en conflit (compteur) ; `T1_001.WAV` n'existe pas encore, donc aucune décision (FanOutCopier.swift:1436-1455).
2. `T1.WAV` : `findUnusedPath` ne regarde que le disque ; `T1_001.WAV` est libre, le clip est écrit là (DestWriter.swift:161-166, 240).
3. `T1_001.WAV` : pas de décision, donc `.overwrite` (FanOutCopier.swift:2014-2015). `rename` remplace le clip précédent, déjà copié et parfois déjà vérifié.
4. Les deux comptent comme prouvés (:1576-1582) : la carte peut être scellée alors que `T1.WAV` n'est pas sur ce disque.

La garde `TargetPathValidator` (:1218-1229) compare les noms prévus, pas les noms à compteur.

Test : `OverwriteSafetyTests.test_increment_neverLandsOnAnotherPlannedName` : dest `A001/T1.WAV` étranger, carte `T1.WAV` + `T1_001.WAV`, `.increment`, `_001`. Attendu : 3 contenus distincts sur le disque. Aujourd'hui : 2.
#### ENG-05
Scénario : un clip déjà présent à destination est verrouillé (Finder › Lire les informations › Verrouillé) et l'utilisateur choisit Overwrite. `rename` échoue sur ce clip → `finalize` lève → résultat `.ioError` (FanOutCopier.swift:2046-2056) → le disque entre dans `deadDestPaths` (:1539-1545) → tous les fichiers suivants sont sautés pour ce disque (:1485-1489). Le disque est sain et a de la place.

Nom long : le fichier temporaire s'appelle `.filmcan-<UUID>-<nom>` (DestWriter.swift:74), soit 46 octets de plus. Un nom de 210 à 255 octets, valide sur la carte, ne peut donc pas être créé (:84-86). Tous les disques tombent sur le même fichier, donc aucun ne reçoit la suite. Rare, mais sans contournement autre que renommer sur la carte.

Tests : `FanOutCopierSafetyTests.test_oneLockedFile_doesNotStopTheDestination` (6 clips, le 2e verrouillé à destination avec `.immutable`, `.overwrite` ; attendu : 5 clips copiés, `success == false`) et `test_longFileName_isCopied` (nom de 220 octets ; attendu : copié).
#### ENG-06
Scénario : copie de `a.mov` et `b.mov`, choisis comme fichiers (panneau d'ajout de source, SourceListView.swift:722 ; Quick Copy, QuickCopySession.swift:223), vers BACKUP. Plus tard, copie de `a.mov`, `b.mov`, `c.mov`.
1. `a` et `b` sont sautés ; seul `c` est à copier, donc un seul écrivain de liste, celui de `c` (FanOutCopier.swift:1363).
2. Les entrées existantes sont filtrées sur « le fichier existe encore ». Pour un fichier seul, le chemin testé ignore l'entrée : `relPath: isDir ? entry.relPath : ""` (:1383) donne toujours `<dest>/c.mov`, qui n'existe pas encore. Toutes les entrées sont jetées (:1388-1392).
3. La génération 2 ne contient que `c.mov`. La reprise ne lit que la plus récente (:738-747).
4. Run suivant : `a` et `b` sont « non listés » → question pour chacun en Ask ; en Skip (Quick Copy), copie complète dans un temporaire avant comparaison. « Check data » sur la dernière liste ne contrôle que `c`.

Les anciennes listes restent sur le disque : rien n'est perdu, mais elles ne servent plus.

Test : `ManifestDedupTests.test_looseFileAdded_keepsEarlierLooseFilesListed` : run `[a, b]`, puis `[a, b, c]`. Attendu : la dernière liste contient a, b, c. Aujourd'hui : c seul.
#### ENG-07
Scénario : carte vers un SSD, Fast, politique Ask (défaut). La copie a de l'avance sur la vérification. L'utilisateur clique Stop.
1. Les fichiers en file sont marqués « annulés » sans être vérifiés (FanOutCopier.swift:2269-2276) et ne sont pas inscrits (:1696-1697). Ils gardent leur nom final.
2. Run Now : ils ne sont pas dans la liste (:1123-1125), donc « à copier » ; `ConflictScanner` les voit sur le disque et pose la question (:1436-1445).
3. Skip : recopie dans un fichier temporaire, comparaison, gardé (correct mais long). Overwrite : recopie. Add counter : doubles, puis ENG-08 à chaque run.
4. Disque presque plein : leurs octets sont dans `neededBytesByDest` (:1252) alors qu'ils occupent déjà la place ; `insufficientSpace` peut refuser tout le run (:1342-1348).

Test : `FanOutCopierSafetyTests.test_stopThenResume_asksNothing` : 8 fichiers, Stop pendant la première relecture (`_testOnDestReread`), puis second run avec un `duplicateResolver` qui note les questions. Attendu : aucune question.
#### ENG-08
Scénario : un `C1.MOV` étranger est déjà dans le dossier du roll, politique « Add counter ». Run 1 : le clip va dans `C1_001.MOV`, inscrit sous ce nom (FanOutCopier.swift:2099-2101, 1713-1719). Run 2 (reprise, ou ajout de clips sur la même carte) : la recherche se fait sur le nom de la carte, `C1.MOV` (:1123-1125) → absent → conflit avec le fichier étranger → `C1_002.MOV`. Sur une carte de 500 Go dont tous les noms sont pris (carte réutilisée qui repart à C0001), chaque relance ajoute 500 Go.

Test : `OverwriteSafetyTests.test_increment_resumeDoesNotCopyAgain` : trois runs identiques. Attendu : un seul `C1_001.MOV`, `filesSkipped == 1` aux runs 2 et 3.
#### ENG-09
Scénario : roll `A001` sur un disque navette, copié par FilmCan ou un autre outil ASC MHL, puis `SHUTTLE/A001` vers `BACKUP`.
1. `FileEnumerator` liste `ascmhl/*.mhl` et `ascmhl/ascmhl_chain.xml` comme des médias : 7 fichiers copiés pour 3 clips.
2. L'écrivain de FilmCan est créé avant la copie dans ce même dossier `ascmhl/` (FanOutCopier.swift:809-811) : il prend le numéro 1, déjà pris par l'historique de la source.
3. Au sceau, `ascmhl_chain.xml`, copié et inscrit avec son hash, est réécrit par FilmCan. Son hash ne correspond plus : « Check data » dit `mismatched 1`.
4. Le run suivant recopie les fichiers de liste changés et remet la chaîne de la source par-dessus : le maillon 4 disparaît.

Les clips sont corrects sur le disque ; c'est la preuve qui devient fausse, et l'utilisateur voit une alerte sur une copie saine.

Test : reprendre `CardHistoryTests` de la branche `qt1/alphareplica-top5`. Version courte : source avec 3 générations, un run, puis `HashListVerifier.verify` sur la dernière liste. Attendu : `mismatched == 0` et aucune entrée `ascmhl/`.
#### ENG-10
Scénario : Movie settings › liste « Simple (hidden) ». Copie vers A et B, B échoue. Retry › depuis A.
`sibling.mhlPath` = `<A>/.filmcan/hashlists/A001.mhl`. `repairRoll` remonte de deux dossiers et croit que le roll est `<A>/.filmcan` (RepairCoordinator.swift:70). `rollEntries` n'utilise que `ASCMHLReader` (:50-57), qui refuse ce format → une ligne en échec (:79-81), rien n'est copié. `FailedDestRetryPanel` propose le bouton dès qu'un autre disque a réussi (:18, 60-62), sans regarder le type de liste.

Contournement tant que la carte existe : « From source » ou relancer le run.

Test : `RepairFailedDestTests.test_repairFromSibling_simpleList` : run `.simpleHidden` vers A, puis `repairFromSibling` vers B. Attendu : `allOK == true` et le clip sur B.
#### Vérifié et sain
Exécuté (Sxx) ou lu en entier.
- Fichier jamais livré à moitié : temporaire puis `rename` ; taille différente, Stop ou erreur de lecture → temporaire supprimé (DestWriter.swift:143-147 ; FanOutCopier.swift:1973-1998).
- Copie non vérifiée puis abîmée après un Stop : jamais annoncée bonne au run suivant. Overwrite la recopie ; Skip la laisse en place et met la destination en échec « conflit » (S20).
- Un fichier illisible sur la carte n'arrête pas les autres (FanOutCopier.swift:1537-1541).
- Deux cartes du même nom : dossiers séparés « -2 » ; deux fichiers prévus au même endroit : refus avant toute écriture (:455-472, 1218-1229).
- Plusieurs fichiers seuls dans un même run : une seule liste, relance sans question (S17).
- Questions pendant le run : fermer la fenêtre ou Stop répond « Skip » à tout, aucun run ne reste suspendu (DuplicatePromptCoordinator.swift:103-128, 132-145).
- Espace libre : les besoins de deux destinations sur le même volume sont additionnés (FanOutCopier.swift:835-852).
- Nettoyage des temporaires : ceux d'un run en cours sont protégés (DestWriter.swift:80 ; OrphanCleaner.swift:40-45).
- Gros dossiers : la recherche dans la liste coûte environ 5 s pour 20 000 fichiers et par disque ; acceptable.
#### Pistes écartées ou non prouvées
- Déjà couverts par d'autres rapports, reproduits ici : même nom et même taille, autre contenu → sauté et « prouvé » (S04 = VER-01) ; réparation qui écrase un fichier étranger protégé par Skip (S06 = HIS-03) ; fichier de l'utilisateur supprimé après une relecture ratée (S07 = VER-09) ; « Source corruption » annoncée à tort en Paranoid (S08b = VER-03).
- Modèle de dossier `{time}` ou `{datetime}` : chaque run crée un nouveau dossier et recopie tout (S14). Écarté : la doc prévient pour `{date}`, même logique.
- Fichier de plus de 4 Go vers un disque FAT32 : aucun contrôle trouvé dans `Sources` ; devrait finir comme ENG-05. Non exécuté, pas de volume FAT32.
- Réparation depuis la source : elle crée son propre service, hors de `activeServices` (RepairCoordinator.swift:182 ; TransferViewModel.swift:1321), donc Stop ne devrait pas l'atteindre. Non vérifié à l'écran.
- Temporaire de la réparation depuis l'autre disque, non déclaré au nettoyeur (SiblingDestSource.swift:67-69) : un run lancé en même temps sur le même roll pourrait l'effacer. Simultanéité non prouvée.

### Moteur : vérification et sceau (VER)

#### VER-01
Réponse à la question centrale : oui, ce chemin existe.

Scénario :
1. Carte son `A001` copiée et vérifiée sur un disque. Badge « Backed up & verified ».
2. Le preneur de son corrige la scène ou la prise dans l'enregistreur ou dans Wave Agent. L'en-tête du WAV est réécrit dans un espace réservé : même taille, autre contenu, autre date. Même effet pour des images RAW non compressées (toutes de même taille) ou les petits fichiers d'index à taille fixe, si la carte est vidée puis réutilisée sans formatage.
3. Le badge passe à « 1 file changed since backup ». L'utilisateur relance le backup, comme prévu.
4. FilmCan affiche « Already backed up », copie 0 fichier et re-scelle. Le badge redevient vert. Le disque a l'ancienne version, la carte peut être effacée.

Chaîne : même volume et même chemin, donc reprise sans question (RollIdentity.swift:29-37, FanOutCopier.swift:562-573) → la taille de la liste égale celle de la source (:1135) → la date n'est regardée que si `isFlat(f)` (:1139) → taille du disque égale (:1156) → `reVerifyExistingOnResume` est faux par défaut (BackupConfiguration.swift:62) → `trustedSkipPathsByDest` reçoit le fichier (:1187) → `verifiedSourcePaths` (:1264) → `shouldSeal` vrai → `seal()` écrit la NOUVELLE date (CardSealService.swift:15-18) → `evaluate` rend `.sealed`.

Ce qui limite le constat : l'infobulle de « Re-verify on resume » dit « Off (trust size) — Won't catch same-size content changes » (BasicOptionsView.swift:228-237). Le saut est donc un choix connu. Le sceau ne l'est pas : docs/architecture.md:101 promet « a card sealed only with a per-file hash proof ». Le commentaire du moteur (:236) et le titre du test (DataIntegrityTests, « size+mtime ») annoncent une comparaison de date que le code ne fait pas. Les fichiers isolés (`relPath` vide) ont le même trou. Le test existant `test_resume_recopiesWhenSourceModifiedSameName` ne couvre qu'une taille différente (4096 → 8192) ; l'autre, `test_resume_reVerify_…`, active la relecture. « Verify data » dirait aussi « all match » : il compare le disque à sa liste, jamais à la carte.

Touche Fast : oui, à la reprise seulement. Première copie inchangée. Seuls les fichiers dont la date a changé seraient relus ; un décalage d'heures entières (VER-14) relirait toute la carte s'il n'est pas toléré. Décision du propriétaire. Variante sans coût : ne pas sceller.

Test : `VerifiedProofTests.test_resume_sameSizeNewDate_isNotProven` — carte `A001/clip.wav` (4096 octets 0xAB), run Fast ; réécrire 4096 octets 0xCD, date + 90 s ; second run Fast. Attendu : `clip.wav` recopié, ou absent de `verifiedSourcePaths` et `shouldSeal == false`. Aujourd'hui : `filesTransferred == 0`, `filesSkipped == 1`, `shouldSeal == true`, le disque contient 0xAB.

#### VER-02
Scénario : un film copie une carte. L'utilisateur ouvre History, clic droit « Check data for DISK1 » sur un ancien disque qui a un secteur illisible, ou il débranche ce disque pendant le contrôle. FilmCan se ferme. La copie en cours s'arrête au milieu. C'est aussi le cas où l'on a le plus besoin du contrôle : un disque douteux.

Chaîne : bouton grisé seulement si la liste manque ou si ce même contrôle tourne déjà (TransferHistoryView.swift:570-574) → `HashListVerifier.verify` (:597) → `Hashing.hash` (HashListVerifier.swift:48) → `handle.readData(ofLength:)` (Hashing.swift:17). Cette ancienne API signale une erreur par une exception Objective-C, que Swift ne peut pas rattraper. `mismatched += 1` (HashListVerifier.swift:49) n'est donc jamais atteint pour une erreur de lecture.

Les sondes provoquent deux erreurs de lecture différentes (EBADF, EISDIR) et le programme s'arrête à chaque fois. Le cas du disque arraché (EIO, ENXIO) est déduit : même appel, même exception pour toute erreur de `read(2)`, mais non provoqué sur un vrai disque.

Test unitaire : extraire la boucle en `Hashing.hashData(handle:)`, lui passer un `FileHandle` dont le descripteur est remplacé par un descripteur en écriture seule (`dup2`, voir `readdata.swift`) ; attendu `nil`. Test réel : image disque (`hdiutil create`), une copie dessus, « Check data », puis `hdiutil detach -force` pendant le contrôle ; attendu : fichiers en erreur, app vivante. Ne touche pas Fast.

#### VER-03
Scénario : Paranoid, un seul disque, débranché (ou plein) au milieu d'un clip de 20 Go. L'historique dit que la carte ou la RAM est en cause. L'utilisateur met de côté une carte saine ou refait tout avec un autre lecteur.

Chaîne : l'écriture échoue et ferme le canal (FanOutCopier.swift:1960-1963) → toutes les destinations sont mortes, la lecture de la source s'arrête (:2174) → `sourceHash` ne couvre que le début du fichier (:2176) → `verifySource` relit la source ENTIÈRE sans vérifier qu'un disque a reçu le fichier (:2308, 2353) → hash différent → `corrupted = true` (:2389-2390) → `run()` lève `sourceCorruption` (:1566-1568) → plus aucun résultat par disque (TransferViewModel.swift:1179-1197). Un petit fichier déjà entièrement lu n'a pas le problème.

Test : celui de la branche, avec sa prise `_testDestWriteFailsFileNames` (absente de `main`) : un clip plus grand que le canal, une destination, `.paranoid`. Attendu : `run()` ne lève pas, `failureReason` est une erreur d'écriture. Ne touche pas Fast.

#### VER-04
Scénario : la source est un dossier où un enregistreur, un proxy ou un journal écrit encore. Le 3e fichier sur 400 a grossi depuis l'inventaire. Il échoue sur les deux disques, puis les 397 suivants ne sont pas copiés. Le run est bien rouge, mais l'utilisateur revient une heure plus tard et presque rien n'est copié.

Chaîne : `bytesWritten != sourceSize` → `sizeMismatch` (DestWriter.swift:143-147) → `.ioError` (FanOutCopier.swift:2046-2055) → `sourceReadError` est nil, donc `deadDestPaths` reçoit chaque disque (:1539-1545) → `enqueueNext` saute tout le reste (:1485-1489). CLAUDE.md (« Never an incomplete file ») dit qu'une erreur de lecture source ne tue pas la destination ; le changement de taille a été oublié. En Paranoid, si le fichier grossit encore, la relecture diffère aussi et tout finit en « Source corruption » (comme VER-03).

Test : `FanOutCopierReadFailureTests.test_sourceGrowsAfterPlanning_failsOnlyThatFile` — carte avec A, B, C ; au premier appel de `progressHandler` (émis après l'inventaire, avant la copie, :1304), ajouter 10 octets à A, B ou C (celui qui passe en premier). Attendu : échec, mais les deux autres fichiers présents sur le disque. Ne change pas la vérification Fast.

#### VER-05
Scénario : disque débranché quand la barre de copie est pleine et que la barre verte avance. La carte du disque et l'historique disent « Verification mismatch — Run again to copy the files that did not match ». L'utilisateur croit à une copie corrompue et doute du disque ou du câble.

Chaîne : la relecture lève une erreur → `hash = nil` (:2486-2489) → `verifyFailed` (:2498-2502) → `.failed(.verify)` en direct (:2518) → `failureReason: verificationFailed ? .verify : failures.first` (:117) ; `filesFailedAfterCopy` compte alors tous les fichiers copiés (:115). Le verdict « échec » reste correct : c'est la cause qui est fausse.

Test : ceux de la branche dans `HonestOutcomeTests` (040a974, 0966f7a). Sans eux : `DestResultBuilder` avec `failures = [.ioError("x")]` et `verificationFailed = true` ; attendu `.ioError`. Ne touche pas Fast.

#### VER-06
Scénario : 100 clips prévus, 3 en conflit (politique Skip). Le disque est rouge dans FilmCan. Dans `A001/ascmhl/`, la génération 0001 est inscrite dans `ascmhl_chain.xml` avec 97 fichiers. Le labo qui reçoit le disque voit une chaîne propre et complète. Grave et non bloquant : FilmCan lui-même affiche l'échec et ne scelle pas la carte. Lié à HIS-04 (« Check data » sur cette même liste annonce « All files match »).

Test : `HashListIntegrityTests.test_failedDestination_isNotChained` — Skip, un fichier homonyme différent déjà présent, un second fichier sain. Attendu : `success == false`, manifeste contenant `filmcan:partial`, pas d'entrée dans la chaîne. Ne touche pas Fast.

#### VER-07
Scénario A (échec) : disque débranché pendant la vérification. La fermeture de la checksum list échoue aussi, puisque le disque n'est plus là. Le log et le PDF, quand ils peuvent être écrits, portent le statut « Failed » puis « Your footage is safe and verified ».
Scénario B (Off) : vérification sur Off, `ascmhl_chain.xml` illisible. Quick Copy affiche « Copied » puis « Files copied and verified… safe and verified ». Rien n'a été relu.
Grave et non bloquant : le statut « Failed » reste affiché à côté (A), la carte n'est scellée dans aucun des deux cas.

Chaîne : `markManifestUnsealed` dès que le run n'est pas arrêté (FanOutCopier.swift:1622-1624) → `build()` le transmet toujours (:120) → `explodeFanOutResult` écrit la phrase sans condition (TransferViewModel.swift:1014).

Test : `ExplodeFanOutResultTests` — `DestResult(success: false, manifestUnsealedReason: "x")`, attendu `warningMessage == nil` ; `DestResult(success: true, verifyMode: .off, manifestUnsealedReason: "x")`, attendu : pas de « verified » dans le texte. Ne touche pas Fast.

#### VER-08
(a) `transferInfoRow`, seul endroit de la fenêtre principale qui montre `warningMessage`, exige `perDestProgress` vide (DestinationListView.swift:309-310). Or cette liste est remplie dès le départ (TransferViewModel.swift:182) et vidée seulement au run suivant. L'historique ne montre pas l'avertissement non plus. Un disque destiné à Netflix part donc sans chaîne valide, sans message.

(b) Scénario : `ascmhl_chain.xml` abîmé. Le run ajoute B.MOV, met la chaîne de côté et échoue à la fermer, mais la liste 0002 complète est déjà écrite (ASCMHLWriter.swift:80-86). L'utilisateur relance : la reprise lit 0002, tout est présent, `plannedFiles` est vide, sortie à :1308-1311 avant `buildSharedMHLs` (:1366). Aucune chaîne n'est recréée. Même blocage pour la liste partielle d'un Stop donné pendant la vérification du dernier fichier. Seuls un nouveau fichier ou « Force re-copy » débloquent.

Test : prolonger `HashListIntegrityTests.test_unreadableChain_isReportedOnTheDestination` par un 3e run sans rien changer ; attendu : `ascmhl_chain.xml` existe et cite la dernière liste. Aujourd'hui il est absent. Ne touche pas Fast.

#### VER-09
Scénario : l'utilisateur a déjà copié la carte au Finder, puis lance FilmCan avec Skip (réglage par défaut de Quick Copy). Chaque fichier est comparé, identique, gardé. La relecture de contrôle tombe sur une erreur passagère (câble, hub) : FilmCan supprime le fichier de l'utilisateur. La carte l'a encore ; si elle a été vidée entre-temps, la copie est perdue.

Chaîne : `adoptedExisting = true` (:2044-2045) → `filesTransferred: 1` (:2105) → relecture → `hash == nil` ou différent → `removeItem(writtenPathByDest)` (:2497, 2502) sans tester `wroteFileThisRun`. Même oubli à :2300.

Test : copier `test_sourceCorruption_keepsPreexistingIdenticalAdoptedFile` en remplaçant la prise par `cfg._testForceDestReadHashNil = true` ; attendu : le fichier existe toujours et `success == false`. Touche une suppression dans le chemin Fast, pas sa vitesse ni son contrôle : accord du propriétaire à demander.

#### VER-10
Scénario : Movie settings › Logs › liste « Simple ». Premier run, puis relance : « Already backed up », clic sur « Verify data », message rouge « No checksum list found ». « Check data » dans l'historique, sur le même backup, fonctionne.

Chaîne : `loadManifestEntries` retombe sur `.filmcan/hashlists/<roll>.mhl` (FanOutCopier.swift:755-760) → tout est sauté → `verifyBackedUp` ne parcourt que `ascMHLDir` (TransferViewModel.swift:952-959) → `total == 0`.

Variante rare, plus trompeuse : le disque A a une liste ASC MHL, le disque B une liste « Simple » d'un autre movie. Le moteur lit les deux, disque par disque ; « Verify data » ne relit que A et affiche « Verified N files — all match » en vert, sans dire que B n'a pas été contrôlé.

Test : `HonestOutcomeTests.test_verifyBackedUp_simpleList_checksTheFiles` — run avec `hashListStyle = .simpleHidden`, puis `TransferViewModel.verifyBackedUp(info)` ; attendu `total == 1`, `missing == 0`, `mismatched == 0`. Ne touche pas Fast.

#### VER-11
Scénario : un dossier de tournage contient un alias Unix `RUSHES_J2` vers un autre disque. Le run est vert, le dossier porte le badge « Backed up & verified », `RUSHES_J2` n'est sur aucun disque. `evaluate` saute les liens de la même façon, donc le badge ne le voit pas non plus. (Les alias du Finder sont de vrais fichiers : ils sont copiés, comme alias.) Une source qui est elle-même un lien est bien suivie. Grave et non bloquant : une carte caméra n'a pas de lien, et les fichiers visés existent encore à leur place d'origine.

Test : `VerifiedProofTests.test_symlinkInSource_isReportedAndPreventsSeal` — source avec un fichier et un lien ; attendu : le lien est signalé et `shouldSeal == false`. Ne touche pas Fast.

#### VER-12
Scénario : un roll déjà listé par un autre outil en md5 ou xxh64 (dossier `ascmhl/` présent sur le disque). FilmCan y ajoute des clips et recopie les anciennes entrées telles quelles dans sa nouvelle liste. « Check data » affiche en rouge autant de « mismatched » que d'entrées étrangères.

Test : `HashListVerifierTests.test_md5Entry_isNotReportedAsMismatch` — liste ASC MHL avec un `<md5>` juste pour un fichier intact ; attendu `mismatched == 0`. Ne touche pas Fast.

#### Vérifié et sain
- **Cache contourné en Fast et Paranoid** : descripteur neuf, `F_NOCACHE` posé avant la première lecture (FanOutCopier.swift:2720-2722). `cache.swift` : après une écriture comme celle de `DestWriter`, 0 page du fichier reste en mémoire (900 octets à 8 Mo) ; sans `F_NOCACHE`, 512 pages sur 512. Limite : le cache interne du disque lui-même n'est pas testable ici.
- **Erreur de lecture pendant la vérification** : toujours un échec, jamais une fin de fichier. Lecture courte : la boucle continue jusqu'à 0 octet. Fichier vide : copié, relu, prouvé.
- **libxxhash absente** : la copie échoue (« xxhash unavailable »), rien n'est annoncé vérifié.
- **Off** : aucun sceau, aucune preuve ; `unverified.json` est écrit avant le premier octet, donc un plantage ne crée pas de fausse confiance ; un run vérifié ensuite relit ces fichiers.
- **Pas de sceau** si : une destination échoue, un run est arrêté avant la fin, un fichier est illisible et ignoré, une des sources échoue, une passe Sequential n'a pas produit de plan, movie de démo.
- **Fichier ajouté à la carte pendant la copie** : absent du sceau, badge « changed ». Fichier tronqué sur le disque : recopié.
- **Sceau v1, marqueur illisible ou copié sur une autre carte** : lu comme « non scellé ». Carte formatée : le marqueur disparaît. Même nom et autre taille : conflit, jamais écrasé en silence.
- **Stop pendant la vérification** : annulation, pas « mismatch ».
- **« Verified — all match »** n'apparaît jamais quand aucune liste n'est lisible (exception à plusieurs disques : VER-10, variante).
- **Garanties de docs/architecture.md (l. 97-105)** tenues à la lecture : aucun fichier à moitié écrit, Stop propre, relecture en Fast et Paranoid. Non tenue : « a card sealed, only with a per-file hash proof » (VER-01).
- **Déjà connu** : aucun constat ne figure dans le rapport de décembre (sections 2, 3, 7 à 15) ni, comme défaut, dans docs/technical-debt.md.
- **Tests proposés** : les classes citées et `_testForceDestReadHashNil` existent dans `main`. Seule `_testDestWriteFailsFileNames` (VER-03) est absente.

#### Pistes écartées ou non prouvées
- Paranoid efface les copies quand la carte est retirée : confirmé, déjà en ENG-03. Même effacement si la relecture source diffère (:2389-2392).
- Correctif c8d25c1 (alphareplica, « re-read a file Fast kept without a second card read ») : il répare une fonction qui n'existe que sur cette branche. Sans objet dans `main`.
- 9233c30 (santé de la carte, « never seal a failing card ») : fonction absente de `main`, pas un défaut de `main`.
- Fichier dont la lecture des attributs échoue (`values` nil, FileEnumerator.swift:93) : sauté sans signalement selon le code, mais non provoqué. Un dossier interdit est bien signalé (`enum.swift`).
- `XXH3_createState` qui renvoie nil : deux hash vides seraient égaux (StreamingHasher.swift:20-22). Seulement en manque total de mémoire.
- Dossier illisible apparu sur la carte après le sceau : `evaluate` ignore la liste des illisibles. Non provoqué.
- Écriture de `unverified.json` refusée au début d'un run Off : simple ligne de journal, la confiance serait fausse ensuite. Il faudrait un disque qui accepte les rushes et refuse ce fichier.
- Filtre « copy only » puis badge « Backed up & verified » : voulu, le sceau enregistre le filtre.
- `test_rereadHashDetached_readError_throws` ne teste pas une erreur de lecture : l'ouverture d'un dossier est déjà refusée (`dirread.swift`). Le code testé est correct.

#### Non couvert
- Aucun test de l'app lancé, aucun vrai disque arraché : VER-02 (EIO/ENXIO), VER-03 et VER-05 reposent sur la lecture du code et, pour VER-03, sur le message du commit.
- Cache interne des disques et lecteurs de carte : `F_NOCACHE` ne contourne que le cache de macOS.
- Décalage des dates FAT32/exFAT après un changement d'heure (VER-14) : non reproduit.
- Santé de la carte et relecture avant sceau d'alphareplica-top5 : lues sur la branche seulement, fonctions absentes de `main`.

### Moteur : checksum lists et identité des rolls (MHL)

#### MHL-01
Fréquence : demande une source dont l'`ascmhl/` a au moins 2 générations (un roll sauvegardé en deux fois suffit) ET un run arrêté avant la fin. Une mauvaise écriture en plus reste rare, mais la promesse « vérifié » est fausse à chaque fois.

Scénario : roll A001 sur la navette, générations 0001 et 0002. Copie vers RAID en Paranoid, Stop en cours. Relance.

Chaîne :
1. `FileEnumerator.swift:38-46` n'exclut pas `ascmhl` : les listes de la navette sont copiées dans `RAID/A001/ascmhl/`.
2. Au Stop, FilmCan écrit sa liste partielle avec le numéro 0001 (numéro choisi avant la copie, `ASCMHLWriter.swift:30`). Les fichiers copiés mais pas encore vérifiés restent en place, hors de cette liste.
3. Relance : `manifestFilesNewestFirst` prend le plus grand numéro, donc le 0002 de la navette (`ASCMHLChain.swift:113-115`, lu par `FanOutCopier.swift:738-747`).
4. Cette liste cite tous les fichiers. Présent + même taille → sauté (`:1123-1168`) et ajouté aux preuves (`:1187`, puis `:1263-1265`). `CardSealService.shouldSeal` n'a plus rien à objecter.

Avec une seule génération sur la navette, le numéro est égal et la plus récente gagne : c'est la nôtre, donc pas de fausse preuve.

Test : `test_sourceHistory_neverProvesTheCopy` — navette avec 2 générations, run vers `raid` avec `shouldCancel` vrai après l'avant-dernier fichier copié ; modifier un octet d'un fichier absent de la liste `filmcan:partial` ; relancer en `.paranoid`, politique Skip. Attendu : échec ou recopie de ce fichier. Aujourd'hui : `success == true` et chemin présent dans `verifiedSourcePaths`.

#### MHL-02
Fréquence : disques réutilisés d'un film ou d'un jour à l'autre, avec des noms qui reviennent (A001, Untitled_01), en copie parallèle. En copie disque après disque, chaque disque a son propre run et la question est posée.

Scénario : la carte X « A001 » est déjà sur le disque 1. Le disque 2 a un « A001 » d'une autre carte Y. Run de X vers les deux disques, disque 1 en premier.

Chaîne :
1. `firstExistingRoll` parcourt les disques et rend le premier trouvé (`FanOutCopier.swift:516-524`) : disque 1, même carte.
2. `recommend` = `resumeSameCard` ; la question n'est posée que dans les autres cas (`:562`) ; `isResume` → `break` (`:573`). Le disque 2 n'est jamais regardé.
3. X est copiée dans le A001 de Y sur le disque 2, et `roll.json` y est réécrit au nom de X (`:793-798`).
4. Même nom, autre taille : conflit → question avec Ask (réglage par défaut), échec avec Skip, remplacement avec Overwrite. Même nom, même taille : sauté et « prouvé » (`:1135`, `:1139` ne regarde la date que pour les rolls à plat, `:1187`).

Mesuré : S4 (Overwrite) → le clip de Y a disparu du disque 2, aucune question d'identité. S16 (même taille) → `success=true`, `proven=1`, le disque 2 ne contient pas la carte X.

Test : `RollIdentityEngineTests.test_otherCardOnSecondDestination_isNotMerged` — X vers d1, Y vers d2 (même nom de dossier, chemins différents), puis X vers [d1, d2] avec un `rollIdentityHandler` qui note l'appel et répond `false`. Attendu : appelé, et `d2/A001` inchangé.

#### MHL-03
Chaîne : un run Off pose la marque générale (`FanOutCopier.swift:1400-1411`). S'il plante ou s'arrête sur une erreur, elle reste. Le run vérifié suivant, avec la carte B dans le même dossier, remplace la marque générale par les noms de la liste de B seulement (`:1774-1776`). En ASC MHL la liste est commune, donc les noms de A y sont : pas de défaut. En liste Simple, chaque carte a sa liste : les noms de A sont oubliés, et A est ensuite sautée comme vérifiée (`:1175-1187`).

Test : `test_offMarker_survivesAnotherCard_simpleList` — étapes du script S17. Attendu : `UnverifiedLedger.load(...)` contient encore `A1.MOV` après la carte B.

#### MHL-04
Fréquence : il faut deux noms identiques à un espace de bord près. Une fois la liste écrite, le plantage revient à chaque run qui ajoute un fichier à ce roll ; il tue aussi les autres copies en cours dans l'app.

Chaîne : `ASCMHLReader.swift:101` coupe les espaces → deux entrées de même nom → `seed` ne filtre que les noms déjà connus du writer, pas les doublons du lot (`ASCMHLWriter.swift:54`) → `Dictionary(uniqueKeysWithValues:)` arrête le programme (`:57`). Une liste d'un autre outil qui cite deux fois le même fichier aurait le même effet.

Test : `ASCMHLReaderTests.test_nameWithEdgeSpaces_isKept` (écrire puis relire `" 001.wav"`), et `ASCMHLWriterTests.test_seedWithDuplicatePaths_doesNotTrap`.

#### MHL-05
Scénario : A001 et B001 dans un même backup. Stop pendant B001. Relance : « complet ». Livraison : A001 n'a pas de chaîne.

Chaîne :
1. `wasCancelled` vaut pour tout le run : toutes les listes passent par `finalizeAsPartial` (`FanOutCopier.swift:1608-1615`), même celle d'une carte finie.
2. Relance : A001 n'a plus rien à copier. Les writers ne sont créés que pour les cartes qui copient (`uniqueRootNames`, `:1363`). Si rien n'est à copier du tout, sortie directe (`:1308-1311`).
3. A001 garde sa liste marquée `filmcan:partial`, sans `ascmhl_chain.xml`.

Branches : `qt1/qa-fixes-2026-12-11` 040a974 et `qt1/qa-c2-engine` 2b97c3d ne corrigent pas ce point et l'élargissent : une destination en échec y laisse aussi en partiel ses cartes déjà complètes, sans moyen de les fermer ensuite. À traiter avant de fusionner.

Vérifier avec l'outil de référence : `python3 -m venv /tmp/ascv && /tmp/ascv/bin/pip install ascmhl`, puis `/tmp/ascv/bin/ascmhl diff <dest>/A001` après l'étape 2.

Un plantage juste avant la fermeture donne le même état (script S9). VER-08 (b) décrit la même impasse après une chaîne illisible : une correction commune est possible.

Test : `HashListIntegrityTests.test_stopDuringSecondCard_thenRerun_chainsTheFirst` — deux cartes, `shouldCancel` vrai pendant la seconde, relance. Attendu : `ASCMHLChain.read(A001/ascmhl).count == 1`. Aujourd'hui : 0.

#### MHL-06
Scénario : navette faite par FilmCan, puis copie de `navette/A001` vers le RAID.

Chaîne : le writer choisit le numéro 1 avant la copie, car le RAID est vide (`ASCMHLWriter.swift:30`) → la chaîne de la navette est copiée et listée comme média → à la fermeture, `append` relit cette chaîne, retire l'entrée de même numéro et réécrit le fichier (`ASCMHLChain.swift:133-146`) → le fichier ne correspond plus à la checksum que FilmCan vient de lister.

Test : `test_rollWithItsOwnHistory_keepsIt_andStillVerifies` — script S2. Attendu : la génération d'origine est toujours dans la chaîne et `HashListVerifier.verify` rend `mismatched == 0`.

#### MHL-07
Scénario : liste Simple, dossier `{date}`. Même carte « A001 » lundi et mardi. Mardi, la liste de lundi est remplacée. « Check data » sur le backup de lundi lit ensuite la liste de mardi.

Chaîne : le chemin ne dépend que du disque et du nom (`SimpleMHLWriter.swift:19-21`) → la liste de lundi est lue, mais ses fichiers ne sont pas dans le dossier de mardi, donc aucune entrée n'est gardée (`FanOutCopier.swift:1380-1392`) → `render()` écrase le fichier (`SimpleMHLWriter.swift:82`).

Test : `test_simpleList_sameRollNameOnTwoDays_keepsBoth` — script S6. Attendu : les 3 noms du jour 1 sont encore dans une liste du disque.

#### MHL-08
Chaîne : la liste Simple écrit des chemins relatifs au dossier de la carte (`FanOutCopier.swift:1713-1714`), mais `rollFolder(forManifestPath:)` rend la racine du disque (`HashListVerifier.swift:20-23`). Le test `test_rollFolder_simpleHidden_fallsBackToDestRoot` fige cette règle sans jamais vérifier de vrais fichiers. Seul « Copy folder contents only » sans dossier marche.

Test : `HashListVerifierTests.test_simpleList_realRoll_allMatch` — run avec `hashListStyle = .simpleHidden`, puis `verify(hashListPath: result.mhlPaths[0])`. Attendu : `missing == 0`. Aujourd'hui : tout manque.

#### MHL-09
Garde cherchée et absente : le « -2 » n'est jamais gardé. La réponse à la question est un simple oui/non (`DuplicatePromptCoordinator.swift:149-155`) et `runRollNames` n'est rempli qu'avant le run (`TransferViewModel.swift:791-799`, `BackupConfiguration.swift:54`, `QuickCopyFormModel.swift:513`).

Chaîne : `AlreadyBackedUpInfo` ne reçoit que les noms demandés (`TransferViewModel.swift:338`), pas les dossiers utilisés → `verifyBackedUp` recalcule les noms avec `plannedRootNames` (`:912`), qui ignore le « -2 » décidé par `resolveCrossRunRollNames` → il lit `A001/ascmhl` de l'autre carte (`:952-959`).

Test : étendre les tests de `verifyBackedUp` — carte X dans `A001`, carte Y dans `A001-2` ; abîmer un fichier de `A001-2` ; appeler `verifyBackedUp` pour Y. Attendu : `mismatched == 1`. Aujourd'hui : 0.

#### MHL-12
Chaîne : `disambiguatedRootNames` compare les noms en tenant compte de la casse (`FanOutCopier.swift:464`), donc pas de « -2 » → `buildSharedMHLs` cherche un writer commun par chemin exact (`:806`) et en crée deux → même numéro, même seconde, noms identiques à la casse près : un seul fichier sur APFS ou exFAT. `TargetPathValidator` ne bloque que si deux clips ont aussi le même chemin.

Test : `DataIntegrityTests.test_cardNamesDifferingOnlyByCase_getTwoFolders` — `x/CARD/A.mov` et `y/Card/B.mov` vers un même disque. Attendu : deux dossiers, ou une liste qui cite A et B.

#### MHL-10
Gravité : lent mais juste, donc « gêne ». Aucun réglage ne permet de l'éviter.

Chaîne : `append` réécrit tout quand le nombre d'entrées est un multiple de 5 (`ASCMHLWriter.swift:69`). `drainVerifies` attend la fin de chaque écriture, disque après disque (`FanOutCopier.swift:1696-1716`) : deux disques doublent le temps. Avec « Force re-copy », le nombre d'entrées ne bouge pas : si c'est un multiple de 5, la liste est réécrite à CHAQUE fichier, sinon jamais avant la fin.

Test : `ASCMHLWriterTests.test_tenThousandAppends_renderCountIsBounded` — compter les écritures (`IOPerfProbe`, clé `mhlRender`) pour 10 000 ajouts. Aujourd'hui : 2 000.

#### Vérifié et sain
- Format ASC MHL : dates ISO 8601, `action`, algorithme et date d'origine gardés pour les entrées reprises ; un md5 n'est jamais renommé xxh128.
- Chaîne cohérente avec les fichiers après chaque scénario sauf MHL-05. L'algorithme C4 lui-même est couvert par des valeurs connues (Tests/C4HashTests.swift:6-13), non relancées ici.
- Stop puis relance d'UNE carte : la liste partielle est remplacée, la chaîne n'a pas de trou.
- Chaîne illisible : mise de côté, jamais réécrite, échec de fermeture signalé au résultat.
- Deux dossiers sources de même nom dans un run : dossiers séparés, une liste chacun.
- Deux cartes « contents only » dans un run : une seule liste commune, complète.
- Noms avec `& < > " '` et accents : aller-retour exact.
- Entrées md5 d'un autre outil : jamais utilisées pour sauter un fichier.
- Registre « non vérifié » en ASC MHL : reste prudent après un plantage.

#### Pistes écartées ou non prouvées
- Déjà signalé par d'autres, non répété ici : même taille mais contenu changé (VER-01, reproduit par le script S3) ; liste fermée pour une destination en échec (VER-06, script S12) ; entrées md5 annoncées fausses (VER-12, script S7) ; une seule liste relue par « Check data » (HIS-06).
- Cartes sans identifiant de volume : elles partagent la même clé `nouuid|` (Services/RollNumberer.swift:12), donc le même nom automatique. Non prouvé : je n'ai pas vérifié qu'un macOS actuel monte une carte sans identifiant.
- Caméras qui formatent toujours avec le même identifiant : deux cartes seraient prises pour la même. Aucune preuve matérielle.
- Trou de numéro et liste hors chaîne après un plantage (script S9) : le code de l'outil de référence les accepte.
- Nom de fichier avec un caractère de contrôle : la liste devient illisible. Prouvé sur le writer, mais je ne connais aucune caméra qui en écrit.
- `HashListBuilder`, `HashListNamer`, `HashListWriter` : aucun appelant dans l'app, donc aucun effet.

### Fenêtre principale (WIN)

#### WIN-01
Scénario : movies A et B, A affiché. Clic droit sur B > « Run Now ». B s'affiche, rien ne part.
Chaîne : `onRun` sélectionne B puis poste l'ordre au tour suivant (BackupListView:39-42). `.id(config.id)` (MainView:291) crée un éditeur neuf, avec `hostWindow` vide. La fenêtre n'est donnée que par un `async` plus tardif (MainWindowTarget:52). `shouldHandle(nil)` rend vrai seulement s'il n'existe aucune fenêtre principale (ligne 27), donc faux ici. Sur l'onglet déjà sélectionné, tout marche.
Test : fenêtre hôte avec `MainView`, deux movies, A sélectionné ; exécuter l'action de l'onglet B ; attendre 1 s ; vérifier que `startTransfer` de B a été appelé (ou `showValidationError` vrai si B est vide).

#### WIN-02
Scénario : A et B enregistrent dans `/Volumes/SSD1`. Copier A. Ouvrir B, jamais copié : la carte SSD1 montre 100 % et « Complete ».
Chaîne : Overview:136 passe `transferViewModel.progress`, commun à tous les onglets. DLV:309 teste seulement qu'il n'est pas vide. DLV:459 cherche une ligne par chemin de destination. `destinationPresentation` prend le dernier résultat du même chemin (Presentation:30) et donne l'état « done » sans regarder `configId` (Presentation:32, 53-57). Un run en parallèle écrit dans son propre modèle, donc ses barres et son échec n'arrivent pas sur ses cartes ; l'icône de l'onglet et History restent justes.
Test : `activeConfigId = A`, `progress.perDestProgress = [ligne complète /dst]`, un résultat réussi pour `/dst` ; `destinationPresentation(for: "/dst", configId: B, …).status` doit être `.pending` (il est `.done`).

#### WIN-03
Scénario : A copie. Lancer B. Stop sur B, puis « Run Now » sur B pendant que l'arrêt se termine.
Chaîne : `cancelAll(for: B)` annule le worker puis le retire aussitôt du suivi (TVM:1333-1339). `isTransferActive(B)` devient faux. Le nouveau Run passe la garde de la ligne 485 et enregistre un worker 2. Le worker 1 finit et `finishConcurrentTransfer` retire l'entrée B, donc le worker 2 (ligne 528). `promptOwner` ne cherche que dans ce suivi (650-653) : une question du worker 2 attend sans fin. Si A finit, ⌘Q quitte sans avertir. Différent de EJC-04 (Stop qui arrête un autre movie).
Test : enregistrer w1 pour B, `cancelAll(for: B)`, enregistrer w2 pour B, terminer w1 ; `isTransferActive(B)` doit rester vrai, et une question de w2 doit arriver sur le modèle principal.

#### WIN-04
Scénario : A copie. B est Netflix, avec une carte « A 001# ». Run sur B, « Auto-fix & run ». Le dossier écrit porte le nom interdit.
Chaîne : `autoFixNetflixNames` remplit les corrections (Actions:14) ; `beginTransfer` les vide et les passe (187-190) ; TVM:108 appelle `startConcurrentTransfer(config:)` sans elles ; TVM:491 lance le worker avec la valeur par défaut `[:]`. La numérotation automatique, si elle est active, masque le défaut.
Test : run A bloqué par une question ; `startTransfer(config: B, rollNameFallbacks: [src: "A_001_"])` ; le dossier à l'arrivée doit être `A_001_`.

#### WIN-05
Scénario : movie « Jour » avec des dossiers réglés. Duplicate. Supprimer l'original sans relancer FilmCan. Lancer la copie : les cartes arrivent en haut du disque, sans dossiers ni renommage. Variante : changer les dossiers de la copie change ceux de l'original.
Chaîne : `newConfig = config` garde `selectedOrganizationPresetId` (BackupListView:45). La fiche appartient à l'original ; `delete` l'enlève (ConfigurationStorage:151). `resolveOrganizationPreset` ne la trouve plus et lit les champs « off » (TVM:728-738), vides pour un movie qui a toujours eu sa fiche. Variante : `updateSelectedPresetFromCurrent` écrit dans la fiche commune (BEV:1028-1050). L'aperçu des dossiers montre le résultat, mais aucun message.
Test : storage temporaire, movie avec fiche ; dupliquer ; la copie doit pointer une fiche dont `ownerFilmId` est le sien ; supprimer l'original ; la fiche de la copie doit exister.

#### WIN-06
Scénario : `configs.json` et `.bak` abîmés. Lancement 1 : bandeau rouge. L'utilisateur quitte, comme demandé, et relance. Tout est vide, sans bandeau. Il crée un movie : l'historique est écrasé.
Chaîne : `quarantine` déplace le fichier et son `.bak` (337-347). Au lancement 2, `hasConfig` est faux : les trois listes sont vidées et `load` sort sans rien signaler (228-236). `saveIsBlocked` est neuf, donc `save` écrit `history.json` vide ; la 1re écriture garde l'ancien en `.bak`, la 2e l'écrase aussi. Les rushes et le Catalog ne sont pas touchés. Rare : il faut les deux fichiers abîmés.
Test : dossier avec `configs.json` = `{ nope` et un `history.json` valide ; ouvrir deux fois `ConfigurationStorage(baseDirectory:)` ; la 2e fois, `transferHistory` doit contenir l'entrée, et encore après deux `add`.

#### WIN-07
Scénario : règle de source « ZOOM* » dans la détection des sources (pas celle du son). Brancher l'enregistreur : badge « Sound recorder card », interrupteur sur Camera.
Chaîne : `refreshAutoDetectedSources` ajoute le chemin sans deviner le type (BEV:720-740) ; `mediaKind` rend `.camera` par défaut (486-488) ; le run lit la même donnée (TVM:812). Contournement : cliquer l'interrupteur, ou clic droit > « Sound card ».
Test : config avec un dossier d'enregistreur reconnu déjà dans `sourcePaths`, `sourceMediaKinds` vide ; après `drivesDidChange()`, `mediaKind(for:)` doit être `.sound`.

#### WIN-08
Scénario : carte son « NO NAME » ajoutée (Sound), copiée, retirée. Carte caméra « NO NAME » ajoutée au même movie : elle est sur Sound.
Chaîne : le retrait n'enlève que l'exclusion (BEV:44-45, 88-89). À l'ajout, `guessMediaKinds` saute un chemin qui a déjà un type (493) et n'écrit jamais Camera (494).
Test : `addSource(p)` avec des WAV ; `removeSource` ; remplacer le contenu par des MOV ; `addSource(p)` ; `mediaKind(for: p)` doit être `.camera`.

#### WIN-09
Scénario : A001 copiée, éjectée, 20 clips de plus tournés, remise. Save To affiche « 64 GB already there » alors que 20 clips ne sont nulle part. « Run Now » les copie bien ; le danger est de croire la carte finie. « Refresh Drives » corrige l'affichage. Le badge de la carte a le même défaut (EJC-07).
Chaîne : au montage, `refreshAllDriveData(includePreview: false)` (BackupEditorView:293) ne relance pas `refreshPreview`, appelé seulement si la liste des chemins change (221-222). `requiredBytes` garde l'ancienne valeur ; `holdsBackup` (Models/DestProgress.swift:36-38) reste vrai ; le dossier du roll existe, donc le contrôle des dossiers passe aussi. Le commentaire de `holdsBackup` promet le contraire.
Test : source copiée, `perDestProgress` complet ; ajouter un fichier ; poster `.filmCanDriveListChanged` ; `previewInfo.totalBytes` doit augmenter.

#### Vérifié et sain
- Questions (doublon, fichiers illisibles, identité de roll) d'une copie en parallèle : elles arrivent à l'écran et reprennent le bon run, hors WIN-03 (PromptRoutingTests).
- ⌘B et les menus agissent dans une seule fenêtre ; double clic sur Run pendant le contrôle des cartes : un seul départ (Actions:23).
- Destination dans la source, chemins identiques, disque débranché ou en lecture seule : refusés avant Run. (Source dans la destination : ENG-01.)
- Suppression d'un movie : confirmation, et menu grisé pendant sa copie (pas de régression).
- `configs.json` seul abîmé avec un `.bak` sain : le `.bak` est repris.
- Démo : ne supprime que ce qui lui appartient, refuse pendant sa copie.
- Barres : pas de retour en arrière, 99 % au maximum avant la vraie fin.
- Conseils de vitesse, feuille Duplicate found, ligne de résultat, titre de fenêtre : rien trouvé à la lecture.

#### Pistes écartées ou non prouvées
- Deux calculs de taille en même temps : le plus ancien peut finir en dernier et afficher un total faux. Non rejoué ; le moteur revérifie la place.
- Interrupteur Camera/Sound remis sur Sound toutes les 6 s avec une règle son active : lu dans BEV:771-774, mais c'est peut-être voulu (la règle gagne).
- Feuille « Pre-flight Report » (DryRunSheet, DryRunPlanner) et `ResultsView` : aucun écran ne les ouvre, donc aucun effet.
- Refresh Drives, visite guidée et tick des 6 s sur plusieurs fenêtres (audit-ui-cleanup 59c4f86) : `main` l'a déjà corrigé autrement (gardes dans MainView, DriveListTicker).
- Non relus en détail : DonationPromptView, QuickTourView (texte et ancres), TitlebarAccessory, DestPickerView.

### Movie settings (MOV)

#### MOV-01
Scénario : cartes A001 (clips `A001C001.mxf`) et A002 (clips `C0001.MP4`), Include = `A*`, un disque, Run.
1. `shouldInclude` teste le motif sans `/` sur le nom du fichier seul (FileEnumerator.swift:201-203, 212). Aucun fichier de A002 n'est retenu.
2. La garde « rien à copier » ne regarde que le total du run (FanOutCopier.swift:922). A001 suffit à la passer.
3. Les dossiers de cartes viennent des fichiers retenus (FanOutCopier.swift:945) : A002 disparaît du plan, sans avertissement.
4. Run réussi. History enregistre `sources: sources`, donc A001 et A002 (HistoryRecorder.swift:63-71).

Limites : A002 n'est PAS scellée (TransferViewModel.swift:546-548), l'éjection depuis l'app avertit donc encore. Seule dans le run, elle échoue avec « Failed to read source », message trompeur. Sur A001, les fichiers qui ne commencent pas par A sont laissés de côté et la carte est scellée ; le sceau garde le filtre, ce qui est voulu (VER, pistes).

Test : `FanOutCopierIntegrationTests.test_includePattern_cardWithNoMatch_isReported` : deux dossiers comme ci-dessus, `includePatterns = ["A*"]` ; attendu : clips de A002 copiés, ou erreur ou avertissement qui nomme A002.

#### MOV-02
Scénario : movie vierge, « Rename files » = `{date}_{filename}`, dossiers non touchés. SSD_B échoue. Retry, depuis la carte.
1. Le run utilise les champs `offOrganization…` et écrit dans `20261222_A001` (TransferViewModel.swift:728-751).
2. Le contexte gardé ne contient que l'identifiant de la fiche, ici vide (HistoryRecorder.swift:79).
3. `resolvedPreset(from:)` rend nil (TransferViewModel.swift:755-757) : la réparation copie toute la carte dans `A001`, sans filtre.
4. `patchDestResultToSuccess` met SSD_B au vert (1394-1397). `20261222_A001` reste incomplet.

Avec une fiche, même effet si l'utilisateur change les dossiers entre le run et Retry : la fiche est relue en direct (756).
Aussi : `sourceMediaKinds` est celui du movie, sans les cartes Sound reconnues par leur nom (HistoryRecorder.swift:83), donc réparées dans le dossier Camera.
Les fichiers réparés sont copiés et vérifiés : ils sont au mauvais endroit, pas perdus.

Test : `RepairFailedDestTests.test_repairFromSource_usesTheRunsOwnPreset` : config sans fiche, renommage actif, échec simulé, réparation ; attendu : fichiers dans le dossier du run, aucun dossier `A001`.

#### MOV-03
Scénario : « Add sound drives by name » actif, motif `SOUND` ; carte caméra `SOUNDSTAGE_A` ajoutée à la main ; dossiers Camera et Sound séparés.
1. L'ajout automatique compare le nom exact (FilmDriveDetector.swift:164) : pas d'étiquette Sound. L'écran et l'aperçu disent Camera (BackupEditorViewModel.swift:486-488).
2. Au run, toute source sans étiquette est testée avec « contient le mot » (TransferViewModel.swift:818-822 ; SourceFilterMatching.swift:13) : elle devient Sound.
3. Choisir Camera efface l'étiquette (BackupEditorViewModel.swift:501-502), donc l'étape 2 s'applique toujours.

Test : `ManualSourceMediaKindTests.test_explicitCamera_beatsSoundNamePattern` : `setMediaKind(.camera)`, motif `SOUND`, run ; attendu : fichiers dans le dossier Camera.

#### MOV-04
Chaîne : `resolveDestFilePath` appelle `OrganizationTemplate.resolve(… counter: 0 …)` (FanOutCopier.swift:601-603), formaté `%03d` (OrganizationTemplate.swift:154). L'aperçu passe aussi 0 (BackupEditorViewModel+NamePreview.swift:10). L'exemple de la doc (`A001_001.R3D`, `A001_002.R3D`) est faux aussi parce que les clips d'une carte gardent leur nom.

Test : `OrganizationTemplateTokenTests.test_counter_countsTheSources` : deux dossiers sources, renommage `{date}_{counter}` ; attendu : `…_001` et `…_002`.

#### MOV-05
Le motif avec `/` est comparé au chemin entier du fichier, du début à la fin (FileEnumerator.swift:212, 223-226). Un fichier ne finit jamais par `/`, donc `*/PROXIES/` ne correspond à rien. `*/PROXIES/*` marche, sauf si PROXIES est à la racine de la carte. Exclure trop peu ne perd rien ; le motif Copy-only de l'aide, lui, ne retient aucun fichier : échec « Failed to read source » si la carte est seule, carte oubliée en silence sinon (MOV-01).

Test : `SourceFilterMatchingTests` ou un test de `FileEnumerator` : chaque exemple cité par l'aide, sur une arborescence A001/CLIPS et A001/CLIPS/PROXIES.

#### MOV-11
Scénario : movie « Film A » avec dossiers `{movie}/{day}/Camera`. Clic droit › Duplicate. Dans « Film A Copy », dossiers changés en `TESTS`. Run sur « Film A » : la carte part dans `TESTS`.
1. La copie change `id` et `name`, mais garde `selectedOrganizationPresetId` (BackupListView.swift:45-51).
2. Modifier la copie écrit dans cette fiche (OrganizationEditorModel.swift:162-177, ou `updateSelectedPresetFromCurrent`, BackupEditorViewModel.swift:1027-1052).
3. Le run de « Film A » lit la même fiche par son identifiant (TransferViewModel.swift:716-717).
4. Supprimer « Film A » retire la fiche (ConfigurationStorage.swift:151). La copie retombe sur les champs `offOrganization…`, vides en général (TransferViewModel.swift:728-738) : ni dossiers, ni filtres. Un nouveau lancement ne répare pas ce dernier cas.

Limite : un movie sans fiche (dossiers jamais modifiés) n'est pas touché. Sans modification ni suppression avant de quitter, le lancement suivant sépare les deux movies.

Test : `FilmPresetOwnershipTests.test_duplicateMovie_getsItsOwnRecord` : dupliquer un movie avec fiche ; attendu : identifiants de fiche différents, `ownerFilmId` égal à celui de la copie. La duplication est dans la vue : il faut d'abord la sortir dans `AppState`.

#### Vérifié et sain
- **Changement de réglages pendant une copie** : le run travaille sur sa propre copie des réglages, prise au départ (TransferViewModel.swift:118-137, 200). Politique de doublons, vérification, dossiers et nom du movie changés en cours de route ne valent que pour le run suivant. Seul Retry relit les réglages actuels (MOV-02).
- **Jour de tournage** : même calcul dans l'aperçu et dans le run (BackupEditorViewModel.swift:601-607 ; TransferViewModel.swift:781-788). Le jour est enregistré avant la copie.
- **« Same settings as » et import d'un fichier** : le nouveau movie a sa propre fiche ; modifier l'un ne touche pas l'autre (« Duplicate » : non, voir MOV-11) (FilmPresetOwnership.swift:58-73 ; FilmsOnly.swift:104-117). Supprimer un movie supprime sa fiche.
- **Édition des filtres et des dossiers** : la fiche modifiée est recopiée dans le movie au rafraîchissement (BackupEditorView.swift:266-268), donc un autre réglage ne l'écrase pas.
- **Fichier `.filmcan-movie`** : disques, cartes, jour et épisode retirés ; nouvel identifiant à l'import ; version trop récente et ancien fichier de presets refusés avec un message clair (FilmsOnly.swift:178-222).
- **Deux sources vers le même dossier ou le même fichier** : refus avant toute écriture (FanOutCopier.swift:1211-1229), sauf la casse (MHL-12).
- **Netflix Ingest** : ASC MHL imposé par le moteur, même si « Simple » était choisi (FanOutCopier.swift:772-773). Le remplacement des réglages demande confirmation.
- **Noms de dossiers** : `/`, `:` et `..` ne peuvent pas sortir de la destination (OrganizationTemplate.swift:178-183, 284-297).
- **Sauvegarde des réglages** : écriture atomique avec copie `.bak`, et aucun enregistrement par-dessus un fichier illisible pendant la session (ConfigurationStorage.swift:202-226, 309-317).

#### Déjà signalé ailleurs
Counter style : ENG-02, ENG-04, ENG-08. « Skip » puis Retry : HIS-03. Dossier de logs commun : HIS-10. « New Movie from These Settings » : HIS-11. Liste Simple : MHL-07, MHL-08, VER-10, ENG-10, ENG-14. Quick Copy et réglages du movie : QCK-02, QCK-03, QCK-08. Import des movies : SET-01.

#### Pistes écartées ou non prouvées
- Carte filtrée puis scellée : voulu, le sceau garde le filtre (VER, pistes).
- Include et Copy-only remplis ensemble : Copy-only est ignoré sans le dire (FileEnumerator.swift:201-206). Prouvé, mais l'aide ne promet rien sur leur combinaison.
- `{date}` ou `{time}` dans les dossiers : une reprise un autre jour recopie tout. Écrit dans l'aide de « Force re-copy » (BasicOptionsView.swift:261).
- Dossier de logs personnalisé repris d'un autre Mac par un fichier `.filmcan-movie` : effet sur le log non suivi jusqu'au bout.
- Défaut connu (a), interrupteur Camera d'une « Sound recorder card » : cause non cherchée ici. MOV-03 est un cas voisin, pas sa cause prouvée.

#### Non couvert
Rien n'a été vu dans l'app : lecture de code et un script seulement. Éditeur de dossiers en arbre (FolderStructure.swift) et détection `{jour}` : non relus en détail.

### Réglages (SET)

#### SET-01

Scénario : l'utilisateur a exporté ses movies en novembre. En décembre, il supprime un movie par erreur et importe ce fichier pour le retrouver. Il clique « Import selected ». Tous ses autres movies reprennent leurs réglages de novembre : anciens disques, anciens dossiers, ancien mode de vérification. Le backup suivant part avec ces réglages.

Chaîne :
1. Fichier lu, tous les movies cochés : `historyImportSelection = Set(configs.map(\.id))` (SettingsView.swift:680).
2. La feuille ne montre que des noms (SettingsView.swift:772-777, 804-807).
3. `importMoviesHistory` → `applyMoviesHistoryImport` : même identifiant, donc `updatedConfigs[index] = config` (ConfigurationStorage.swift:459-460) ; même chose pour les réglages de dossiers (471-472) et les entrées d'historique (481-482).
4. `save()` (500). L'ancienne version n'existe plus que dans `configs.json.bak`, écrasé au `save()` suivant (309-314).
5. L'éditeur ouvert reprend aussitôt la version importée (BackupEditorView.swift:269-272).

L'autre import (`.filmcan-movie`) crée toujours un nouveau movie et n'écrase jamais (docs/features/destination-presets.md:21).

Test : `ConfigurationStorage(baseDirectory:)` temporaire ; ajouter un movie avec destination `/Volumes/OLD` ; exporter ; passer la destination à `/Volumes/NEW` ; importer. Aujourd'hui la destination redevient `/Volumes/OLD` sans aucun signal. Le correctif doit exposer la liste des movies qui seront remplacés, et le test la vérifie.

#### Vérifié et sain

Réglages, un par un (défauts identiques entre l'écran et le lecteur, sauf mention) :

| clé | contrôle | lecteur | défaut |
|---|---|---|---|
| `historyRetentionLimit` | General, champ + flèches (10 à 1000) | TransferViewModel:18, 1247 ; import | 200 (SET-05) |
| `disableSpotlightIndexing` | General, interrupteur | SpotlightIndexing:16, TransferViewModel:205 | oui |
| `reportArchiveEnabled` | General, interrupteur | ReportArchive:19 | oui |
| `reportArchiveFolder` | Choose… / Reset | ReportArchive:27, aussi pour un rapport recréé | vide = Documents/FilmCan Reports (SET-04) |
| `appearanceAccentMode`, `appearanceAccentHex` | Appearance | FilmCanTheme:62-67 | kodak, #FFC900 |
| `appearanceSuccessHex` | Verified progress | FilmCanTheme:75, 89 | #3B9953 |
| `appearanceBackgroundHex`, `SidebarHex`, `PanelHex`, `TextHex` | Window | FilmCanTheme:25-55 | #1B1B1B, #1F1F1F, #2A2A2A, #F4F2EE |
| `notifyOnComplete`, `notifyOnError` | This Mac | TransferViewModel:9-10 | oui, oui |
| `ntfyEnabled`, `ntfyURL` | Phone, Own ntfy server | TransferViewModel:11-12, PhonePush | non, vide |
| `ntfyUseCustomServer` | Use my own… | PhonePush:77 | absent = selon l'URL |
| `phonePushTopic` | QR code, New Channel… | PhonePush:97 | vide, créé par un clic |
| `ntfyTitleTemplate`, `ntfyMessageTemplate` | Message | TransferViewModel:13-14 | mêmes textes |
| `webhookEnabled`, `webhookURL` | Webhook | TransferViewModel:15-16 | non, vide |
| `webhookIncludeFullPaths` | Include full file paths | TransferViewModel:17 | non (sans effet : NOT-07) |
| trousseau `ntfyBearerToken`, `webhookHeaders` | champs | NotificationDispatcher:72, 90, 124, 138 | vide (SET-03, NOT-06) |
| `filmcan.cardRoleOverrides` (et détails) | Recognition › Forget | FilmDriveDetector:85 (détails : écran seulement) | vide |
| `settingsPage` | colonne de gauche | SettingsView:87 ; anciennes valeurs reprises | general |
| `defaultLogLocation` | aucun | aucun | SET-13 |

- Import : fichier abîmé ou ancien fichier de présets refusé avec un message, avant toute écriture. Doublons d'identifiants dans le fichier : fusionnés. L'éditeur ouvert ne réécrit pas l'ancienne version par-dessus.
- Secrets : ni jeton, ni en-têtes, ni canal ntfy dans l'export. Jeton au trousseau, copie en clair des anciennes versions effacée après migration. Le canal QR est dans les préférences, par choix. URL de webhook dans le journal : NOT-20.
- La limite d'historique n'efface que des entrées de `history.json` : ni PDF, ni log, ni Catalog, ni fichier copié.
- Recognition : une correction vaut pour la fenêtre principale et Quick Copy (même `detectedCardRole`). « Forget » d'un roll garde l'ancien nom réservé. L'aide des familles de cartes correspond au détecteur.
- Raccourcis affichés : les huit existent, avec la bonne touche et la bonne action, et n'agissent que dans la fenêtre principale de devant.
- Sparkle : adresse en https, clé publique présente, appcast au build 38 comme project.yml. Installer pendant une copie passe par la question « Quit FilmCan? ». Vérification automatique non dite dans la doc : NOT-19.
- Appearance : chaque couleur a son Reset ; la fenêtre principale se redessine à chaque changement.
- Bannière de test sans réponse quand macOS refuse : NOT-14.
- Boutons de don de la page About : repliés sur deux lignes dans `main`. Branche `fa19114` : même but, inutile.

#### Pistes écartées ou non prouvées

- Taille de la fenêtre : `SettingsWindowSizer` (SettingsView.swift:118-130) prend la fenêtre active 50 ms après l'ouverture, sinon la première visible. Si les Réglages ne sont pas encore devant, c'est la fenêtre principale qui passerait à 740x660. Jamais observé : à essayer avec plusieurs fenêtres.
- Alerte « Import/Export Error » posée sur la vue mère pendant que la feuille de choix est ouverte : pourrait ne s'afficher qu'après sa fermeture. Non rejoué.
- Défaut connu (a), carte son restée sur Camera, cause probable : `refreshAutoDetectedCards` passe son tour quand la carte est déjà dans la liste (BackupEditorViewModel.swift, `if sources.contains(path) && !config.soundDayFolderAutoDetect { continue }`), donc l'étiquette Sound n'est pas posée. Zone fenêtre principale.
- Correction d'une carte oubliée après formatage : l'identifiant du volume change en général au formatage. Dépend de la caméra, non testé.
- Volume sans identifiant : la correction ne peut pas être retenue (BackupEditorViewModel.swift:653-656). Aucun cas réel trouvé.
- Valeur de couleur invalide → blanc : seulement en modifiant les préférences à la main.
- Texte et fond de même couleur : permis, mais choix de l'utilisateur, et les Réglages restent utilisables pour le Reset.
- Très vieil export sans `filmPresets` : un movie dont le préset manque garderait un lien mort, sans message. Non testé.
- Catalog et Quick Copy déjà ouverts pendant un changement de couleur : pas de redessin forcé trouvé, effet à l'écran non vérifié.
- En-têtes du webhook visibles en clair à l'écran, alors que le jeton est masqué : à trancher par le propriétaire.
- Clavier et VoiceOver : code lu seulement, contrôles natifs avec libellé. Rien essayé à l'écran.

### Quick Copy (QCK)

#### QCK-01
Scénario : carte Sony montée « Untitled », Quick Copy vers BACKUP, Stop à 50 %, fermer. Clic droit sur la même carte, FilmCan Copy, Run.
Chaîne : `init` → `refreshGenericRollNames()` (Session:72) → `existingRollNames` liste les dossiers présents, dont `Untitled_01` (GenericRollNameScanner:17-18), sans regarder à qui ils sont → `Untitled_02` → `runRollNames` (FormModel:513) → le moteur cherche un roll existant sous ce nom (FanOutCopier:554), n'en trouve pas et copie tout. Dans la MÊME fenêtre, la reprise marche (Session:335). La fenêtre principale garde le nom par carte (BackupConfiguration.swift:275-284).
Test : `QuickCopyFormModelTests.test_genericCard_alreadyOnDestination_resumesItsRoll` : dossier `Untitled_01` avec un `roll.json` au même UUID et même chemin source ; attendu `rollNameOverrides[path] == "Untitled_01"`, aujourd'hui `Untitled_02`. `test_existingFoldersOnDestination_areSkipped` doit rester vrai pour une autre carte.

#### QCK-02
Scénario : nouveau movie vierge, Verification = Paranoid, exclusion `*.THM`, dossiers non touchés. Quick Copy, choisir ce movie, Run : copie en Fast, `.THM` compris. La fenêtre affiche bien « Fast check », mais rien ne dit que le movie demande autre chose.
Chaîne : `FilmStarter.blank` donne `preset: nil` → le réglage va dans `config.engineOptions` (BackupEditorViewModel:175-179) et n'est recopié dans une fiche que si elle existe (:1180-1182) → `selectedPreset` nil → `effectiveVerification` = `.fast`.
Test : `QuickCopyFormModelTests.test_selectFilm_withoutRecord_usesTheMoviesOwnSettings` : film sans fiche, Paranoid, `offOrganizationExcludePatterns = ["*.THM"]` ; attendu `makeConfiguration().engineOptions.verificationMode == .paranoid` et `runPreset()?.excludePatterns == ["*.THM"]`.

#### QCK-03
Scénario : movie avec dossiers `{movie}/{day}/Camera`, jour automatique, départ Day01, un run par jour. Le 3e jour, Quick Copy avec ce movie : « Shoot day » dit Day01 et la carte rejoint les rolls du premier jour.
Chaîne : `applyRollNumberingAndDay` écrit le jour dans `RollNumberingStore` (:785, :803), jamais dans le movie enregistré → `selectFilm` lit `film.day`.
Test : `QuickCopyFormModelTests.test_selectFilm_usesTheRunningShootDay` : état `currentDay = "Day03"`, `lastRunDate = aujourd'hui` ; attendu `form.day == "Day03"` (le jour devra être injecté).

#### QCK-04
Scénario : carte de 500 Go, disque avec 600 Go libres, Stop après 400 Go. Il reste 200 Go libres et 100 Go à copier. « Not enough space on BACKUP », Run gris.
Chaîne : `runBlocker` compare `totalBytes` (toute la sélection) à la place libre ; seule exception `holdsBackup`, vraie uniquement après une copie complète dans la même fenêtre. Le commentaire FormModel:594-596 dit que le moteur refuserait : faux, il ne compte que les fichiers manquants.
Test à la main : image disque APFS de 1 Go, carte de 700 Mo, Stop vers 60 %, Back to settings ; attendu Run actif et reprise. Unitaire : `destinationsShortOfSpace` devra recevoir les octets restants par disque.

#### QCK-05
Scénario : movie avec RAID_A et RAID_B, RAID_B débranché. Quick Copy depuis le Finder : Save To ne montre que RAID_A, aucun message, Run, « Copied and verified ». L'utilisateur croit avoir ses deux copies.
Chaîne : `includedDestinationPaths.filter(pathExists)` → `drives(for:)` → `addNewlyOffered` ne reçoit que RAID_A. Même filtre sur les dernières destinations (Session:62-63), puis la liste mémorisée est remplacée à Run (:339). Si RAID_B est branché pendant que la fenêtre est ouverte, il est bien ajouté.
Test : `QuickCopySessionDropTests.test_movieDestinationMissingAtOpening_isListedNotConnected` : movie avec un dossier existant et un absent ; attendu `form.missingDestinations` contient l'absent et `missingDestinationWarning != nil`.

#### Vérifié et sain
- Vérification, doublons, mise en page, projet, jour, Camera/Sound et disques choisis dans la fenêtre arrivent au moteur (FormModel:482-514 → Session:324-353 → TransferViewModel:1088-1113). Exclusions et renommage d'une fiche existante aussi, via `runPreset()`.
- Source ajoutée deux fois : ignorée (Session:231-236). Carte et son DCIM : les cartes ajoutées par le movie sont filtrées ; ajoutées à la main, elles sont copiées deux fois, dans deux dossiers, sans perte.
- Source débranchée avant Run : le moteur refuse avec une erreur claire (FanOutCopier:900-904), jamais un faux succès.
- Fermeture pendant une question : Stop répond à la question et la relance toutes les 0,5 s (Session:358-394). Une fenêtre fermée reste suivie jusqu'à la fin réelle du run avant le quitter automatique.
- Quitter automatique : attend les runs de la fenêtre principale (Coordinator:156). Jamais de quitter sans que l'utilisateur ferme la fenêtre.
- Fenêtre principale cachée : toujours récupérable par File › New Window, « Edit in FilmCan », ou le Dock quand aucune fenêtre n'est visible.
- Échec partiel : un résultat par disque ; « Back to settings » puis Run ne recopie que le disque en échec (sauf QCK-04).
- Rangement avec movie : nom et id du movie dans History et le Catalog ; le sceau se pose avec ou sans movie.

#### Pistes écartées ou non prouvées
- Source dans la destination, destination sur la carte, source = destination : non bloqué dans Quick Copy, déjà décrit par ENG-01.
- PDF perdu si l'app quitte : EJC-03. Message téléphone perdu : NOT-12. « Stop and Quit » sans trace : HIS-08. Deux copies vers un même dossier partagé : MHL-11. Éjection d'un disque à plusieurs lignes : EJC-01.
- Deux fenêtres sur la même carte et le même roll en même temps : hors périmètre dans la spec ; conséquence exacte non suivie dans le moteur.
- Zoom H5/H6 : un `.WAV` et un fichier de projet par prise donneraient 50 % d'audio, donc Camera (seuil strict, voulu par un test). Contenu réel des cartes non vérifié.
- « Edit in FilmCan » pourrait montrer la fenêtre Catalog si la principale est fermée (Coordinator:197-211 prend toute fenêtre titrée) : ordre des fenêtres non testé.
- Alerte « already copied » absente de Quick Copy : aucune doc ne la promet.
- Masquage réel, menu Services et Dock : non testables en lecture seule ; gate Q1-Q3, Q11-Q13 à passer dans l'app.

### History et Catalog (HIS)

#### HIS-01
Scénario 1 :
1. Carte A001 (30 clips) copiée sur A et B, vérifiée : « 2× ✓ ». Juste.
2. La carte, non formatée, repart en caméra : 15 clips de plus.
3. Deuxième run qui n'atteint que A : B décoché, B en échec avant son premier fichier (plein, par exemple), ou Quick Copy avec B débranché, car il saute les disques absents (QuickCopy/QuickCopySession.swift:324-331).
4. Le Catalog affiche 45 fichiers et « 2× ✓ ». Les 15 nouveaux clips ne sont que sur A. L'utilisateur formate.

Le moteur décrit ces relances du jour sur la même carte comme courantes (FanOutCopier.swift:559-560).

Scénario 2 : disque navette, `/Volumes/SSD/D1/SOUND` lundi vers A et B, `/Volumes/SSD/D2/SOUND` mardi vers A seul, dossiers de destination par jour. Un seul roll « SOUND », « 2× ✓ » ; celui de lundi disparaît de la liste. Le moteur, lui, sait que ce sont deux sources (Models/RollIdentity.swift:29-37).

Chaîne : `record` ne crée une copie que pour les disques qui ont reçu un fichier (MediaCatalogStore.swift:104-123 ; `rollFolders`, FanOutCopier.swift:72-74) → `identityKey` = movie + nom du roll + volume source, sans le chemin ni les clips (MediaCatalog.swift:52-54) → `merge` ajoute les nouveaux fichiers au roll (:128-131) et ne touche pas aux copies absentes du run (:132-138) → `coverage` compte B (:56-63) → badge « 2× ✓ » (Views/CatalogView.swift:288-291). Effet de plus : `clipKeys` garde les anciens clips seulement (:127).

Gardes existantes : si B a reçu au moins un fichier puis échoué, sa copie passe bien à « non vérifiée ». Dans la fenêtre principale, un B coché mais débranché arrête le run avant la copie (FanOutCopier.swift:1234-1240) : ce cas ne déclenche pas le défaut.

Test : `MediaCatalogTests.test_merge_newClipOnOneDrive_isNotSafe` — fusionner un roll `[C0001]` avec copies A et B vérifiées, puis le même roll `[C0001, C0002]` avec copie A seule. Attendu : `coverage == .single`. Aujourd'hui : `.safe(drives: 2)`. Second test : deux `sourcePath` différents, clips différents, même nom et même volume. Attendu : 2 rolls.

#### HIS-02
Scénario : un dossier de la carte est illisible (erreur de lecture, droits). FilmCan montre la liste, l'utilisateur continue. Les autres fichiers sont copiés et vérifiés sur A et B. Le Catalog dit « 2× ✓ ». La carte n'est pas scellée, mais le Catalog donne le feu vert.

Chaîne : `runPlan.files` ne contient que les fichiers lisibles, les autres vont dans `ignoredUnreadable` (FanOutCopier.swift:927-935) → `isProven` compare seulement `plan.files` (MediaCatalogStore.swift:162-166) → `verified: true` (:112-113). `CardSealService.shouldSeal` exige `ignoredUnreadable.isEmpty` (:101).

Test : `MediaCatalogTests.test_isProven_ignoredUnreadable_isFalse` — `RunPlan(files: [f1], ignoredUnreadable: ["/Volumes/CARD/BAD"])`, `DestResult.verifiedSourcePaths = [f1.sourcePath]`. Attendu : `isProven == false`. Aujourd'hui : `true`.

#### HIS-03
Scénario :
1. B contient déjà `A001/C0001.MP4`, un autre clip (ancienne carte du même nom, ou fichier posé au Finder). A est vide.
2. Run vers A et B. À la question « doublon », l'utilisateur répond Skip pour garder l'ancien clip.
3. A réussit. B échoue : « A different file with the same name is already there ». Correct.
4. Le bouton « Retry… » est proposé. L'utilisateur choisit l'autre disque (seul choix si la carte est retirée).
5. L'ancien clip de B est remplacé sans question. Si c'était la seule copie, il est perdu. B passe au vert.

Chaîne : contenu différent avec Skip → `.conflict`, fichier laissé en place (FanOutCopier.swift:2024-2043) → panneau affiché une fois le run fini, pour tout échec, `.conflict` compris (DestinationListView.swift:66-69, 690-693 ; `FailedDestRetryPanel`, `hasSibling`) → `repairRoll` ne protège un fichier présent que si `isFlatFolder` (RepairCoordinator.swift:102-111) → `copyFromSibling` finit par `rename` par-dessus (SiblingDestSource.swift:103-108) → succès (TransferViewModel.swift:1369-1371).

Garde existante : si le dossier `A001` de B vient de FilmCan et d'une autre carte, une question « même carte ou autre carte » passe avant ; répondre « autre carte » évite le conflit. Un dossier fait au Finder n'a pas cette question.

Test : `RepairFailedDestTests.test_repairFromSibling_keepsDifferentFileAlreadyThere` — reprendre `test_repairFailedDest_fromSibling_copiesAllFilesAndUpdatesResult`, écrire d'abord un `a.bin` différent dans `failedRoot`, `failureReason: .conflict`. Attendu : contenu d'origine intact et `ok == false`. Aujourd'hui : écrasé, `ok == true`.

#### HIS-04
Scénario : 50 fichiers vers B, un fichier rate la vérification et est supprimé. B est « FAILED ». Dans History (List view décochée), clic droit, « Check data for B » : « Verified 49 file(s). All files match. », coche verte devant B. Même chose après Stop : la liste partielle est au même chemin.

Chaîne : un fichier raté n'est pas ajouté à la liste (FanOutCopier.swift:1692-1697), la liste est scellée quand même (:1608-1627) ou écrite en partiel au même chemin (ASCMHLWriter.swift:94-99 ; le lecteur n'a pas de cas à part pour une liste partielle) → `verify` ne connaît que ses entrées (HashListVerifier.swift:40-54) → `verificationSuccess` ignore `result.success` (TransferHistoryView.swift:606-612) → l'icône suit ce statut et non le résultat (:829-837) → le disque est noté comme portant la sauvegarde (:614-616). Limite : le mot « FAILED » reste en bas de la carte.

Test : extraire la décision dans une fonction pure (résultat enregistré + rapport → statut), puis `HistoryCheckDataTests.test_failedDestination_allListedFilesMatch_staysFailed`. Attendu : échec. Aujourd'hui, le code donne `.success`.

#### HIS-05
Scénario : run vers A et B, B a échoué ou est devenu douteux. « Check data for A » lit A seulement ; la feuille dit « Checked: A, B ». L'utilisateur croit B relu.

Chaîne : `runVerification` lit une seule liste (:597) → `destinationsVerified(in:)` rend tous les résultats qui ont un `hashListPath` (:1172-1180) → affichés dans « Checked » (:653, :1139-1143) et passés à `setVerifiedDestinations` (:615-616), lu par la fenêtre principale (Views/BackupEditor/BackupEditorView+Overview.swift:379-386 ; DestinationListView.swift:174-189). C'est une des causes possibles du défaut ouvert (b), la barre « already there ».

Test : rendre la fonction testable avec le chemin relu, puis `test_checkOneDestination_reportsOnlyThatOne` : 2 résultats avec liste, contrôle de A. Attendu : `[A]`. Aujourd'hui : `[A, B]`.

#### HIS-06
Scénario : 3 cartes copiées en un run sur BACKUP1. Une semaine après, « Check data for BACKUP1 » répond « Verified 312 file(s). All files match. ». 312 = la première carte. Les deux autres n'ont pas été relues.

Chaîne : une liste par roll (`mhlPaths`), mais `mhlPath = mhlPaths.first` (FanOutCopier.swift:118-119) → `hashListPath: dr.mhlPath` (TransferViewModel.swift:1020) → seul champ enregistré (TransferHistoryEntry.swift:67, 228) → seule liste relue (TransferHistoryView.swift:919-922). « Verify data » du message « Already backed up » relit bien toutes les cartes.

Test : `ExplodeFanOutResultTests.test_twoCards_historyKeepsBothChecksumLists` — `DestResult` avec 2 `mhlPaths`, enregistré par `HistoryRecorder`. Attendu : les 2 chemins dans l'entrée. Aujourd'hui : 1.

#### HIS-07
Scénario : une carte est arrêtée après quelques fichiers sur B, sous le nom « Untitled ». L'utilisateur la relance sous « A001 ». L'alerte dit : « “A001” already copied as “Untitled” on B ». Il annule, croyant la carte sauvée.

Chaîne : `record` garde aussi les copies d'un run échoué, avec `verified: false` (MediaCatalogStore.swift:104-122) → `earlierCopies` exige seulement `!roll.copies.isEmpty` (MediaCatalog.swift:184) → message sans mention d'échec (EarlierCopyWarning.swift:18-25).

Test : `CardFingerprintTests.test_earlierCopies_ignoresUnverifiedCopies`. Attendu : liste vide. Aujourd'hui : 1 résultat.

#### HIS-08
Scénario : copie de nuit, coupure de courant à 60 %. Au retour, History montre le dernier run réussi et rien d'autre. Même chose si l'utilisateur a choisi « Stop and Quit ».

Chaîne : `recordHistory` et `MediaCatalogStore.record` ne sont appelés qu'après la dernière passe (TransferViewModel.swift:353-365) → « Stop and Quit » appelle `cancelAll()` puis rend `.terminateNow` sans attendre (FilmCanApp.swift:253-257).

Test : ceux de la branche (`InterruptedRunJournalTests`, commit 5c73470).

#### HIS-09
Scénario : B échoue, « Retry » le répare. La fenêtre passe au vert. Le Catalog garde « 1 drive only » et demande une deuxième copie. L'utilisateur relance : « Already backed up ». Le Catalog ne bouge pas. Il ne se corrige que si un fichier est recopié.

Chaîne : `repairFailedDest` ne modifie que `results` et `progress` (TransferViewModel.swift:1361-1425) → au run suivant tout est sauté, `nothingCopied` est vrai, et la branche qui appelle `recordHistory` et `record` n'est pas prise (:328-343). Pour Off puis Fast : les fichiers sont relus et prouvés (FanOutCopier.swift:1175-1188), mais ce résultat est jeté au même endroit. Enregistrer ce cas demande aussi de remplir `rollFolders` pour un roll entièrement sauté : aujourd'hui il ne l'est que par un fichier copié (:72-74).

Erreur dans le sens prudent : rien n'est perdu, mais l'écran qui doit dire « sûr ou pas » a tort.

Test : `RepairFailedDestTests.test_repairedDestination_updatesCatalog` (store temporaire, réparation réussie ; attendu : copie B `verified == true`) et `MediaCatalogTests.test_rerunNothingCopied_recordsProvenCopies`.

#### HIS-10
Scénario : « Custom folder » pour les logs, disques A et B. A échoue, B réussit. Un seul fichier reste, `transfer_20261222-143005.log`, « Status: SUCCESS », destination B. L'échec de A n'a plus de log. Le PDF à côté du log est remplacé de la même façon, donc « Open report — A » ouvre celui de B (la copie d'archive reste séparée par disque).

Chaîne : boucle sur les destinations avec le même dossier et le même modèle (BackupLogWriter.swift:83-104) → nom identique dans la même seconde → écriture qui remplace (:246) → chemin du PDF tiré du log (BackupReportWriter.swift:8-10, 347). `{counter}` vaut toujours « 001 » (LogFileNamer.swift:48, LogFolderNamer.swift:50), alors que l'aide annonce « 001, 002, 003… » (LogsOptionsView.swift:103). Date fixe : `customDate` remplace l'heure du run (BackupLogWriter.swift:82, 16).

Test : `BackupLogWriterTests.test_customFolder_twoDestinations_writeTwoLogs` — 2 résultats, `logLocation = .custom`, dossier temporaire. Attendu : 2 `logFilePath` différents et 2 fichiers. Aujourd'hui : 1, sauf si la seconde change entre les deux. Second test : deux runs avec `run_{counter}` ; attendu 2 fichiers.

#### HIS-11
Scénario : un run Paranoid, avec dossiers par jour et une source Sound. Clic droit, « New Movie from These Settings », Run. Le nouveau movie copie en Fast, dans un simple dossier au nom de la carte à la racine du disque, le son traité comme de la caméra.

Chaîne : `recallSettings` part de `BackupConfiguration.empty` (:1208) et ne recopie que 8 réglages en plus des chemins (:1210-1225). `TransferOptionsSnapshot` n'enregistre pas `verificationMode` (TransferHistoryEntry.swift:78-95) ; `EngineOptions()` vaut `.fast` (EngineOptions.swift:18). `entry.runContext` (preset, modèles de dossiers, `sourceMediaKinds`, `hashListStyle`) n'est jamais lu ici.

Test : extraire `BackupConfiguration.init(recalling: entry)`, puis `test_recall_keepsVerificationModeFoldersAndSoundTags`.

#### Vérifié et sain
- Catalog : deux disques nommés « Untitled » comptent pour deux ; deux dossiers d'un même volume comptent pour un.
- Catalog : relancer pour ajouter un disque ne rétrograde pas la copie déjà vérifiée sur l'autre.
- Catalog : une copie en Verification Off ou un run échoué n'est jamais « vérifié », hors HIS-01 et HIS-02. Fichier illisible mis de côté, pas écrasé.
- Même carte reconnue malgré un autre nom, un décalage horaire entier ou une copie du contenu seul. Une carte formatée et reremplie ne correspond pas à l'ancienne.
- « Check data » : liste vide ou illisible = message d'erreur, jamais « tout va bien ». « Verify data » relit toutes les cartes sur tous les disques.
- History : écriture atomique avec copie `.bak` ; fichier illisible mis de côté et écriture bloquée ; limite de 10 à 1000 entrées, les plus anciennes partent d'abord ; import et export lus.
- Retry depuis l'autre disque : relit la copie écrite, traite toutes les cartes, ne scelle une liste que si tout est passé. Retry depuis la carte garde le choix Skip.
- `explodeFanOutResult` : une ligne par disque, succès repris du moteur sans arrangement.
- Export JSON et fenêtre Catalog : lus, rien trouvé. `TotalTransfersEditMode` et `HashListBuilder` ne sont appelés par rien : sans effet.
- Branches : les lignes en cause de tous les constats notés « aucun » (HIS-01 à 06, 09, 10, 11, 14, 15, 18) sont toujours là sur les quatre branches (relu avec `git show <branche>:<fichier>`).

#### Pistes écartées ou non prouvées
- Deux partitions d'un même disque physique comptent pour « 2× ✓ » (`driveKey` = volume, MediaCatalog.swift:18-20). Vrai dans le code, mais compter par volume semble voulu (commentaire :18-19) : à trancher par le propriétaire.
- Recherche du Catalog sur le fil principal : 0,31 s par lettre pour 400 000 fichiers, 0,05 s pour 100 000 (mesuré hors de l'app). Gênant seulement avec des séquences d'images.
- `LogItemizeParser` peut prendre un mot comme « hd » ou « cf » pour un code rsync : sans effet, les compteurs retombent sur ceux du moteur.
- History d'un Quick Copy sans movie non affichée : limite déjà écrite dans CLAUDE.md:109.
- `configs.json` absent alors que `history.json` existe : l'historique serait ignoré puis écrasé. Aucun chemin trouvé qui mène là.
- « Verify data » ne compte pas une carte dont la liste a disparu : la liste était forcément lisible juste avant, au début du run.
- `docs/technical-debt.md:73` cite un test qui n'existe plus (`…chainKeepsOneGeneration`) et contredit CLAUDE.md:109. Doc périmée, hors de ma zone.

### Rapports PDF (PDF)

#### PDF-01
Scénario : une carte a un dossier illisible. FilmCan demande quoi faire, l'utilisateur continue. Le PDF remis à la production dit « Verified ✓ ».
Chaîne : le moteur note les illisibles dans `RunPlan.ignoredUnreadable` (FanOutCopier.swift:925-935) → `explodeFanOutResult` ne transmet comme avertissement que la liste non fermée (TransferViewModel.swift:1014) → le rapport ne liste que ce qui est sur le disque (BackupReport.swift:207-211) → tout y est prouvé, donc `verified = true` (:165).
Gravité alignée sur HIS-02. L'utilisateur a accepté l'omission ; le lecteur du PDF, non.
Test : `BackupReportTests.test_ignoredUnreadable_neverVerified` : carte avec `LOCKED/` en 000, `unreadableHandler = { _ in true }`. Attendu : `verified == false` et `LOCKED` cité.

#### PDF-02
Scénario : A001 est copiée le matin. L'après-midi, A001 et B001 sont branchées, Run. Le PDF de l'après-midi ne parle que de B001.
Chaîne : `rollFolders` n'est rempli que par un fichier réellement écrit (FanOutCopier.swift:71-74) → les rolls du PDF viennent de ce seul dictionnaire (BackupReport.swift:134-141) → un résultat sans roll est sauté (TransferViewModel.swift:386).
Test : `BackupReportTests.test_resumedCard_isListed` : copier A, puis A+B. Attendu : 2 rolls.

#### PDF-03
Scénario : deux cartes nommées « Untitled », numérotées A001 et A002 par FilmCan. Le PDF montre deux fois « Untitled ».
Chaîne : la clé de `rollFolders` est le chemin de la source → `lastPathComponent` de cette clé devient le titre (BackupReport.swift:142).
Test : `BackupReportTests.test_rollTitle_isTheAssignedName` : `rollNames = [a: "A001", b: "A002"]`. Attendu : titres A001 et A002. Pour un roll « contents only », garder le nom de la carte, comme le Catalog.

#### PDF-04
Scénario : Movie settings › liste « Simple (hidden) », Paranoid. Run réussi, PDF gris « Not everything is verified ».
Chaîne : `ReportRecreation.checksums` ne lit que `ascmhl/` (ReportRecreation.swift:62-67) → aucun fichier listé → note « Not in the checksum list » (BackupReport.swift:240) → `proved` faux, donc `.copiedNotVerified` (:242-244). Le défaut est la liste ASC MHL : seuls les movies réglés sur Simple sont touchés.
Test : `BackupReportTests.test_simpleList_verifiedRun_isNotCalledUnverified`.

#### PDF-05
Scénario : un movie copie vers `RAID/Master` et `RAID/Safety`. L'archive du Mac ne garde que le rapport de la 2e ; si la 1re a échoué, son rapport « Failed » disparaît.
Chaîne : `driveName` rend le nom du volume (ReportArchive.swift:93-98) → même dossier → `replaceItemAt` (:128-129).
Test : `ReportArchiveTests.testTwoDestinationsOnOneVolumeKeepBothReports`.

#### PDF-06
Scénario : gate G4 avec, en plus, un fichier dont la taille a changé et une liste abîmée.
Chaîne : `statusText` met les problèmes en fin de phrase (BackupReport.swift:118) → `lineBreakMode = .byTruncatingMiddle` (BackupReportWriter.swift:150) dans une case d'une ligne (:242).
Test : `BackupReportTests.test_render_statusIsNeverCut` : `Recreated` avec 3 manquants, 2 tailles changées, 14 non listés, 1 liste illisible. Attendu : le texte du PDF contient « 3 missing » et « 2 changed size ».

#### Déjà signalé ailleurs, confirmé en lisant ma zone
- EJC-02 (PDF perdu si le disque part ou si l'app quitte), EJC-05 (rapport recréé sans bail).
- VER-02 (la recréation avec relecture peut planter), VER-07 (« Your footage is safe and verified » dans un PDF en échec).
- HIS-10 (logs qui s'écrasent, `{counter}` toujours 001), HIS-12 (refus de départ rangé sous le premier disque ; ce cas n'a aucun PDF), HIS-16 (« X of X »).

#### Vérifié et sain
- Verification Off, fichier absent de la liste ou de taille changée : aucun checksum dans le rapport d'origine.
- Un clip arrêté avant sa vérification n'entre pas dans la liste (FanOutCopier.swift:1696-1697).
- Rapport recréé : date de création écrite, « Files were not re-read », jamais « Verified ». Plusieurs générations : la plus récente gagne ; liste illisible comptée ; liste Simple refusée.
- Le PDF est dessiné hors du fil principal, et écrit même si le log est coupé. Un run en échec qui a copié au moins un fichier d'une carte a son PDF.
- « Contents only » : seuls les fichiers de la carte sont listés (lu).
- Mise en page : noms très longs, accents, emoji, japonais, arabe, carte vide, 435 fichiers sur 49 pages, aucun rang coupé.
- Noms d'archive : `/`, `:` et points en tête neutralisés. Tailles décimales, comme le Finder.

#### Pistes écartées ou non prouvées
- Plus d'environ 43 rolls dans un run : le résumé déborde sur le pied de page (P8, 60 rolls). Cas irréaliste.
- « Force re-copy », Stop avant vérification : une ancienne ligne de la liste pourrait faire dire « Verified this run » ou « From an earlier backup ». Non exécuté.
- Rapport recréé de deux disques homonymes : même nom de fichier, donc remplacement probable. Même cause que PDF-05, non exécuté.
- Non testé : vrais MXF, BRAW, R3D, durée nulle ; calendrier non grégorien dans les noms de log ; log sur un vrai disque plein.

### Notifications (NOT)

#### NOT-01
Scénario : un movie, SSD_A et SSD_B, téléphone activé, modèles par défaut. SSD_B se remplit pendant la copie.
1. `sendSource` boucle sur chaque résultat (NotificationDispatcher.swift:16).
2. Pour SSD_A, `success` est vrai : `backupStatus = "Done."`, `backupDetails = "No backup failed."` (NotificationSummaryBuilder.swift:71-73).
3. `{destinations}` vient de `config.destinationPaths`, donc de tous les disques (lignes 86, 94). Le titre par défaut l'utilise (TransferViewModel.swift:13).
4. Un second message arrive pour SSD_B, avec le même titre terminé par « Failed. ». Si un seul message est lu ou reçu, l'échec passe pour un succès. La bannière du Mac n'a pas ce défaut (ligne 82).
Test : `NotificationSummaryBuilderTests.test_defaultTitle_namesOnlyThisDestination` : deux destinations, résultat réussi pour SSD_A, modèles par défaut ; `messageTitle` ne contient pas `SSD_B` et `messageBody` ne contient pas « No backup failed ». Les tests actuels n'ont qu'une destination.

#### NOT-02
Scénario : copie « One destination at a time » sur deux disques, politique de doublon par défaut « Ask ». L'utilisateur part. Le second disque contient un fichier homonyme différent.
1. Chaque disque est un passage séparé (TransferViewModel.swift:223-225, 258), avec ses propres questions.
2. `resolveDuplicate`, `resolveUnreadable`, `resolveRollIdentity` suspendent le moteur (683-704) et n'affichent qu'une feuille. `sendSource` n'est appelé qu'en fin de run (366).
3. La réponse « fichiers illisibles » n'est pas gardée d'un passage à l'autre (DuplicatePromptCoordinator.swift:164-180) : elle est redemandée pour le second disque.
Résultat : copie arrêtée toute la nuit, sans message.
Test : espion sur l'envoi ; `resolveUnreadable(paths:)` doit déclencher une alerte avant la réponse. À la main : deux disques virtuels, mode séquentiel, homonyme différent sur le second.

#### NOT-03
Scénario : dossier « Rushes » sur chaque disque.
`destinationName` et `formatQuotedList` ne gardent que le dernier élément du chemin (NotificationSummaryBuilder.swift:56, 16). Titre obtenu : « A001's backup to "Rushes" and "Rushes" for Film : Failed. » Bannière, ntfy et webhook v1 et v2 sont touchés. En v1, `fields` ne porte pas le chemin non plus.
Test : `destinationSummary` pour les deux chemins ; les deux `body` doivent différer et contenir le nom du volume.

#### NOT-04
Scénario : webhook `http://192.168.1.20:5678/webhook/x`, interrupteur actif, copie terminée.
1. `sendWebhook` appelle `sendJSON` (NotificationDispatcher.swift:139).
2. `isAllowedURL` refuse `http` hors localhost/127.0.0.1 (WebhookService.swift:89-91) ; seule trace : `DebugLog.warn` (188).
3. Erreur réseau et code ≥ 400 : même sort (204-206). `sendJSON` n'a pas de `completion`, donc aucun écran ne peut montrer l'échec.
Test : donner à `sendJSON` un résultat, puis vérifier `.rejectedURL` et le 4xx avec un serveur local. À la main : saisir cette URL, constater qu'aucun avertissement n'apparaît.

#### NOT-05
Scénario : l'utilisateur suit la doc et colle une URL Slack ou Discord. Le corps envoyé n'a que `title`, `message`, `fields` (NotificationDispatcher.swift:142-146). Slack documente l'erreur `no_text` quand `text` manque ; Discord exige au moins un contenu parmi content, embeds, components, file, poll. L'échec reste invisible (NOT-04).
Sources : https://docs.slack.dev/messaging/sending-messages-using-incoming-webhooks/ et https://docs.discord.com/developers/resources/webhook
Test : unitaire sur le payload (`text` ou `content` présent) si le format est ajouté ; sinon relecture de la doc dans les quatre langues.

#### NOT-06
Scénario : serveur ntfy personnel avec jeton, ou webhook avec en-têtes. Mise à jour, copie longue lancée sans ouvrir Settings, utilisateur absent.
1. docs/release.md : chaque nouvelle version déclenche une demande du trousseau.
2. Au lancement, `SecretsMigration` ne lit que l'ancien `webhookSecret`, absent en général. Aucune demande à ce moment.
3. En fin de run, `sendNtfy`/`sendWebhook` appellent `KeychainStore().get` (NotificationDispatcher.swift:124, 138), appel synchrone.
4. `startTransfer` attend `sendSource` (TransferViewModel.swift:366). Sans réponse : pas de message, `isTransferring` reste vrai (398), les disques restent réservés (`defer` ligne 142), le rapport PDF n'est pas lancé (379).
5. « Deny » : `get` rend `nil`, l'envoi part sans jeton, un 401/403 n'est visible nulle part (NOT-15).
Non touché : le mode QR, qui n'utilise pas de jeton.
Test : lecteur de secret injectable qui bloque ; `startTransfer` doit se terminer quand même. À la main : enregistrer un jeton avec un build, lancer une petite copie avec un autre build sans ouvrir Settings.

#### NOT-07
1. L'interrupteur écrit `webhookIncludeFullPaths`, lu seulement dans `sendAggregated` (NotificationDispatcher.swift:107), donc si `webhookTemplateFormatVersion >= 2` (12).
2. Cette valeur vaut 1 (Models/BackupConfiguration.swift:85, 158) et aucune vue ne l'écrit. En v1, `sendWebhook` ignore l'interrupteur (142-146).
3. Interrupteur coupé : `{backupDetails}` reprend `errorMessage` (NotificationSummaryBuilder.swift:79), et `sourceNotFound`, `sourceReadFailed`, `sourceCorruption` contiennent le chemin complet (FanOutCopier.swift:300-304). Il part au webhook et sur ntfy.
Conséquence limitée (un chemin, pas de rushes en jeu), classé grave car la fonction annoncée ne marche pas.
Test : payload v1 avec l'option active (chemin présent), puis avec l'option coupée et l'erreur « Source not found: /Volumes/A001/x » (chemin absent).

#### Issue du run : ce qui part

| Issue | Bannière Mac | Téléphone / webhook | Remarque |
|---|---|---|---|
| Réussi | oui, une par disque | oui, un par disque | |
| Partiel | oui, juste | oui, titre trompeur | NOT-01 |
| Échec d'un disque | oui | oui | NOT-03 si dossiers homonymes |
| Erreur avant copie (place, disque non inscriptible), carte absente au départ | oui, une seule | oui, un seul | NOT-09 |
| Annulé | oui (« fails ») | oui | NOT-17, NOT-18, NOT-21 |
| Tout déjà en place | non | non | NOT-11 |
| Verification Off | oui, sans réserve | oui, sans réserve | NOT-10 |
| Question en attente | non | non | NOT-02 |

Aucun chemin trouvé où le message propre à un disque en échec dit « Done ». Le succès trompeur vient du titre du disque réussi (NOT-01).

#### Vérifié et sain
- Une erreur du moteur avant copie produit bien une notification d'échec (TransferViewModel.swift:270, 1179-1197).
- Les deux interrupteurs « Show a banner… » ne coupent que le Mac, et l'écran le dit.
- Démo : téléphone et webhook coupés (DemoSession.swift:91).
- Runs simultanés : chaque run a son view model et sa configuration ; pas de mélange de noms trouvé. Quick Copy utilise le nom du movie choisi.
- Titre ntfy : accents, emoji et retours à la ligne codés en RFC 2047 ; corps en UTF-8.
- JSON du webhook produit par `JSONSerialization`, donc échappé. Token inconnu dans un modèle : laissé tel quel.
- Redirection vers un autre hôte ou vers http : refusée, le jeton ne fuit pas.
- Jeton jamais envoyé à un canal QR ; jeton et topic ntfy absents des messages de journal lus.
- QR : topic dans le fragment de l'URL, 128 bits aléatoires. « New Channel… » demande confirmation ; FilmCan n'envoie plus à l'ancien topic.
- Bouton de test ntfy : utilise le vrai envoi et explique 401, 403, 404, 429 et URL refusée.

#### Pistes écartées ou non prouvées
- `wasVerified: false` en Fast : déjà signalé (HIS-20, VER-16).
- Mise en veille juste après la copie : l'assertion d'énergie est relâchée à la fin du moteur (FanOutCopier.swift:887-888), avant l'envoi. Perte possible, non mesurée.
- Message ntfy très long (liste de fichiers en conflit) : limite du serveur non vérifiée.
- Priorité ntfy : aucune n'est envoyée, un échec sonne comme un succès. Rien ne promet le contraire.
- `moveWebhookSecretIntoHeaders` pourrait remplacer des en-têtes si le trousseau autorise un secret et refuse l'autre : très improbable.
- `wasPaused` coupe les notifications, mais rien ne met ce drapeau à vrai dans le code lu.
- Non testé : app réelle, téléphone réel, page `/phone/` en ligne.

### Éjection (EJC)

#### EJC-01

Scénario : copie vers un disque exFAT USB. Aucun bandeau orange, du début à la fin.

Chaîne : `ExFATBanner` exige `dp.requiresFullFsync` (ExFATBanner.swift:8, 18). Les 11 créations de `DestProgress` du moteur, les 2 de `TransferViewModel` (:183, :994) et celle de Quick Copy (QuickCopyViews.swift:638) ne donnent jamais cette valeur ; le drapeau calculé en :1079 va au `DestWriter`, pas à la ligne de progression.

Note pour la correction : le bandeau disparaît au statut `.complete`, émis à la dernière relecture (FanOutCopier.swift:2515), donc avant la fermeture de la checksum list (:1614) et avant le log (TransferViewModel.swift:347). Le texte « until the backup ends » demande de le garder jusqu'à la fin du run.

Test : celui de la branche, `HonestOutcomeTests` (`mergeProgress(into:incoming:fullFsyncDests:)`). À la main : ligne 3 de docs/smoke-qa-checklist.md:156.

#### EJC-02

Scénario 1 : « PDF report with thumbnails » activé, carte de 300 clips. La notification « terminé » arrive. L'utilisateur éjecte le disque aussitôt. Soit un clip est en cours de lecture et l'éjection est refusée sans dire pourquoi, soit le disque part et le PDF n'existe nulle part.

Scénario 2 : Quick Copy lancé depuis le Finder, avec un movie qui a le rapport activé. L'utilisateur ferme la fenêtre dès que la copie est finie. FilmCan quitte tout seul et le PDF est perdu.

Chaîne : `sendSource` (:366) → `Task.detached` pour le PDF (:385) → fin de `startTransfer`, bail rendu (:142), `isTransferring = false` (:398) → les vignettes sont lues sur la destination (BackupReportWriter.swift:392-413) → `render` échoue si le dossier n'est plus là (:206-207), `DebugLog.warn` seulement (:428-431), `generate` rend nil → `ReportArchive.archive` n'est pas appelé (TransferViewModel.swift:387-391). Quit : `isBusy` ne connaît pas le rapport (FilmCanApp.swift:237-244). Fermeture : `reap` → `quitIfIdle` → `terminate` (QuickCopyCoordinator.swift:145-158).

Ce qui limite le constat : rapport désactivé par défaut (BackupConfiguration.swift:11) ; il peut être recréé depuis le Catalog. Aucune image n'est perdue.

Test : reprendre `ReportJobsTests` de qt1/alphareplica-top5. À la main : rapport activé, éjecter dès la notification ; attendu : refus clair, puis PDF présent.

#### EJC-03

Scénario : disque navette `SHUTTLE` avec `A001` et `A002`, ajoutés comme deux sources.
1. Run avec A001 seul : A001 est scellé.
2. A002 est ajouté, mais son run échoue, est arrêté, ou n'est jamais lancé.
3. Clic sur l'icône d'éjection du disque. Le disque part sans aucun avertissement. L'utilisateur peut l'effacer.

Même résultat si une seule source, `/Volumes/CARD/DCIM`, est choisie avec « Choose a Folder on This Drive… » : le reste de la carte n'est jamais contrôlé.

Chaîne : l'en-tête du disque passe `summary.paths.first` (SourceListView.swift:171-172 ; menu contextuel 561-571) → `VolumeEjectFlow.eject` évalue le sceau de ce seul chemin (VolumesInUse.swift:120-122) → `evaluate` lit `<ce dossier>/.filmcan/seal.json` (CardSealService.swift:48-51) → `.sealed`, pas d'alerte → `DriveEjector` prend le disque entier (DriveEjector.swift:50) et le démonte avec `kDADiskUnmountOptionWhole` (:60).

Limite : le badge vert manque sur la ligne A002, seul indice à l'écran. L'ordre compte : si A002 est en premier, l'avertissement sort.

Test : sortir la décision dans une fonction pure, par exemple `VolumeEjectFlow.unsealedSources(on: root, among: [String]) async -> [String]`, puis `CardSealServiceTests.test_eject_secondFolderNotSealed_warns` : deux dossiers, `CardSealService.seal` sur le premier seulement, attendu `[second]`. À la main : disque virtuel avec deux dossiers, un seul copié, éjecter ; l'alerte doit nommer A002.

#### EJC-04

Scénario : movie A copie vers un RAID. Dans l'onglet B, Run Now : B copie en parallèle. L'utilisateur revient sur A et clique Stop Backup. B s'arrête aussi. Personne ne le dit dans l'onglet A.

Chaîne : A est le run principal (`activeConfigId == A`), B part dans un worker (TransferViewModel.swift:107-109, 481-496) → Stop appelle `cancelAll(for: A)` (BackupEditorView+Options.swift:410) → `activeConfigId == configId` → `cancelAll()` (:1328-1331) → comme ce n'est pas un worker, boucle sur TOUS les workers (:1306-1317, commentaire « App-level cancel: stop all in-flight transfers across tabs »). `cancelDestination` en copie parallèle fait pareil (:1282-1284). Dans l'autre sens (Stop sur B), seul B s'arrête.

L'intention est écrite dans un test existant : `PromptRoutingTests.test_cancellingWorkerFromItsPrompt_resumesWorkerOnly`, « cancelling a worker's prompt must not cancel the main run ». Le sens inverse n'est pas testé. Les Quick Copy ne sont pas touchés.

Test : `PromptRoutingTests.test_stoppingMainRun_leavesConcurrentWorkerRunning` : `main.activeConfigId = a`, `main.registerConcurrentWorker(worker, configId: b)`, `main.cancelAll(for: a)`. Attendu : `worker.isCancellingAll == false` et `main.isTransferActive(for: b)`. Lu dans le code : `true` et `false`.

#### EJC-10

Scénario : disque exFAT USB. La carte passe à « terminé », l'utilisateur tire le câble sans éjecter. Au rebranchement, le dernier clip peut porter son nom temporaire `.filmcan-<id>-clip.mov`, ou la checksum list peut manquer. La carte, elle, est peut-être déjà scellée. Un nouveau run sur ce roll efface les fichiers `.filmcan-*` (OrphanCleaner.swift:16-45, appelé par FanOutCopier.swift:1057) puis recopie depuis la carte, si elle n'a pas été effacée.

Réponse à la question du brief : « terminé » arrive bien APRÈS le `F_FULLFSYNC` du contenu de chaque fichier et après l'écriture des checksum lists. Il arrive AVANT que le dernier renommage, la checksum list et le sceau soient forcés sur le disque.

Chaîne : `flushCloseAndRename` fait `F_FULLFSYNC`, ferme, puis renomme, sans rien après (DestWriter.swift:193-228) → la relecture de vérification prouve le contenu, pas que le renommage est sur le disque → `seal()` écrit la liste et la chaîne avec une écriture atomique simple (ASCMHLWriter.swift:76-90, 153 ; ASCMHLChain.swift:146) → statut final (FanOutCopier.swift:1635). Le `F_FULLFSYNC` du fichier suivant force sans doute les renommages précédents : seuls les derniers fichiers sont exposés.

Ce qui limite le constat : il faut débrancher sans éjecter, et macOS prévient. Une éjection normale vide tout. Étape supposée : macOS garde encore ces écritures en mémoire quelques secondes. Non mesuré.

Correction possible : un `F_FULLFSYNC` par disque, une seule fois, après la dernière écriture. Elle touche le moteur, donc aussi Fast : décision du propriétaire, à mesurer.

Test (à la main, vrai disque exFAT USB) : copier 20 petits fichiers, tirer le câble dès « terminé », rebrancher, chercher `.filmcan-*` et relire la liste. Dix essais. Pas de test unitaire possible sans disque réel.

#### Vérifié et sain

- **Bail d'un run** : pris une fois et rendu par `defer` juste après (TransferViewModel.swift:140-142). Succès, échec, erreur avant copie, Stop : toujours rendu. Il couvre toutes les passes, la vérification, la checksum list, le sceau, l'historique, le Catalog et le log. Il ne manque que le PDF (EJC-02).
- **Fuite du bail par une question sans réponse** : non. Stop répond à toutes les questions en attente (`duplicates.close()`, DuplicatePromptCoordinator.swift:103-122) ; fermer la fenêtre Quick Copy aussi (QuickCopySession.swift:358-394).
- **Onglet supprimé pendant la copie** : impossible, Delete est grisé (BackupListView.swift:242-243).
- **Avant le bail** : `probeRun` (:128) ne fait que lire. Carte éjectée à ce moment : le run échoue avec un message.
- **Deux runs sur le même volume** : comptage par run, un volume compté une fois par run, double libération sans effet (VolumesInUse.swift:23-43, `VolumesInUseTests`).
- **Destination dans un sous-dossier** : ramenée à `/Volumes/X`.
- **Garde du Finder** : file dédiée et verrou, jamais le fil principal, donc réponse même si l'app est occupée (VolumesInUse.swift:67-80). Démarrée à chaque lancement (FilmCanApp.swift:183). Refus Finder et icônes grises déjà passés à la main (Q17, Q18).
- **Éjection** : chaque chemin de `DriveEjector` répond une fois et une seule ; entrée retirée du movie seulement après succès ; échec toujours affiché.
- **Liste après éjection** : rafraîchie sur montage, démontage, renommage, et toutes les 6 s (DriveListTicker.swift:33-40).
- **Anti-veille d'un run** : pris au début de `FanOutCopier.run` et rendu par `defer`, vérification longue comprise ; compté, donc runs concurrents et Quick Copy couverts (FanOutCopier.swift:887-888). Capot fermé : le Mac dort, voulu et écrit dans PowerAssertion.swift:17-18.
- **Fenêtre principale fermée pendant un run** (lu, non testé) : l'app reste ouverte (FilmCanApp.swift:226-228), le run continue et garde son bail jusqu'à la fin.
- **Tests existants** : `VolumesInUseTests` lu en entier. `DriveSpeedClassifierTests` couvre disque interne, externe et exFAT, mais rien ne vérifie que le drapeau arrive au bandeau : c'est pourquoi EJC-01 est passé. `DriveInfoCacheTests` : noms des tests lus seulement.
- **VolumeRemounter** : code mort. Aucun appel dans l'app ni dans les tests. Il ne peut donc remonter aucun disque.
- **Sceau lu à l'éjection** : relu au moment du clic, pas pris du badge. Fichier ajouté, retiré ou changé, carte formatée, sceau d'une autre carte : tous donnent l'avertissement (CardSealService.swift:48-92).

#### Pistes écartées ou non prouvées

- Carte verrouillée jamais scellée, décalage d'heure sur FAT32/exFAT, réparation qui ne scelle pas : vrais, déjà dans VER-13, VER-14, VER-15.
- Filtre « copy only » puis carte dite sauvegardée : voulu, le sceau garde le filtre (VER, pistes).
- Destination atteinte par un lien symbolique hors de /Volumes : `volumeRoot` rend nil (vérifié par script), donc pas de bail. Rare, et macOS refuse déjà l'éjection tant qu'un fichier est ouvert.
- Volume renommé, ou remonté sous un autre nom (`CARD 1`), pendant un run : le bail garde l'ancien nom, donc le nouveau n'est pas protégé. La copie échoue de toute façon, ses chemins n'existent plus. Lu, non testé.
- Éjection du disque physique d'un conteneur APFS : la garde compare le disque de synthèse (VolumesInUse.swift:82-95) et pourrait ne pas le reconnaître. Chaque volume passe sans doute aussi par la garde. À tester sur un vrai disque APFS.
- Copie séquentielle, premier disque fini : il reste bloqué jusqu'à la fin du run, avec « Stop the copy first ». Correct (son log s'écrit à la fin), mais le conseil est mauvais. Choix produit.
- Refus par une autre app : le message finit sans doute par un code brut, « (error 0x…) » (DriveEjector.swift:83-89). Non vérifié, il aurait fallu éjecter.
- « Stop and Quit » sans attendre le moteur : déjà HIS-08.

#### Non couvert

- Aucune éjection réelle : texte montré par le Finder au refus, « Force Eject » (non protégé, écrit dans VolumesInUse.swift:62), image disque, disque à plusieurs partitions, conteneur APFS, partage SMB.
- Aucune vraie `NSAlert` (EJC-08), aucun écran regardé (EJC-07), aucune mise en veille, aucun débranchement (EJC-10).

Numéros : ceux de la première version sont gardés (EJC-01 bandeau, EJC-02 rapport PDF).

### Documentation (DOC)

#### DOC-01
Texte seulement ; gravité ramenée à `gêne` car le détail (i) est juste. Le saut sur la taille et ses effets sur le sceau sont dans VER.md ; le Stop pendant cette relecture est ENG-11.

Scénario : une carte est copiée et vérifiée. Un clip s'abîme sur le disque sans changer de taille. L'utilisateur coche « Re-verify on resume » pour s'en assurer et relance.
1. Le clip est dans la liste, sa taille est bonne : FanOutCopier.swift:1122-1138, puis 1156.
2. L'option est cochée : seul `sourceHashForReverify` est comparé à la liste (:1169-1173). La carte est intacte, donc le test passe.
3. Le disque n'est pas relu (:1174-1185 ne vaut que pour les fichiers écrits avec Verification Off). Le clip est ajouté aux fichiers de confiance (:1186) et sauté.
4. L'app annonce « Already backed up ». Le clip abîmé n'est pas signalé, sauf si l'utilisateur clique « Verify data ».

Test : dans `DataIntegrityTests`, copier un fichier en Fast, inverser un octet de la copie sans changer sa taille, relancer avec `reVerifyExistingOnResume = true`, et attendre que le fichier soit recopié ou en échec. Prévision d'après le code : il est sauté. Non exécuté.

#### Détail DOC-11
- README.md:39 « + New Backup » ; docs/features/destination-presets.md:10 « File › New Backup » : c'est « + » et « New Movie… » (FilmCanApp.swift:28).
- destination-presets.md:14 « Like ‹movie› » : « Same settings as » (NewMovieChoice.swift).
- destination-presets.md:84 « Verify using hash list » : choix retiré (OrganizationPreset.swift:18-25).
- destination-presets.md:87 et troubleshooting.md:80 : conseils pour rsync, moteur supprimé.
- safe-checks.md:14 « Delete files not in source » : option absente de l'app.
- safe-checks.md:33, faq.md:35, multi-destination.md:41, copy-engines.md:65 : « Options » ; c'est « Movie settings › Copy & Verify ».
- options.md:52 : « Rename only patterns » dépend de « Rename files », pas de « Folder layout » (DestinationsOptionsView.swift, `renameRows`).
- options.md : « Re-verify on resume », « Episode / Project », « Unit » et « Camera format » absents.
- source-selection.md:20 « Auto-detect camera sources » : « Add camera drives by name ». :30-36 icône à cliquer : c'est un interrupteur Camera/Sound. :56 « Not a camera card » : « Not a card » (SourceListView.swift:362).
- transfer-history.md:35 « Use It Again » : « New Movie from These Settings » (TransferHistoryView.swift:284).
- troubleshooting.md:78-79 et multi-destination.md:60-61 « From source / From sibling » : la feuille dit « Source » et « Sibling: ‹disque› ».
- visualizations.md:44 « Orange: paused » : il n'y a pas de Pause.
- « Fast » pour « Fast check » dans plusieurs pages.
- catalog.md:50-51 : le menu ne cite pas « Create report from… ».

#### Détail DOC-14
- Impossibles : #4 (trois clips isolés : refusés, BackupEditorViewModel.swift:1103) ; #14 (webhook v2 : aucun écran, NOT-13) ; #3 (bandeau absent, EJC-01).
- Contraires au code : #7 (« red message blocks the job » : c'est une alerte avec Continue Anyway, puis l'erreur du moteur) ; #16 (DOC-09) ; #2 (balise `<sealed/>` : jamais écrite) ; ligne 262 (DOC-08) ; ligne 148 (« signed with Developer ID » : certificat auto-signé, docs/release.md:15) ; ligne 269 (« rsync code is dormant » : supprimé).
- Mots périmés : F7 et S4b (« None », « New Backup », « Like »), S7 (« folder organization off »), P1 (« Advanced »), C7 et R3 (« Not a camera card »), T13 (sans objet).
- Le « Speed advice gate » est rangé après les limites connues : facile à manquer.
- Présent sur qa-fixes et absent de `main` : bloc « Status and handoff », niveaux A à D, tests 6b, 8b, 21, 22, 23, 24, 25, passe visuelle VP1-VP16, numéros RA et RC à la place des doublons R, date et build de chaque réussite. 193 lignes contre 171.
- À la fusion : les coches Q, M, L, T de `main` (cbde3ea) sont plus récentes, à garder. VP11 parle de 8 pages de Réglages, il y en a 6. 6b et 24 testent du code qui n'est que sur la branche.

#### Vérifié et sain
- Gatekeeper : même marche à suivre, par version de macOS, dans README, installation, troubleshooting, site, release.md et CLAUDE.md.
- docs/features/stop.md : Stop à la place de Run Now et délai de 1,5 s ; Movie settings en quatre groupes ; choix de « Start from » ; six pages de Réglages ; raccourcis de la page Shortcuts identiques aux menus.
- Fast par défaut ; Skip, Overwrite, Add counter et Ask each time ; exclusions par défaut identiques au code.
- Rapport recréé (menu du Catalog) ; phrase sur les anciens presets.
- « Auto-detected sources are never removed » : vrai pour la fenêtre principale, hors dossier son du jour.
- Version 1.5.0 / 38 identique dans project.yml, version.json et l'appcast. Signature conforme à release.md.
- Liens relatifs entre fichiers suivis et images : aucun mort. `/#support` marche sur le site, pas sur GitHub.
- `website/` : les pages générées ne sont pas dans git ; elles sont refaites à chaque déploiement, donc pas périmées.
- rsync.md et custom-rsync.md : simple renvoi, corrects.

#### Écarts déjà notés ailleurs
EJC-01 (bandeau), EJC-10 (cache du disque), ENG-07 (Stop), MHL-08 (Check data), MHL-15 (référence ASC MHL), MOV-04 (`{counter}`), NOT-05, NOT-13, NOT-19, NOT-21 (webhook, vie privée, textes), PDF-19 (aide du log, traductions du rapport), QCK-11, QCK-20 (Quick Copy), SET-07 (Recognition), VER-11 (liens symboliques), VER-18 (Fast et Off).

#### Pistes écartées ou non prouvées
- AGENTS.md : cité dans la demande, n'existe pas dans le dépôt.
- roll-numbering.md:29 (« the destination preview and the log path still show the card name ») : l'aperçu reçoit bien un nom de roll (DestinationListView.swift:515) ; le chemin du log n'a pas été vérifié.
- ESSAI-CHECKLIST.md, checklist.md, docs/perf-hdd-fast-mode.md : débuts lus seulement. Documents datés, non cités par CLAUDE.md.
- Phrases sur le moteur de CLAUDE.md (« Fan-Out Engine ») et docs/architecture.md (« Safety guarantees ») : confrontées aux constats ENG, VER, EJC et MHL, pas vérifiées une à une ici.
- Captures de website/assets/docs : présentes, mais pas regardées ; elles peuvent montrer l'ancien écran.
- fr/de/es : structure comparée et phrases fausses recherchées ; pas relus phrase par phrase.

