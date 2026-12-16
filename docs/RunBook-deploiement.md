# RunBook : déploiement de l'API Books

API REST de la librairie Maison Lefèvre, hébergée sur un VPS. Ce document permet à un autre développeur de l'exploiter, de la dépanner et de la réinstaller.

La préparation du serveur (accès SSH, sécurité) est décrite dans [RunBook-vps.md](RunBook-vps.md), les tests de sécurité dans [RunBook-pentest.md](RunBook-pentest.md). Installation réalisée le 16/12/2026.

> Aucun mot de passe, secret ni contenu du fichier `.env` ne doit figurer dans ce fichier. `<IP>` et `<PORT WEB>` sont à remplacer par les valeurs du serveur.

## En bref

| Question | Réponse |
|---|---|
| Adresse publique | `http://<IP>:<PORT WEB>` |
| Comment déployer ? | Pull Request de `dev` vers `main`, puis fusion ; les tests de sécurité passent d'abord |
| Où est le code en production ? | `/home/deploy/apps/Based-repo-for-deploiement-on-vps` |
| Où sont les secrets ? | `.env` dans ce dossier ; secrets GitHub Actions |
| Qu'est-ce qui tourne ? | conteneurs `db`, `api`, `nginx`, `adminer`, et le Nginx de l'hôte |
| Comment accéder au serveur ? | `ssh wns-server` |

## Sommaire

