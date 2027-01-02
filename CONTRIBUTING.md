# Participer à Skiomigo

Une faute dans votre langue, une webcam hors service ou une idée après une journée de ski ? [Ouvrez un signalement](https://github.com/Biohospitalix/Skiomigo/issues/new/choose) ou [discutez et votez](https://github.com/Biohospitalix/Skiomigo/discussions/categories/ideas). Vous pouvez écrire en français, anglais, allemand, italien ou néerlandais.

Les publications sont publiques. Utilisez des exemples fictifs. Retirez les métadonnées des captures et gardez vos coordonnées, fichiers GPX et données Santé privés. Pour un problème confidentiel, écrivez à contact@kilomigo.com. Restez courtois et critiquez les propositions avec des exemples concrets.

## Développer

1. Créez un fork et une branche pour une seule modification. Ouvrez le projet dans Xcode avec les SDK iOS et watchOS adaptés. Le simulateur utilise les identifiants de démonstration.
2. Sur appareil, créez le fichier ignoré `Config/Local.xcconfig` avec `SKI_TEAM = VOTRE_EQUIPE` et `SKI_BUNDLE = org.example.votreidentifiant` sur deux lignes séparées. Activez les capacités nécessaires dans votre équipe.
3. Modifiez le projet via `Tools/generate_project.py` et les traductions via `Tools/translations.py`. Relancez les scripts modifiés avec Python 3. Pour afficher l’onglet en simulation, utilisez `-demo YES -tab community`.
4. Exécutez `bash Tests/run.sh` et `python3 Tests/languages.py --catalogs`. Vérifiez les écrans touchés sur petit et grand formats, en mode sombre et avec du texte agrandi.
5. Ouvrez une pull request en décrivant les tests effectués. Le responsable du projet relit les changements et gère seul la signature et les publications Apple.

Les contributions sont soumises à la [licence du dépôt](LICENSE). Vous gardez vos droits. Avant toute intégration de code tiers, le responsable du projet doit obtenir un accord écrit distinct couvrant son exploitation commerciale dans Skiomigo, sa modification, sa distribution, la sous-licence et la transmission de ces droits à un éventuel acquéreur. Une pull request seule ne vaut pas accord commercial.

Pour les données cartographiques, indiquez une source publiquement réutilisable et sa licence. Ne copiez pas de plans propriétaires.
