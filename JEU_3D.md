# Skiomigo — Exploration, jeu de ski 3D et pistes européennes

Ce guide décrit la version iOS du projet. Il couvre le jeu, les choix de rendu, le catalogue embarqué et les contrôles à refaire après une modification. Les chemins et commandes partent de la racine du dépôt.

- [Jouer et explorer](#jouer-et-explorer)
- [Comprendre les chiffres](#comprendre-les-chiffres)
- [Épreuves, sauts et chutes](#épreuves-sauts-et-chutes)
- [Top 10 en ligne](#top-10-en-ligne)
- [Modifier le jeu](#modifier-le-jeu)
- [Relief et direction artistique](#relief-et-direction-artistique)
- [Mettre les données à jour](#mettre-les-données-à-jour)
- [Compiler et vérifier](#compiler-et-vérifier)
- [Sources et licences](#sources-et-licences)

## Jouer et explorer

**Pistes → Exploration** relit les sorties du Journal, y compris les anciennes sorties Watch déjà transférées. Choisir la journée, la saison à partir du 1er juillet ou toutes les saisons. Le calcul se fait localement, sortie par sortie, sans modifier les enregistrements.

Le pourcentage du domaine vaut le nombre de pistes nommées validées divisé par le nombre de pistes nommées retenues. Une piste compte une fois, quelle que soit sa longueur. Les remontées sont suivies séparément. Les homonymes du domaine sont regroupés. Les tracés sans nom ou avec moins de trois échantillons sont écartés.

[Exploration.swift](Skiomigo/Exploration.swift) échantillonne le plan tous les 12 m. Le rapprochement accepte une distance maximale de 20 m et demande 4 m d’écart avec le second candidat. Un intervalle GPS de plus de 15 s interrompt l’interpolation. Refaire le même passage ne rapporte aucun point supplémentaire. Le gris indique une piste à découvrir, les pointillés une couverture partielle et le trait plein une couverture d’au moins 80 %. Les pistes parallèles, les trous GPS et les changements de plan peuvent modifier le résultat.

**Pistes → Jouer** fonctionne sans avoir enregistré de sortie. Toucher une piste sur le plan avant d’ouvrir le jeu la place en tête de liste. Dans **Stations**, rechercher un domaine, une région ou un pays. **Journal → sortie → Rejouer mes pistes** permet de choisir une descente de la journée. Le raccourci pendant une remontée reste facultatif. Jouer à l’arrêt, jamais en skiant.

1. Choisir un avatar, une épreuve, puis **Chrono** ou **Sauts** si la piste a des tremplins. Toucher **Démarrer**. Le compte à rebours dure trois secondes.
2. Glisser horizontalement pour tourner. La barre du bas affiche la position du skieur, la porte à franchir et la suivante. La ligne bleue au sol montre une trajectoire possible.
3. Incliner l’appareil vers l’avant pour se grouper et accélérer, vers soi pour freiner. La tenue pendant le compte à rebours sert de position neutre. Le menu météo permet de couper l’inclinaison. Sans capteur, avec l’option coupée ou si l’appareil est presque à plat au départ, glisser vers le haut pour accélérer et vers le bas pour freiner.
4. Une porte manquée ajoute 3 s. Un piquet enfourché fait tomber.
5. Au départ ou en pause, choisir **Éclaircies**, **Lumière du soir** ou **Neige**, et régler **Son** et **Musique** séparément. Si une autre app joue déjà de la musique, celle du jeu se tait.

Les médailles comparent le résultat à une descente de référence calculée par le moteur sur la même piste. Le meilleur temps local est rejoué par un fantôme bleu translucide.

Sur iPhone Duo, la scène occupe l’écran interne en portrait avec les commandes en surimpression. L’écran externe reçoit une disposition compacte. Le jeu fonctionne hors ligne. Le bouton **3D** ouvre aussi un aperçu Apple Plans qui peut nécessiter du réseau.

Le chrono mesure exclusivement la simulation. La vitesse GPS enregistrée ne sert pas au classement. Une partie ne valide aucune piste dans Exploration et ne modifie ni Santé ni les statistiques de sortie. Le fantôme reste sur l’appareil. Le seul échange réseau propre au jeu est le [Top 10](#top-10-en-ligne), facultatif.

## Comprendre les chiffres

Les chiffres ci-dessous correspondent aux fichiers présents lors de la rédaction. Les quatre dernières lignes concernent uniquement l’extension européenne.

| Mesure | Valeur | Ce qui est compté |
|---|---:|---|
| Catalogue historique | 250 | Plans individuels conservés avec leurs identifiants |
| Extension européenne | 2 377 | Entrées supplémentaires dans 39 codes de pays ou territoires |
| Catalogue combiné | 2 627 | Stations, secteurs et domaines, avec recouvrements géographiques |
| Tronçons importés | 54 257 | Géométries avant assemblage, comptées par domaine |
| Parcours assemblés | 51 387 | Entrées produites par le sélecteur |
| Parcours de plus de 35 m | 48 239 | Départs compatibles avec le contrôle du relief 3D |
| Parcours de 35 m ou moins | 3 148 | Perspective simplifiée |

Un domaine et ses stations peuvent référencer les mêmes pistes. Une piste peut aussi comporter plusieurs branches. Ces nombres ne donnent donc pas un total de pistes uniques et ne garantissent pas la couverture intégrale de l’Europe.

Les cinq raccourcis français restent Tignes–Val d’Isère, La Plagne–Les Arcs, Les Trois Vallées, Le Grand Domaine et Les Sybelles. La section européenne affiche les 15 premières entrées supplémentaires, classées par longueur cumulée des lignes cartographiées hors polygones. Ce classement approximatif inclut notamment Dolomiti Superski, Ski amadé, Ski Arlberg et Zermatt–Cervinia. Les autres entrées restent accessibles par recherche.

## Épreuves, sauts et chutes

### Épreuves

Le sélecteur ne propose que les épreuves compatibles avec la longueur, le dénivelé et la couleur de la piste. Ces seuils et ces réglages sont des choix de jeu, pas un règlement de course.

| Épreuve | Écart de base entre portes | Vitesse maximale du moteur | Piste demandée |
|---|---:|---:|---|
| Ski libre | Aucune porte | 97 km/h | Toutes |
| Slalom | 16 m | 54 km/h, moins si les portes sont serrées | 120 m et 18 % au moins, pas sur une verte |
| Géant | 34 m | 97 km/h, moins si les portes sont serrées | 150 m et 10 % au moins |
| Super-G | 64 m | 115 km/h | Rouge, noire ou non classée, 900 m, 230 m de dénivelé, 19 % |
| Course de descente | 104 m | 133 km/h | Rouge, noire ou non classée, 1 500 m, 400 m de dénivelé, 21 % |

Une verte à 8 % ne propose donc que le ski libre. Une verte à 14 % ajoute le géant. Edelweiss propose tout sauf la course de descente, faute de longueur.

### Avatars

| Avatar | Ce qui change à l’image | Ce qui change à la conduite |
|---|---|---|
| Alpin | Bassin dans la courbe, jambe extérieure plus tendue, planté de bâton | Référence |
| Télémark | Ski extérieur devant, talon intérieur levé, changement de pied pendant la transition | Un peu moins vif |
| Monoski | Pieds joints sur une planche large | Accroche un peu supérieure, changement de carre plus lent |
| Surf | Regular, carre pointes ou carre talons, sans bâtons | Impulsion de saut plus forte, changement de carre plus lent |

Chaque avatar a ses records. Les postures s’appuient sur les [sources listées plus bas](#technique-de-glisse). Les coefficients de conduite sont des choix de jeu.

### Sauts

Des tremplins de 7 m de long et 0,9 m de haut apparaissent environ tous les 190 m, sur des pentes de 10 à 48 %. Se grouper dans l’élan puis relâcher juste avant la lèvre donne une impulsion. Le vol suit une trajectoire balistique et l’atterrissage dépend de la pente d’arrivée. Une bosse du relief peut aussi faire décoller.

En mode **Sauts**, chaque seconde de vol vaut 100 points, une impulsion 25, une réception propre 40. Une porte manquée retire 50 points.

### Chutes

Passer un piquet entre ses skis provoque la chute. Passer plus loin fait seulement manquer la porte. Une réception trop en travers ou trop violente fait tomber aussi. Le skieur roule, glisse et se relève en 2,6 s, presque à l’arrêt. Les skis alpins et le monoski déchaussent. Le télémark et le surf restent aux pieds.

## Top 10 en ligne

**Le service n’est pas encore en ligne.** Tant qu’il ne répond pas, l’écran indique que le tableau est indisponible et le record local est conservé.

Le tableau existe par piste, par épreuve et par objectif (temps ou points), pour les pistes du catalogue. Les descentes reprises d’une sortie personnelle en sont exclues. L’ouverture du tableau interroge `https://kilomigo.com/skiomigo/scores`. Rien n’est publié avant d’avoir saisi un pseudo de 2 à 12 caractères et touché **Publier**. L’envoi contient le pseudo, le score, la discipline, l’identifiant calculé de la piste et sa longueur. Aucune position GPS ni donnée de sortie.

Le code, les limites et la mise en service sont décrits dans [Serveur/README.md](Serveur/README.md).

## Modifier le jeu

| Fichier | Responsabilité |
|---|---|
| [PisteStore](Skiomigo/PisteStore.swift) | Fusion des index, localisation des pays, décodage à la demande et cache de 12 plans |
| [CoursePicker](Skiomigo/CoursePicker.swift) | Recherche, favoris, parcours sélectionné sur la carte et lancement |
| [SkiCatalogue](Skiomigo/SkiCatalogue.swift) | Altitudes, sens de descente, axe des surfaces et raccord des tronçons |
| [SkiGame](Skiomigo/SkiGame.swift) | Épreuves, portes, tremplins, mouvement, chutes, inclinaison, médailles, fantôme et clé du record |
| [SkiGameView](Skiomigo/SkiGameView.swift) et [RaceHUD](Skiomigo/RaceHUD.swift) | Commandes, pause, sélecteurs, compteur, pente, minicarte, météo et résultat |
| [SkiSynth](Skiomigo/SkiSynth.swift) et [SkiSound](Skiomigo/SkiSound.swift) | Musique originale en boucle, neige, vent et signaux, calculés sans fichier audio |
| [SkiArcade](Skiomigo/SkiArcade.swift) | Top 10 et saisie du pseudo |
| [SkiTerrain](Skiomigo/SkiTerrain.swift) et [SkiWorld](Skiomigo/SkiWorld.swift) | Altitudes, axe de piste, soleil, maillage et placement des éléments du décor |
| [SkiScene](Skiomigo/SkiScene.swift) et [SkiSky](Skiomigo/SkiSky.swift) | Caméra SceneKit, éclairage, ombres, ciel, neige et matériaux |
| [SkiMarking](Skiomigo/SkiMarking.swift) et [SkiSlope](Skiomigo/SkiSlope.swift) | Damage, balisage et vue simplifiée de secours |
| [SkiPose](Skiomigo/SkiPose.swift) et [SkiRider](Skiomigo/SkiRider.swift) | Postures des quatre avatars, appui, chute, flexion des skis et neige projetée |

### Du tracé au chrono

Le catalogue associe les altitudes aux coordonnées dans leur ordre d’origine. Il approxime l’axe des surfaces fermées, réoriente les tracés vers la descente et rapproche les tronçons compatibles. Les branches disjointes et les sections anonymes peuvent rester séparées. La reprise d’une sortie rejette notamment les descentes de moins de 45 m et les sauts entre points de 220 m ou plus. Ce filtre GPS est distinct du seuil de rendu 3D.

Les portes sont reproductibles. L’épreuve, la pente et la courbure déterminent leur espacement et leur décalage. Les côtés alternent et la trajectoire rentre vers l’intérieur des lacets. L’ouverture dépend de l’épreuve. Le moteur interpole la position latérale à l’instant du franchissement et retire une marge de chaque côté. Le visuel et le jugement doivent rester alignés.

La simulation limite une mise à jour à 0,25 s et l’intègre par pas de 1/120 s au maximum. L’accélération suit la pente réelle le long de la neige. Le frottement, la traînée, les traversées et le freinage la réduisent. Se grouper diminue la traînée. L’accélération latérale disponible baisse quand la vitesse augmente. Dans les tests, après 6 s en position droite, le moteur atteint 18, 41, 63 et 87 km/h sur des pentes de 3, 18, 35 et 60 %.

Un résultat exige une arrivée et un chrono positif. Le temps final ajoute 3 s par porte manquée. La clé locale commence par l’épreuve puis `.v2.`, suivie d’une empreinte des latitudes, longitudes et altitudes. Corriger le profil peut donc créer un nouveau record indépendant. Les temps `giant.v1.` restent sur l’appareil mais ne sont plus comparés, car la physique a changé. Si les règles changent encore, augmenter la version et adapter le contrôle du serveur.

## Relief et direction artistique

L’objectif est un rendu alpin stylisé, lisible sur téléphone, avec des reliefs reconnaissables et une animation souple. Le niveau graphique recherché reste une référence artistique. Les performances n’ont pas été mesurées sur console.

- **Repère.** Unités en mètres, X vers l’est, Y vers le haut et Z vers le sud. Le moteur construit l’axe de piste à environ 3 m d’intervalle. Skis, caméra et ruban damé suivent cet axe. Le maillage s’espace progressivement vers l’horizon.
- **Relief.** La recherche essaie les niveaux 13 IGN, 12 et 11 Mapzen, 10 IGN puis 9 Mapzen. Le profil européen guide la descente même lorsque le paysage vient d’une grille moins précise. La 3D exige une longueur supérieure à 35 m, une altitude disponible au départ et un écart strictement inférieur à 180 m avec le profil. En cas d’échec, vérifier ces conditions avant de modifier la caméra.
- **Pente à l’écran.** Un grand-angle aplatit les pentes, comme une caméra d’action. L’objectif vertical reste à 55°, un peu plus à grande vitesse. La caméra ne suit que 62 % de la pente, avec retard, pour que l’horizon garde l’angle réel et que la neige se dérobe aux ruptures. Le triangle près du pourcentage est dessiné à l’angle réel. Ne pas exagérer le relief pour compenser un mauvais cadrage.
- **Contact avec la neige.** Les semelles entrent d’environ 1 cm dans la neige. La carre s’enfonce, la semelle fléchit, les spatules battent, chaque ski suit ses propres irrégularités et les jambes les absorbent. Le ski pivote légèrement avant de mordre et repousse un bourrelet. Les sillons ont un fond ombré et des bords clairs. Une chute laisse une trace large.
- **Roche et neige.** Les normales sont lissées entre triangles. Le matériau mélange neige et roche selon la pente et un bruit à plusieurs échelles ancré dans le monde. Les détails trop petits à l’écran s’atténuent à distance. Éviter les seuils de couleur par triangle qui faisaient apparaître des plaques rectangulaires. La neige damée possède une texture distincte.
- **Exposition.** Le soleil est fixé dans le repère géographique. Le matin utilise un azimut de 146° et une hauteur de 10°, le soir 223° et 7°. Les normales et les crêtes interposées modulent la lumière. Une pente nord peut donc rester dans l’ombre alors qu’une pente sud reçoit le soleil. Les ambiances sont simulées, sans prévision météo ni calcul astronomique en temps réel.
- **Décor.** Le masque forestier IGN couvre les cinq zones détaillées. Sur les nouveaux parcours européens, le jeu place des bosquets selon la latitude, l’altitude et la pente, avec un plafond de 3 400 arbres. Les 612 volumes de Saint-Sorlin-d’Arves reprennent des emprises et hauteurs de bâtiments IGN avec des toitures stylisées.
- **Balisage.** Les jalons reprennent la couleur de difficulté. Les panneaux ronds sont espacés de 100 m. La largeur de piste, les portes, la numérotation, les pylônes et les arbres restent illustratifs. Le jeu ne sert pas à la navigation.
- **Skieur.** Des sections elliptiques forment la veste, les manches et le pantalon. Le modèle ajoute capuche, casque, masque, sac, gants, chaussures et fixations. Contrôler de profil la flexion, les articulations et le point de contact des bâtons. De dos, vérifier la lecture du changement d’appui et la visibilité de la prochaine porte.

## Mettre les données à jour

La compilation ordinaire utilise les ressources déjà présentes. Pour les régénérer, prévoir Python 3, NumPy, Pillow, curl et un dossier de cache hors du dépôt. Conserver les trois exports d’une même édition d’[OpenSkiData](https://openskidata.org/) et limiter leur téléchargement à une fois par jour. Utiliser les noms `ski_areas.geojson.gz`, `runs.geojson.gz` et `lifts.geojson.gz`.

### Actualiser uniquement l’Europe

Les commandes suivantes supposent les exports dans `~/Downloads/osd`. Le premier script accepte les fichiers gzip et les réponses déjà décompressées sous ces mêmes noms. Il sélectionne les domaines de ski alpin en activité, filtre les pays et les identifiants historiques, simplifie les tracés et conserve les altitudes en décimètres. Les critères géographiques exacts figurent dans [build_ski_europe.py](Tools/build_ski_europe.py).

```bash
CACHE="$HOME/Downloads/osd"
python3 Tools/build_ski_europe.py "$CACHE"
python3 Tools/build_europe_dem.py "$CACHE" --count
python3 Tools/build_europe_dem.py "$CACHE"
```

[build_europe_dem.py](Tools/build_europe_dem.py) réutilise les PNG de `$CACHE/dem`. L’option `--count` calcule le nombre de tuiles sans les télécharger. La génération de référence a utilisé 3 524 tuiles. Si la dernière ligne indique des tuiles manquantes, relancer le dernier script avec le même cache. Il remplace l’archive du projet uniquement si la liste est vide. Une ancienne archive peut donc subsister après un échec.

| Zoom Mapzen | Seuil de tronçons par domaine | Marge autour du domaine | Pas approximatif dans les Alpes |
|---|---:|---:|---:|
| 9 | Tous | 10 600 m | 210 m |
| 11 | 10 | 1 700 m | 53 m |
| 12 | 110 | 850 m | 26 m |

La génération inclut aussi les emprises historiques. Un domaine peut profiter des tuiles fines d’un voisin. L’espacement des pixels ne mesure pas la précision verticale.

Vérifier ensemble les trois fichiers produits dans `Skiomigo/`, environ 69 Mio au total pour cette édition.

| Ressource | Format et dépendances |
|---|---|
| `europe-index.json` | Identifiant, nom, pays, région, limites, compteurs, longueur de classement, position et tailles du bloc |
| `europe.bin` | Signature `EU01`, un bloc DEFLATE par domaine contenant pistes et remontées. L’index doit provenir du même export |
| `europe-dem.bin` | Signature `SKI1`, tuiles Terrarium converties en mètres entiers, différences horizontales et compression DEFLATE |

### Reconstruire les données françaises

**Attention, [build_pistes.py](Tools/build_pistes.py) supprime et recrée le dossier `Skiomigo/Pistes`.** Vérifier les modifications locales et conserver une copie récupérable avant une reconstruction. Le script historique exige de vrais fichiers gzip. Pour une simple actualisation de l’extension européenne, utiliser uniquement la procédure précédente.

```bash
CACHE="$HOME/Downloads/osd"
IGN="$HOME/Library/Caches/Skiomigo/terrain"
mkdir -p "$IGN"
gzip -t "$CACHE"/{ski_areas,runs,lifts}.geojson.gz &&
  python3 Tools/build_pistes.py "$CACHE" --countries FR
```

Après réussite, vérifier les identifiants des cinq favoris et la présence d’Edelweiss aux Sybelles. Régénérer les données dépendantes dans cet ordre, en s’arrêtant si une commande échoue.

```bash
python3 Tools/build_relief.py "$IGN"
python3 Tools/build_ski_terrain.py "$IGN"
python3 Tools/build_ski_detail.py
python3 Tools/build_saint_sorlin.py "$IGN/saint-sorlin.geojson"
```

- `ski-relief.json` associe un profil en décimètres à chaque tronçon dans l’ordre du plan. Le cache des requêtes est `ign.jsonl`.
- `mountains.bin` contient le relief IGN quantifié au demi-mètre et les masques forestiers. Les grilles utilisées dans les cinq zones sont d’environ 7 × 10 m près des tracés et 54 × 76 m à distance.
- `ski-detail.json` affine Edelweiss avec un pas maximal de 5 m. Le profil détaillé est ignoré si les coordonnées sources ont changé.
- `saint-sorlin.json` contient les bâtiments. Le script réutilise la réponse GeoJSON en cache. Choisir un nouveau chemin pour actualiser la source.

Relancer ensuite la procédure européenne. Elle dépend des identifiants et emprises du catalogue historique. Vérifier les différences de fichiers avant toute diffusion. Conserver les caches de travail en dehors des ressources de l’app.

## Compiler et vérifier

Sur le Mac avec Xcode et le simulateur iOS installés, exécuter depuis la racine du projet.

```bash
DD="$(mktemp -d)"
bash Tests/run.sh
xcodebuild -project skiomigo.xcodeproj -scheme Skiomigo \
  -configuration Debug -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath "$DD" CODE_SIGNING_ALLOWED=NO build
python3 Tests/languages.py "$DD"
ls -lh "$DD/Build/Products/Debug-iphonesimulator/Skiomigo.app"/europe*
```

Après un changement de texte, mettre à jour [Tools/translations.py](Tools/translations.py) et lancer `python3 Tools/translations.py` avant de recompiler.

### Contrôles automatisés

[Tests/run.sh](Tests/run.sh) compile et lance les tests Swift. [Tests/Recovery/main.swift](Tests/Recovery/main.swift) couvre notamment l’exploration, les cinq domaines de référence, les épreuves, les portes, la vitesse selon la pente, les sauts, les chutes, l’inclinaison, les postures, le son, les médailles, le fantôme, les mouvements à 30 et 60 images/s et l’exposition nord/sud. L’audit européen décode chaque bloc, compare les compteurs, vérifie les altitudes et assemble les parcours.

Lancer aussi les tests du serveur de scores avec `(cd Serveur && python3 -m unittest)`.

La sortie de référence est `Europe 2377 54257 51387 48239 48239 48239`. Dans l’ordre, elle compte les domaines ajoutés, les tronçons, les parcours assemblés, ceux de plus de 35 m, ceux qui passent le contrôle d’altitude au départ et ceux dont le milieu de la liste de points et l’arrivée ont du relief. Ces mesures ne garantissent ni le rendu de chaque image ni la continuité du terrain entre les points contrôlés.

### Reproduire une descente sur simulateur

Dans la même session de terminal, démarrer le simulateur souhaité dans Xcode. Avec un seul appareil démarré, utiliser `booted`. Si plusieurs sont actifs, remplacer cette valeur par l’identifiant affiché par `xcrun simctl list devices booted`.

```bash
DEVICE=booted
xcrun simctl install "$DEVICE" "$DD/Build/Products/Debug-iphonesimulator/Skiomigo.app"
xcrun simctl launch --terminate-running-process "$DEVICE" fr.jgrosjean.skiomigo \
  -AppleLanguages '(fr)' -AppleLocale fr_FR -demo YES -tab journal \
  -previewDomain 775634f8f5f5b072 -previewRun Edelweiss \
  -previewPlaying YES -previewProgress 0.747 -previewSide NO -game.sky clear
```

| Domaine | `-previewDomain` | `-previewRun` | Points à observer |
|---|---|---|---|
| Les Sybelles | `775634f8f5f5b072` | `Edelweiss` | Village, arêtes, soleil, arrivée, 31 portes de géant et 5 tremplins |
| Dolomiti Superski | `faf58e1c65fba124` | `Ried` | Longue descente et bosquets vers `-previewProgress 0.67` |
| Zermatt–Cervinia | `fc76f378a2f19efc` | `Hohtälli` | Contraste des versants et des portes à haute altitude |

Les arguments de prévisualisation sont destinés à la configuration Debug. Le nom doit correspondre exactement. À défaut, l’application choisit le plus long parcours du domaine. Vérifier le titre sur la capture. La progression est une fraction de la longueur. La conduite automatique sert aux prises de vue et ne sauvegarde aucun record. Pour essayer les commandes et la difficulté, relancer avec `-previewPlaying NO`.

Autres arguments utiles : `-game.avatar` (`alpine`, `telemark`, `monoski`, `snowboard`), `-game.event` (`free`, `slalom`, `giant`, `superg`, `downhill`), `-game.goal` (`time`, `jumps`), `-previewFall YES` pour viser un piquet, `-previewStats YES` pour les mesures SceneKit et `-scoresURL http://localhost:8099/skiomigo/scores` pour un serveur local. Le simulateur n’a pas de capteur de mouvement : régler l’inclinaison sur un iPhone.

Pour contrôler le mouvement de profil, passer `-previewSide YES`. Ajouter `-previewGrade YES` pour élargir le cadrage latéral. Comparer les modes `clear`, `evening` et `snow` sur la même section. Sur l’écran interne du Duo utilisé pour les essais, la capture se fait avec `xcrun simctl io "$DEVICE" screenshot --display=1 "$DD/edelweiss.png"`. Sur un simulateur à écran unique, omettre `--display=1`.

### Avant diffusion

- Comparer une piste nord et une piste sud. Tourner la caméra et vérifier que les ombres et la roche restent attachées au relief.
- Vérifier les raccords du ruban damé, les crêtes à distance et les changements de résolution. Rechercher les taches rectangulaires, les arbres sur la piste et les bâtiments flottants.
- Manquer une porte, enfourcher un piquet, puis réussir la même descente. Vérifier les 3 s, la chute, le record et le fantôme.
- Sur un iPhone, essayer l’inclinaison assis, debout et allongé. Vérifier le son avec le mode silencieux.
- Tester les deux écrans du Duo, une ancienne sortie Watch, un parcours court en perspective simplifiée et une ouverture hors ligne.
- Mesurer sur un appareil physique le temps de préparation, la mémoire et la fluidité sur une longue piste. Les vérifications visuelles réalisées sur simulateur pour les trois exemples ne fournissent pas ces mesures.

## Sources et licences

- [OpenSkiData](https://openskidata.org/) et [ODbL](https://opendatacommons.org/licenses/odbl/1-0/). Data from OpenSkiData / OpenSkiMap.org, © OpenStreetMap contributors (ODbL), Skimap.org, Who's On First, © Mapterhorn.
- [Mapzen Terrain Tiles](https://github.com/tilezen/joerd/blob/master/docs/attribution.md), SRTM / NASA. Produced using Copernicus data and information funded by the European Union - EU-DEM layers.
- © IGN, RGE ALTI®, BD TOPO® et masque forêt 2021–2023. [Service altimétrique](https://cartes.gouv.fr/aide/fr/guides-utilisateur/utiliser-les-services-de-la-geoplateforme/calcul-altimetrique/), [Géoplateforme WMTS](https://data.geopf.fr/wmts?SERVICE=WMTS&VERSION=1.0.0&REQUEST=GetCapabilities), [Géoplateforme WFS](https://data.geopf.fr/wfs/ows?SERVICE=WFS&VERSION=2.0.0&REQUEST=GetCapabilities), [Licence Ouverte 2.0](https://www.etalab.gouv.fr/licence-ouverte-open-licence/).

### Technique de glisse

Références consultées pour les postures. Elles guident l’animation et ne valident pas une simulation biomécanique.

- Géant : [angles des genoux](https://pmc.ncbi.nlm.nih.gov/articles/PMC4717421/) et [pression plantaire](https://pmc.ncbi.nlm.nih.gov/articles/PMC5417654/).
- Télémark : [étude par capteurs](https://www.ncbi.nlm.nih.gov/pmc/articles/PMC10098951/) et [changement de pied](https://skiinghistory.org/article/technique-whatever-happened-lead-change).
- Surf : [virage coupé](https://www.redbull.com/us-en/how-to-carve-turns-snowboard) et [rôle des genoux](https://nicholaswmin.github.io/alpine/articles/separate-knees/article.html).
- Monoski : [brevet d’une planche à pieds joints](https://patents.google.com/patent/US5096217). Aucun guide technique dédié n’a été trouvé, la posture est une interprétation.

Conserver les attributions avec les données distribuées. La [licence du code](LICENSE) est distincte de celles des jeux de données.
