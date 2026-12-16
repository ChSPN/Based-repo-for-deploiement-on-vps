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
