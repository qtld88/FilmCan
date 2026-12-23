# Docs et site FilmCan : vérification du 2026-12-23

**Suivi, le même jour (branche `qt1/doc-site-fixes-2026-12-23`)** : D-01 à D-30, A-01 à A-06 et S-01 à S-03 sont corrigés, docs en 4 langues et captures refaites. L-01 à L-16 sont corrigés dans les docs de cette branche ; le site en ligne garde ces écarts jusqu'à la publication. Le reste de ce fichier décrit l'état **avant** correction.

**Docs du `main` local : non, pas à jour.** **Site : non**, ni celui en ligne (pour la 1.5.0), ni ses sources (pour `main`).

Trois états comparés :

| État | Référence |
|---|---|
| App publiée | 1.5.0, tag `Release_1.5.0` |
| En ligne | http://www.filmcan.eu/, 113 pages identiques à ce que donne `origin/main` (`1ca3909`) |
| À venir | `main` local, `d76190d` : la référence pour le comportement |

Gravité : **sûreté** = trompe sur la sûreté d'une copie ; **faux** ; **manque** ; **cosmétique**.
Les chemins du code partent de `FilmCan/Sources/`. Les lignes de doc sont celles de la partie anglaise. « 4 » = même écart en en, fr, de, es.

## Le compte

| | Sûreté | Faux | Manque | Cosmétique | Total |
|---|---|---|---|---|---|
| Docs de `main` | 4 | 11 | 10 | 5 | 30 |
| Sources du site | 0 | 2 | 0 | 1 | 3 |
| En ligne (1.5.0) | 1 | 14 | 1 | 0 | 16 |
| Aide dans l'app | 0 | 4 | 1 | 1 | 6 |
| **Total** | 5 | 31 | 12 | 7 | **55** |

## 1. Docs du `main` local

