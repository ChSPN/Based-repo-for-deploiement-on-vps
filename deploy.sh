#!/usr/bin/env bash
# Déploiement de l'API sur le VPS : mise à jour du code, reconstruction, vérification.
# S'arrête à la première erreur, sur une variable non définie ou sur un échec dans un tube (|).
set -euo pipefail

# Tout est dans main() : bash lit la fonction en entier avant de l'exécuter.
main() {
  # Se placer dans le dossier du script, quel que soit l'endroit d'où on le lance
  cd "$(dirname "$(readlink -f "$0")")"

  if [ ! -f .env ]; then
    echo "ERREUR : fichier .env absent dans $(pwd)." >&2
    exit 1
  fi

  # 1. Mettre le code à jour, puis relancer la nouvelle version de ce script
  if [ "${CODE_A_JOUR:-non}" = "non" ]; then
    if [ "$(git branch --show-current)" != "main" ]; then
      echo "ERREUR : le dépôt n'est pas sur la branche main." >&2
      exit 1
    fi
    # Ne rien écraser en silence
    if [ -n "$(git status --porcelain --untracked-files=no)" ]; then
      echo "ERREUR : des fichiers ont été modifiés sur le serveur :" >&2
      git status --short --untracked-files=no >&2
      exit 1
    fi
    git pull --ff-only origin main
    CODE_A_JOUR=oui exec bash ./deploy.sh
  fi

  # 2. Construire d'abord : si la construction échoue, l'ancienne version continue de tourner
  docker compose build
  docker compose up -d

  # 3. default.conf est monté en volume : recréer Nginx pour qu'il relise le fichier
  docker compose up -d --no-deps --force-recreate nginx

  # 4. Vérifier que l'application répond (30 essais, toutes les 2 secondes)
  for essai in $(seq 1 30); do
    if curl -fsS -o /dev/null http://127.0.0.1:7700/categories; then
      # Images orphelines uniquement : les volumes, donc la base, ne sont pas touchés
      docker image prune -f
      echo "Déploiement réussi."
      return 0
    fi
    sleep 2
  done

  echo "ERREUR : l'application ne répond pas. État et journaux :" >&2
  docker compose ps >&2
  docker compose logs --tail=50 api nginx >&2
  exit 1
}

main "$@"
exit
