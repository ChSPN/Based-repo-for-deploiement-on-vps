# RunBook : prise en main du VPS

Mode d'emploi pour qu'un autre développeur puisse reprendre le serveur.
Aucun mot de passe ni aucune clé privée ne doit figurer dans ce fichier.

## Règles à respecter

- Le serveur physique est partagé avec la promo : ne modifier que sa propre VM.
- Ne pas changer le port SSH : l'hôte redirige un port public vers la VM, le changer couperait l'accès.

## Accès

- Utilisateur : `ubuntu`
- Adresse (`<IP>`) et port (`<PORT>`) : fournis par la formatrice.

## 1. Première connexion (16/12/2026)

```bash
ssh -p <PORT> ubuntu@<IP>
```

1. À la première visite, répondre `yes` pour enregistrer l'empreinte du serveur.
2. Saisir le mot de passe (rien ne s'affiche pendant la frappe).
3. L'invite devient `ubuntu@vm-14:~$` : on travaille alors sur le serveur. `exit` pour en sortir.

État constaté à l'arrivée : 13 mises à jour disponibles et un redémarrage demandé.

## 2. Changement du mot de passe (16/12/2026)

Le mot de passe fourni au départ figurait dans un document partagé : il a été remplacé.

```bash
passwd
```

Résultat attendu : `passwd: password updated successfully`. Le nouveau mot de passe est conservé dans un gestionnaire de mots de passe, jamais dans ce dépôt.

## 3. Mise à jour du système (16/12/2026)

```bash
sudo apt update     # actualise la liste des paquets
sudo apt upgrade    # installe les nouvelles versions
```

Un nouveau noyau Linux est installé (6.8.0-155, contre 6.8.0-147 en cours d'exécution) : un redémarrage de la VM est nécessaire pour l'utiliser.

```bash
sudo reboot         # redémarre uniquement la VM ; la session SSH se ferme
```

Attendre environ une minute, se reconnecter, puis vérifier la version avec `uname -r`.

Résultat après redémarrage : Ubuntu 24.04.5 LTS, noyau 6.8.0-155-generic, 0 mise à jour en attente.

## 4. Création de la paire de clés SSH (16/12/2026)

À lancer **sur son propre poste**, pas sur le serveur :

```powershell
ssh-keygen -t ed25519 -C "<étiquette>"
```

- Accepter l'emplacement par défaut (`~/.ssh/id_ed25519`), sans jamais écraser une clé existante.
- Choisir une phrase secrète et la conserver dans un gestionnaire de mots de passe.
- Deux fichiers sont créés : `id_ed25519` (clé privée, à ne jamais partager ni versionner) et `id_ed25519.pub` (clé publique, à copier sur le serveur).

## 5. Installation de la clé publique sur le serveur (16/12/2026)

Sur le serveur (`ubuntu@vm-14:~$`), en remplaçant `<clé publique>` par le contenu du fichier `.pub` :

```bash
mkdir -p ~/.ssh && chmod 700 ~/.ssh
echo '<clé publique>' >> ~/.ssh/authorized_keys   # >> ajoute, sans écraser les clés déjà présentes
chmod 600 ~/.ssh/authorized_keys
```

Des droits trop ouverts font que SSH ignore la clé.

Test depuis son poste (`ssh -p <PORT> ubuntu@<IP>`) : la phrase secrète de la clé est demandée, et non plus le mot de passe du serveur. **Test réussi.**

Pour un nouveau développeur : il crée sa propre paire de clés et une personne ayant déjà accès ajoute sa clé publique à `authorized_keys`. On ne partage jamais une clé privée.

## 6. Raccourci de connexion (16/12/2026)

Sur son poste, dans le fichier `~/.ssh/config` :

```
Host wns-server
  HostName <IP>
  User ubuntu
  Port <PORT>
  IdentityFile ~/.ssh/id_ed25519
```

La connexion se fait ensuite avec `ssh wns-server`. **Testé.** Si la saisie de la phrase secrète tarde trop, le serveur ferme la connexion : relancer la commande.

## 7. Connexion par mot de passe désactivée (16/12/2026)

Garder une session ouverte pendant toute la manipulation.

```bash
echo 'PasswordAuthentication no' | sudo tee /etc/ssh/sshd_config.d/00-cle-uniquement.conf
sudo sshd -T | grep -i passwordauthentication   # attendu : passwordauthentication no
sudo sshd -t                                     # vérifie la configuration, n'affiche rien si tout va bien
sudo systemctl restart ssh
```

Tests depuis un second terminal, tous deux **réussis** :

- `ssh wns-server` : connexion acceptée avec la clé ;
- `ssh -o PubkeyAuthentication=no wns-server` : `Permission denied (publickey).`

Retour arrière : supprimer `/etc/ssh/sshd_config.d/00-cle-uniquement.conf`, puis redémarrer `ssh`.

## 8. Protection contre les essais répétés : fail2ban (16/12/2026)

```bash
sudo apt install fail2ban
printf '[sshd]\nenabled = true\nmaxretry = 5\nfindtime = 10m\nbantime = 1h\n' | sudo tee /etc/fail2ban/jail.local
sudo systemctl restart fail2ban
sudo fail2ban-client status sshd        # attendu : la prison sshd est listée avec ses compteurs
```

Règle : 5 échecs en 10 minutes entraînent un blocage d'une heure.

Vérification faite dans `/var/log/auth.log` : les connexions montrent l'adresse publique du visiteur, ni celle de l'hôte ni une adresse interne `10.10.10.x`. fail2ban ne risque donc pas de bloquer l'hôte partagé.

Débloquer une adresse : `sudo fail2ban-client set sshd unbanip <adresse>`. Une adresse bloquée ne peut plus se connecter en SSH : la commande se lance depuis une autre adresse, ou on attend la fin du blocage.

## En bref pour reprendre le serveur

| Élément | État |
|---|---|
| Système | Ubuntu 24.04.5 LTS, à jour au 16/12/2026 |
| Connexion SSH | par clé uniquement, port inchangé côté VM |
| fail2ban | actif sur `sshd` |
| Pare-feu `ufw`, interdiction de la connexion `root` | non traités pendant cette phase (options du guide) |
| Application | pas encore déployée (phase 2) |
