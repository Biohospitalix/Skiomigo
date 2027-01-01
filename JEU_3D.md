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

Depuis les changements locaux qui suivent la build 20, la barre du bas propose **Plans**, **Jouer**, **Suivi**, **Journal** et **Communauté**. Une session en cours sur iPhone ou relayée depuis la montre ouvre **Suivi**.

**Plans** ouvre la liste des stations. Hors station, rechercher une station, une région ou un pays, choisir un grand domaine ou retrouver sa station favorite. Toucher le nom pour consulter le plan ou la cabine pour ouvrir directement les fiches des remontées. Le bouton de retour sur la carte permet de changer de station.

Si la localisation est déjà autorisée, l’accueil cherche une piste ou une remontée à moins de 900 m et réévalue la proximité après 250 m de déplacement. Sur place, **Suivi GPS** ouvre le suivi sans démarrer d’enregistrement. Si la position est inconnue, l’onglet **Suivi** reste disponible. Tester hors station à Paris et au départ d’Edelweiss (45.23834, 6.20798). Vérifier que le plan des Sybelles se cadre aussi depuis Paris.

**Plans → station → Exploration** relit les sorties du Journal, y compris les anciennes sorties Watch déjà transférées. Choisir la journée, la saison à partir du 1er juillet ou toutes les saisons. Le calcul se fait localement, sortie par sortie, sans modifier les enregistrements.

Le pourcentage du domaine vaut le nombre de pistes nommées validées divisé par le nombre de pistes nommées retenues. Une piste compte une fois, quelle que soit sa longueur. Les remontées sont suivies séparément. Les homonymes du domaine sont regroupés. Les tracés sans nom ou avec moins de trois échantillons sont écartés.

[Exploration.swift](Skiomigo/Exploration.swift) échantillonne le plan tous les 12 m. Le rapprochement accepte une distance maximale de 20 m et demande 4 m d’écart avec le second candidat. Un intervalle GPS de plus de 15 s interrompt l’interpolation. Refaire le même passage ne rapporte aucun point supplémentaire. Le gris indique une piste à découvrir, les pointillés une couverture partielle et le trait plein une couverture d’au moins 80 %. Les pistes parallèles, les trous GPS et les changements de plan peuvent modifier le résultat.

L’onglet **Jouer** reprend la station sélectionnée et montre ses pistes principales, la plus intéressante en premier. Une piste est retenue si elle vaut une course :

- au moins 450 m de long, 120 m de dénivelé et 20 % de pente moyenne ;
- un départ qui plonge, à 9 % ou plus sur les 240 premiers mètres, et aucun vrai replat ensuite ;
- plus de 45 s pour un bon joueur, soit le temps du moteur majoré d’un cinquième.

Le plafond suit la taille du domaine : 2 ou 3 pistes dans une petite station, 6 dans une grosse, de 22 à 32 dans un domaine qui en relie plusieurs (110 noms de pistes ou plus). Les circuits comme la Sellaronda ne sont pas des pistes et n’apparaissent pas. Une station sans piste convenable l’indique. Les pistes mythiques (Sarenne, Face de Bellevarde, Combe de Caron…) passent avant ces critères. La liste est dans [SkiCatalogue](Skiomigo/SkiCatalogue.swift).

**Départ.** Une piste qui commence à plat part plus bas, là où la pente atteint 12 % sur 60 m et 10 % sur 240 m (moins sur une piste douce). Le départ ne descend jamais sous la moitié du parcours. Le tracé change, donc les records de ces pistes repartent de zéro.

Les Perrons Haut et Bas ne sont jamais damés. Comme les itinéraires « freeride » du plan, ils se skient en **poudreuse** : neige profonde, sans portes ni filets, plus lente et moins vive. Le plan ne dit rien du damage des autres noires.

**Plans → station → Jouer** fonctionne sans avoir enregistré de sortie. Toucher une piste sur le plan avant d’ouvrir le jeu la place en tête de liste. Dans **Stations**, rechercher un domaine, une région ou un pays. **Journal → sortie → Rejouer mes pistes** permet de choisir une descente de la journée. Le raccourci pendant une remontée reste facultatif. Jouer à l’arrêt, jamais en skiant.

1. Choisir un avatar, une épreuve, puis **Chrono** ou **Sauts** si la piste a des tremplins.
2. Toucher le bouton de direction à côté de **Démarrer** pour choisir la commande et la sensibilité, puis démarrer. Activer **Entraînement** au même endroit pour apprendre une piste.
3. Toute la zone sous l’en-tête reçoit les pouces. Les boutons dessinés en bas indiquent où les poser, sans obliger à viser. Le skieur reste entre les deux pouces, jamais dessous.
4. Une porte manquée ajoute 3 s. Un piquet enfourché fait tomber.
5. Au départ ou en pause, choisir **Éclaircies**, **Lumière du soir** ou **Neige**, et régler **Son** et **Musique** séparément. Les deux sont activés par défaut, même si l’iPhone est en mode silencieux. Si une autre app joue déjà de la musique, celle du jeu se tait.

### Commandes de direction iOS

Tous les modes donnent au moteur la même consigne : un **angle de skis** entre −1 et 1, un frein et un schuss. Lâcher remet les skis dans la pente, sans dépasser ni osciller. Aucun mode ne lit la position des portes.