| ID | Gravité | Où | Ce qui est écrit | Ce que fait l'app (preuve) | Langues | Texte proposé |
|---|---|---|---|---|---|---|
| D-01 | sûreté | `docs/faq.md:41`, `features/hash-lists.md:4`, `quickstart.md:41`, `privacy.md:9`, `troubleshooting.md:86`, `reference/transfer-errors.md:87` | La liste n'est créée que si la vérification est active. | Une liste est écrite aussi avec Off, marquée « unverified » (`Services/FanOutCopier.swift:1105`, `:1130-1139`, `Services/ASCMHLWriter.swift:289`), et History sait la contrôler (`Utilities/HashListVerifier.swift:166-169`). `hash-lists.md:50` le dit, donc la doc se contredit. Avoir une liste ne prouve pas que la copie a été relue. | 4 | "A checksum list is always written. With Verification Off it is marked as never checked: it does not prove the copy is good." |
| D-02 | sûreté | `docs/troubleshooting.md:88-91`, `features/multi-destination.md:49`, `features/netflix-ingest.md:110`, `README.md:31` | Bannière « DO NOT UNPLUG », qui disparaît à la fin de la vérification du disque. | Le texte est « Keep this drive connected until the backup ends », et il reste jusqu'à la fin du run : liste, journal et rapport s'écrivent encore (`Views/Components/DriveFlushBanner.swift:4-5`, `:28`). | 4 (README : en) | "**Keep this drive connected until the backup ends** stays until the whole run is over. Do not unplug the drive before." |
| D-03 | sûreté | `docs/features/stop.md:10-12`, `features/quick-copy.md:64` | Stop coupe proprement, rien d'autre. | Stop finit d'abord les contrôles des fichiers déjà copiés. **Stop Now** les coupe : ces fichiers restent sur le disque, non vérifiés et hors de la liste (`Views/Components/StopRunButton.swift:30-34`, `QuickCopy/QuickCopyViews.swift:713-714`). | 4 | "Stop finishes checking the files already copied. **Stop Now** skips those checks: the files stay on the drive, unchecked, and the next backup checks them." |
| D-04 | sûreté | `docs/features/copy-engines.md:49`, `reference/transfer-errors.md:61-63`, `:73` | Rien sur une carte qui meurt pendant la relecture Paranoid. | Les copies sont gardées, **non vérifiées**, avec un avertissement (`ViewModels/TransferViewModel.swift:1300-1305`, `Services/FanOutCopier.swift:3467`). | 4 | "The card could not be read again after the copy. N files kept on this drive but not verified: connect the card and run again to check." |
| D-05 | faux | `docs/features/copy-engines.md:55-57`, `features/stop.md:19-20`, `faq.md:38` | Un fichier listé et présent est sauté. | La taille doit aussi correspondre. Si la date a changé, le clip est relu sur la carte : même contenu, sauté ; autre contenu, FilmCan applique « If a file already exists » (`Services/FanOutCopier.swift:1655-1705`). | 4 | "…and still has the right size. A clip whose date changed is read again on the card before it is skipped." |
| D-06 | faux | `docs/features/hash-lists.md:22`, `:70`, `copy-engines.md:31`, `backup-report.md:51`, `troubleshooting.md:83` | Liste Simple toujours dans `<destination>/.filmcan/hashlists/`. | Vrai seulement si le roll est à la racine du disque. Rangé dans des dossiers, sa liste est dans le `.filmcan/hashlists/` **de ce dossier** (`Services/SimpleMHLWriter.swift:19-28`). | 4 | "…in `.filmcan/hashlists/` of the folder that holds the roll." |
| D-07 | faux | `docs/features/hash-lists.md:85`, `troubleshooting.md:108` | Pour continuer l'historique d'une carte, il faut la disposition « Copy folder contents ». | C'est l'inverse : avec **Copy folder contents only**, l'historique est refusé (`Services/FanOutCopier.swift:1155-1167`, `Services/CardHistory.swift:406-409`). | 4 | "The card keeps its own folder at the destination (**Copy folder contents only** is off)." |
| D-08 | faux | `docs/features/copy-engines.md:83-93`, `multi-destination.md:52`, `:58-63`, `troubleshooting.md:77-79`, `architecture.md:81` | Retry apparaît sur tout disque en échec ; seul « Sibling » demande un autre disque réussi. Réservé à Paranoid selon troubleshooting. | Pas de Retry du tout si aucun autre disque n'a réussi, même avec la carte branchée (`Views/DestinationListView.swift:722-727`, `Views/FailedDestRetryPanel.swift:19-24`). Aucun lien avec le mode. | 4 | "Retry appears when at least one other drive succeeded. If every drive failed, press Run Now again." |
| D-09 | faux | `docs/features/source-selection.md:90`, `:67-86` | Include d'abord, puis exclude ; copy-only s'ajoute. | Exclude passe d'abord. Si Include est rempli, **copy-only est ignoré** (`Utilities/FileEnumerator.swift:257-266`). La doc ne dit pas que les motifs visent les fichiers, pas le nom de la carte. | 4 | "Exclude always wins. If Include is filled in, Copy-only is ignored. Patterns look at files, not at the card's name." |
| D-10 | faux | `docs/features/push-notifications.md:26` | Settings › **Push**. | La page s'appelle **Notifications** (`Models/SettingsWording.swift:46`). La ligne 39 de la même page est juste. | 4 | "Settings › **Notifications**" |
| D-11 | faux | `docs/features/safe-checks.md:22-23` | Journal impossible : l'app continue sans. « Hash list could not be created ». | Le journal va d'abord dans le dossier de l'app (`Utilities/BackupLogWriter.swift:36-46`). Le message sur la liste n'existe pas ; l'app dit, après la copie, « the checksum list couldn't be written » (`Services/HistoryRecorder.swift:127-130`). | 4 | "Log: FilmCan uses its own log folder instead. Checksum list: a warning after the copy, run again to write it." |
| D-12 | faux | `docs/features/cards-and-drives.md:17` | Icône d'éjection sur une carte ou un disque. | Pas d'icône sur un partage réseau ni sur le disque interne (`Views/Components/EjectButton.swift:17`). | 4 | "…on a card or an external drive (not on a network share or the Mac's own disk)." |
| D-13 | faux | `docs/features/roll-numbering.md:29` | Limite : l'aperçu montre encore le nom de la carte. | L'aperçu utilise le nom du roll (`Views/BackupEditor/BackupEditorView+Overview.swift:306-326`). La partie « journal » n'a pas été confirmée. | 4 | Retirer la partie « destination preview ». |
| D-14 | faux | `README.md:34`, `:52`, `docs/faq.md:18`, `quickstart.md:69` | Sélectionne des fichiers, puis FilmCan Copy. | Plusieurs fichiers isolés bloquent Run (`QuickCopy/QuickCopyFormModel.swift:711`). `quick-copy.md:84` le dit bien. | 4 (README : en) | "Select folders, or one loose file…" |
| D-15 | faux | `docs/architecture.md:3-4` | Le seul trafic sortant est sur demande, mise à jour comprise. | La recherche de mise à jour est active d'office, une fois par jour (`Info.plist:47-50`). `privacy.md:16` est juste. Page non publiée. | en | "…except a daily update check, on by default." |
| D-16 | manque | `docs/features/cards-and-drives.md:8-9` | Pas de badge avec Off ou une carte illisible. | Pas de badge non plus si des liens ou des éléments illisibles ont été laissés de côté (`Services/CardSealService.swift:158`, `Models/LeftOutItem.swift:31-50`). Seul `backup-report.md:93` parle des liens. | 4 | "No badge either when links or unreadable items were left out. FilmCan lists them and asks first." |
| D-17 | manque | `docs/reference/transfer-errors.md:41-63` | Liste des messages. | Absents : filtres qui écartent tout, fichiers visant le dossier des listes, « Another backup is copying into the same folder » (`Services/FanOutCopier.swift:392`, `:413`, `:420`). | 4 | Ajouter ces trois messages, avec quoi faire. |
| D-18 | manque | `docs/reference/transfer-errors.md:82-87` | Résultats de Check data. | Absents : « N files could not be read, so not checked » et « another tool listed them… » (`Utilities/HashListVerifier.swift:211`, `:214`). | 4 | "Could not be read: the drive was probably unplugged. Nothing says these files are damaged." |
| D-19 | manque | `docs/features/destination-presets.md:54-72` | Liste des variables. | `{movie}`, `{day}`, `{episode}`, `{unit}`, `{cameraFormat}` n'y sont pas, alors que `{movie}` est dans l'exemple ligne 40 (`Utilities/OrganizationTemplate.swift:206-210`). | 4 | Ajouter un groupe « Movie and shoot ». |
| D-20 | manque | `docs/features/transfer-history.md:58` | « Kept based on your settings ». | Limite **par movie**, 200 par défaut, Settings › General (`Views/SettingsView.swift:710`, `App/FilmCanApp.swift:220`). | 4 | "FilmCan keeps the last 200 backups of each movie. Change it in Settings › General." |
| D-21 | manque | aucune page | — | Settings › General exporte et importe les movies avec leur historique et leur numérotation, sans le Catalog ni les PDF. Importer un movie déjà là **remplace** ses réglages (`Views/SettingsView.swift:738-758`, `:887`). | 4 | Nouvelle section « Move everything to another Mac ». |
| D-22 | manque | `docs/features/push-notifications.md:94-96` | Seulement fini ou échoué. | L'app prévient aussi quand la copie attend une réponse (`Services/NotificationDispatcher.swift:36-49`). | 4 | "FilmCan is waiting for your answer: the copy goes on once you answer on the Mac." |
| D-23 | manque | `docs/features/options.md:52`, `destination-presets.md:31-50` | Folder layout = un champ texte. | Il y a aussi un éditeur en arbre (`Views/BackupEditor/Options/DestinationsOptionsView.swift:109-119`). | 4 | "Edit the folders as a tree, or as text." |
| D-24 | manque | `docs/features/visualizations.md:11`, `quick-copy.md:29` | Barre : used, to copy, free. | Quatrième part, rayée de vert : « already there » (`Views/DestinationListView.swift:809-816`). | 4 | "…already there (striped green)…" |
| D-25 | manque | `docs/roadmap.md:10` | « Unreleased » ne liste que les nouveautés de décembre. | Les corrections de l'audit n'y sont pas (`docs/audit-2026-12-22/bilan-nuit.md`). | 4 | À écrire avec le numéro de la prochaine version. |
| D-26 | cosmétique | `docs/features/options.md:76` ; en fr, de, es aussi les liens vers les modes de vérification et `multi-destination.md` vers le pipeline | Liens vers une section. | 10 ancres mortes sur le site construit : 1 en anglais, 3 par autre langue. La page s'ouvre, mais en haut. | 4 | Recalculer les ancres. |
| D-27 | cosmétique | `docs/features/transfer-history.md:44`, `quick-copy.md:42`, `:77`, `copy-engines.md:58`, `stop.md:21` | Delete history card ; Run ; Edit in FilmCan… ; « N already backed up ». | Delete Entry… (`Views/TransferHistoryView.swift:314`) ; Run Now (`QuickCopy/QuickCopyViews.swift:476`) ; Edit in FilmCan (`:394`) ; « N files already here » (`Views/Components/InlineFanOutProgress.swift:117`). | 4 | Reprendre les mots de l'app. |
| D-28 | cosmétique | `docs/index.md:11-26` | Sommaire des fonctions. | Manquent : Source Selection, Roll Numbering, Catalog, Cards and Drives, Visualizations. Elles sont dans le menu du site et dans `features/index.md`. | 4 | Ajouter les 5 liens. |
| D-29 | cosmétique | `README.md:19`, `:27`, `:33`, `docs/index.md:17`, `features/index.md:14`, `faq.md:44`, `:60`, `:78`, `troubleshooting.md:69`, `source-selection.md:37` | « presets », « Destination Presets ». | Il n'y a plus de presets, seulement des movies (`Models/FilmsOnly.swift`) ; `options.md:6` le dit. Le titre de la page a changé, pas les liens. | 4 (README : en) | "movie settings", "Starting a movie from another". |
| D-30 | cosmétique | `docs/troubleshooting.md`, partie es | « ¿Aún atascado? » n'est pas un titre. | Seul écart de structure entre les langues. | es | Mettre `##` devant. |

