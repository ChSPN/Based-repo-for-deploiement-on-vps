# RunBook : déploiement de l'API sur le VPS

Aucun mot de passe, secret ni contenu du fichier `.env` ne doit figurer dans ce fichier.
La préparation du serveur (accès, sécurité) est décrite dans [RunBook-vps.md](RunBook-vps.md).

## 1. État du serveur avant le déploiement (16/12/2026)

```bash
docker --version && docker compose version
git --version
free -h
nginx -v
sudo ss -tlnp
```

| Élément | Constat |
|---|---|
| Docker et Compose | absents |
| Git | 2.43.0 |
| Mémoire | 1,9 Gio, aucun swap |
| Nginx sur l'hôte | absent |
| Ports ouverts vers l'extérieur | SSH uniquement |

## 2. Ajout de 2 Go de swap (16/12/2026)

Le swap est un espace disque utilisé quand la mémoire vive est pleine : il évite que la construction Docker soit tuée faute de mémoire.

```bash
sudo fallocate -l 2G /swapfile
sudo chmod 600 /swapfile
sudo mkswap /swapfile
sudo swapon /swapfile
echo '/swapfile none swap sw 0 0' | sudo tee -a /etc/fstab   # conservé après redémarrage
free -h
```

Résultat : `Swap: 2.0Gi`.

## 3. Installation de Docker (16/12/2026)

Paquets fournis par Ubuntu :

```bash
sudo apt install docker.io docker-compose-v2 docker-buildx
sudo usermod -aG docker ubuntu     # Docker sans sudo ; se reconnecter ensuite
docker compose version             # 2.40.3
docker run hello-world             # attendu : « Hello from Docker! »
```

Attention : un membre du groupe `docker` a en pratique les droits administrateur sur le serveur.

## 4. Récupération du code et fichier `.env` (16/12/2026)

Sur le serveur :

```bash
mkdir -p ~/apps && cd ~/apps
git clone https://github.com/ChSPN/Based-repo-for-deploiement-on-vps.git
cd Based-repo-for-deploiement-on-vps
for k in DB_PASSWORD JWT_SECRET SEED_ADMIN_PASSWORD SEED_USER_PASSWORD; do echo $k=$(openssl rand -hex 32); done > .env
chmod 600 .env
cut -d= -f1 .env    # affiche les noms des réglages, pas les secrets
```

Les secrets sont tirés au hasard et n'existent que dans `.env`, sur le serveur. Ce fichier est ignoré par Git (`.gitignore`). `DB_PASSWORD` est pris en compte à la création de la base : le changer ensuite dans `.env` ne change pas le mot de passe de la base existante.

## 5. Démarrage des conteneurs (16/12/2026)

Depuis le dossier du projet, sur le serveur :

```bash
docker compose up -d --build
docker compose ps
docker compose logs api
```

Résultat : les quatre conteneurs `db`, `api`, `nginx` et `adminer` sont `Up` ; le journal de `api` indique la création des deux comptes de test, puis « API démarrée ».

`nginx` écoute sur `127.0.0.1:7700` et `adminer` sur `127.0.0.1:8080` : ni l'un ni l'autre n'est accessible depuis Internet.

## 6. Tests depuis le serveur (16/12/2026)

```bash
curl -i http://127.0.0.1:7700/categories   # 200 : liste des quatre catégories (route publique)
curl -i http://127.0.0.1:7700/books        # 401 : « Authentification requise »
```

Les deux résultats sont conformes.

## 7. Nginx de l'hôte : ouvrir l'API sur Internet (16/12/2026)

```bash
sudo apt install -y nginx
```

La page « Welcome to nginx! » à l'adresse publique confirme que le port public mène au port 80 de la VM.

La configuration est versionnée dans [`deploy/nginx-hote.conf`](../deploy/nginx-hote.conf). Depuis son poste, à la racine du projet :

```powershell
scp deploy/nginx-hote.conf wns-server:/tmp/nginx-hote.conf
ssh -t wns-server 'sudo cp /tmp/nginx-hote.conf /etc/nginx/sites-available/default && sudo nginx -t && sudo systemctl reload nginx'
```

`nginx -t` vérifie la configuration avant le rechargement : en cas d'erreur, rien n'est rechargé.

Test depuis Internet : `http://<IP>:<PORT WEB>/categories` affiche les quatre catégories. **Réussi.**

Limite actuelle : l'accès est en `http`, sans chiffrement. N'utiliser que les comptes de test tant que le HTTPS n'est pas en place.