1. [Architecture](#1-architecture)
2. [Au quotidien](#2-au-quotidien)
3. [En cas de problème](#3-en-cas-de-problème)
4. [Installer depuis zéro](#4-installer-depuis-zéro)
5. [Déploiement automatique](#5-déploiement-automatique)
6. [Tests réalisés](#6-tests-réalisés)
7. [Limites et améliorations](#7-limites-et-améliorations)

Annexes : [questions sur le déploiement](#annexe-a--questions-sur-le-déploiement), [questions sur l'automatisation](#annexe-b--questions-sur-lautomatisation)

## 1. Architecture

```mermaid
flowchart LR
    V["Visiteur"] -->|"HTTP"| H["Nginx de l'hôte<br/>port 80 de la VM"]
    H -->|"127.0.0.1:7700"| N["nginx<br/>(conteneur)"]
    N --> A["api<br/>(Node.js)"]
    A --> D[("db : PostgreSQL<br/>volume pgdata")]
    T["Développeur"] -.->|"tunnel SSH"| AD["adminer<br/>127.0.0.1:8080"]
    AD --> D
```

Seul le Nginx de l'hôte est ouvert sur Internet. Le `nginx` du conteneur filtre les routes (`/auth`, `/books`, `/categories`), limite le débit sur `/auth` et la taille des requêtes.

| Route | Accès |
|---|---|
| `POST /auth/signup`, `POST /auth/login` | tout le monde |
| `GET /categories` | tout le monde |
| `GET /books` | utilisateur connecté |
| `POST`, `PUT`, `DELETE /books` | administrateur |

## 2. Au quotidien

Les commandes se lancent depuis son poste (PowerShell).

### Déployer une nouvelle version

Travailler sur `dev` et pousser, ouvrir une Pull Request vers `main`, attendre que `Pentest` soit vert, puis fusionner. Ensuite, remettre son poste à jour :

```powershell
git fetch
git merge origin/main
```

Suivre le résultat dans l'onglet **Actions** de GitHub : coche = en ligne, croix = échec (voir la [section 3](#3-en-cas-de-problème)).

Pour relancer un déploiement sans rien modifier : **Actions → Déploiement → Run workflow**.

### Voir l'état et les journaux

```powershell
ssh wns-server 'docker compose -p based-repo-for-deploiement-on-vps ps'
```

```powershell
ssh wns-server 'docker compose -p based-repo-for-deploiement-on-vps logs --tail=50 api nginx'
```

### Redémarrer l'API

```powershell
ssh wns-server 'docker compose -p based-repo-for-deploiement-on-vps restart api'
```

### Revenir à la version précédente

Sur `dev`, annuler le commit fautif avec `git revert <identifiant du commit>`, puis déployer comme ci-dessus. L'historique garde la trace de l'erreur et de sa correction. Une migration de base déjà appliquée n'est pas annulée par cette opération.

### Consulter la base

Ouvrir un tunnel SSH, qui reste actif tant que la commande tourne (`Ctrl+C` pour le fermer) :

```powershell
ssh -N -L 8080:127.0.0.1:8080 wns-server
```

Copier le mot de passe de la base sans l'afficher :

```powershell
ssh wns-server 'docker exec based-repo-for-deploiement-on-vps-db-1 printenv POSTGRES_PASSWORD' | Set-Clipboard
```

Ouvrir `http://localhost:8080` : système **PostgreSQL**, serveur `db`, utilisateur `postgres`, base `app`.

## 3. En cas de problème

| Symptôme | Cause probable | Que faire |
|---|---|---|
| `pentest` rouge, `deploy` non lancé | un test de sécurité échoue | voir [RunBook-pentest.md](RunBook-pentest.md) |
| Déploiement rouge pendant la construction | erreur dans le code ou le `Dockerfile` | l'ancienne version reste en ligne ; corriger, ou `git revert` |
| Déploiement rouge : « l'application ne répond pas » | l'application plante au démarrage ; l'ancienne version a été remplacée | lire les journaux de `api`, puis `git revert` |
| « des fichiers ont été modifiés sur le serveur » | fichier édité à la main dans la copie de `deploy` | reporter la modification dans Git, puis la retirer du serveur |
| Erreur de connexion SSH dans Actions | secrets `SSH_*` ou `authorized_keys` | vérifier les sections [5.2](#52-compte-et-clé-réservés-au-déploiement) et [5.3](#53-les-secrets-github) |
| `curl: (22) ... 502` puis « Déploiement réussi. » | l'API finissait de démarrer | rien, c'est normal |
| « 502 Bad Gateway » dans le navigateur, par exemple après un redémarrage du serveur | conteneurs arrêtés : ils ne redémarrent pas tout seuls | **Actions → Déploiement → Run workflow** |
| Page « Welcome to nginx! » | configuration de l'hôte absente | refaire la [section 4.6](#46-ouvrir-lapi-sur-internet) |
| Postman : « Jeton invalide ou expiré » | jeton de plus d'une heure, ou copié en partie | se reconnecter et copier le jeton entier |

La copie du projet dans `/home/ubuntu/apps` date de l'installation et ne sert plus aux déploiements : ne pas y lancer `docker compose up`, qui remettrait en ligne une ancienne version.

## 4. Installer depuis zéro

Les commandes de cette section se tapent sur le serveur, sauf mention « sur son poste ».

### 4.1 État de départ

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

### 4.2 Ajouter 2 Go de swap

Le swap est un espace disque utilisé quand la mémoire vive est pleine : il évite que la construction Docker soit tuée faute de mémoire.

```bash
sudo fallocate -l 2G /swapfile
sudo chmod 600 /swapfile
sudo mkswap /swapfile
sudo swapon /swapfile
echo '/swapfile none swap sw 0 0' | sudo tee -a /etc/fstab   # conservé après redémarrage
free -h                                                      # attendu : Swap: 2.0Gi
```

### 4.3 Installer Docker

```bash
sudo apt install docker.io docker-compose-v2 docker-buildx
sudo usermod -aG docker ubuntu     # Docker sans sudo ; se reconnecter ensuite
docker compose version             # 2.40.3 au moment de l'installation
docker run hello-world             # attendu : « Hello from Docker! »
```

Un membre du groupe `docker` a en pratique les droits administrateur sur le serveur.

### 4.4 Récupérer le code et créer le `.env`

```bash
mkdir -p ~/apps && cd ~/apps
git clone https://github.com/ChSPN/Based-repo-for-deploiement-on-vps.git
cd Based-repo-for-deploiement-on-vps
for k in DB_PASSWORD JWT_SECRET SEED_ADMIN_PASSWORD SEED_USER_PASSWORD; do echo $k=$(openssl rand -hex 32); done > .env
chmod 600 .env
cut -d= -f1 .env    # affiche les noms des réglages, pas les secrets
```

Les secrets sont tirés au hasard et n'existent que sur le serveur. `.env` est ignoré par Git. `DB_PASSWORD` est pris en compte à la création de la base : le changer ensuite dans `.env` ne change pas le mot de passe de la base existante.

### 4.5 Démarrer les conteneurs

```bash
docker compose up -d --build
docker compose ps
docker compose logs api
```

Attendu : les quatre conteneurs sont `Up` ; le journal de `api` indique la création des deux comptes de test, puis « API démarrée ».

### 4.6 Ouvrir l'API sur Internet

Sur le serveur :

```bash
sudo apt install -y nginx
```

La configuration est versionnée dans [`deploy/nginx-hote.conf`](../deploy/nginx-hote.conf). Sur son poste, à la racine du projet :

```powershell
scp deploy/nginx-hote.conf wns-server:/tmp/nginx-hote.conf
ssh -t wns-server 'sudo cp /tmp/nginx-hote.conf /etc/nginx/sites-available/default && sudo nginx -t && sudo systemctl reload nginx'
```

`nginx -t` vérifie la configuration avant le rechargement : en cas d'erreur, rien n'est rechargé.

### 4.7 Vérifier

Sur le serveur :

```bash
curl -i http://127.0.0.1:7700/categories   # 200 : liste des catégories
curl -i http://127.0.0.1:7700/books        # 401 : « Authentification requise »
```

Depuis Internet : `http://<IP>:<PORT WEB>/categories` affiche les catégories.

Avec Postman, après avoir copié le mot de passe du compte de test (sur son poste) :

```powershell
ssh wns-server 'docker exec based-repo-for-deploiement-on-vps-api-1 printenv SEED_USER_PASSWORD' | Set-Clipboard
```

1. `POST /auth/login` avec `{"email": "user@example.com", "password": "..."}` : `200` et un `token`.
2. `GET /books`, onglet Authorization, type Bearer Token avec ce jeton : `200` et la liste des livres.

## 5. Déploiement automatique

```mermaid
flowchart LR
    P["push sur main"] --> G["GitHub Actions<br/>pentest puis deploy"]
    G -->|"SSH, utilisateur deploy"| S["deploy.sh"]
    S --> C{"construction<br/>réussie ?"}
    C -->|"oui"| U["redémarrage<br/>puis vérification"]
    C -->|"non"| K["ancienne version conservée<br/>déploiement rouge"]
```

### 5.1 Le script `deploy.sh`

[`deploy.sh`](../deploy.sh), à la racine du projet :

| Étape | Détail |
|---|---|
| Arrêt à la première erreur | `set -euo pipefail` |
| Fonctionne depuis n'importe quel dossier | il se place d'abord dans son propre dossier |
| Contrôles | `.env` présent, branche `main`, aucun fichier suivi modifié sur le serveur |
| Mise à jour | `git pull --ff-only`, puis le script se relance pour utiliser sa nouvelle version |
| Construction puis démarrage | `docker compose build` avant `up -d` |
| Prise en compte de `default.conf` | le conteneur `nginx` est recréé |
| Vérification | `/categories` doit répondre (30 essais), sinon journaux et code d'erreur |
| Nettoyage | `docker image prune -f` : les volumes, donc la base, ne sont pas touchés |

### 5.2 Compte et clé réservés au déploiement

Sur le serveur, un compte `deploy` sans mot de passe et sans `sudo`, avec sa propre copie du projet et du `.env` :

```bash
sudo adduser --disabled-password --gecos deploy deploy
sudo usermod -aG docker deploy
sudo -iu deploy git clone https://github.com/ChSPN/Based-repo-for-deploiement-on-vps.git apps/Based-repo-for-deploiement-on-vps
sudo install -o deploy -g deploy -m 600 ~ubuntu/apps/Based-repo-for-deploiement-on-vps/.env /home/deploy/apps/Based-repo-for-deploiement-on-vps/.env
```

Sur son poste, une clé dédiée, sans phrase secrète puisqu'aucune personne n'est là pour la saisir :

```powershell
ssh-keygen -t ed25519 -C "github-actions" -N '""' -f $HOME\.ssh\id_ed25519_github
```

Sa partie publique est placée dans `/home/deploy/.ssh/authorized_keys` (droits 600, dossier 700), précédée d'une restriction :

```
restrict,command="bash /home/deploy/apps/Based-repo-for-deploiement-on-vps/deploy.sh" ssh-ed25519 AAAA... github-actions
```

Avec cette clé, le serveur lance toujours `deploy.sh`, quelle que soit la commande demandée ; les tunnels et le terminal interactif sont refusés.

Pour remplacer la clé (perte ou fuite) : en créer une nouvelle, remplacer la ligne dans `authorized_keys`, puis mettre à jour `SSH_PRIVATE_KEY`.

### 5.3 Les secrets GitHub

Dans **Settings → Secrets and variables → Actions** :

| Secret | Contenu |
|---|---|
| `SSH_HOST` | adresse du serveur |
| `SSH_PORT` | port SSH |
| `SSH_USER` | `deploy` |
| `SSH_PRIVATE_KEY` | clé privée dédiée, en entier |
| `SSH_KNOWN_HOSTS` | la ligne `ecdsa` du serveur, lue dans son `known_hosts` |
| `APP_DIR` | `/home/deploy/apps/Based-repo-for-deploiement-on-vps` |

Avec la clé restreinte, le chemin réellement exécuté est celui d'`authorized_keys` : si le projet est déplacé, il faut le corriger à cet endroit aussi.

### 5.4 Le workflow

[`.github/workflows/deploy.yml`](../.github/workflows/deploy.yml) se déclenche sur un `push` sur `main` ou à la demande. Le job `deploy` attend la réussite du job `pentest`. Il vérifie l'empreinte du serveur à partir de `SSH_KNOWN_HOSTS`, utilise `appleboy/ssh-action` à une version figée, et n'autorise qu'un déploiement à la fois (`concurrency`).

## 6. Tests réalisés

| Test | Résultat |
|---|---|
| `/categories` et `/books` sans jeton, depuis le serveur | 200 et 401 |
| `/categories` depuis Internet | 200 |
| Connexion puis `GET /books` avec Postman | 200 et 200 |
| Table `users` dans Adminer | colonne `password_hash` (empreinte Argon2id), pas de mot de passe |
| `deploy.sh` lancé deux fois de suite | même résultat |
| Autre commande demandée avec la clé de GitHub (`ls`) | c'est le déploiement qui se lance |
| Déploiement #1 : ajout du workflow | réussi |
| Déploiement #2 : catégorie « Poésie » et un livre | réussi, visible sur `/categories` |
| Déploiement #3 : `RUN exit 1` dans le `Dockerfile` | échec, l'ancienne version a continué de répondre |
| Déploiement #4 : `git revert` de la panne | réussi |

![Déploiements dans GitHub Actions](captures/github-actions.webp)

Les tests de sécurité et leur validation sont dans [RunBook-pentest.md](RunBook-pentest.md).

## 7. Limites et améliorations

| Limite | Conséquence | Amélioration possible |
|---|---|---|
| Accès en HTTP | mots de passe et jetons circulent en clair : comptes de test uniquement | nom de domaine et certificat HTTPS |
| Pas de politique de redémarrage des conteneurs | après un redémarrage du serveur, le site reste arrêté | `restart: unless-stopped` dans `docker-compose.yml` |
| Seul un échec à la construction préserve l'ancienne version | une version qui plante au démarrage coupe le service | retour arrière automatique dans `deploy.sh` |
| Pas de sauvegarde de la base | un volume supprimé ou abîmé est perdu | `pg_dump` planifié et avant chaque déploiement |
| `deploy` est membre du groupe `docker` | droits équivalents à ceux d'un administrateur ; un code malveillant poussé sur `main` s'exécute sur le serveur | protéger la branche `main`, Docker sans droits administrateur |

## Annexe A : questions sur le déploiement

### Question 1 : pourquoi publier le port 7700 sur `127.0.0.1` et pas sur `0.0.0.0` ?

Avec `127.0.0.1`, seul le serveur lui-même peut atteindre le port 7700 : les visiteurs d'Internet sont obligés de passer par le Nginx du serveur. Avec `0.0.0.0`, toute machine capable de joindre le serveur par le réseau atteindrait l'application directement, en contournant ce Nginx, donc le futur HTTPS et les filtres qu'on y placera.

Sur notre VM, l'hôte redirige depuis Internet les ports que nous connaissons vers le SSH et vers le port web (80) seulement : le risque viendrait surtout des autres machines du réseau interne partagé (`10.10.10.x`). Un pare-feu `ufw` ne suffirait pas à les bloquer, car Docker ouvre ses ports en passant devant lui.

### Question 2 : où sont les données de PostgreSQL, et que fait `docker compose down -v` ?

Les données sont dans le volume Docker `pgdata`, stocké sur le disque du serveur, en dehors du conteneur : elles survivent à sa suppression. `docker compose down` supprime les conteneurs mais garde le volume ; avec `-v`, le volume est supprimé aussi et la base est effacée. Au démarrage suivant, les migrations recréent les tables et le seed recrée les deux comptes de test, les catégories et les livres de départ, mais tout ce qui avait été ajouté ou modifié depuis (nouveaux comptes, nouveaux livres) est perdu.

### Question 3 : au redémarrage de `api`, le seed recrée-t-il les utilisateurs ?

Non. Le seed s'exécute à chaque démarrage, mais il est idempotent : avant de créer un élément, il vérifie qu'il n'existe pas déjà (pour les utilisateurs, `if (await users.existsBy({ email: u.email })) continue;` dans `src/seed.ts`). Conséquences : changer un `SEED_..._PASSWORD` dans `.env` ne change pas le mot de passe d'un compte existant, et un compte ou un livre de départ supprimé revient au redémarrage suivant.

### Question 4 : pourquoi des migrations plutôt que `synchronize: true` en production ?

`synchronize: true` modifie la base automatiquement pour la faire ressembler au code, sans relecture : renommer ou retirer un champ peut supprimer une colonne et ses données. Une migration est un fichier écrit, relu et versionné qui décrit chaque changement ; elle s'applique une seule fois, dans l'ordre, de la même façon sur tous les environnements, et peut prévoir un retour arrière. Ici, `src/data-source.ts` met `synchronize: false` et `migrationsRun: true` : les migrations en attente sont jouées au démarrage.

### Question 5 : pourquoi `.env` n'est-il pas dans Git, et comment l'application le reçoit-elle ?

Il contient des secrets (mot de passe de la base, clé de signature des jetons, mots de passe des comptes). Un dépôt, surtout public, les exposerait, et l'historique Git les garderait même après suppression du fichier. Il est donc listé dans `.gitignore`, et chaque environnement a le sien. Docker Compose lit `.env` au lancement, remplace les `${...}` de `docker-compose.yml` et transmet les valeurs aux conteneurs sous forme de variables d'environnement, que l'application lit avec `process.env`.

## Annexe B : questions sur l'automatisation

**À quoi servent `chmod` et `+x` ?** `chmod` règle les droits d'un fichier ; `+x` ajoute le droit de l'exécuter. Ce droit est enregistré dans Git (`git update-index --chmod=+x deploy.sh`).

**Pourquoi une version figée de l'action ?** Avec `@master`, le code exécuté peut changer à tout moment sans relecture, alors qu'il reçoit la clé SSH. Une version figée reste celle qu'on a choisie ; un identifiant de commit serait encore plus sûr, car une étiquette peut être déplacée.

**Que se passe-t-il si le `git pull` modifie `deploy.sh` ?** Le script en cours pourrait exécuter un mélange d'ancien et de nouveau. Tout est donc dans une fonction, lue en entier avant de s'exécuter, et le script se relance après la mise à jour.

**Pourquoi ne pas faire `docker compose down -v` à chaque déploiement ?** `-v` supprime le volume, donc la base de données (voir la question 2 de l'annexe A).