## 2. Sources du site (`main` local)

Les textes de l'accueil sont justes. Il reste les images, toutes du 2026-11-05.

| ID | Gravité | Où | Ce qui est montré | Ce que fait l'app (preuve) | Langues | Proposition |
|---|---|---|---|---|---|---|
| S-01 | faux | `website/assets/screenshot-main.png`, `assets/screenshot-main.png` (README), `docs/main-window-ready.jpg` | Onglets Basic / Source / Destinations / Logs et menu Preset. | Panneau « Movie settings » à quatre groupes, plus de presets (`Views/BackupEditor/BackupEditorView+Options.swift`, `Models/FilmsOnly.swift`). | 4 | Refaire les captures. |
| S-02 | faux | `website/assets/docs/settings-push.jpg` | Onglet Push, réglage ntfy à la main. | Page Notifications, avec QR code (`Models/SettingsWording.swift:46`, `Views/Settings/PhonePushQRBlock.swift`). | 4 | Refaire la capture. |
| S-03 | cosmétique | `website/assets/docs/options-tabs.jpg` | Ancien panneau. | Plus utilisée par aucune page, mais encore publiée. | — | Supprimer. |

## 3. En ligne aujourd'hui, pour quelqu'un qui a la 1.5.0

Cause principale : les docs en ligne ont été écrites **après** le tag 1.5.0. Elles décrivent des fonctions que la 1.5.0 n'a pas. Les preuves sont dans le code du tag `Release_1.5.0`. Adresses : `http://www.filmcan.eu/docs/…`, et `/fr`, `/de`, `/es` devant `docs`.

