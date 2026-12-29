# Skiomigo · Le ski appartient à tout le monde

[![Tests](https://github.com/Biohospitalix/Skiomigo/actions/workflows/tests.yml/badge.svg)](https://github.com/Biohospitalix/Skiomigo/actions/workflows/tests.yml)
[![MPL 2.0](https://img.shields.io/badge/code-MPL_2.0-004225)](LICENSE)

**Skiomigo est disponible sur l’App Store.** Suivez vos descentes, retrouvez les pistes et revivez votre journée sur iPhone, iPhone Duo et Apple Watch.

[Télécharger sur l’App Store](https://apps.apple.com/fr/app/skiomigo/id6850863405) · [Découvrir Skiomigo](https://biohospitalix.github.io/Skiomigo/) · [Proposer une idée ou voter](https://github.com/Biohospitalix/Skiomigo/discussions/categories/ideas) · [Signaler un problème](https://github.com/Biohospitalix/Skiomigo/issues/new/choose)

<p><img src="docs/phone-ski.png" width="21%" alt="Départ à Paradiski"> <img src="docs/phone-community.png" width="21%" alt="Communauté"> <img src="docs/inside-mirror.png" width="35%" alt="Suivi sur iPhone Duo"> <img src="docs/watch-ski-fr.png" width="16%" alt="Apple Watch"></p>

## Une appli faite avec les skieurs

Depuis **Communauté**, proposez une traduction, corrigez une webcam ou votez pour une fonctionnalité. Pour aider au développement, consultez le [guide de contribution](CONTRIBUTING.md), la [feuille de route](ROADMAP.md) et les [contributeurs](https://github.com/Biohospitalix/Skiomigo/graphs/contributors).

Le [code est sous MPL 2.0](LICENSE). Le nom, le logo et les illustrations de Skiomigo restent réservés. Les données de pistes sont sous [ODbL](https://opendatacommons.org/licenses/odbl/1-0/), © [contributeurs OpenStreetMap](https://www.openstreetmap.org/copyright) via OpenSkiData.

**Skiomigo est gratuite, sans abonnement et sans pub. Et ça le restera.**

L’application fonctionne sur iPhone, iPhone Duo et Apple Watch. Les sorties restent sur les appareils jumelés. Plans, les webcams et Photos iCloud peuvent utiliser le réseau. La météo facultative transmet à Open-Meteo des dates, une altitude arrondie et des coordonnées à deux décimales. Voir Journal → Réglages → Confidentialité.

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
| `Tests/` | Test du moteur de calcul |

## Mettre à jour les pistes
Télécharger `ski_areas.geojson`, `lifts.geojson` et `runs.geojson` (≈ 290 Mo compressés,
une fois par jour au maximum) depuis https://openskidata.org, compressés en `.gz`, puis :

```bash
python3 Tools/build_pistes.py ~/Downloads/osd --countries FR
```

Pour d'autres pays : `--countries FR,CH,IT,AT,AD,ES`.

## Pendant l'enregistrement

Activité en direct (écran verrouillé, Dynamic Island, Apple Watch), pause après 5 min sans
bouger, arrêt après 1 h 30, ou 15 min à partir de 16 h 30. Délais réglables dans le Journal.

La carte « enneigée » est un habillage du relief, pas l'enneigement réel.

## Tester
```bash
swiftc -o /tmp/enginetest Shared/Models.swift Shared/SkiEngine.swift Shared/Idle.swift Tests/main.swift && /tmp/enginetest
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
