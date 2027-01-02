# Skiomigo Android · bêta locale

Ouvrir `Skiomigo.apk` sur Android 8 ou plus récent avec Android System WebView à jour. Donner accès à la localisation précise pendant l’utilisation et autoriser la notification du suivi. Attendre « GPS prêt » avant de démarrer. Les enregistrements se trouvent dans le stockage privé de l’application. Une désinstallation les efface. Exporter les traces GPX à conserver avant toute désinstallation.

Version 2.0-beta7 (8), au niveau du code iPhone du 1er janvier 2027 (`8138e87`), avec le choix de la neige, la dameuse et la descente revécue : accueil par station et par pays, plan avec fiche de chaque piste et remontée, recherche sur le plan, exploration, suivi GPS, Journal, webcams préférées, communauté et jeu de ski 3D. Elle s’installe par-dessus la bêta précédente sans effacer les sorties.

Le jeu propose cinq commandes (deux flèches, 1 pouce, joystick, inclinaison, arcade), un tutoriel, l’entraînement à vitesse limitée, les virages dérapés, les figures, trois neiges (damée, poudreuse, bosses) et le vrai décor : relief, forêts, bâtiments et remontées. Les records repartent de zéro, comme sur iPhone.

Le service Android utilise le GPS et le baromètre disponible. Le moteur Java reprend les calculs de Shared/SkiEngine.swift. Les écrans locaux en HTML, CSS et JavaScript réutilisent les illustrations, les stations, les webcams et une partie des traductions du projet iOS. La météo facultative interroge Open-Meteo avec une position arrondie à deux décimales. Les liens externes s’ouvrent dans le navigateur.

## Le jeu

Java fait tous les calculs (`src/Slope.java`, `Descent.java`, `Relief.java`, `Scenery.java`, `Sound.java`), à l’identique de l’iPhone : mêmes pistes, mêmes temps, mêmes médailles. `Controls.java` traduit les doigts et l’inclinaison en commandes. Godot 4.8 (`jeu/`) dessine le décor, le skieur et l’écran de jeu. Les deux communiquent par le plugin `Ski` de `src/Game.java`, dans un processus séparé `:jeu`. L’iPhone garde SceneKit. Aucun fichier Swift ne dépend de Godot.

`assets.py` recompresse `horizon.bin` de LZMA en DEFLATE, que Java lit sans bibliothèque : environ 12 Mo de plus, même contenu. `ski-profiles.bin` est lu piste par piste, à la demande de l’écran. La mini-carte est dessinée une fois par descente par `src/Plan.java`. Le panorama est découpé en secteurs, pour ne pas dessiner ce qui est derrière la caméra. Le réglage d’essai `look` tourne la caméra vers un cap, comme `-previewLook` sur iPhone.

Les fichiers `*.uid` de Godot font partie des sources. Les données (stations, relief, textes) viennent du projet iOS par `assets.py`. La compilation s’arrête si un texte du jeu n’existe plus dans le catalogue iOS : reporter alors le changement dans `jeu/`.

### Dameuse et descente revécue

La dameuse se conduit sur tout le domaine, depuis l’onglet Jouer d’une station : neige fraîche ou bosses de fin de journée. `Groom.java` porte les calculs de l’iPhone, `Groomer.java` prépare la neige autour de l’engin sur un autre fil, `dameuse.gd` et `pupitre.gd` dessinent. Le travail est gardé par station et par état de neige dans `files/jeu/dameuse-*.bin`.

Une descente du Journal se revit dans le décor du jeu. `Relive.java` pose la trace GPS sur la piste du plan, `revoir.gd` et `lecteur.gd` la montrent. Elle se filme aussi, en 1080 × 1920 : l’extrait le plus rapide de 20 s, la descente entière (90 s au plus), ou jusqu’à trois extraits dans le résumé de la journée. Godot dessine chaque image, `Film.java` l’encode en MP4 avec l’encodeur du téléphone. Les films passent à l’application par `files/film/`.

## Compiler