| ID | Gravité | Page | Ce qui est écrit | Ce que fait la 1.5.0 (preuve, au tag) | Langues | Texte proposé |
|---|---|---|---|---|---|---|
| L-01 | sûreté | `features/copy-engines.html`, `faq.html`, accueil (FAQ 5) | Fast ne relit rien (« no re-read »). | Fast relit chaque copie sur le disque et la compare (`Models/VerifyMode.swift`, `Services/FanOutCopier.swift:1418-1423`). Le site sous-estime le mode par défaut. | 4 | "Fast re-reads every copy from the drive and compares it. It does not re-read the card." |
| L-02 | faux | `features/copy-engines.html`, `multi-destination.html`, `troubleshooting.html` | Un bouton Retry répare un disque en échec. | Il ne s'affiche jamais : son panneau n'est dessiné que pendant la copie, et demande qu'elle soit finie (`Views/DestinationListView.swift:61`, `:542`). | 4 | "If a drive fails, press Run Now again: only the missing files are copied." |
| L-03 | faux | `features/destination-presets.html`, `quick-copy.html`, `options.html`, `transfer-history.html` | Plus de presets ; bouton + avec choix ; fichiers `.filmcan-movie` ; menu Movie dans Quick Copy. | La 1.5.0 a encore les presets (`Views/Sheets/OrganizationSheet.swift:25`, `QuickCopy/QuickCopyViews.swift:281`). Rien de tout cela n'y existe. | 4 | Remettre la page du tag, ou publier la nouvelle version. |
| L-04 | faux | `features/push-notifications.html` | Notifications téléphone par QR code. | Absent : aucun `PhonePush` dans la 1.5.0. | 4 | Idem. |
| L-05 | faux | `features/backup-report.html` | Copie des rapports sur le Mac ; rapport créé après coup depuis le Catalog. | Absents : aucun `ReportArchive` ni `ReportRecreation`. | 4 | Idem. |
| L-06 | faux | `features/copy-engines.html`, `troubleshooting.html` | Listes dans `<dest>/.filmcan/hashlists/`. | Par défaut, elles sont dans `<roll>/ascmhl/`. L'autre dossier ne sert qu'au style Simple (`Services/SimpleMHLWriter.swift:17-19`). | 4 | "In `<roll>/ascmhl/` (default)." |
| L-07 | faux | `features/copy-engines.html`, `stop.html`, `faq.html`, accueil (FAQ 4) | Un fichier est sauté s'il est sur **tous** les disques. | Chaque disque est regardé seul (`Services/FanOutCopier.swift:810-835`). | 4 | "…copied only where it is missing." |
| L-08 | faux | `features/transfer-history.html` | Effacer l'historique empêche de reprendre. | La reprise lit la liste sur le disque (`Services/FanOutCopier.swift:819-822`). | 4 | "It does not affect resuming." |
| L-09 | faux | `features/destination-presets.html` | `{counter}` compte 001, 002, 003. | Il vaut toujours 000 dans les dossiers (`Services/FanOutCopier.swift:467`). | 4 | Retirer la variable et l'exemple. |
| L-10 | faux | `features/push-notifications.html` | Webhook pour Slack et Discord ; clés `movie`, `source`… | Ces services refusent ce format. Les clés sont `{movie}`, avec les accolades (`Services/NotificationSummaryBuilder.swift:90`). | 4 | Retirer Slack et Discord, écrire les vraies clés. |
| L-11 | faux | `features/safe-checks.html`, `troubleshooting.html` | Confirmation « Delete files not in source » ; conseil « For rsync ». | L'option et le moteur rsync n'existent plus. | 4 | Supprimer ces lignes. |
| L-12 | faux | `reference/transfer-errors.html` | `Verification failed for N files`, `Cannot read source file`, `Hash list could not be written`, etc. | Ces textes ne sont pas dans la 1.5.0. | 4 | Reprendre la liste de `main`, triée pour la 1.5.0. |
| L-13 | faux | `roadmap.html` | Quick Copy « Unreleased », PDF « in progress ». | Les deux sont dans la 1.5.0 (`QuickCopy/`, `Services/BackupReportWriter.swift`). | 4 | Les passer sous 1.5.0. |
| L-14 | faux | accueil (Smart Date), `faq.html`, `destination-presets.html` | « Custom day boundary ». | L'app n'a qu'une date fixe (`Views/BackupEditor/Options/DestinationsOptionsView.swift:250`). | 4 | "Keep one fixed date in folder names." |
| L-15 | faux | `features/source-selection.html` | Settings › **Recognition**. | Cette page n'existe pas dans la 1.5.0 (`Views/SettingsView.swift:41-89`). | 4 | Retirer ce paragraphe. |
| L-16 | manque | `privacy.html` | Rien n'est envoyé sans ton accord. | La 1.5.0 cherche une mise à jour d'office (`Info.plist:37`). Rien sur tes fichiers n'est envoyé. | 4 | Reprendre `privacy.md:16`. |

