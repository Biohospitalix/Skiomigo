# Skiomigo · L’univers du ski

[![Tests](https://github.com/Biohospitalix/Skiomigo/actions/workflows/tests.yml/badge.svg)](https://github.com/Biohospitalix/Skiomigo/actions/workflows/tests.yml)
[![Usage non commercial](https://img.shields.io/badge/code-usage_non_commercial-004225)](LICENSE)

**Skiez pour de vrai. Rejouez vos pistes en 3D.**

**Tracker GPS sur iPhone et Apple Watch.** Lancez le tracker GPS sur iPhone ou Apple Watch. À chaque descente, votre journée prend forme sur la carte. Retrouvez le dénivelé skié, vos photos et les pistes qu’il vous reste à explorer. Même vos anciennes sorties comptent.

**Jeu de ski en 3D · Bêta 2.0.** Le matin, vous descendez Edelweiss aux Sybelles. Le soir, vous retrouvez ses virages dans le jeu. Les tracés et le relief réels servent de base aux décors en 3D. Choisissez le ski libre, le slalom, le géant, le Super-G ou la descente selon la piste.

**Jeu de dameuse · Bêta 2.0.** La station ferme. À vous le domaine en monde ouvert. Passez d’une piste à l’autre, abaissez la fraise et voyez les bosses disparaître derrière les chenilles. Après 55 cm de neige fraîche, par où commencerez-vous ?

<p><img src="docs/ski25-tracker.jpg" width="23%" alt="Le suivi GPS en direct"> <img src="docs/ski25-geant.jpg" width="23%" alt="Le géant sur Edelweiss"> <img src="docs/ski25-revivre.jpg" width="23%" alt="Votre descente en 3D"> <img src="docs/ski25-dameuse.jpg" width="23%" alt="Le damage au soleil couchant"></p>

Explorez toutes les stations du catalogue. Ses 2 627 entrées regroupent des stations, des secteurs et des domaines, de Tignes aux Arcs en passant par les Trois Vallées. Jouez uniquement à l’arrêt. Les classements sont réservés au jeu.

[Télécharger le tracker sur l’App Store](https://apps.apple.com/fr/app/skiomigo/id6850863405) · [Voir la galerie de la bêta](https://biohospitalix.github.io/Skiomigo/#jeu) · [Découvrir le jeu 3D](JEU_3D.md) · [Signaler un problème](https://github.com/Biohospitalix/Skiomigo/issues/new/choose)

## Bêta Android

Le tracker GPS, le jeu de ski et la dameuse sont à tester sur Android.

1. [Rejoignez le groupe des testeurs](https://groups.google.com/g/skiomigo-beta-android) avec le compte Google de votre téléphone.
2. [Acceptez le test et installez Skiomigo](https://play.google.com/apps/testing/fr.jgrosjean.skiomigo) depuis Google Play.

Vos retours : contact@kilomigo.com.

## Une appli faite avec les skieurs

Depuis **Communauté**, proposez une traduction, corrigez une webcam ou votez pour une fonctionnalité. Pour aider au développement, consultez le [guide de contribution](CONTRIBUTING.md), la [feuille de route](ROADMAP.md) et les [contributeurs](https://github.com/Biohospitalix/Skiomigo/graphs/contributors).

Le [code source](LICENSE) est réservé aux usages non commerciaux. Toute exploitation commerciale nécessite une [autorisation écrite préalable](mailto:contact@kilomigo.com). Les droits déjà accordés sur les [anciennes versions sous MPL 2.0](https://github.com/Biohospitalix/Skiomigo/blob/90985f885cbc2739c709a1741c8f2d8e06f1d65d/LICENSE) sont maintenus.

Le nom, le logo et les illustrations de Skiomigo restent réservés. Les données de pistes sont sous [ODbL](https://opendatacommons.org/licenses/odbl/1-0/), © [contributeurs OpenStreetMap](https://www.openstreetmap.org/copyright) via OpenSkiData.

**Le tracker GPS restera gratuit et sans publicité, dès le lancement et tout au long de la sortie.**

Les offres destinées aux stations et les partenariats publicitaires dans le jeu sont réservés aux titulaires des droits et à leurs partenaires autorisés. Aucune publicité n’est actuellement diffusée. [Contacter Skiomigo](mailto:contact@kilomigo.com).

L’application fonctionne sur iPhone, iPhone Duo et Apple Watch. Les sorties restent sur les appareils jumelés. Plans, les webcams et Photos iCloud peuvent utiliser le réseau. La météo facultative transmet à Open-Meteo des dates, une altitude arrondie et des coordonnées à deux décimales. Le Top 10 facultatif du jeu, pas encore en service, utilisera kilomigo.com. Voir Journal → Réglages → Confidentialité.

## Assistance et tests

- [Textes pour les testeurs](Publication/TestFlight.md) et [assistance](Publication/fr.html), avec quatre autres langues. Contact public : contact@kilomigo.com.
- Les saisons vont du 1er juillet au 30 juin. Les anciennes sorties JSON sont conservées. Les résumés sont recréés à la première lecture. Les données de démonstration sont réservées au Debug.
- Tests locaux : `bash Tests/run.sh`. Après compilation simulateur, lancer `python3 Tests/languages.py /chemin/DerivedData` avec le dossier de compilation du projet. Après modification des traductions, exécuter `python3 Tools/translations.py` puis `python3 Tools/testflight.py`.
- À tester sur appareils réels : autorisations GPS/Santé, localisation sous verrouillage, sortie Watch sans iPhone puis reconnexion, confirmation de sauvegarde, autonomie, export vidéo avec iCloud.
- Régénérer les icônes et le masque des Aiguilles d’Arves avec `bash Tools/brand.sh`. Voir les [conditions d’utilisation du logo](BRAND.md).

## Installer sur iPhone et montre
1. Ouvrir `skiomigo.xcodeproj` dans Xcode.
2. Choisir le schéma **Skiomigo**, puis l'iPhone branché, et lancer (▶).
3. La montre jumelée reçoit l'appli (sinon : appli Watch sur l'iPhone → Skiomigo → Installer).
4. Sur la montre, accepter les accès Localisation et Santé au premier démarrage.

Le mode développeur doit être activé sur les deux appareils. Avec un compte Apple gratuit,
l'installation expire au bout de 7 jours (il suffit de relancer depuis Xcode).

## Contenu
| Dossier | Rôle |
|---|---|
| `Shared/` | GPS + baromètre, détection descentes/remontées, stats, sauvegarde |
| `Skiomigo/` | Appli iPhone : direct, carte des pistes, journal, export GPX |
| `SkiomigoWatch/` | Appli montre : entraînement Santé, pouls, calories, envoi à l'iPhone |
| `Tools/` | `build_pistes.py` (données), `generate_project.py` (projet Xcode) |
| `Serveur/` | Top 10 facultatif du jeu, [mise en service](Serveur/README.md) |
| `Tests/` | Tests du moteur de calcul, du jeu et des remontées |

## Mettre à jour les pistes
**Attention, le script ci-dessous recrée le dossier `Skiomigo/Pistes`.** Lire la [procédure de reconstruction](JEU_3D.md#reconstruire-les-données-françaises) avant de le lancer.

Télécharger `ski_areas.geojson`, `lifts.geojson` et `runs.geojson` (≈ 290 Mo compressés,
une fois par jour au maximum) depuis https://openskidata.org, compressés en `.gz`, puis :

```bash
python3 Tools/build_pistes.py ~/Downloads/osd --countries FR
```

Pour actualiser les autres pays, suivre la [procédure européenne](JEU_3D.md#actualiser-uniquement-leurope).

## Pendant l'enregistrement

Activité en direct (écran verrouillé, Dynamic Island, Apple Watch), pause après 5 min sans
bouger, arrêt après 1 h 30, ou 15 min à partir de 16 h 30. Délais réglables dans le Journal.

La carte « enneigée » est un habillage du relief, pas l'enneigement réel.

## Tester
```bash
swiftc -o /tmp/enginetest Shared/OutingTrack.swift Shared/OutingReplay.swift Shared/Models.swift Shared/SkiEngine.swift Shared/Idle.swift Tests/main.swift && /tmp/enginetest
```

Au simulateur, lancer en Debug avec les arguments `-demo YES -tab journal` pour une sortie fictive.

## Comment sont calculées les stats
- Une descente ou une remontée est comptée à partir de 25 m de dénivelé.
- Vitesse max, vitesse moyenne et distance à ski ne portent que sur les descentes.
- Calories : mesurées par la montre ; estimées sur iPhone à partir du poids.

## Apple Santé
La montre enregistre chaque sortie comme entraînement de ski alpin (calories et pouls mesurés).
L'iPhone enregistre les siennes avec leur tracé et lit le poids ; désactivable dans le Journal.
Lancer les deux en même temps créerait deux entraînements pour la même sortie.

## Données
[Données de pistes distribuées](Skiomigo/Pistes) sous [ODbL 1.0](https://opendatacommons.org/licenses/odbl/1-0/), via [OpenSkiData / OpenSkiMap.org](https://openskidata.org), [© contributeurs OpenStreetMap](https://www.openstreetmap.org/copyright), [Skimap.org](https://skimap.org), [Who’s On First](https://whosonfirst.org) et [© Mapterhorn](https://mapterhorn.com).
Le fond de carte (Apple Plans) a besoin du réseau s'il n'est pas déjà en cache ;
les pistes, elles, sont embarquées.

## Journée, station, photos, webcams

- **Revivre ma journée** (fiche d'une sortie) : rejoue sur la carte toutes les sorties du jour : descentes à ×1–×15 (×4 par défaut) avec la vitesse du moment en grand, remontées et pauses en accéléré (×60 au moins), altitude, piste et photos.
- **Station par défaut** : étoile dans la barre de la carte (ou balayage dans la liste). Elle s'affiche quand on n'est dans aucune station ; ailleurs, la station où l'on se trouve prend le relais.
- **Photos** : photos et vidéos de la pellicule prises entre le début et la fin du ski (à 10 minutes près), classées et sélectionnables par heure. Rien n'est copié.
- **Webcams** : liens HTTPS de webcams répertoriées par station dans OpenStreetMap, ouverts en dehors de l’application. Les favoris sont locaux. Vérifier les destinations après chaque génération avec `python3 Tools/build_webcams.py`.

## Suivi en direct

Une sortie lancée sur la montre s'affiche sur l'iPhone, et inversement, avec arrêt possible depuis l'autre appareil (à portée). Un seul appareil enregistre.

## Vidéo à partager

Fiche d'une sortie → « Partager une vidéo », en 1080 × 1920 avec « Skiomigo » en bas :
- **Résumé de la journée** : montage vertical de 30 à 60 secondes, jusqu’à 16 moments répartis sur la journée, photos et extraits de 6 s maximum (le moment le plus rapide de chaque vidéo), la descente la plus rapide sur la carte, un bilan ;
- **Vidéo enrichie** : une vidéo entière.
On peut ajouter n'importe quel média de la galerie à ceux trouvés sur les heures de ski.
Vitesse, altitude, heure et carte en surimpression d'après l'horodatage, son d'origine conservé, annotations texte et dessin. Partage par la feuille iOS.

## Langues

L’appli suit la langue de l’iPhone : français, anglais, néerlandais, italien, allemand. Textes dans `Tools/translations.py`.

### Story de la journée

Dans le Journal, ouvrez une sortie puis **Partager une vidéo → Résumé de la journée**. En mode **Automatique**, Skiomigo choisit jusqu’à 16 moments en privilégiant les selfies identifiés par Photos puis les favoris. Les rafales, les prises à moins de 90 secondes et celles à moins de 120 m en moins de 15 minutes sont regroupées. La couverture automatique ne repasse pas dans le montage. En mode **Je choisis**, cochez les médias voulus puis touchez une photo dans le bandeau de couverture. Une étoile indique celle qui ouvrira le film.

Le montage conserve le son des extraits et alterne photos, statistiques, animation du tracé et bilan. Vérifiez le résultat avant partage, notamment les lieux visibles sur la carte. Si le fond de carte échoue, le tracé reste visible sur fond uni. Les originaux stockés dans iCloud peuvent nécessiter une connexion.


La descente la plus rapide affiche sa vitesse maximale pendant les six secondes du replay. À l’arrêt, l’altitude remplace le zéro et le nom de piste apparaît si le tracé permet de l’identifier.

Après création, Skiomigo ajoute la vidéo à Photos avec votre autorisation. Ouvrez **Journal → Dernière vidéo** pour retrouver la copie locale, la partager, réessayer la sauvegarde ou retirer cette copie. En quittant l’écran, le rendu continue dans la limite du temps accordé par iOS. Fermer de force l’application interrompt un rendu inachevé.

Le fichier AlpsmigoCore.swift est embarqué pour compiler ce dépôt seul. Dans l’espace de travail Alpsmigo, modifier la source commune dans alpsmigo/core/apple puis lancer python3 tools/core.py --sync depuis alpsmigo.

Le GPS, les traces, les cartes, les photos et le replay dépendent de la source commune alpsmigo/core/outings. Pour mettre à jour les copies autonomes, lancer `python3 tools/core.py --outings --sync` depuis alpsmigo après revue des écarts.

## Exploration sur iPhone

Dans **Pistes → Exploration**, choisissez aujourd’hui, la saison (à partir du 1er juillet) ou toutes les saisons. Touchez une piste pour voir sa couverture estimée. Dépliez une couleur ou les remontées pour obtenir le détail par nom. Gris pour les tracés à découvrir, pointillés pour les parcours partiels, trait plein dès 80 % de couverture. Le pourcentage du domaine est la proportion de pistes validées parmi les pistes nommées retenues, hors remontées.

Le calcul local relit les sorties du Journal une par une, y compris les anciennes sorties Watch déjà transférées. Il ne modifie aucun fichier. Les tracés du plan actuel sont échantillonnés tous les 12 m. Les passages répétés ne sont comptés qu’une fois. Trois positions distinctes du plan sont nécessaires. Les tronçons sans nom ou trop courts sont exclus. Les pistes homonymes d’un même domaine sont regroupées. Un changement de plan, des pistes proches ou des trous GPS peuvent modifier l’estimation.

## Fiches des remontées

Sur le plan des pistes, la liste des remontées donne le type, l’année, le constructeur et les données techniques disponibles, hors ligne. Sources et mise à jour dans [docs/REMONTÉES.md](docs/REMONTÉES.md).

## Rejouer les pistes

[Guide complet du jeu 3D, de l’exploration et du catalogue européen](JEU_3D.md) · [Tests et prévisualisation sur simulateur](JEU_3D.md#compiler-et-vérifier)

- **Pistes → Jouer** ouvre les parcours du domaine, même sans sortie. Touchez une piste sur le plan avant d’ouvrir le jeu pour la retrouver en tête. Le bouton Stations du sélecteur permet de changer de domaine. Les cinq domaines mis en avant sont Tignes–Val d’Isère, La Plagne–Les Arcs (Paradiski), Les Trois Vallées, Le Grand Domaine et Les Sybelles.
- **Journal → sortie → Rejouer mes pistes** reprend les descentes de la journée. Le menu du haut permet de passer de l’une à l’autre. Un raccourci est aussi proposé lors d’une remontée enregistrée sur iPhone.
- **Quatre avatars** : ski alpin, télémark, monoski et surf, chacun avec sa posture, sa conduite et ses records.
- **Cinq épreuves** : ski libre, slalom, géant, super-G et course de descente. Seules celles adaptées à la longueur, à la pente et à la couleur de la piste sont proposées.
- **Deux objectifs** : le chrono, ou les sauts quand la piste a des tremplins.
- Glissez pour tourner. Inclinez l’iPhone vers l’avant pour accélérer, vers vous pour freiner, ou glissez vers le haut et vers le bas si l’inclinaison est coupée. Une porte manquée coûte 3 s. Un piquet enfourché, et c’est la chute.
- Musique originale façon console des années 90 et bruits de neige, réglables séparément.
- Médailles, fantôme du meilleur temps et records restent sur l’appareil. Un **Top 10** façon borne d’arcade est prêt côté app. Il ne publiera un pseudo et un score que si vous touchez **Publier**. Son serveur n’est pas encore en ligne.
- Sur iPhone Duo, la piste reste en plein écran, en portrait sur l’écran interne et en format compact sur l’écran externe. Le jeu ne lit pas la vitesse enregistrée et n’ajoute rien aux statistiques, à l’exploration ou à Santé. Ne l’utilisez pas en skiant.
- Le relief et le masque des forêts des cinq domaines sont embarqués. La vue de jeu fonctionne hors ligne. Le bouton 3D ouvre en plus un aperçu sur Apple Plans qui peut nécessiter du réseau. Les pistes de 35 m ou moins et les zones sans relief embarqué utilisent une perspective simplifiée. Les surfaces sont ramenées à un axe approché. Les branches non jointives et les tronçons anonymes restent jouables séparément. Largeur, végétation, portes et pylônes sont illustratifs. Le jeu ne permet pas de naviguer en montagne.

### Données et maintenance

Sources publiques consultées le 31 décembre 2026 pour les ressources du jeu. Altitudes © IGN, RGE ALTI® via le [service altimétrique](https://cartes.gouv.fr/aide/fr/guides-utilisateur/utiliser-les-services-de-la-geoplateforme/calcul-altimetrique/). Relief et forêts © IGN, [Géoplateforme WMTS](https://data.geopf.fr/wmts?SERVICE=WMTS&VERSION=1.0.0&REQUEST=GetCapabilities), couches ELEVATION.ELEVATIONGRIDCOVERAGE.HIGHRES et IGNF_MASQUE-FORET.2021-2023, [Licence Ouverte 2.0](https://www.etalab.gouv.fr/licence-ouverte-open-licence/). Les tracés restent attribués à OpenStreetMap via OpenSkiData, ODbL.

Après régénération des pistes, lancer `python3 Tools/build_relief.py /tmp/ski-terrain` puis `python3 Tools/build_ski_terrain.py /tmp/ski-terrain` avec NumPy et Pillow. Ces outils utilisent uniquement les géométries publiques du catalogue. Le profil de chaque piste est stocké en décimètres dans ski-relief.json, dans l’ordre du plan. Le décor de mountains.bin est échantillonné à environ 7 × 10 m près des tracés et 54 × 76 m à distance, quantifié au demi-mètre puis compressé par tuile. Le maillage 3D est simplifié pour le téléphone. Les tests contrôlent la cohérence des profils, le décodage du relief et la couverture des cinq domaines.

Pour les essais Debug, utiliser `-demo YES -tab pistes -resort 68b126bc3175516c -previewExploration YES` ou `-demo YES -tab journal -previewGame YES`. Pour ouvrir une piste précise, utiliser `-demo YES -previewDomain 91c44085267ba327 -previewRun "Mont de la Guerre"`. L’option Debug `-previewPlaying YES` lance un pilotage automatique en milieu de parcours pour les captures.

Le village de Saint-Sorlin-d’Arves utilise les emprises et hauteurs de la BD TOPO® © IGN, [Géoplateforme WFS](https://data.geopf.fr/wfs/ows?SERVICE=WFS&VERSION=2.0.0&REQUEST=GetCapabilities), couche BDTOPO_V3:batiment, Licence Ouverte 2.0. Pour régénérer les 612 volumes simplifiés, lancer `python3 Tools/build_saint_sorlin.py /tmp/saint-sorlin.geojson`. Le script conserve en cache la réponse publique. Le jeu place les bâtiments sur son propre maillage et ajoute des toitures stylisées.

Les profils détaillés se régénèrent avec `python3 Tools/build_ski_detail.py` (IGN RGE ALTI®, Licence Ouverte 2.0). Le profil d’Edelweiss à Saint-Sorlin-d’Arves utilise un échantillonnage de 5 m au maximum. Il est ignoré si le tracé change. Les portes, les tremplins et les balises de jeu sont calculées sur le tracé, leurs positions et numéros sont fictifs.

En 3D, le menu météo au départ ou en pause propose des éclaircies, la lumière du soir et la neige. Ces ambiances fonctionnent hors ligne. Le soleil virtuel occupe une position fixe par ambiance, sud-est le matin et sud-ouest le soir. La simulation utilise les normales du relief et calcule le masquage du soleil le long de la piste à partir des altitudes IGN et Mapzen disponibles. Ce rendu stylisé ne prédit ni l’ensoleillement ni les conditions réelles.


### Catalogue européen hors ligne

Les 250 plans existants gardent leurs identifiants et profils IGN. Les 2 377 entrées supplémentaires se chargent par domaine dans `europe.bin`. La sélection européenne met en avant les 15 premiers selon la longueur cumulée des lignes cartographiées, hors polygones. Les domaines se recoupent, les totaux ne sont ni des kilométrages officiels ni des comptes de pistes uniques. Les surfaces sont approximées par leur axe. Le jeu utilise le profil fourni le long de la piste et un modèle de terrain distinct pour le paysage. En dehors des données de végétation IGN, les bosquets des nouveaux parcours sont illustratifs.

Placer les trois exports [OpenSkiData](https://openskidata.org/) dans un dossier de cache sous les noms `ski_areas.geojson.gz`, `runs.geojson.gz` et `lifts.geojson.gz`. Depuis la racine, lancer `python3 Tools/build_ski_europe.py CACHE` puis `python3 Tools/build_europe_dem.py CACHE` avec NumPy, Pillow et curl. Conserver le cache des tuiles. Le second script produit `europe-dem.bin` une fois toutes les tuiles présentes. Le terrain utilise les zooms 9, 11 (au moins 10 tronçons) et 12 (au moins 110 tronçons), soit environ 210, 53 et 26 m dans les Alpes. Les tuiles de zoom plus fin peuvent aussi couvrir les domaines voisins. Les crêtes sont maillées plus finement à moyenne distance et la texture de roche est calculée selon la pente et la position sur le terrain.

Données dérivées sous [ODbL](https://opendatacommons.org/licenses/odbl/1-0/). Data from OpenSkiData / OpenSkiMap.org, © OpenStreetMap contributors (ODbL), Skimap.org, Who's On First, © Mapterhorn.

[Mapzen Terrain Tiles](https://github.com/tilezen/joerd/blob/master/docs/attribution.md), SRTM / NASA. Produced using Copernicus data and information funded by the European Union - EU-DEM layers.