**Ni rail, ni éjection.** À l’origine, le skieur suivait chaque courbe sans appui, comme sur un rail. La build 22 a fait l’inverse : la pente ramenait les skis au rythme d’un objet qui glisse, environ 4 s, et chaque courbe déportait le skieur. Maintenant, sans appui, les skis suivent la pente avec un retard d’environ une demi-seconde à 50 km/h sur une rouge. Ils y reviennent plus vite si c’est raide, plus lentement sur un replat. Deux secondes sans appui déportent de 0,7 m en médiane (4,3 m en build 22) et de 3,6 m dans les courbes serrées (8,4 m). Il faut donc encore appuyer dans un vrai virage. Ce retard (`fallLine`) est un réglage de jeu, pas une mesure. En vol, le skieur file toujours droit. Un appui franc donne l’angle complet, même contre la courbe. Simplification : la pente suit l’axe de la piste, le dévers n’est pas simulé. Seul le mode Arcade, où l’on choisit une ligne, garde la ligne demandée.

| Mode | Direction | Vitesse |
|---|---|---|
| **Deux flèches** (par défaut) | Pouce gauche ou droit. Appui bref pour corriger, appui long pour tourner | Les deux pouces ensemble freinent. L’autre pouce ajouté pendant un virage fait déraper |
| **1 pouce** | Poser n’importe où, glisser pour orienter. Plein angle à 62 points, quel que soit l’écran | Glisser vers le bas ou poser un second pouce pour freiner, ou déraper en virage |
| **Joystick** | Pouce gauche, avec la même réponse que 1 pouce | Boutons − et + à droite, indépendants. Le skieur se groupe seul à 70 %, + le groupe à fond |
| **Inclinaison** | Pencher le téléphone. Plein angle à 17° | Toucher l’écran pour freiner |
| **Arcade** | Balayer ou toucher un côté pour changer de ligne, plusieurs fois dans le même geste si on veut | Balayer vers le bas pour freiner |

**Dosage des flèches.** L’appui commence à 30 % de l’angle dès la première image et atteint le plein angle en 0,6 s. L’angle maximal passe de 34° à 9 m/s à 18° à 26 m/s. Sans cette réduction, un même appui faisait traverser toute la piste à grande vitesse. Déplacements mesurés en géant, arrêt du virage compris :

| Appui | 28 km/h | 50 km/h | 72 km/h | 93 km/h |
|---|---|---|---|---|
| 0,1 s | 0,2 m | 0,4 m | 0,4 m | 0,4 m |
| 0,25 s | 0,6 m | 1,0 m | 1,1 m | 1,2 m |
| 0,5 s | 1,6 m | 2,5 m | 3,3 m | 3,5 m |
| 1 s | 3,8 m | 6,3 m | 7,8 m | 7,9 m |

Un test bloque toute régression de ce tableau. En slalom, l’entrée est 1,5 fois plus vive.

**Passage d’un pouce à l’autre.** Si les deux appuis se chevauchent moins de 0,13 s, le plus récent dirige et rien ne freine. Deux pouces posés ensemble freinent immédiatement. Freiner garde la traversée en cours puis la referme. Si un virage est déjà tenu depuis 0,32 s, le second pouce déclenche un dérapage du même côté. Au lever, 90 ms de tolérance évitent un virage parasite.

**Choisir et comprendre.** Les commandes se choisissent directement sur l’écran de départ. **Tous les gestes** ouvre [ControlsGuide](Skiomigo/RaceHUD.swift) : pour la commande choisie, comment aller plus vite, carver, déraper, freiner, sauter et faire une figure. Ce guide s’ouvre une fois avant la toute première descente et reste accessible en pause.

**Équité.** Flèches, 1 pouce, Joystick et Inclinaison partagent le même moteur et le même Top 10. Le mode **Arcade** exécute le changement de ligne à la place du joueur et **Entraînement** limite l’allure à 47 km/h sans chute sur piquet. Ils ont chacun leur record local et n’entrent pas au Top 10.

### Trois façons de tourner

| Virage | Geste | Effet |
|---|---|---|
| **En schuss** | Tourner doucement, jusqu’à 55 % de la commande | Le skieur reste groupé et garde toute sa vitesse |
| **Carvé** | Tenir la commande | Il se redresse en partie. La courbe se serre et la vitesse reste |
| **Dérapé** | Freiner en tournant | Les skis partent en travers, le virage est plus court, la neige vole et la vitesse chute |

Renverser la commande d’un coup fait aussi décrocher un peu les carres. Le test compare 0,6 s du même virage à 72 km/h : 72 km/h en sortie carvée, 60 km/h en sortie dérapée avec 70 % d’angle en plus. Auparavant, toucher une flèche redressait le skieur et coûtait de la vitesse à chaque virage.

### Tutoriel

La première descente propose une prise en main en cinq gestes : carver, tourner en schuss, déraper, freiner, faire une figure. [SkiLesson](Skiomigo/SkiLesson.swift) valide chaque geste d’après ce que fait le skieur, pas d’après un minuteur. **Passer** relance une vraie descente. **Tutoriel**, dans le menu de direction, le rejoue. Cette descente suit les règles de l’Entraînement et n’entre pas au Top 10. Le compteur affiche alors **max 47**. La limite saute dès le dernier geste réussi, et le tutoriel ne revient plus après une descente complète. En Arcade, il n’y a que trois gestes.

### Pourquoi les anciennes commandes étaient injouables