### Ce que la publication de `main` changera

- **Corrigé d'un coup, app et docs publiées ensemble :** L-01, L-03 à L-05, L-07 à L-16. L-02 l'est pour l'essentiel (reste D-08), L-06 aussi (reste D-06).
- **Restera faux ou incomplet :** tout D-01 à D-30 et S-01 à S-03.
- **Deviendra faux :** les captures de la section 2, justes pour la 1.5.0.
- **Piège :** publier les docs de `main` sans l'app aggraverait la section 3. Une 1.5.0 n'a ni sondage de la carte, ni Stop Now, ni export CSV/JSON.

## 4. Textes d'aide dans l'app (`main`) qui contredisent la doc

| ID | Gravité | Où | Ce qui est écrit | Ce que fait l'app (preuve) | Proposition |
|---|---|---|---|---|---|
| A-01 | faux | `Models/VerifyMode.swift:23` | Fast ne relit pas la carte. | Fast en relit des échantillons (`Services/SpotCheck.swift`). La doc est juste. | "…then re-reads samples of the card." |
| A-02 | faux | `Views/BackupEditor/Options/LogsOptionsView.swift:119` | ARRI, RED et BRAW : une icône, sauf avec un plugin QuickLook. | Les images viennent des outils gratuits des fabricants (`Services/RawStills.swift`). | "…unless the camera maker's free tool is installed." |
| A-03 | faux | `Services/CardHistory.swift:407-408` | Refus d'un historique : cite « Copy folder contents » sans dire s'il faut l'activer. | Le refus vient dès que le dossier du roll ne garde pas les dossiers de la carte, dont le cas de cette option (voir D-07). | "…does not keep the card's folders as they are (for example **Copy folder contents only** is on)." |
| A-04 | faux | `Views/QuickTourView.swift:307` | Utilisé (foncé), libre (clair). | L'inverse : utilisé en gris clair, libre en gris foncé (`Views/FilmCanTheme.swift`, `FCCapacity`). | "used (light grey), free (dark grey)" |
| A-05 | manque | `Views/SettingsView.swift:622-636` | Liste des mots à insérer dans un message. | `{cardHealth}` fonctionne mais n'est pas proposé (`Services/NotificationSummaryBuilder.swift:168`). | Ajouter la ligne. |
| A-06 | cosmétique | `Models/VerifyMode.swift:21` | Paranoid : « Recommended ». | Le mode par défaut est Fast, et la doc ne recommande aucun mode. | Retirer le mot, ou dire quand choisir Paranoid. |

