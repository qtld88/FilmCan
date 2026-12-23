# Audit FilmCan, 2026-12-22 : phase 3, plan de correction

Construit sur le [rapport](report.md) et la [checklist](checklist.md). 197 constats : 172 sans question, 25 en attente d'une décision (marqués **D**).

## Comment c'est découpé

Neuf lots. Un fichier n'appartient qu'à un seul lot. `FanOutCopier.swift` (45 constats) est dans le lot Moteur, coupé en trois tranches qui se suivent. `TransferViewModel.swift` (43) est dans le lot Run.

| Vague | Lots | Condition |
|---|---|---|
| 1 | 0 | seul : il réunit les branches |
| 2 | 1a, 4, 6, 7 | lot 0 validé |
| 3 | 1b, 2, 3, 5 | vague 2 réunie |
| 4 | 1c, 8 | vague 3 réunie |

**Constat à cheval sur deux lots :** le lot principal le porte, l'autre fait sa part dans ses propres fichiers. La ligne de checklist se joue à la vague indiquée, quand toutes les parts sont là.

**Nuit du 23 décembre :** une seule session fait les lots l'un après l'autre, sur une seule branche. Les vagues donnent alors l'ordre. Les constats **D** sont sautés.

## Règles communes

- Le test d'abord, en échec, puis la correction. Un commit par constat, avec son ID. Ni `push`, ni fusion dans `main`.
- Moteur (lot 1, et les conflits du lot 0) : sous-agent Opus. Même copie chronométrée trois fois avant et après : ni plus lente, ni moins vérifiée.
- Chaque lot écrit ses nouveaux tests dans son propre fichier, `FilmCan/Tests/Audit<Lot>Tests.swift`. Les noms de classes du rapport sont indicatifs. Le lot 0 crée ces fichiers vides.
- `project.pbxproj` : régénéré par xcodegen, jamais fusionné à la main.
- Un fichier qui n'est dans aucun lot ne se modifie pas sans le noter dans le bilan.
- Un constat cite parfois un fichier d'un autre lot seulement comme preuve. S'il faut finalement le modifier, c'est le lot propriétaire qui le fait, et le bilan le note.
- Un constat corrigé n'est fini qu'après sa ligne de checklist dans la vraie app.

## Lot 0 : Base

1. Sauvegarder les vraies données de l'app, puis corriger TST-01 avant de lancer la moindre suite.
2. Fusionner `qt1/qa-fixes-2026-12-11`, puis `qt1/alphareplica-docs` (il contient `alphareplica-top5`). Conflits simulés : 10 fichiers pour la première avec `main`, 6 pour la seconde, 9 entre `qa-fixes` et `alphareplica-top5`, dont `FanOutCopier.swift` à chaque fois.
3. Corriger MHL-05 : `040a974` l'élargirait.
4. Jouer la ligne de checklist de chaque constat que ces branches disent corriger. Celui qui échoue va dans le lot qui possède son fichier.
5. Chronométrer Fast avant et après.

`qt1/qa-c2-engine` ne sert plus : tout y est repris par `qa-fixes`, sauf une autre version de « Stop Now ».

Corrigés seulement en partie par ces branches, donc gardés dans leur lot : ENG-11, VER-07, WIN-10, PDF-06, PDF-12, EJC-01.

| ID | Gravité | Part d'un autre lot | Test à ajouter | Checklist jouée |
|---|---|---|---|---|
| MHL-01 | bloquant | — | celui de la branche | vague 1 |
| EJC-02 | grave | — | celui de la branche | vague 1 |
| ENG-07 | grave | — | celui de la branche | vague 1 |
| ENG-09 | grave | — | celui de la branche | vague 1 |
| HIS-07 | grave | — | celui de la branche | vague 1 |
| HIS-08 | grave | — | celui de la branche | vague 1 |
| MHL-05 | grave | — | voir le rapport, « Scénarios et tests proposés » | vague 1 |
| MHL-06 | grave | — | celui de la branche | vague 1 |
| VER-03 | grave | — | celui de la branche | vague 1 |
| VER-05 | grave | — | celui de la branche | vague 1 |
| VER-06 | grave | — | celui de la branche | vague 1 |
| ENG-12 | gêne | — | celui de la branche | vague 1 |
| ENG-13 | gêne | — | celui de la branche | vague 1 |
| HIS-12 | gêne | — | celui de la branche | vague 1 |
| HIS-13 | gêne | — | celui de la branche | vague 1 |
| HIS-16 | gêne | — | celui de la branche | vague 1 |
| HIS-17 | gêne | — | celui de la branche | vague 1 |
| HIS-19 | gêne | — | celui de la branche | vague 1 |
| HIS-20 | gêne | — | celui de la branche | vague 1 |
| MHL-13 | gêne | — | celui de la branche | vague 1 |
| MHL-14 | gêne | — | celui de la branche | vague 1 |
| NOT-18 | gêne | — | celui de la branche | vague 1 |
| PDF-08 | gêne | — | celui de la branche | vague 1 |
| QCK-19 | gêne | — | celui de la branche | vague 1 |
| TST-01 | gêne | — | la suite entière, puis `qa_iso.sh check` : rien n'a changé | vague 1 |
| VER-16 | gêne | — | celui de la branche | vague 1 |
| WIN-11 | gêne | — | celui de la branche | vague 1 |
| HIS-21 | cosmétique | — | celui de la branche | vague 1 |
| PDF-18 | cosmétique | — | celui de la branche | vague 1 |

