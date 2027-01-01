# Top 10 du jeu Skiomigo

Petit service HTTP qui garde les dix meilleurs scores de chaque piste. Python standard et SQLite, aucune dépendance. **Il n’est pas encore déployé.**

## Ce qu’il enregistre

Pour chaque ligne : empreinte de la piste et épreuve, type de tableau, pseudo, discipline, score. Au-delà de dix lignes par tableau, les moins bonnes sont effacées.

L’adresse IP sert uniquement à limiter les envois (12 par minute). Elle reste en mémoire vive et disparaît au premier envoi reçu après une minute, ou au redémarrage. Le service n’écrit aucun journal d’accès. Vérifier aussi les journaux du proxy.

## Interface

- `GET /skiomigo/scores?run=giant.v2.<empreinte>&board=time` renvoie `{"scores":[…]}`. `board` vaut `time` (millisecondes) ou `jumps` (points).
- `POST /skiomigo/scores` reçoit `run`, `board`, `nickname`, `style`, `value` et `length`, puis renvoie le rang et le tableau.
- `GET /healthz` sert à la surveillance interne.

## Essayer en local

```bash
cd Serveur && python3 -m unittest
```

```bash
SCORES_DB=/tmp/scores.sqlite PORT=8099 python3 Serveur/scores.py
```

Lancer ensuite l’app en Debug avec `-scoresURL http://localhost:8099/skiomigo/scores`.

## Mettre en service

À faire après sauvegarde de la configuration du proxy, et sans modifier les autres services.

1. Copier ce dossier sur le serveur, puis construire l’image avec `docker build -t skiomigo-scores:1 .`
2. Vérifier que le réseau externe indiqué dans `compose.yaml` existe, puis lancer `docker compose up -d`. Aucun port n’est publié sur l’hôte.
3. Dans le site kilomigo.com de Caddy, ajouter la route avant la règle générale, valider la configuration, puis recharger.

```
handle /skiomigo/* {
    reverse_proxy skiomigo-scores:8099
}
```

4. Vérifier que le site répond comme avant, puis tester un `GET` sur une piste.
5. Ajouter le volume `scores` aux sauvegardes.

Avant de diffuser l’app, compléter les pages de confidentialité publiées (`Publication/` et `docs/`) et la fiche App Store. Le site kilomigo.com annonce aujourd’hui ne contenir aucun service de données : mettre à jour cette règle et son test.

## Modérer

Le filtre de mots est simple et se contourne. Pour retirer toutes les lignes d’un pseudo :

```bash
docker compose exec scores python3 /app/scores.py --remove PSEUDO
```

## Limites

Le serveur refuse les formats inconnus, les temps impossibles et les points absurdes. Il ne rejoue pas la descente : une personne motivée peut envoyer un faux score plausible. C’est un tableau amical. Un pseudo n’est pas réservé, deux joueurs peuvent prendre le même.