## 5. Les 25 décisions, une par une

| N° | Sujet | Docs |
|---|---|---|
| 1 | Clip à la date changée | non décrit : D-05 |
| 2 | Carte morte en Paranoid | non décrit : D-04 |
| 3 | Fichier étranger jamais supprimé | juste (`transfer-errors.md:55`), sans le cas de la relecture |
| 4 | Marque « jamais vérifié » | juste (`backup-report.md:71`) |
| 5 | Liens sur la carte | presque absent : D-16 |
| 6 | Décalage d'heures entières | non décrit, sans conséquence |
| 7 | Check data relit le disque | non précisé, rien de faux |
| 8 | Re-verify on resume | juste (`options.md:19`) |
| 9 | Liste enregistrée toutes les 2 s | non décrit, sans conséquence |
| 10 | Mémoire des disques vidée à la fin | juste (`copy-engines.md:20-24`) |
| 11 | Include patterns | incomplet : D-09, D-17 |
| 12 | `{counter}` retiré | juste sur `main` ; faux en ligne : L-09 |
| 13 | Accents dans les dossiers | juste (exemple « Amélie ») ; le réemploi de l'ancien nom n'est pas dit |
| 14 | Import d'un movie déjà là | non décrit : D-21 |
| 15 | Limite d'historique par movie | vague : D-20 |
| 16 | Contenu de l'export | non décrit : D-21 |
| 17 | Quick Copy et réglages du movie | juste (`quick-copy.md:30`, `:40`) |
| 18 | Day facultatif | juste (`quick-copy.md:36`) |
| 19 | Deux copies vers un même dossier | non décrit : D-17 |
| 20 | Slack et Discord | juste sur `main` ; faux en ligne : L-10 |
| 21 | Clés du webhook | juste ; les anciennes clés, encore envoyées, ne sont pas citées |
| 22 | Pas d'éjection sur le réseau | faux : D-12 |
| 23 | Un disque trop petit arrête tout | juste (`safe-checks.md:21`, `transfer-errors.md:43`) |
| 24 | Sondage de la carte en Fast | juste (`copy-engines.md:123-129`) ; l'aide de l'app est fausse : A-01 |
| 25 | Branche oubliée | sans effet sur la doc |