## Lot 1 : Moteur

Fichiers : `FanOutCopier`, `DestWriter`, `RepairCoordinator`, `SiblingDestSource`, `ASCMHLWriter`, `ASCMHLReader`, `ASCMHLChain`, `SimpleMHLWriter`, `SimpleMHLReader`, `MHLWriting`, `HashListVerifier`, `HashListBuilder`, `HashListWriter`, `HashListNamer`, `Hashing`, `HashAlgorithm`, `StreamingHasher`, `Constants`, `FileEnumerator`, `DefaultExcludes`, `SourceCollisionValidator`, `ConflictScanner`, `CardSealService`, `CardSeal`, `CardFingerprint`, `CustomCopierService`, `TransferService`, `DestStatus`, `DestResult`, `DestProgress`, `UnverifiedLedger`, `OrphanCleaner`, `CancellationState`, `RunPlan`, `RollIdentity`, `SpotlightIndexing`, `SourceReads`, `CardHistory`, `SpotCheck`, `SourceHealthNotice`, `FileDates`, `InterruptedRunJournal`, `PartialHeldStore`. (Certains arrivent avec le lot 0.)

### Tranche 1a, fichiers perdus ou écrasés

Vague 2. 13 constats. Attend des parts des lots 3, 4.

| ID | Gravité | Part d'un autre lot | Test à ajouter | Checklist jouée |
|---|---|---|---|---|
| ENG-01 | bloquant | — | voir le rapport, « Scénarios et tests proposés » | vague 2 |
| ENG-02 | bloquant | lot 4 | voir le rapport, « Scénarios et tests proposés » | vague 2 |
| **D** ENG-03 | bloquant | — | voir le rapport, « Scénarios et tests proposés » | vague 2 |
| ENG-04 | bloquant | — | voir le rapport, « Scénarios et tests proposés » | vague 2 |
| HIS-03 | bloquant | — | voir le rapport, « Scénarios et tests proposés » | vague 2 |
| MHL-02 | bloquant | — | voir le rapport, « Scénarios et tests proposés » | vague 2 |
| VER-02 | bloquant | — | lecture qui échoue au milieu d'un fichier : le hash rend une erreur, le contrôle continue | vague 2 |
| ENG-05 | grave | — | voir le rapport, « Scénarios et tests proposés » | vague 2 |
| ENG-08 | grave | — | voir le rapport, « Scénarios et tests proposés » | vague 2 |
| MHL-12 | grave | — | voir le rapport, « Scénarios et tests proposés » | vague 2 |
| VER-04 | grave | — | voir le rapport, « Scénarios et tests proposés » | vague 2 |
| **D** VER-09 | grave | — | voir le rapport, « Scénarios et tests proposés » | vague 2 |
| ENG-15 | gêne | lot 3 | source à la racine d'un volume avec le marqueur : absent du plan, de la liste et du compte | vague 3 |

### Tranche 1b, preuves, listes et sceau

Vague 3. 16 constats. Attend des parts des lots 2, 3, 8.

