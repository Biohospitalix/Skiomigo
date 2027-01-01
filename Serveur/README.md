# Top 10 du jeu Skiomigo

Petit service HTTP qui garde les dix meilleurs scores de chaque piste. Python standard et SQLite, aucune dépendance. Déployé sur le VPS Kilomigo le 1er janvier 2027. La build 2.0 (20) active le Top 10 sur les pistes du catalogue.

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

## Exploitation sur le VPS

Répertoire de déploiement en service `/opt/personal-apps/releases/skiomigo-scores-20270101-v3`, image `skiomigo-scores:3`, qui accepte les clés `.v2.` à `.v5.`. Le service met environ 5 s à répondre après un démarrage. Pour revenir à la précédente, qui refuse `.v5.`, lancer `sudo docker compose up -d` dans `/opt/personal-apps/releases/skiomigo-scores-20270101-v2` : la base est commune. Le projet Compose `personal-apps-skiomigo-scores` utilise le réseau externe `personal-apps-gateway_default` et le volume persistant `personal-apps-skiomigo-scores_scores`. Aucun port publié sur l’hôte. L’image tourne sous UID 10001, avec 128 Mio, 0,5 CPU et 64 processus au maximum.

Dans le bloc `kilomigo.com` de la passerelle, avant le proxy général, seule cette route est ajoutée.

```caddyfile
reverse_proxy /skiomigo/scores skiomigo-scores:8099
```

La configuration précédente se trouve dans `/opt/personal-apps/bootstrap/Caddyfile.before-skiomigo-20270101-113612`. Pour revenir en arrière, retirer uniquement cette route de la configuration courante, valider le Caddyfile, puis redémarrer la passerelle et contrôler les deux sites. La version installée de Caddy ignore SIGUSR1 et son API d’administration est désactivée. Arrêter ensuite le service avec `sudo docker compose stop scores` dans le répertoire de déploiement. Conserver le volume.

### Vérifications sans publication de score

```bash
sudo docker compose ps
sudo docker compose exec -T scores wget -qO- http://127.0.0.1:8099/healthz
curl -fsS 'https://kilomigo.com/skiomigo/scores?run=giant.v5.1234&board=time'
curl -fsS 'https://kilomigo.com/skiomigo/scores?run=giant.v5.1234&board=jumps'
sudo systemctl list-timers skiomigo-scores-backup.timer
```

### Sauvegardes

Le minuteur [systemd](ops/skiomigo-scores-backup.timer) déclenche [le service](ops/skiomigo-scores-backup.service) à 02 h 35 UTC. Le [script](ops/backup.py) installé dans `/usr/local/lib/skiomigo-scores/` utilise la sauvegarde native SQLite par pages, vérifie l’intégrité et le schéma, puis remplace atomiquement le fichier du jour. Conservation locale de sept jours dans `/var/backups/skiomigo-scores/`, sans réplication hors VPS. Test initial de restauration sur une copie isolée de la base vide. Pour vérifier une sauvegarde, en ouvrir une copie temporaire et contrôler `PRAGMA integrity_check` et la table `scores`. Ne pas écraser la base active.

### Suivi de la bêta

Vérifier les mentions de confidentialité de Kilomigo et de Skiomigo ainsi que les déclarations de collecte. Le bouton et la notice sont actifs en Release dans `SkiGameView.swift` et `Support.swift` depuis la build 20. Vérifier sur TestFlight que les sorties GPS personnelles restent exclues.

## Modérer

Le filtre de mots est simple et se contourne. Pour retirer toutes les lignes d’un pseudo :

```bash
docker compose exec scores python3 /app/scores.py --remove PSEUDO
```

## Limites

Le serveur refuse les formats inconnus, les temps impossibles et les points absurdes. Il ne rejoue pas la descente : une personne motivée peut envoyer un faux score plausible. C’est un tableau amical. Un pseudo n’est pas réservé, deux joueurs peuvent prendre le même.
