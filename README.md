<picture>
  <source media="(prefers-reduced-motion: reduce)" srcset="docs/images/bandeau-fixe.svg" />
  <img width="100%" alt="Déploiement sécurisé, pas de mise en ligne sans tests de sécurité" src="docs/images/bandeau.svg" />
</picture>

Une API de gestion de livres se met en ligne toute seule sur un serveur. Avant chaque mise en ligne, des tests jouent le rôle d'un attaquant : si un seul échoue, rien n'est publié.

J'ai réalisé ce projet en décembre 2026, pendant ma formation Concepteur Développeur d'Applications. Le code de l'API et sa configuration Docker étaient fournis. J'ai pris en charge **le serveur, le déploiement automatique, les tests de sécurité et leur documentation**.

<p><img width="100%" alt="" src="docs/images/fil.svg" /></p>

## Comment ça marche

```mermaid
flowchart LR
    A["Code envoyé"] --> B["Tests de sécurité"]
    B -->|"tout passe"| C["Mise en ligne sur le serveur"]
    B -->|"un test échoue"| D["Rien n'est publié"]
```

<img width="100%" alt="GitHub Actions : les tests de sécurité réussissent, puis le déploiement se lance" src="docs/captures/pentest-puis-deploiement.png" />

## Ce que les tests essaient

- **Se connecter sans en avoir le droit :** mot de passe faible, injection SQL, essais en rafale
- **Falsifier un jeton de connexion :** jeton absent, modifié ou signé avec un secret faible
- **Dépasser ses droits :** modifier un livre sans être administrateur
- **Envoyer des données piégées :** identifiant invalide, champ manquant, balise de script

En tout, **110 vérifications**. Pour contrôler qu'elles servent vraiment, j'ai retiré exprès une protection sur une branche d'essai : les tests l'ont repérée et ont échoué.

<img width="100%" alt="La protection retirée exprès fait échouer les tests de sécurité" src="docs/captures/pentest-echec-faille.png" />

<p><img width="100%" alt="" src="docs/images/fil.svg" /></p>

## Technologies

| Partie | Outils |
|---|---|
| API | Node.js, Express, TypeScript, TypeORM |
| Données | PostgreSQL |
| Serveur | Linux, Docker, Nginx |
| Automatisation | GitHub Actions |
| Tests de sécurité | Postman, Newman |

## Documentation

- [Prendre en main le serveur](docs/RunBook-vps.md) : accès SSH et sécurité
- [Déployer l'application](docs/RunBook-deploiement.md) : exploiter, dépanner et réinstaller
- [Les tests de sécurité](docs/RunBook-pentest.md) : scénarios d'attaque, faiblesses constatées et limites

<p><img width="100%" alt="" src="docs/images/fil.svg" /></p>

## Lancer en local

    cp .env.example .env        # puis adapte les valeurs
    docker compose up --build

Au démarrage, le container `api` joue les **migrations** puis le **seed** (idempotent), puis démarre l'API.
L'application est exposée sur http://localhost:7700 (via Nginx).

Les données sont conservées dans le volume `pgdata`. Pour repartir de zéro :

    docker compose down -v

## Comptes de test (créés par le seed)

| Email               | Rôle  | Mot de passe                |
| ------------------- | ----- | --------------------------- |
| `admin@example.com` | admin | `SEED_ADMIN_PASSWORD` du `.env` |
| `user@example.com`  | user  | `SEED_USER_PASSWORD` du `.env`  |

## Essayer

    # Connexion -> récupère un jeton JWT
    curl -s -X POST localhost:7700/auth/login -H "Content-Type: application/json" \
      -d '{"email":"user@example.com","password":"<SEED_USER_PASSWORD>"}'

    # Catégories : publiques
    curl -s localhost:7700/categories

    # Livres : jeton obligatoire
    curl -s localhost:7700/books -H "Authorization: Bearer <token>"

## Voir les données

    docker compose exec db psql -U postgres -d app -c "SELECT email, is_admin FROM users;"

Adminer est disponible sur http://localhost:8080 (serveur `db`, utilisateur `postgres`, base `app`).


<p><img width="100%" alt="" src="docs/images/fil.svg" /></p>

## En savoir plus

- [Mon profil GitHub](https://github.com/ChSPN)
- [Mon profil LinkedIn](https://www.linkedin.com/in/charlene-scomparin/)