| ID | Gravité | Part d'un autre lot | Test à ajouter | Checklist jouée |
|---|---|---|---|---|
| **D** MHL-03 | bloquant | — | voir le rapport, « Scénarios et tests proposés » | vague 3 |
| MHL-04 | bloquant | — | voir le rapport, « Scénarios et tests proposés » | vague 3 |
| **D** VER-01 | bloquant | — | voir le rapport, « Scénarios et tests proposés » | vague 3 |
| **D** EJC-10 | grave | lot 8 | ordre des écritures (renommage, liste, sceau, puis un seul vidage final par disque) | vague 4 |
| ENG-06 | grave | — | voir le rapport, « Scénarios et tests proposés » | vague 3 |
| ENG-10 | grave | lot 3 | voir le rapport, « Scénarios et tests proposés » | vague 3 |
| MHL-07 | grave | — | voir le rapport, « Scénarios et tests proposés » | vague 3 |
| MHL-08 | grave | — | voir le rapport, « Scénarios et tests proposés » | vague 3 |
| VER-08 | grave | lot 3 | voir le rapport, « Scénarios et tests proposés » | vague 3 |
| **D** VER-11 | grave | lot 2 | voir le rapport, « Scénarios et tests proposés » | vague 3 |
| ENG-14 | gêne | — | liste ASC MHL puis Simple, un clip ajouté : 3e run, rien recopié, aucune question | vague 3 |
| **D** MHL-10 | gêne | — | voir le rapport, « Scénarios et tests proposés » | vague 3 |
| **D** MHL-11 | gêne | — | deux runs ouverts sur le même dossier : le 2e est refusé, la chaîne cite tout | vague 3 |
| VER-12 | gêne | — | voir le rapport, « Scénarios et tests proposés » | vague 3 |
| **D** VER-14 | gêne | — | toutes les dates décalées d'une heure : carte intacte ; un seul fichier décalé : 1 changé | vague 3 |
| **D** VER-17 | gêne | — | le descripteur ouvert pour relire porte `F_NOCACHE` | vague 3 |

### Tranche 1c, le reste

Vague 4. 5 constats. Attend des parts des lots 4, 6, 8.

| ID | Gravité | Part d'un autre lot | Test à ajouter | Checklist jouée |
|---|---|---|---|---|
| **D** MOV-01 | bloquant | lot 4 | voir le rapport, « Scénarios et tests proposés » | vague 4 |
| MOV-05 | grave | lot 4 | voir le rapport, « Scénarios et tests proposés » | vague 4 |
| **D** DOC-01 | gêne | lot 4, lot 8 | voir le rapport, « Scénarios et tests proposés » | vague 4 |
| ENG-11 | gêne | — | Stop pendant la relecture d'un gros fichier : arrêt au bloc suivant, run annulé | vague 4 |
| NOT-17 | gêne | lot 6 | annulation pendant la question : `failureReason` lisible, sans nom de type Swift | vague 4 |

Parts à faire ici pour d'autres lots : MOV-06 (lot 2), PDF-02 (lot 7).

## Lot 2 : Run, History et Catalog

Fichiers : `TransferViewModel`, `TransferViewModel+Presentation`, `TransferViewModel+RunProbe`, `DuplicatePromptCoordinator`, `HistoryRecorder`, `TransferHistoryEntry`, `TransferResult`, `TransferResultSummary`, `TransferProgress`, `TransferHistoryView`, `CatalogView`, `MediaCatalog`, `MediaCatalogStore`, `EarlierCopyWarning`, `BackupLogWriter`, `LogFileNamer`, `LogFolderNamer`, `EngineOptions`, `LogsOptionsView`, `FilmCanApp`, `AlreadyBackedUpSheet`, `UnreadableFilesSheet`.

Vague 3. 31 constats. Attend des parts des lots 1a, 3, 5, 6, 7, 8.