## 8. Test de connexion avec Postman (16/12/2026)

Le mot de passe du compte de test se copie depuis son poste, sans s'afficher :

```powershell
ssh wns-server 'grep ^SEED_USER_PASSWORD= apps/Based-repo-for-deploiement-on-vps/.env | cut -d= -f2' | Set-Clipboard
```

1. `POST /auth/login` avec `{"email": "user@example.com", "password": "..."}` : `200` et un `token`.
2. `GET /books`, onglet Authorization, type Bearer Token avec ce jeton : `200` et la liste des livres.

Le jeton expire au bout d'une heure. Une erreur « Jeton invalide ou expiré » peut aussi venir d'un jeton copié en partie.

## 9. Consulter la base avec Adminer (16/12/2026)

Adminer n'écoute que sur le serveur. On y accède par un tunnel SSH ouvert depuis son poste, qui reste actif tant que la commande tourne (`Ctrl+C` pour le fermer) :

```powershell
ssh -N -L 8080:127.0.0.1:8080 wns-server
```

Ouvrir `http://localhost:8080` : système **PostgreSQL**, serveur `db`, utilisateur `postgres`, base `app`, mot de passe `DB_PASSWORD` du `.env`.

Constat : la table `users` ne contient pas les mots de passe mais leur empreinte (`password_hash`, Argon2id).

## 10. Questions de compréhension

### 1. Pourquoi publier le port 7700 sur `127.0.0.1` et pas sur `0.0.0.0` ?

Avec `127.0.0.1`, seul le serveur lui-même peut atteindre le port 7700 : les visiteurs d'Internet sont obligés de passer par le Nginx du serveur. Avec `0.0.0.0`, toute machine capable de joindre le serveur par le réseau atteindrait l'application directement, en contournant ce Nginx, donc le futur HTTPS et les filtres qu'on y placera.

Sur notre VM, l'hôte redirige depuis Internet les ports que nous connaissons vers le SSH et vers le port web (80) seulement : le risque viendrait surtout des autres machines du réseau interne partagé (`10.10.10.x`). Un pare-feu `ufw` ne suffirait pas à les bloquer, car Docker ouvre ses ports en passant devant lui.

### 2. Où sont les données de PostgreSQL, et que fait `docker compose down -v` ?

Les données sont dans le volume Docker `pgdata`, stocké sur le disque du serveur, en dehors du conteneur : elles survivent à sa suppression. `docker compose down` supprime les conteneurs mais garde le volume ; avec `-v`, le volume est supprimé aussi et la base est effacée. Au démarrage suivant, les migrations recréent les tables et le seed recrée les deux comptes de test, les catégories et les livres de départ, mais tout ce qui avait été ajouté ou modifié depuis (nouveaux comptes, nouveaux livres) est perdu.

### 3. Au redémarrage de `api`, le seed recrée-t-il les utilisateurs ?

Non. Le seed s'exécute à chaque démarrage, mais il est idempotent : avant de créer un élément, il vérifie qu'il n'existe pas déjà (pour les utilisateurs, `if (await users.existsBy({ email: u.email })) continue;` dans `src/seed.ts`). Conséquences : changer un `SEED_..._PASSWORD` dans `.env` ne change pas le mot de passe d'un compte existant, et un compte ou un livre de départ supprimé revient au redémarrage suivant.

### 4. Pourquoi des migrations plutôt que `synchronize: true` en production ?

`synchronize: true` modifie la base automatiquement pour la faire ressembler au code, sans relecture : renommer ou retirer un champ peut supprimer une colonne et ses données. Une migration est un fichier écrit, relu et versionné qui décrit chaque changement ; elle s'applique une seule fois, dans l'ordre, de la même façon sur tous les environnements, et peut prévoir un retour arrière. Ici, `src/data-source.ts` met `synchronize: false` et `migrationsRun: true` : les migrations en attente sont jouées au démarrage.

### 5. Pourquoi `.env` n'est-il pas dans Git, et comment l'application le reçoit-elle ?

Il contient des secrets (mot de passe de la base, clé de signature des jetons, mots de passe des comptes). Un dépôt, surtout public, les exposerait, et l'historique Git les garderait même après suppression du fichier. Il est donc listé dans `.gitignore`, et chaque environnement a le sien. Docker Compose lit `.env` au lancement, remplace les `${...}` de `docker-compose.yml` et transmet les valeurs aux conteneurs sous forme de variables d'environnement, que l'application lit avec `process.env`.
