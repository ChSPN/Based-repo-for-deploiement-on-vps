# RunBook synthétique : prise en main du VPS

Pour qu'un autre développeur reprenne le serveur. Réalisé le 16/12/2026. Aucun mot de passe ni clé privée dans ce fichier. La suite est dans le [RunBook de déploiement](RunBook-deploiement.md).

## En bref

| Élément | Valeur |
|---|---|
| Système | Ubuntu 24.04.5 LTS |
| Connexion | `ssh -p <PORT> ubuntu@<IP>` (`<IP>` et `<PORT>` fournis par l'équipe de formation) |
| Authentification | clé SSH uniquement, mot de passe refusé |
| Comptes | `ubuntu` (administration), `deploy` (déploiement automatique) |
| Protection | fail2ban : 5 échecs en 10 minutes, blocage d'une heure |

**Règles :** le serveur physique est partagé, ne modifier que sa propre VM. Ne pas changer le port SSH : l'accès serait perdu.

## Ce qui a été fait

Commandes à taper sur le serveur, dans cet ordre.

| Étape | Commande | Vérification |
|---|---|---|
| Remplacer le mot de passe fourni | `passwd` | `password updated successfully` |
| Mettre à jour puis redémarrer | `sudo apt update && sudo apt upgrade`, puis `sudo reboot` | `uname -r` : 6.8.0-155 |
| Installer la clé publique | voir ci-dessous | connexion avec la phrase secrète de la clé |
| Refuser les mots de passe | voir ci-dessous | `Permission denied (publickey)` sans clé |
| Installer fail2ban | voir ci-dessous | `sudo fail2ban-client status sshd` |

### Clé SSH

Sur son poste : `ssh-keygen -t ed25519` (avec une phrase secrète). Puis, sur le serveur, ajouter le contenu du fichier `.pub` :

```bash
mkdir -p ~/.ssh && chmod 700 ~/.ssh
echo '<clé publique>' >> ~/.ssh/authorized_keys
chmod 600 ~/.ssh/authorized_keys
```

Raccourci sur son poste, dans `~/.ssh/config`, pour se connecter avec `ssh wns-server` :

```
Host wns-server
  HostName <IP>
  User ubuntu
  Port <PORT>
  IdentityFile ~/.ssh/id_ed25519
```

### Refuser les mots de passe

Vérifier d'abord que la clé fonctionne, et garder une session ouverte.

```bash
echo 'PasswordAuthentication no' | sudo tee /etc/ssh/sshd_config.d/00-cle-uniquement.conf
sudo sshd -t && sudo systemctl restart ssh
sudo sshd -T | grep -i passwordauthentication    # attendu : passwordauthentication no
```

Test depuis son poste : `ssh -o PubkeyAuthentication=no wns-server` doit être refusé.

### fail2ban

```bash
sudo apt install fail2ban
printf '[sshd]\nenabled = true\nmaxretry = 5\nfindtime = 10m\nbantime = 1h\n' | sudo tee /etc/fail2ban/jail.local
sudo systemctl restart fail2ban
```

Les journaux montrent bien l'adresse du visiteur et non celle de l'hôte : le blocage ne touche pas les autres élèves.

## Reprendre le serveur

- **Ajouter un développeur :** il crée sa propre clé, et une personne ayant déjà accès ajoute sa clé publique à `authorized_keys`. Une clé privée ne se partage jamais.
- **Adresse bloquée par fail2ban :** `sudo fail2ban-client set sshd unbanip <adresse>`, depuis une autre adresse, ou attendre une heure.
- **Revenir aux mots de passe :** supprimer `/etc/ssh/sshd_config.d/00-cle-uniquement.conf`, puis redémarrer `ssh`.
- **Non traité :** pare-feu `ufw` et interdiction de la connexion `root`.