| ID | Gravité | Part d'un autre lot | Test à ajouter | Checklist jouée |
|---|---|---|---|---|
| EJC-04 | grave | lot 3 | voir le rapport, « Scénarios et tests proposés » | vague 3 |
| HIS-01 | grave | — | voir le rapport, « Scénarios et tests proposés » | vague 3 |
| HIS-02 | grave | — | voir le rapport, « Scénarios et tests proposés » | vague 3 |
| HIS-04 | grave | — | voir le rapport, « Scénarios et tests proposés » | vague 3 |
| HIS-05 | grave | — | voir le rapport, « Scénarios et tests proposés » | vague 3 |
| HIS-06 | grave | — | voir le rapport, « Scénarios et tests proposés » | vague 3 |
| HIS-09 | grave | — | voir le rapport, « Scénarios et tests proposés » | vague 3 |
| HIS-10 | grave | — | voir le rapport, « Scénarios et tests proposés » | vague 3 |
| HIS-11 | grave | — | voir le rapport, « Scénarios et tests proposés » | vague 3 |
| MHL-09 | grave | — | voir le rapport, « Scénarios et tests proposés » | vague 3 |
| MOV-02 | grave | — | voir le rapport, « Scénarios et tests proposés » | vague 3 |
| NOT-02 | grave | lot 6 | voir le rapport, « Scénarios et tests proposés » | vague 3 |
| VER-07 | grave | lot 5, lot 7 | voir le rapport, « Scénarios et tests proposés » | vague 3 |
| VER-10 | grave | — | voir le rapport, « Scénarios et tests proposés » | vague 3 |
| WIN-02 | grave | — | voir le rapport, « Scénarios et tests proposés » | vague 3 |
| WIN-03 | grave | — | voir le rapport, « Scénarios et tests proposés » | vague 3 |
| WIN-04 | grave | lot 3 | voir le rapport, « Scénarios et tests proposés » | vague 3 |
| EJC-05 | gêne | — | bail et anti-veille pris pendant « Check data », rendus à la fin et sur erreur | vague 3 |
| HIS-14 | gêne | — | les deux vues tirent date et menu de la même fonction | vague 3 |
| HIS-15 | gêne | — | 2 fichiers exclus, 1er run : `filesAlreadyThere == 0` | vague 3 |
| HIS-18 | gêne | — | roll non vérifié sur 2 disques : compté « Not verified », pas « 1 drive only » | vague 3 |
| MOV-06 | gêne | lot 1a | deux passes séquentielles à 2 min d'écart : même `{datetime}` | vague 3 |
| NOT-09 | gêne | — | échec avant la copie : aucun message au nom du bon disque | vague 3 |
| NOT-11 | gêne | — | tout déjà là : un message « already in place » | vague 3 |
| NOT-16 | gêne | — | 4 clips sur 6 déjà là : fichiers et octets du même ensemble | vague 3 |
| PDF-13 | gêne | lot 7 | log coupé, PDF actif : l'entrée porte le chemin du PDF | vague 3 |
| VER-13 | gêne | lot 3 | carte en lecture seule : résultat réussi avec la note « sceau non écrit » | vague 3 |
| VER-15 | gêne | — | réparation qui complète la preuve : `seal` appelé une fois | vague 3 |
| WIN-12 | gêne | lot 3 | run en parallèle déjà complet : même feuille que pour un run seul | vague 3 |
| PDF-17 | cosmétique | — | date écrite dans le log = heure locale du nom du log | vague 3 |
| PDF-19 | cosmétique | lot 8 | relecture de l'aide | vague 4 |

Parts à faire ici pour d'autres lots : MOV-03 (lot 4), MOV-10 (lot 4), NOT-01 (lot 6), NOT-06 (lot 6), NOT-08 (lot 6), NOT-10 (lot 6), PDF-01 (lot 7), PDF-02 (lot 7), PDF-09 (lot 7), PDF-14 (lot 7), QCK-14 (lot 5), SET-04 (lot 7), VER-11 (lot 1b), WIN-10 (lot 3).

## Lot 3 : Fenêtre principale et éjection

Fichiers : `BackupEditorView`, `BackupEditorView+Actions`, `BackupEditorView+Overview`, `BackupEditorView+Options`, `BackupListView`, `MainView`, `MainWindowTarget`, `DestinationListView`, `SourceListView`, `DestinationSpaceCheck`, `DriveUtilities`, `DriveListTicker`, `NetflixValidationSheet`, `DriveFlushBanner`, `EjectButton`, `DriveEjector`, `VolumesInUse`, `PreviewCalculator`, `PreviewInfo`, `MainScreenSummary`, `FailedDestRetryPanel`, `RetryRepairSheet`, `DestResultRow`, `FlowLinkView`, `UIStrings`. (Certains arrivent avec le lot 0.)

Vague 3. 11 constats. Attend des parts des lots 2, 5.

| ID | Gravité | Part d'un autre lot | Test à ajouter | Checklist jouée |
|---|---|---|---|---|
| EJC-03 | grave | lot 5 | voir le rapport, « Scénarios et tests proposés » | vague 3 |
| WIN-01 | grave | — | voir le rapport, « Scénarios et tests proposés » | vague 3 |
| WIN-09 | grave | — | voir le rapport, « Scénarios et tests proposés » | vague 3 |
| EJC-06 | gêne | — | deux volumes sur un disque : l'autre est nommé, refus s'il est occupé | vague 3 |
| EJC-07 | gêne | — | fin de run : le badge relit le sceau | vague 3 |
| EJC-08 | gêne | — | la boucle principale tourne pendant l'alerte d'éjection | vague 3 |
| **D** EJC-09 | gêne | — | volume réseau : pas d'icône | vague 3 |
| MOV-08 | gêne | — | carte de 5 clips dont 4 exclus : 1 fichier, sa taille | vague 3 |
| WIN-10 | gêne | lot 2 | barre et schéma : même état avant, après la copie et après « Check data » | vague 3 |
| WIN-13 | gêne | — | texte de la feuille : parle du nom à l'arrivée | vague 3 |
| WIN-14 | gêne | — | logs coupés : menu grisé ; préréglage Netflix : dossier `Reports` | vague 3 |