Autres corrections visibles du bilan : Stop et Stop Now (D-03), « could not be read » dans Check data (D-18). « Disconnected » au lieu de « I/O error » est juste (`transfer-errors.md:52`).

## 6. Vérifié et correct

- Accueil dans `main` : textes justes, 86 clés dans chacune des 4 langues.
- 4 langues : mêmes pages, mêmes structures, sauf D-30. Aucune langue en retard.
- Version et téléchargement : 1.5.0 partout, le DMG répond, `version.json` et `appcast.xml` sont bons.
- Le site se construit en local sans rien installer. Aucun lien interne mort, sauf les ancres de D-26.
- Pas publiés par erreur : `docs/plans/`, l'audit, `docs/promo/`. La liste des pages est fixe (`scripts/build_docs.py:32`).
- Lues, sans autre écart que ceux du tableau : `docs/release.md`, `reference/netflix-asc-mhl-requirements.md`, `catalog.md`, `smart-date.md`, `netflix-ingest.md` (D-02 seulement).
- Webhook : chaque movie envoie bien le format décrit. Un second format existe dans le code, mais aucun réglage ne l'active (`Models/BackupConfiguration.swift:88`).
- Installation, permissions, premier lancement, mise à jour, roadmap 1.5.0, santé de carte, colonnes CSV et JSON du rapport, Smart Date, copie depuis le Finder.

## 7. Pas vérifié

- Rien n'a été joué dans l'app : tout vient du code, des pages et des captures.
- Qualité des traductions : structure, chiffres et code comparés, pas chaque phrase.
- Le nom de la carte dans le chemin du journal (D-13).
- Les installateurs des fabricants (REDline, art-cmd) : seuls les chemins cherchés par FilmCan sont dans le code.
- Le besoin réel de **Full Disk Access** en 1.5.0 : le site en ligne le demande, les docs de `main` disent que non. À essayer sur un Mac neuf.
- Le refus par Slack et Discord : repris de l'audit, pas essayé.
