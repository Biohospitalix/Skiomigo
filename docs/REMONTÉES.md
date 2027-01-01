# Fiches des remontées de Skiomigo

Les fiches fonctionnent hors ligne. Les liens externes s’ouvrent à la demande. Les cartes de fond peuvent dépendre du réseau.

## Sources et mise à jour

- Tracés et estimations des altitudes aux extrémités d’après OpenSkiData / OpenSkiMap.org, © contributeurs OpenStreetMap (ODbL), Skimap.org, Who’s On First, © Mapterhorn.
- Registre [CAIRN du STRMTG](https://www.strmtg.developpement-durable.gouv.fr/base-de-donnees-cairn-a398.html), [extraction au 1er août 2026](https://www.strmtg.developpement-durable.gouv.fr/IMG/xlsx/site_extract_cairn_appareils-2026-08-01.xlsx), Licence Ouverte 2.0. Les débits et vitesses sont des valeurs autorisées. La date de pose ne donne pas nécessairement la date d’ouverture.
- [Bartholet](https://www.bartholet.swiss/fr/reference/telesiege-6-places-gaston-express-au-corbier-france/) pour le Gaston Express. Le registre prévaut pour les mesures comparables.
- [Remontées-Mécaniques.net](https://www.remontees-mecaniques.net/) pour les liens externes. Le fichier Tools/lift-links.json ne contient que des références CAIRN et des chemins de liens. Les textes, photos et tableaux restent chez leurs auteurs.

Après génération des plans français et européens, mettre dans le même dossier CACHE le fichier lifts.geojson.gz et le classeur du STRMTG nommé cairn-2026.xlsx. Utiliser Python 3 avec openpyxl puis lancer depuis la racine du dépôt

```sh
python3 Tools/build_lift_facts.py CACHE
swiftc Shared/OutingTrack.swift Shared/OutingReplay.swift Skiomigo/PisteStore.swift Skiomigo/LiftFacts.swift Tests/Lifts/main.swift -o /tmp/test-skiomigo-lifts
/tmp/test-skiomigo-lifts
```

La génération se déroule hors ligne. Pour changer de millésime, vérifier les colonnes du registre, actualiser la date dans l’interface, le script et les tests, puis contrôler les remplacements d’appareils.

## Contrôle des rapprochements

Le numéro CAIRN est confronté au type et au nom ou à la géométrie. En cas d’absence ou d’erreur, une recherche secondaire compare le nom normalisé, la station déjà identifiée sur le plan, le type et la longueur. Quelques petites stations font l’objet de correspondances explicites par identifiant OpenStreetMap. Les altitudes de gare sont écartées si elles s’écartent de plus de 65 m des extrémités cartographiées. Une remontée à plusieurs tronçons peut partager sa référence entre plusieurs tracés.

Pour actualiser un lien, vérifier la station, le type, le nom, le constructeur et si possible le nombre de places. Dans Tools/lift-links.json, reporter sous la référence à six caractères le segment compris entre « reportage- » et « .html » dans report, et entre « station- » et « .html » dans stationLink. En cas de doute, garder seulement la station. Le champ related renvoie à un autre appareil du même nom sur le même site. Il ne prouve ni filiation ni remplacement. Plusieurs numéros peuvent partager un reportage sur des appareils jumelés.