Parts à faire ici pour d'autres lots : EJC-01 (lot 5), EJC-04 (lot 2), ENG-10 (lot 1b), ENG-15 (lot 1a), MOV-11 (lot 4), MOV-12 (lot 4), QCK-06 (lot 5), VER-08 (lot 1b), VER-13 (lot 2), WIN-04 (lot 2), WIN-12 (lot 2).

## Lot 4 : Movies, dossiers et stockage

Fichiers : `BackupEditorViewModel`, `BackupEditorViewModel+NamePreview`, `ConfigurationStorage`, `AppState`, `OrganizationTemplate`, `OrganizationEditorModel`, `OrganizationPreset`, `FilmsOnly`, `FilmPresetOwnership`, `NewMovieChoice`, `MediaKindGuesser`, `CameraCardDetector`, `FilmDriveDetector`, `SourceFilterMatching`, `BackupConfiguration`, `SourceOptionsView`, `BasicOptionsView`, `NamingOptionsSection`, `RollNumberer`, `RollNumbering`, `SourceMediaKind`.

Vague 2. 15 constats. Attend des parts des lots 2, 3, 5, 6, 8.

| ID | Gravité | Part d'un autre lot | Test à ajouter | Checklist jouée |
|---|---|---|---|---|
| MOV-03 | grave | lot 2 | voir le rapport, « Scénarios et tests proposés » | vague 3 |
| **D** MOV-04 | grave | lot 8 | `{counter}` absent des mots proposés pour les dossiers | vague 4 |
| MOV-11 | grave | lot 3 | voir le rapport, « Scénarios et tests proposés » | vague 3 |
| MOV-12 | grave | lot 3 | carte son déjà listée : étiquette, interrupteur et dossier « Sound » ; un choix à la main reste | vague 3 |
| **D** SET-01 | grave | lot 6 | voir le rapport, « Scénarios et tests proposés » | vague 2 |
| WIN-06 | grave | — | voir le rapport, « Scénarios et tests proposés » | vague 2 |
| WIN-08 | grave | — | voir le rapport, « Scénarios et tests proposés » | vague 2 |
| **D** MOV-07 | gêne | — | « Amélie », « Été », « 東京 » gardés ; dossier déjà créé sous l'ancien nom réutilisé | vague 2 |
| MOV-09 | gêne | — | « Same settings as » : pas de date personnalisée | vague 2 |
| MOV-10 | gêne | lot 2 | `presets.json` abîmé : alerte encore là au 2e lancement | vague 3 |
| **D** QCK-09 | gêne | lot 5 | même nom de dossier par les deux chemins | vague 3 |
| QCK-17 | gêne | lot 5 | choix enregistré « Camera » sur une carte de WAV : Camera | vague 3 |
| **D** QCK-18 | gêne | — | 3 Quick Copy sans movie : les entrées des movies restent | vague 2 |
| **D** SET-05 | gêne | lot 6 | 6 runs de B, limite 5 : l'entrée de A reste | vague 2 |
| **D** SET-06 | gêne | lot 6 | export puis import dans un stockage vide : la numérotation continue | vague 2 |

Parts à faire ici pour d'autres lots : DOC-01 (lot 1c), ENG-02 (lot 1a), MOV-01 (lot 1c), MOV-05 (lot 1c), QCK-08 (lot 5), SET-12 (lot 6).

## Lot 5 : Quick Copy

Fichiers : `QuickCopyCoordinator`, `QuickCopyFormModel`, `QuickCopyServiceProvider`, `QuickCopySession`, `QuickCopyViews`, `FolderTreeBuilder`, `FolderTreePreview`, `GenericCardName`, `GenericRollNameScanner`.

Vague 3. 17 constats. Attend des parts des lots 2, 3, 4, 8.