1. Le doigt déplaçait une *position visée*, poursuivie par un ressort limité par l’adhérence. Selon l’écart, le skieur partait brutalement ou semblait ne pas répondre. L’angle des skis, seule chose visible à l’écran, n’était pas ce que le joueur commandait.
2. **Trois lignes** se verrouillait après un cran jusqu’au lever du doigt. La barre affichant un curseur n’était pas une commande : glisser dessus en mode Flèches ou 2 pouces ne faisait rien.
3. Un seul `DragGesture` suivait un seul doigt, et sa remise à zéro dépendait d’un changement d’état SwiftUI. Un doigt reposé très vite ou un second doigt pouvait laisser une commande périmée.
4. Les boutons touchaient le bord bas sans différer les gestes système. Sur iPhone SE, ce bord ouvre le Centre de contrôle.
5. La posture était lissée deux fois et la caméra suivait le skieur au plus près : le virage commençait avant de se voir.
6. Les tests pilotaient le moteur sans temps de réaction. Avec 0,22 s de délai et des gestes imprécis, le même moteur laissait passer 4 à 5 portes sur 31 et provoquait environ 3 chutes.

### Architecture des commandes

[SkiControls](Skiomigo/SkiControls.swift) contient toute la logique, sans SwiftUI ni UIKit. Une seule `UIView` multipoint, dans [SkiGameView](Skiomigo/SkiGameView.swift), lui transmet les contacts bruts. Aucun reconnaisseur de geste n’attend ni n’arbitre. Le moteur lit l’état à l’image suivante. Un contact inconnu est adopté, un contact que le système n’annonce plus est retiré. `defersSystemGestures` donne la priorité au jeu sur les bords.

La référence d’inclinaison est la tenue moyenne pendant le compte à rebours, recalée à chaque reprise. Le filtre calme les tremblements à l’arrêt et s’ouvre pendant un vrai geste. L’écran ne se met pas en veille pendant une partie.

Le jeu passe de 60 à 30 images/s si l’iPhone signale une température élevée ou passe en économie d’énergie. La simulation garde son pas de 1/120 s, donc ni la physique ni le chrono ne changent.

Le score d’un saut et les messages de chute s’affichent en petit sous le chrono. Rien ne doit couvrir la piste ni la porte suivante.

### Comparaison avec d’autres jeux

