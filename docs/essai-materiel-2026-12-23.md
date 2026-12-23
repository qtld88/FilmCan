# Essai sur vrai matériel, 2026-12-23

Version testée : `main` local, commit `efdc3de`, build Debug isolée (`com.filmcan.app.qa`).
Preuves : `~/FilmCanQA/materiel-2026-12-23/`.

**État : terminé.** Restent non testés les débranchements sans éjecter (à la demande de l'utilisateur) et la comparaison de vitesse avec l'ancien `main`.

## Matériel

| Rôle | Volume | Détail |
|---|---|---|
| Carte | `UNTITLED` | SD 64 Go, exFAT, lecteur interne, 5 clips, 26,26 Go |
| SSD | `2FAST` | Samsung T5 2 To, USB 5 Gb/s, APFS |
| Disque dur | `TLF 4` | Expansion HDD 5 To, USB 5 Gb/s, exFAT |

Règle de l'utilisateur : aucun débranchement sans éjecter.

## Résultats

| Test | Matériel | Attendu | Vu | Verdict |
|---|---|---|---|---|
| Copie complète Fast vers deux disques (12 fichiers, 26,26 Go) | carte, SSD, disque dur | tout copié et vérifié, carte scellée | 12 fichiers par disque, « verified », sceau de 12 fichiers sur la carte, 16 min 39 | réussi |
| Affichage de la copie dès le départ (G3) | les trois | barre, débit et temps restant avancent | 59 à 68 Mo/s affichés, temps restant présent dès les 45 premières secondes | réussi |
| Carte fatiguée | carte | signalée si les lectures sont lentes | « Worn card », 85 lectures de plus de 5 s ; blocages de 5,1 s revus hors de FilmCan, 178 reprises du lecteur SD dans le journal système | réussi, alerte juste |
| Démontage demandé pendant la copie (`diskutil unmount`) | carte | refusé avec une explication | refusé : « FilmCan is copying to or from this drive. Stop the copy first. » | réussi |
| Bandeau « Keep this drive connected » | SSD, disque dur | visible, nomme les disques | visible, mais nomme les dossiers : « full, full » | défaut D1 |
| Rapport PDF, CSV, JSON, checksum list, catalogue | SSD, disque dur | disent ce qui s'est passé | empreintes et état justes, carte usée citée dans le PDF, deux copies au catalogue | réussi (fichiers lus, pas l'écran) |
| Copies comparées à la carte, empreintes calculées hors de FilmCan | SSD, disque dur | identiques | 12 fichiers sur 12 identiques sur chaque disque (xxh128sum), avant éjection | réussi |
| Deuxième run sur la même carte | les trois | rien de recopié, message juste | « Already backed up, 12 files here, nothing to copy » en quelques secondes, aucun fichier réécrit (dates et numéros inchangés) | réussi |
| Paranoid sur 3 petits clips (3,4 Go) | les trois | copié, vérifié, scellé | 3 clips par disque en 2 min 32, « Complete », copies identiques à la carte (contrôle externe) | réussi |
| Stop au milieu d'un clip | les trois | arrêt propre, rien d'incomplet | arrêt en 1 à 2 s, fichier temporaire effacé sur les deux disques, historique, journal et PDF disent « 0 sur 3 » | réussi |
| Stop Now pendant la vérification | les trois | arrêt immédiat, rien d'annoncé vérifié | arrêt en 2 s, clips gardés sous leur nom, hors de la checksum list | réussi |
| Relance après Stop Now | les trois | les clips gardés sont contrôlés, le reste copié | une question « Duplicate found » s'ouvre (défaut D4) ; après « Skip », comparés sans être réécrits, 3e clip copié, copies identiques (contrôle externe) | réussi avec défaut |
| Éjection depuis l'app juste après une copie | SSD, disque dur | attend la fin du rapport, puis éjecte | bouton grisé à l'instant où « Complete » s'affiche, actif 35 s plus tard (délai exact non mesuré), puis les deux disques démontés, « Drive not connected » | réussi |
| Relecture à froid des 8 copies, après éjection et remontage logiciel | SSD, disque dur | identiques à la carte, noms finaux | 40 fichiers sur 40 identiques, aucun fichier temporaire. Les câbles n'ont pas été débranchés | réussi |
| Carte avant et après tous les essais | carte | clips identiques | relecture complète hors de FilmCan : 41 fichiers sur 42 identiques, tous les clips compris ; le seul changé est `.filmcan/seal.json`, réécrit par FilmCan | réussi |
| Écriture hors des dossiers de test | SSD, disque dur | aucune | aucune par FilmCan ; macOS a créé `.__FILMCAN_TEST_2026-12-23` sur `TLF 4` | réussi |
| Vraies données et préférences FilmCan | Mac | intactes | identiques avant et après (`qa_iso.sh check`) | réussi |
| Vitesse comparée à `main` d'avant l'audit | tous | pas plus lent | la carte usée fausse la mesure | non testé |
| Débrancher sans éjecter juste après « done » (EJC-10) | disque dur | tout est là | refusé par l'utilisateur : rushes importants sur `TLF 4` | non testé |
| Carte ou disque arraché pendant une copie | tous | arrêt propre | même raison | non testé |