| ID | Gravité | Part d'un autre lot | Test à ajouter | Checklist jouée |
|---|---|---|---|---|
| EJC-01 | grave | lot 3 | disque externe : bandeau dans Quick Copy jusqu'à la fin | vague 3 |
| QCK-01 | grave | — | voir le rapport, « Scénarios et tests proposés » | vague 3 |
| QCK-02 | grave | — | voir le rapport, « Scénarios et tests proposés » | vague 3 |
| QCK-03 | grave | — | voir le rapport, « Scénarios et tests proposés » | vague 3 |
| QCK-04 | grave | — | octets restants par disque : 80 % déjà là, Run possible | vague 3 |
| QCK-05 | grave | — | voir le rapport, « Scénarios et tests proposés » | vague 3 |
| NOT-12 | gêne | — | fermeture : attend l'envoi, 15 s au plus | vague 3 |
| QCK-06 | gêne | lot 3 | « contents only » déjà copié : état « already there » | vague 3 |
| QCK-07 | gêne | — | film A puis film B : seuls les disques de B | vague 3 |
| **D** QCK-08 | gêne | lot 4 | chaque réglage du movie se retrouve dans `makeConfiguration()` | vague 3 |
| QCK-10 | gêne | — | retour de l'édition : le mode de vérification est relu | vague 3 |
| **D** QCK-11 | gêne | lot 8 | « Shoot day » vide : Run possible, dossier du jour omis | vague 4 |
| QCK-12 | gêne | — | dossier rendu par `rollFolders` | vague 3 |
| QCK-13 | gêne | — | horloge avancée d'un jour : la date du départ reste | vague 3 |
| QCK-14 | gêne | lot 2 | phase « running » après la dernière coche : Quit demande | vague 3 |
| QCK-15 | gêne | — | deux dossiers d'un même disque : places additionnées | vague 3 |
| QCK-16 | gêne | — | 3 éléments illisibles : le résumé dit 3 | vague 3 |

Parts à faire ici pour d'autres lots : EJC-03 (lot 3), QCK-09 (lot 4), QCK-17 (lot 4), VER-07 (lot 2).

## Lot 6 : Réglages et notifications

Fichiers : `SettingsView`, `FilmCanTheme`, `RecognitionSettingsView`, `DonationPromptView`, `ColorHex`, `SettingsWording`, `KeychainStore`, `SecretsMigration`, `NotificationDispatcher`, `NotificationSummaryBuilder`, `NotificationService`, `NotificationSettings`, `WebhookService`, `DebugLog`, `PhonePush`, `PhonePushQRBlock`.

Vague 2. 21 constats. Attend des parts des lots 2, 4, 8.

| ID | Gravité | Part d'un autre lot | Test à ajouter | Checklist jouée |
|---|---|---|---|---|
| NOT-01 | grave | lot 2 | voir le rapport, « Scénarios et tests proposés » | vague 3 |
| NOT-03 | grave | — | voir le rapport, « Scénarios et tests proposés » | vague 2 |
| NOT-04 | grave | — | voir le rapport, « Scénarios et tests proposés » | vague 2 |
| NOT-06 | grave | lot 2 | voir le rapport, « Scénarios et tests proposés » | vague 3 |
| NOT-07 | gêne | — | voir le rapport, « Scénarios et tests proposés » | vague 2 |
| NOT-08 | gêne | lot 2 | deux cartes : les deux noms dans `{sources}` | vague 3 |
| NOT-10 | gêne | lot 2 | run Off, éléments ignorés, liste non écrite : une ligne de réserve chacun | vague 3 |
| **D** NOT-13 | gêne | lot 8 | clés sans accolades présentes | vague 4 |
| NOT-14 | gêne | — | autorisation refusée : état « bloqué par macOS » | vague 2 |
| NOT-15 | gêne | — | serveur absent puis présent : 2e essai réussi ; 401 : erreur gardée | vague 2 |
| NOT-20 | gêne | — | URL refusée : le secret n'est pas dans la trace | vague 2 |
| SET-02 | gêne | — | fenêtre des Réglages en apparence sombre | vague 2 |
| SET-03 | gêne | — | trousseau simulé : « refusé » distinct de « vide » | vague 2 |
| SET-07 | gêne | — | nom générique mémorisé : présent dans la page | vague 2 |
| SET-08 | gêne | — | en-têtes vidés : restent vides, ancien secret effacé | vague 2 |
| SET-09 | gêne | — | contraste calculé d'au moins 4,5:1 pour chaque thème | vague 2 |
| NOT-21 | cosmétique | lot 8 | titres pour échec et Stop | vague 4 |
| SET-10 | cosmétique | — | sélecteur sans opacité (capture) | vague 2 |
| SET-11 | cosmétique | — | chaque raccourci des menus est dans la liste | vague 2 |
| SET-12 | cosmétique | lot 4 | 1 réussi, 1 échec, 1 arrêté : compte 1 | vague 2 |
| SET-13 | cosmétique | — | la compilation suffit | vague 2 |

Parts à faire ici pour d'autres lots : NOT-02 (lot 2), NOT-17 (lot 1c), SET-01 (lot 4), SET-05 (lot 4), SET-06 (lot 4).

## Lot 7 : Rapports PDF

Fichiers : `BackupReport`, `BackupReportWriter`, `ReportRecreation`, `ReportArchive`, `ReportArchiveSettingsSection`, `BackupReportExport`, `ReportJobs`, `RawStills`, `SonyClipXML`. (Certains arrivent avec le lot 0.)