- [Ski Challenge](https://www.ski-challenge.com/playguide-tutorial/faq/) propose les deux côtés de l’écran, avec les deux ensemble pour freiner, l’inclinaison et des curseurs. Sa [version 2.15](https://www.ski-challenge.com/de/playguide-tutorial/the-next-level/page/4/) réduit la sensibilité à grande vitesse. Sa [vidéo des commandes](https://www.youtube.com/watch?v=j0MNlyijjpc) montre de grandes flèches translucides et un skieur dégagé.
- [Skiing Yeti Mountain](https://www.pocketgamer.com/skiing-yeti-mountain/review) règle l’angle du skieur par un petit glissement du pouce. Les [joueurs](https://www.pocketgamer.com/skiing-yeti-mountain/app-army-assemble-skiing-yeti-mountain/) saluent sa précision, sauf sur tablette où le pouce dérive. D’où la course fixe en points et l’origine qui suit le pouce.
- [Grand Mountain Adventure 2](https://www.pocketgamer.com/grand-mountain-adventure-2/app-army-assemble) tourne en appuyant d’un côté de l’écran. Plusieurs joueurs signalent un temps d’apprentissage, d’où l’Entraînement et le tutoriel. La version [Wonderlands](https://gameskeys.net/grand-mountain-adventure-wonderlands-controls-guide/) a une touche de dérapage à tenir en tournant. Ajouter l’autre pouce pendant le virage est notre adaptation à l’écran tactile.
- [Schussed](https://play.google.com/store/apps/details?id=uk.co.janric.schussed) fait tourner par inclinaison, tient la ligne à plat, fait perdre de la vitesse dans les virages appuyés et ne compte pas ses leçons au classement.
- Les jeux de course sans fin lisent le balayage pendant le geste, pas au lever du doigt. Le mode Arcade fait de même.

Ces constats viennent des pages des éditeurs, de tests et d’avis publiés, et d’une vidéo officielle de Ski Challenge. Les autres jeux n’ont pas été pris en main.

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
| Parcours assemblés | 51 398 | Entrées produites par le sélecteur |
| Parcours de plus de 35 m | 47 908 | Départs compatibles avec le contrôle du relief 3D |
| Parcours de 35 m ou moins | 3 491 | Perspective simplifiée |

Un domaine et ses stations peuvent référencer les mêmes pistes. Une piste peut aussi comporter plusieurs branches. Ces nombres ne donnent donc pas un total de pistes uniques et ne garantissent pas la couverture intégrale de l’Europe.

Les cinq raccourcis français restent Tignes–Val d’Isère, La Plagne–Les Arcs, Les Trois Vallées, Le Grand Domaine et Les Sybelles. La section européenne affiche les 15 premières entrées supplémentaires, classées par longueur cumulée des lignes cartographiées hors polygones. Ce classement approximatif inclut notamment Dolomiti Superski, Ski amadé, Ski Arlberg et Zermatt–Cervinia. Les autres entrées restent accessibles par recherche.

## Épreuves, sauts et chutes

### Épreuves

Le sélecteur ne propose que les épreuves compatibles avec la longueur, le dénivelé et la couleur de la piste. Ces seuils et ces réglages sont des choix de jeu, pas un règlement de course.

| Épreuve | Écart de base entre portes | Vitesse maximale du moteur | Piste demandée |
|---|---:|---:|---|
| Ski libre | Aucune porte | 108 km/h | Toutes |
| Slalom | 25 m | 58 km/h, moins si les portes sont serrées | 120 m et 18 % au moins, pas sur une verte |
| Géant | 47 m | 108 km/h, moins si les portes sont serrées | 150 m et 10 % au moins |
| Super-G | 78 m | 126 km/h | Rouge, noire ou non classée, 900 m, 230 m de dénivelé, 19 % |
| Course de descente | 120 m | 133 km/h | Rouge, noire ou non classée, 1 500 m, 400 m de dénivelé, 21 % |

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

**Appel.** Arriver en schuss, puis faire le geste de frein sur le tremplin ou dans les 14 m avant une bosse. Il ne ralentit pas et donne l’impulsion, dans tous les modes.

**Bosses naturelles.** Là où le profil est assez fin (un point tous les 5 m), une cassure d’au moins 13 points de pente devient un saut sur toute la largeur. Le décollage suit l’axe de la pente d’avant et le vol reste balistique, sans tremplin ajouté. Plan Corbé, à Albiez, en a sept. La plus forte passe de 8 à 37 % et donne 1,3 s de vol, 1,5 s avec l’appel. Deux traits bleus la signalent, sauf en poudreuse. Prise de travers, elle s’avale. Aucune porte n’est posée dans les 48 m qui suivent.

Des tremplins de 7 m de long et 0,9 m de haut apparaissent environ tous les 190 m, sur des pentes de 10 à 48 %. Le vol suit une trajectoire balistique et l’atterrissage dépend de la pente d’arrivée. Une bosse du relief peut aussi faire décoller.

**Figures.** En l’air, c’est l’appui qui choisit. À gauche ou à droite : un 360 de ce côté. Le geste de frein : un salto. Chaque nouvel appui ajoute un tour si la hauteur le permet, et les deux se combinent. Il faut avoir relâché la commande depuis le décollage : tenir un virage en quittant la neige ne lance rien. Un appui trop tardif est ignoré. Juste avant cette limite, la figure part mais ne se termine pas, et c’est la chute. Un 360 dure 0,55 s et vaut 200 points, un salto 0,70 s et 300 points. Les suivants du même saut valent davantage.

En mode **Sauts**, chaque seconde de vol vaut 100 points, une impulsion 25, une réception propre 40. Une porte manquée retire 50 points.

### Chutes

Toucher un piquet ou un fanion fait tomber, sur toute la largeur dessinée (82 cm) et jusqu’à 1,6 m de haut. Auparavant, seuls les 22 premiers centimètres comptaient et on traversait le reste. Passer plus loin fait seulement manquer la porte. En Entraînement, le contact ralentit sans faire tomber. Une réception trop en travers ou trop violente fait tomber aussi. Le skieur roule, glisse et se relève en 2,6 à 4,2 s selon la vitesse, presque à l’arrêt. Les skis alpins et le monoski déchaussent. Le télémark et le surf restent aux pieds.

## Neige au choix

Avant le départ, chaque piste propose une neige damée, poudreuse ou creusée de bosses. Les bosses sont réservées aux rouges, aux noires et aux traces GPS d’au moins 25 % de pente moyenne. Les pistes jamais damées n’ont pas le choix « Damée ». Poudreuse et bosses se skient sans portes, et chaque neige a son record, son fantôme et son Top 10.

- **Poudreuse.** Frottement doublé, skis qui pivotent 22 % moins vite et s’enfoncent.
- **Bosses.** 6 m de large, une rangée tous les 5 m en quinconce, de 25 cm à 1 m de creux selon la pente. Leur place est inventée. Le départ, l’arrivée, les replats et les bords restent lisses.
- **Physique des bosses.** La pente et la courbure sous les skis entrent dans le calcul. Les jambes absorbent les trois quarts de la bosse. Chaque crête prise de face coûte de la vitesse, et trop vite elle renvoie en l’air. Une réception brutale fait tomber. On tourne plus court sur une crête. La bosse ne dévie jamais les skis d’elle-même : aucun pilotage caché.
- **Mesure.** À 35 %, suivre les creux gagne 7 % sur un tout droit en schuss. À 50 %, foncer en schuss donne 5 chutes, et 32 km/h aucune. Les médailles viennent d’une conduite automatique qui suit les creux.
- **Affichage.** La surface est dessinée tous les 90 cm, crêtes claires et creux bleutés pour lire sa ligne. La caméra ne suit que 20 % du mouvement vertical.

## Mode dameuse

Depuis « Jouer », chaque station propose de conduire une dameuse sur tout le domaine, pistes sans nom comprises. Deux états de départ : 55 cm de neige fraîche partout, ou des pistes creusées de bosses en fin de journée.

- **Conduite.** Direction à gauche, levier d’avance à droite. Le levier reste où on le laisse. Les chenilles pivotent sur place. La montée ralentit l’engin, et au-delà de 75 % il patine. Arbres, pylônes et bâtiments arrêtent l’engin. Rien ne conduit à la place du joueur.
- **Qualité.** Jusqu’à 18 km/h, un passage suffit. Plus vite, la fraise saute et il faut repasser. Un vrai damage se fait plutôt vers 10 km/h : la limite est relevée pour finir une piste en quelques minutes. Pour la même raison, la largeur à damer va de 12 à 22 m selon la difficulté.
- **Neige.** Le champ est au mètre près. Les bosses grossissent avec la pente, en quinconce et sans ligne droite. Leur emplacement est inventé : aucune donnée ne le donne. Le sol vient du vrai relief, lu tous les 10 m et lissé par une courbe sans cassure. Le dévers des pistes est réduit de moitié, comme après un terrassement.
- **Affichage.** 49 carreaux de 32 m au mètre près suivent l’engin. Un trou découpé dans la grille de 10 m leur laisse la place. Le décor se reconstruit en arrière-plan tous les 260 m. Le velours reste visible de loin sous forme de rubans.
- **Sauvegarde.** Une partie par station et par état de neige, sur l’appareil. Le plan montre la part damée de chaque piste et permet d’en rejoindre une autre.

Code : [Groomer.swift](Skiomigo/Groomer.swift) pour les calculs, testés par la suite Recovery, [GroomStage.swift](Skiomigo/GroomStage.swift) pour la 3D et [GroomView.swift](Skiomigo/GroomView.swift) pour l’écran. Essai Debug : ajouter `-previewGroom powder` ou `bumps` aux arguments de prévisualisation. En mode démo, la partie repart de zéro.

## Revivre une descente

Depuis le Journal, une descente enregistrée se revoit dans le décor du jeu. Elle se choisit dans la liste de la journée ou pendant « Revivre ma journée ».

- **Fidélité.** Vitesse, altitude, heure et trajectoire viennent de l’enregistrement. Rien n’est simulé. Le GPS donne environ une position par seconde : des virages plus courts que 2 à 3 secondes n’apparaissent pas, et l’app n’en invente pas.
- **Calage.** La trace lissée est ramenée sur la piste du plan à moins de 40 m, si elle va dans le même sens. Ce que le lissage enlève est montré comme un écart à l’axe, limité à la largeur du jeu. L’altitude du sol est celle du relief. Dans l’essai automatique, avec un GPS bruité de 2,5 m, l’écart médian à la vraie trajectoire est de 1,9 m.
- **Arrêts et trous.** Un arrêt est dix fois plus court. Un trou de plus de 30 secondes coupe la descente, et la plus longue partie est gardée.
- **Vidéo.** Depuis la descente : l’extrait le plus rapide de 20 secondes, ou la descente entière, accélérée au-delà de 90 secondes. Dans le résumé de la journée : jusqu’à trois passages, par défaut la descente la plus rapide et celle au plus grand dénivelé. Les images en 3D sont créées en premier et attendent que l’app soit à l’écran, car iOS interdit la carte graphique en arrière-plan.

Code : [SkiRelive.swift](Skiomigo/SkiRelive.swift) pour le calage, [ReliveView.swift](Skiomigo/ReliveView.swift) pour l’écran et [ReliveFilm.swift](Skiomigo/ReliveFilm.swift) pour la vidéo. Essai Debug : `-demo YES -previewRelive 0`, ou `99` pour le résumé, avec `-previewFilm YES` pour lancer la vidéo.

## Top 10 en ligne

**Le service est en ligne sur Kilomigo.** La build 2.0 (20) réactive le bouton en Release. Si le service ne répond pas, l’écran indique que le tableau est indisponible et le record local est conservé.

Le tableau existe par piste, par épreuve et par objectif (temps ou points), pour les pistes du catalogue. Les descentes reprises d’une sortie personnelle en sont exclues. L’ouverture du tableau interroge `https://kilomigo.com/skiomigo/scores`. Rien n’est publié avant d’avoir saisi un pseudo de 2 à 12 caractères et touché **Publier**. L’envoi contient le pseudo, le score, la discipline, l’identifiant calculé de la piste et sa longueur. Aucune position GPS ni donnée de sortie.

Le code, les limites et la mise en service sont décrits dans [Serveur/README.md](Serveur/README.md).

## Modifier le jeu

| Fichier | Responsabilité |
|---|---|
| [PisteStore](Skiomigo/PisteStore.swift) | Fusion des index, localisation des pays, décodage à la demande et cache de 12 plans |
| [CoursePicker](Skiomigo/CoursePicker.swift) | Recherche, favoris, parcours sélectionné sur la carte et lancement |
| [SkiCatalogue](Skiomigo/SkiCatalogue.swift) | Altitudes, sens de descente, axe des surfaces et raccord des tronçons |
| [SkiGame](Skiomigo/SkiGame.swift) | Épreuves, portes, tremplins, mouvement, chutes, médailles, fantôme et clé du record |
| [SkiControls](Skiomigo/SkiControls.swift) | Contacts, modes de commande, dosage, inclinaison |
| [SkiLesson](Skiomigo/SkiLesson.swift) | Étapes du tutoriel |
| [SkiResort](Skiomigo/SkiResort.swift) | Remontées par type et par constructeur, gares et arrivées |
| [SkiGameView](Skiomigo/SkiGameView.swift) et [RaceHUD](Skiomigo/RaceHUD.swift) | Commandes, pause, sélecteurs, compteur, pente, minicarte, météo et résultat |
| [SkiSynth](Skiomigo/SkiSynth.swift) et [SkiSound](Skiomigo/SkiSound.swift) | Musique originale en boucle, neige, vent et signaux, calculés sans fichier audio |
| [SkiArcade](Skiomigo/SkiArcade.swift) | Top 10 et saisie du pseudo |
| [SkiTerrain](Skiomigo/SkiTerrain.swift) et [SkiWorld](Skiomigo/SkiWorld.swift) | Altitudes, axe de piste, soleil, maillage et placement des éléments du décor |
| [SkiScene](Skiomigo/SkiScene.swift) et [SkiSky](Skiomigo/SkiSky.swift) | Caméra SceneKit, éclairage, ombres, ciel, neige et matériaux |
| [SkiMarking](Skiomigo/SkiMarking.swift) et [SkiSlope](Skiomigo/SkiSlope.swift) | Damage, balisage et vue simplifiée de secours |
| [SkiPose](Skiomigo/SkiPose.swift) et [SkiRider](Skiomigo/SkiRider.swift) | Postures des quatre avatars, appui, chute, flexion des skis et neige projetée |

### Du tracé au chrono

Le catalogue associe les altitudes aux coordonnées dans leur ordre d’origine. Il approxime l’axe des surfaces fermées, réoriente les tracés vers la descente et rapproche les tronçons compatibles. Les branches disjointes et les sections anonymes peuvent rester séparées. La reprise d’une sortie rejette notamment les descentes de moins de 45 m et les sauts entre points de 220 m ou plus. Ce filtre GPS est distinct du seuil de rendu 3D.

Les portes sont reproductibles. Le relief les place : serrées dans les murs, calées sur les ruptures de pente, proches de l’axe sur pente douce. Sous 12 %, le tracé laisse filer, avec une porte de loin en loin au plus pour garder la ligne. Les côtés alternent et la trajectoire rentre vers l’intérieur des lacets. L’ouverture dépend de l’épreuve. Le moteur interpole la position latérale à l’instant du franchissement et retire une marge de chaque côté. Le visuel et le jugement doivent rester alignés.

La simulation limite une mise à jour à 0,25 s et l’intègre par pas de 1/120 s au maximum. L’accélération suit la pente réelle le long de la neige. Le frottement, la traînée, les traversées et le freinage la réduisent. Se grouper diminue la traînée. Le joueur fixe l’angle des skis. Ils pivotent vers cet angle à une vitesse limitée par l’adhérence, donc plus lentement quand on va vite. Seul un pivot brusque ou un dérapage coûte vraiment de la vitesse. L’élan au portillon est de 20 km/h. En dessous de 25 km/h, le skieur pousse sur ses bâtons, mais aucune vitesse n’est garantie : sur un plat, l’élan s’use. Auparavant il partait à 40 km/h et ne descendait jamais sous 25. Le frottement vaut 0,040. En schuss établi, le moteur tend vers 56 km/h à 10 %, 91 à 20 % et 115 à 30 %, proche d’un bon amateur estimé à 61, 102 et 129. Dans les tests, après 6 s en position droite, le moteur atteint 21, 41, 65 et 91 km/h sur des pentes de 3, 18, 35 et 60 %.

Un résultat exige une arrivée et un chrono positif. Le temps final ajoute 3 s par porte manquée. La clé locale commence par l’épreuve puis `.v5.`, suivie d’une empreinte des latitudes, longitudes et altitudes. Corriger le profil peut donc créer un nouveau record indépendant. Les temps des versions précédentes restent sur l’appareil mais ne sont plus comparés, car la physique a changé. [Serveur/scores.py](Serveur/scores.py) accepte `.v2.` à `.v5.` : **déployer cette version du serveur avant de diffuser l’app**, sinon le Top 10 refuse les nouveaux temps. La version 5 sépare les temps d’avant et d’après la build 22, où les skis ont cessé de suivre les courbes tout seuls. Si les règles changent encore, augmenter la version et adapter le contrôle du serveur.

## Relief et direction artistique

L’objectif est un rendu alpin stylisé, lisible sur téléphone, avec des reliefs reconnaissables et une animation souple. Le niveau graphique recherché reste une référence artistique. Les performances n’ont pas été mesurées sur console.

- **Repère.** Unités en mètres, X vers l’est, Y vers le haut et Z vers le sud. Le moteur construit l’axe de piste à environ 3 m d’intervalle. Skis, caméra et ruban damé suivent cet axe. Le maillage s’espace progressivement vers l’horizon.
- **Relief.** La recherche va de la grille la plus fine à la plus large : couloir des pistes à 13 m, IGN, puis les quatre niveaux de `horizon.bin`, et Mapzen en dernier recours. Le profil européen guide la descente même lorsque le paysage vient d’une grille moins précise. La 3D exige une longueur supérieure à 35 m, une altitude disponible au départ et un écart strictement inférieur à 180 m avec le profil. En cas d’échec, vérifier ces conditions avant de modifier la caméra.
- **Pente à l’écran.** Un grand-angle aplatit les pentes, comme une caméra d’action. L’objectif vertical reste à 55°, un peu plus à grande vitesse. La caméra ne suit que 62 % de la pente, avec retard, pour que l’horizon garde l’angle réel et que la neige se dérobe aux ruptures. Le triangle près du pourcentage est dessiné à l’angle réel. Ne pas exagérer le relief pour compenser un mauvais cadrage.
- **Paysage reconnaissable.** Le décor s’étend jusqu’à 25 km autour de chaque piste nommée, en France comme ailleurs. Avant, hors de cinq domaines, le relief tenait sur des points espacés de 210 m et le brouillard le coupait à 7 km : le Granier n’avait plus de falaise. Le sol lointain suit la vraie nature du terrain : forêts, lacs, villes, glaciers et vallées sans neige. Les parois montrent des bancs d’épaisseur inégale. Leur teinte, dolomie, calcaire ou roche sombre, dépend d’une carte grossière des massifs et reste une interprétation.
- **Tracé dans le plan.** La mini-carte montre le relief ombré, les forêts, les lacs, les remontées et les autres pistes autour de la piste choisie. « Relief en 3D » ouvre le même tracé sur le plan du domaine.
- **Contact avec la neige.** Les semelles entrent d’environ 1 cm dans la neige. La carre s’enfonce, la semelle fléchit, les spatules battent, chaque ski suit ses propres irrégularités et les jambes les absorbent. Le ski pivote légèrement avant de mordre et repousse un bourrelet. Les sillons ont un fond ombré et des bords clairs. Une chute laisse une trace large.
- **Roche et neige.** Les normales sont lissées entre triangles. Le matériau mélange neige et roche selon la pente et un bruit à plusieurs échelles ancré dans le monde. Les détails trop petits à l’écran s’atténuent à distance. Éviter les seuils de couleur par triangle qui faisaient apparaître des plaques rectangulaires. La neige damée possède une texture distincte.
- **Exposition.** Le soleil est fixé dans le repère géographique. Le matin utilise un azimut de 146° et une hauteur de 10°, le soir 223° et 7°. Les normales et les crêtes interposées modulent la lumière. Une pente nord peut donc rester dans l’ombre alors qu’une pente sud reçoit le soleil. Les ambiances sont simulées, sans prévision météo ni calcul astronomique en temps réel.
- **Téléskis.** La piste du jeu est plus large que la vraie. Un téléski, un fil neige ou un tapis qui la longe est écarté à 18 m de l’axe. S’il la traverse, sa ligne s’interrompt à cet endroit.
- **Remontées.** Le type vient du plan, le constructeur, le nombre de places, l’attache et la bulle viennent de `lift-facts.json`, relié aux fiches de remontees-mecaniques.net. Leitner, Doppelmayr, Poma, Bartholet, GMM et Montaz Mautino ont chacun leurs sièges et leurs gares, dessinés d’après les photos des reportages des Sybelles, sans reprendre aucune image. Environ un télésiège sur quatre a un constructeur connu. Les autres gardent un dessin neutre. Les couleurs exactes de chaque appareil ne sont pas connues et les véhicules sont immobiles. Sans attache connue, une vitesse de plus de 3,2 m/s, six places ou une bulle désignent un débrayable. L’écart entre les sièges suit la vitesse, les places et le débit.
- **Arrivées.** Portique simple en pleine montagne, aire de départ de remontée, ou front de neige avec public, terrasse et chalets.
- **Sapins.** Entre 1 800 et 2 150 m, ils deviennent plus petits et plus rares. Une piste entièrement au-dessus de 2 050 m, comme Perrons Haut, n’en montre aucun.
- **Décor.** Autour de chaque piste proposée, les arbres et les bâtiments sont placés là où ils sont vraiment, dans un rayon de 400 m pour la forêt et de 1 km pour les bâtiments. Au plus 900 bâtiments et environ 3 000 arbres lointains par piste, pour limiter la chauffe. Aucun mur ni aucun arbre sur la piste du jeu, plus large que la vraie. Hors de ces zones, des bosquets sont imaginés selon l’altitude et la pente.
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
swiftc -O Tools/build_ski_relief.swift -o relief
./relief TRACES.json CACHE_TUILES DOSSIER_DES_RELEVES/EU.json
python3 Tools/build_ski_detail.py DOSSIER_DES_RELEVES
python3 Tools/build_ski_scenery.py TRACES.json CACHE_DECOR forets
python3 Tools/build_ski_scenery.py TRACES.json CACHE_DECOR batiments
python3 Tools/build_saint_sorlin.py "$IGN/saint-sorlin.geojson"
```

- `ski-relief.json` associe un profil en décimètres à chaque tronçon dans l’ordre du plan. Le cache des requêtes est `ign.jsonl`.
- `mountains.bin` contient le relief IGN quantifié au demi-mètre et les masques forestiers. Les grilles utilisées dans les cinq zones sont d’environ 7 × 10 m près des tracés et 54 × 76 m à distance.
- `ski-detail.bin` donne un profil à pas maximal de 5 m aux pistes proposées. [build_ski_relief.swift](Tools/build_ski_relief.swift) lit les tuiles [Mapterhorn](https://mapterhorn.com/attribution/) de niveau 14, qui réunissent les modèles officiels ouverts : France, Autriche, Suisse, Italie alpine, Espagne, Norvège, Suède, Finlande, Slovaquie, Tchéquie, Pologne, Allemagne, Slovénie et une partie de la Roumanie. [build_ski_detail.py](Tools/build_ski_detail.py) assemble les relevés. Environ 94 % des pistes proposées ont ce profil. Le reste, surtout en Russie, dans les Balkans et en Vénétie, garde des altitudes plus espacées et n’a pas de bosses.
- **Dameuse simulée.** Ces modèles décrivent le sol d’été. Aux Karellis, une route coupée par le tracé donnait un faux tremplin, de 1 à 58 % de pente. Le relevé moyenne donc trois lignes sur 14 m de large, lisse sur 8 m et rabote toute cassure de plus de 17 points. Une piste jamais damée n’est lissée que sur 4 m.
- `ski-profiles.bin` donne la même finesse à 32 406 tronçons nommés que le jeu ne propose pas, mais que la recherche trouve. Lancer `./relief NOMMEES.json CACHE_TUILES RELEVE.json`, puis `python3 Tools/build_ski_detail.py --reste RELEVE.json`. Ces profils ne comptent pas dans la sélection. Sur 39 743 tronçons nommés, 2 420 n’ont aucune source ouverte assez fine et gardent des altitudes espacées.
- `horizon.bin` donne les montagnes et la nature du sol : 27 m jusqu’à 1,8 km des pistes proposées, 54 m jusqu’à 4 km, 108 m jusqu’à 11 km et 216 m jusqu’à 25 km. Autour des autres pistes nommées, chaque rayon est plus court. Le relief vient de Mapterhorn et le sol d’ESA WorldCover. Compiler [build_ski_horizon.swift](Tools/build_ski_horizon.swift) avec `swiftc -O`, puis lancer `./horizon TRACES.json CACHE europe-dem-complet.bin`. Le troisième argument est l’archive sortie de `build_europe_dem.py` : le script en retire les tuiles devenues inutiles. Un fichier de plus de 100 Mo est refusé par GitHub. Celui-ci en fait 92 : réduire les rayons avant d’affiner un niveau.
- `ground.bin` donne un terrain au pas d’environ 13 m jusqu’à 300 m de chaque piste proposée et 110 m des autres pistes nommées, hors des cinq domaines déjà couverts par `mountains.bin`. De 140 à 300 m, il rejoint la grille générale pour éviter une marche visible. Il vient des mêmes tuiles Mapterhorn, de niveau 13. [build_ski_ground.swift](Tools/build_ski_ground.swift) se compile avec `SkiTerrain.swift` et les fichiers Swift listés dans [Tests/run.sh](Tests/run.sh) pour la suite Recovery.
- `forests.bin` et `buildings.bin` contiennent les vrais arbres et les vrais bâtiments autour des pistes proposées. [build_ski_scenery.py](Tools/build_ski_scenery.py) lit le masque forêt et la BD TOPO de l’IGN en France, [ESA WorldCover 2021](https://esa-worldcover.org/) à 10 m et [Overture Maps](https://docs.overturemaps.org/attribution/) ailleurs. Il ne télécharge que les blocs utiles. Les bâtiments gardent leur emprise, leur orientation et leur hauteur quand elle est connue. Les toits, les façades et l’essence des arbres restent stylisés.
- `saint-sorlin.json` contient les bâtiments du premier essai. Le jeu ne le lit plus. Le script réutilise la réponse GeoJSON en cache. Choisir un nouveau chemin pour actualiser la source.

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

[Tests/run.sh](Tests/run.sh) compile et lance les tests Swift. [Tests/Recovery/main.swift](Tests/Recovery/main.swift) couvre notamment l’exploration, les cinq domaines de référence, les épreuves, les portes, la vitesse selon la pente, les sauts, les chutes, l’inclinaison, les postures, le son, les médailles, le fantôme, les mouvements à 30 et 60 images/s, les séquences de contacts de chaque mode, le déplacement par appui, un joueur simulé à 0,2 s de réaction et l’exposition nord/sud. L’audit européen décode chaque bloc, compare les compteurs, vérifie les altitudes et assemble les parcours.

Lancer aussi les tests du serveur de scores avec `(cd Serveur && python3 -m unittest)`.

La sortie de référence est `Europe 2377 54257 51398 47907 47907 47907`. Dans l’ordre, elle compte les domaines ajoutés, les tronçons, les parcours assemblés, ceux de plus de 35 m, ceux qui passent le contrôle d’altitude au départ et ceux dont le milieu de la liste de points et l’arrivée ont du relief. Ces mesures ne garantissent ni le rendu de chaque image ni la continuité du terrain entre les points contrôlés.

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
| Les Sybelles | `775634f8f5f5b072` | `Edelweiss` | Village, arêtes, soleil, arrivée, 19 portes de géant et 4 sauts |
| Dolomiti Superski | `faf58e1c65fba124` | `Ried` | Longue descente et bosquets vers `-previewProgress 0.67` |
| Zermatt–Cervinia | `fc76f378a2f19efc` | `Hohtälli` | Contraste des versants et des portes à haute altitude |

Les arguments de prévisualisation sont destinés à la configuration Debug. Le nom doit correspondre exactement. À défaut, l’application choisit le plus long parcours du domaine. Vérifier le titre sur la capture. La progression est une fraction de la longueur. La conduite automatique sert aux prises de vue et ne sauvegarde aucun record. Pour essayer les commandes et la difficulté, relancer avec `-previewPlaying NO`.

Autres arguments utiles : `-game.avatar` (`alpine`, `telemark`, `monoski`, `snowboard`), `-game.event` (`free`, `slalom`, `giant`, `superg`, `downhill`), `-game.goal` (`time`, `jumps`), `-previewFall YES` pour viser un piquet, `-previewTrick spin` ou `flip` pour une figure, `-previewLesson YES` avec `-game.lesson NO` pour le tutoriel, `-previewStats YES` pour les mesures SceneKit, `-previewRate 30` pour forcer 30 images/s, `-previewTrace YES` pour enregistrer chaque contact et chaque image dans `Documents/trace.csv` en fin de partie ou à la pause, `-game.controls` (`arrows`, `slide`, `stick`, `tilt`, `lanes`), `-game.training YES` et `-scoresURL http://localhost:8099/skiomigo/scores` pour un serveur local. Le simulateur n’a pas de capteur de mouvement : régler l’inclinaison sur un iPhone.

`-previewLook DEGRÉS` tourne la caméra vers un cap compté depuis le nord, 45 m au-dessus du skieur, pour comparer le décor à une photo. `-previewMap YES` ouvre le plan en 3D.

Pour contrôler le mouvement de profil, passer `-previewSide YES`. Ajouter `-previewGrade YES` pour élargir le cadrage latéral. Comparer les modes `clear`, `evening` et `snow` sur la même section. Sur l’écran interne du Duo utilisé pour les essais, la capture se fait avec `xcrun simctl io "$DEVICE" screenshot --display=1 "$DD/edelweiss.png"`. Sur un simulateur à écran unique, omettre `--display=1`.

### Avant diffusion

- Comparer une piste nord et une piste sud. Tourner la caméra et vérifier que les ombres et la roche restent attachées au relief.
- Vérifier les raccords du ruban damé, les crêtes à distance et les changements de résolution. Rechercher les taches rectangulaires, les arbres sur la piste et les bâtiments flottants.
- Manquer une porte, enfourcher un piquet, puis réussir la même descente. Vérifier les 3 s, la chute, le record et le fantôme.
- Sur un iPhone froid et débranché, faire trois descentes d’Edelweiss en géant par mode. Vérifier les appuis courts, le changement rapide de pouce, le freinage à deux pouces et la température après dix minutes. Les tests automatiques ne jugent ni le confort ni le plaisir.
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