Depuis ce dossier, lancer `./build.sh`. Il faut le JDK 17, le SDK Android 36, Gradle 8.11, Python 3 et Godot 4.8 avec ses modèles d’export. Variables facultatives : `JAVA_HOME`, `ANDROID_HOME`, `GODOT`, `GRADLE` (chemins), `ABIS` (`arm64-v8a` seul pour un essai rapide) et `SORTIE` (fichier produit).

Le premier lancement génère une clé locale. Conserver en lieu sûr .local/local.jks et .local/password pour signer les mises à jour. Ne jamais les publier. L’identifiant est fr.jgrosjean.skiomigo. Incrémenter `versionCode` dans `build.gradle` pour la version suivante.

## Contrôles

Sur le Mac de compilation, depuis ce dossier, après `build.sh` :

```sh
export JAVA_HOME="$PWD/.local/amazon-corretto-17.jdk/Contents/Home" PATH="$PWD/.local/amazon-corretto-17.jdk/Contents/Home/bin:$PATH"
mkdir -p .local/test
javac -d .local/test src/Altitude.java src/OutingEngine.java src/Engine.java tests/EngineTest.java
java -ea -cp .local/test fr.jgrosjean.skiomigo.EngineTest
for script in web/*.js; do node --check "$script" || exit 1; done
python3 tests/check.py
node tests/comparer.mjs
javac -d .local/test src/{Slope,Moguls,Descent,Relief,Scenery,Resort,Controls,Sound,Groom,Groomer,Relive}.java tests/Parity.java tests/SceneryTest.java
java -ea -cp .local/test fr.jgrosjean.skiomigo.SceneryTest .local/parite/runs.tsv
```

`comparer.mjs` compile les sources Swift et Java, joue les mêmes descentes des deux côtés avec toutes les commandes et refuse le moindre écart de temps, de trajectoire, de relief, de musique, de bruit de neige, de bosses, de conduite de la dameuse ou de descente revécue. À relancer après chaque changement du jeu iPhone. `tests/SceneryTest.java` vérifie les maillages du décor. `check.py` compare aussi chaque tuile de panorama à celle de l’iPhone.

Une différence est tolérée et affichée : sur un départ parfaitement droit, le dernier bit d’un cosinus d’Apple peut inverser la gauche et la droite des portes. Cela touche au plus 1 parcours testé sur une centaine. Son tracé est en miroir de celui de l’iPhone.

Dans les bosses, le pilote automatique des médailles hésite sans cesse entre deux creux et le dernier bit d’un sinus peut changer son choix : les temps de référence diffèrent de 1,35 % au plus. Les descentes conduites au doigt restent identiques.

## Limites de cette bêta

- Essayée sur émulateur seulement. La fluidité, la chauffe, l’inclinaison et le son restent à juger sur un vrai téléphone.
- Dans le jeu, pas de vue « Relief en 3D » : elle repose sur Apple Plans.
- Plan vectoriel hors ligne des pistes et des remontées, sans fond topographique 3D.
- Montage vertical silencieux à partir de la trace, de trois extraits 3D et de 16 photos au plus, choisies manuellement. Garder l’écran ouvert. Le format dépend de MediaRecorder dans WebView (MP4 ou WebM). Le film d’une seule descente est toujours en MP4. Pas de montage d’extraits vidéo de la galerie, d’annotations ou de sélection automatique dans la galerie.
- Pas de montre, de données de santé, de widget, d’activité en direct ni de paiement intégré.
- Le terrain du jeu est dessiné avec une grille un peu moins fine que sur iPhone. Les calculs utilisent le même relief.
- L’APK pèse environ 235 Mo : relief, dont 104 Mo de panorama, stations et moteur Godot en deux architectures.
- Valider sur appareil le démarrage, les autorisations, l’écran verrouillé, les interruptions, la reprise après pause, le GPX et la lecture du fichier vidéo. Le service ne redémarre pas après un arrêt forcé. Les points déjà écrits restent accessibles dans le Journal.

Code sous [licence non commerciale](../LICENSE). Pour les illustrations et le nom, voir ../BRAND.md. Pistes © contributeurs OpenStreetMap via OpenSkiData, sous ODbL.