## Défauts

| N° | Gravité | Défaut | Comment le voir |
|---|---|---|---|
| D1 | gêne | Le bandeau nomme les dossiers de destination, pas les disques. **Corrigé le 2026-12-23** (tests automatiques ; pas revu dans l'app). | Deux destinations dont le dossier a le même nom sur deux disques, puis Run. |
| D2 | gêne | La carte affiche « Backed up & verified » en vert pendant une nouvelle copie, à cause d'un ancien sceau. **Corrigé le 2026-12-23** (tests automatiques ; pas revu dans l'app). | Carte déjà scellée, nouveau movie, nouvelles destinations, Run : badge vert à 4 %. |
| D3 | cosmétique | Le journal texte ne signale pas la carte usée ; le PDF et la notification le font. **Corrigé le 2026-12-23** (tests automatiques ; pas revu dans l'app). | Lire `transfer_*.log` après une copie d'une carte lente. |
| D4 | gêne | Après « Stop Now », la relance demande quoi faire de fichiers que FilmCan a écrits lui-même. L'aide du bouton promet « the next backup checks them ». La copie attend tant que personne ne répond. Même gêne que celle corrigée par `8167750` pour une carte arrachée. **Corrigé le 2026-12-23** (tests automatiques ; pas rejoué dans l'app avec la vraie carte). | Stop, puis Stop Now pendant la vérification, puis Run. |
| D5 | cosmétique | Après cette reprise, le journal et la notification disent « 3 transferred, 0 skipped », alors que 2 clips sur 3 ont seulement été comparés. **Corrigé le 2026-12-23** (tests automatiques ; pas revu dans l'app). | Même geste, lire `transfer_*.log`. |

## Vitesse

- Pendant la copie, la carte limite tout : 59 à 68 Mo/s affichés vers les deux disques.
- 16 min 39 pour 26,26 Go. FilmCan a relu en entier les 3 gros clips sur la carte, parce qu'elle répondait mal : environ deux passages de la carte au lieu d'un. Une carte saine n'a pas ce surcoût.
- La carte ne permet pas de mesurer la vitesse maximale du SSD ni du disque dur.

## Laissé sur les volumes

- `2FAST` et `TLF 4` : `_FILMCAN_TEST_2026-12-23`, environ 31 Go sur chaque disque. Sur `TLF 4`, aussi `.__FILMCAN_TEST_2026-12-23` (4 Ko, macOS).
- Carte : `.filmcan/seal.json` remplacé (copie de l'ancien : `~/FilmCanQA/materiel-2026-12-23/card-before/seal.json`). Aucun fichier ajouté.