Vague 2. 15 constats. Attend des parts des lots 1a, 2.

| ID | Gravité | Part d'un autre lot | Test à ajouter | Checklist jouée |
|---|---|---|---|---|
| PDF-01 | grave | lot 2 | voir le rapport, « Scénarios et tests proposés » | vague 3 |
| PDF-02 | grave | lot 1a, lot 2 | voir le rapport, « Scénarios et tests proposés » | vague 3 |
| PDF-03 | grave | — | voir le rapport, « Scénarios et tests proposés » | vague 2 |
| PDF-04 | grave | — | voir le rapport, « Scénarios et tests proposés » | vague 2 |
| PDF-05 | grave | — | voir le rapport, « Scénarios et tests proposés » | vague 2 |
| PDF-06 | grave | — | voir le rapport, « Scénarios et tests proposés » | vague 2 |
| PDF-07 | gêne | — | échec à 3 sur 6 : raison et « 3 of 6 files » ; Stop : « Stopped » | vague 2 |
| PDF-09 | gêne | lot 2 | dossier non inscriptible : l'échec remonte | vague 3 |
| PDF-10 | gêne | — | écriture coupée : l'ancien PDF s'ouvre encore | vague 2 |
| PDF-11 | gêne | — | lecteur qui ne répond pas : retour en 15 s au plus | vague 2 |
| PDF-12 | gêne | — | 5 000 images : une ligne par dossier | vague 2 |
| PDF-14 | gêne | lot 2 | type reconnu au lancement : « Sound » | vague 3 |
| PDF-15 | gêne | — | roll renommé : la liste est copiée | vague 2 |
| PDF-16 | gêne | — | même nom de clip sur deux cartes : statut par carte | vague 2 |
| SET-04 | gêne | lot 2 | dossier absent : « not found », et la copie manquée est signalée | vague 3 |

Parts à faire ici pour d'autres lots : PDF-13 (lot 2), VER-07 (lot 2).

## Lot 8 : Documentation

Fichiers : tout `docs/`, `README.md`, `CLAUDE.md`, le site, `package_release.sh`, `QuickTourView.swift`, `NetflixNameValidator.swift` (commentaire). En dernier : la doc décrit l'app corrigée.

Vague 4. 24 constats. Aucune part à attendre.

| ID | Gravité | Part d'un autre lot | Test à ajouter | Checklist jouée |
|---|---|---|---|---|
| **D** NOT-05 | grave | — | relecture | vague 4 |
| DOC-02 | gêne | — | relecture | vague 4 |
| DOC-04 | gêne | — | relecture | vague 4 |
| **D** DOC-05 | gêne | — | relecture | vague 4 |
| DOC-06 | gêne | — | relecture | vague 4 |
| DOC-07 | gêne | — | relecture | vague 4 |
| DOC-08 | gêne | — | relecture | vague 4 |
| DOC-09 | gêne | — | relecture | vague 4 |
| DOC-10 | gêne | — | relecture | vague 4 |
| DOC-11 | gêne | — | relecture | vague 4 |
| DOC-12 | gêne | — | relecture | vague 4 |
| DOC-13 | gêne | — | relecture | vague 4 |
| DOC-14 | gêne | — | relecture | vague 4 |
| DOC-15 | gêne | — | relecture | vague 4 |
| DOC-16 | gêne | — | relecture | vague 4 |
| DOC-21 | gêne | — | relecture | vague 4 |
| NOT-19 | gêne | — | relecture | vague 4 |
| VER-18 | gêne | — | relecture | vague 4 |
| DOC-17 | cosmétique | — | relecture | vague 4 |
| DOC-18 | cosmétique | — | relecture | vague 4 |
| DOC-19 | cosmétique | — | relecture | vague 4 |
| DOC-20 | cosmétique | — | relecture | vague 4 |
| MHL-15 | cosmétique | — | relecture | vague 4 |
| QCK-20 | cosmétique | — | relecture | vague 4 |

Parts à faire ici pour d'autres lots : DOC-01 (lot 1c), EJC-10 (lot 1b), MOV-04 (lot 4), NOT-13 (lot 6), NOT-21 (lot 6), PDF-19 (lot 2), QCK-11 (lot 5).

## Décisions à prendre

**Réponse du 23 décembre 2026 : tout comme recommandé.** Les 25 sont codées ou réglées, voir [bilan-nuit.md](bilan-nuit.md).

### Vérification et mode Fast

| N° | Constat | Question | Ma recommandation |
|---|---|---|---|
| 1 | VER-01 | Un clip de la carte a changé de date mais pas de taille : le relire sur la carte avant de le dire « déjà là » ? | oui. Seuls ces clips-là coûtent du temps. |
| 2 | ENG-03 | La carte meurt pendant la relecture Paranoid : garder les copies déjà faites, marquées « non vérifiées », au lieu de les effacer ? | oui. |
| 3 | VER-09 | Un fichier que FilmCan n'a pas écrit : ne jamais le supprimer, même si sa relecture échoue ? | oui. |
| 4 | MHL-03 | Garder la marque « jamais vérifié » tant que toutes les listes du dossier n'ont pas été relues ? | oui. Un peu plus de relecture, dans un cas rare. |
| 5 | VER-11 | Un raccourci (lien) sur la carte : le signaler comme non copié et ne pas donner le sceau sans ton accord ? | oui. |
| 6 | VER-14 | Accepter un décalage d'heures entières si toute la carte a le même (changement d'heure) ? | oui. |
| 7 | VER-17 | « Check data » : toujours relire le disque, jamais la mémoire du Mac ? | oui. Parfois plus lent, mais c'est un vrai contrôle. |
| 8 | DOC-01 | « Re-verify on resume » : relire aussi les copies, ou seulement corriger le texte ? | relire aussi les copies. L'option est faite pour ça. |
| 9 | MHL-10 | Enregistrer la checksum list au plus toutes les 2 s, au lieu de tous les 5 fichiers ? | oui. Beaucoup plus rapide sur les suites d'images ; après un plantage, 2 s de fichiers à relire. |
| 10 | EJC-10 | Vider une dernière fois la mémoire de chaque disque avant d'annoncer « terminé » ? | oui. Une fois par disque ; la durée sera mesurée. |

### Choix produit

| N° | Constat | Question | Ma recommandation |
|---|---|---|---|
| 11 | MOV-01 | « Include patterns » : filtrer aussi sur le nom de la carte ? | non. Garder le filtre sur les fichiers, corriger l'aide, et prévenir si une carte ne donne aucun fichier. |
| 12 | MOV-04 | `{counter}` dans les dossiers vaut toujours 000 : le réparer ou le retirer ? | le retirer. La numérotation des rolls fait déjà ce travail. |
| 13 | MOV-07, QCK-09 | Garder les accents dans les noms de dossiers (« Amélie » au lieu de « Am_lie »), dans la fenêtre principale et Quick Copy ? | oui. Un dossier déjà créé sous l'ancien nom continue de servir. |
| 14 | SET-01 | Import d'un movie déjà présent : le signaler et ne pas le cocher d'office ? | oui. |
| 15 | SET-05, QCK-18 | Limite d'historique : par movie, au lieu d'une seule pour tous ? | oui. Les Quick Copy sans movie ont la leur. |
| 16 | SET-06 | Export : emporter aussi la numérotation des rolls et le Catalog ? | la numérotation oui ; pour le Catalog, dire qu'il ne part pas. |
| 17 | QCK-08 | Quick Copy : appliquer tous les réglages du movie ? | oui. |
| 18 | QCK-11 | « Shoot day » dans Quick Copy : facultatif partout ? | oui. |
| 19 | MHL-11 | Deux copies en même temps vers le même dossier partagé : refuser la 2e avec la raison ? | oui. |
| 20 | NOT-05 | Slack et Discord : envoyer leur format, ou les retirer de la doc ? | les retirer de la doc. |
| 21 | NOT-13 | Webhook : ajouter les clés propres (`movie`) à côté des anciennes (`{movie}`) ? | oui. Rien ne casse chez ceux qui l'utilisent déjà. La « v2 » sort du README. |
| 22 | EJC-09 | Partage réseau : cacher l'icône d'éjection ? | oui. |
| 23 | DOC-05 | En parallèle, un disque trop petit arrête tout le run : garder et l'écrire dans la doc ? | oui. |

### Branches

| N° | Constat | Question | Ma recommandation |
|---|---|---|---|
| 24 | sondage | Garder en mode Fast la petite relecture de la carte par sondage (`alphareplica-top5`) ? | oui, si le chrono de la nuit ne montre pas de vrai ralentissement. |
| 25 | audit-ui-cleanup | Reprendre aussi cette branche oubliée du 14 décembre (6 commits, dont un départ de copie plus fluide) ? | oui, mais après les corrections, dans un lot à part. Je ne l'ai pas testée. |

## Après les corrections

1. Répondre aux décisions, puis corriger les constats **D** dans leur lot.
2. Demander ton accord pour fusionner dans `main`.
3. Suite complète sur `main`, rapport mis à jour.
4. Gate G1-G8 sur vrai matériel avant toute release.
