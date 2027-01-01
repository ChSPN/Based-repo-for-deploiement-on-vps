# RunBook : passer l'API en HTTPS

> **État au 01/01/2027 : préparé, pas encore appliqué ni testé.** L'API répond toujours en HTTP.
> Aucun jeton, mot de passe ni clé ne doit figurer dans ce fichier. `<IP>`, `<PORT WEB>`, `<DOMAINE>` et `<VERSION>` sont à remplacer.

## Pourquoi cette méthode

- Un certificat Let's Encrypt est demandé pour un **nom de domaine**.
- La vérification habituelle (HTTP-01) passe par le port public 80, et TLS-ALPN-01 par le 443. Ici, seul `<PORT WEB>` est ouvert, et il mène au port 80 de la VM.
- Il reste la vérification **DNS-01** : on prouve que le domaine est à soi en y écrivant une valeur, sans ouvrir de port.

L'adresse finale sera `https://<DOMAINE>:<PORT WEB>`.

## 1. Obtenir un nom de domaine

Chez un fournisseur DNS géré par acme.sh, par exemple [DuckDNS](https://www.duckdns.org) (gratuit) : créer un nom, lui donner l'adresse `<IP>`, garder le jeton dans le gestionnaire de mots de passe.

Vérifier sur son poste que le nom répond `<IP>` :

```powershell
Resolve-DnsName <DOMAINE>
```

## 2. Obtenir le certificat

Sur le serveur. Choisir la dernière version publiée sur <https://github.com/acmesh-official/acme.sh/releases>.

```bash
sudo -i
git clone --depth 1 --branch <VERSION> https://github.com/acmesh-official/acme.sh.git /root/acme-src
cd /root/acme-src && ./acme.sh --install

# Saisie masquée : le jeton ne reste pas dans l'historique
read -rsp "Jeton DuckDNS : " DuckDNS_Token && export DuckDNS_Token && echo
/root/.acme.sh/acme.sh --issue --server letsencrypt --dns dns_duckdns -d <DOMAINE>
unset DuckDNS_Token
```

acme.sh garde le jeton dans `/root/.acme.sh/account.conf`, pour le renouvellement : seul root doit pouvoir le lire.

```bash
chmod 700 /root/.acme.sh && chmod 600 /root/.acme.sh/account.conf
```

## 3. Installer le certificat

Toujours en root. La commande de rechargement est rejouée à chaque renouvellement.

```bash
install -d -m 700 /etc/nginx/certs
/root/.acme.sh/acme.sh --install-cert -d <DOMAINE> \
  --key-file /etc/nginx/certs/privkey.pem \
  --fullchain-file /etc/nginx/certs/fullchain.pem \
  --reloadcmd "systemctl reload nginx"
chmod 600 /etc/nginx/certs/privkey.pem
exit
```

## 4. Activer le HTTPS

Sur son poste, à la racine du projet, après avoir remplacé `<DOMAINE>` dans `deploy/nginx-hote-https.conf` :

```powershell
scp deploy/nginx-hote-https.conf wns-server:/tmp/nginx-hote.conf
ssh -t wns-server 'sudo cp /etc/nginx/sites-available/default /root/nginx-avant-https.conf && sudo cp /tmp/nginx-hote.conf /etc/nginx/sites-available/default && sudo nginx -t && sudo systemctl reload nginx'
```

Si `nginx -t` signale une erreur, rien n'est rechargé : l'ancienne configuration continue de tourner.

## 5. Vérifier

| Essai (`curl.exe` sous Windows) | Attendu | Obtenu, date |
| --- | --- | --- |
| `curl -i https://<DOMAINE>:<PORT WEB>/categories` | 200, sans alerte de certificat | |
| `curl -i https://<DOMAINE>:<PORT WEB>/books` | 401 | |
| `curl -i http://<DOMAINE>:<PORT WEB>/categories` | 400, aucune donnée | |
| `curl -i --tls-max 1.1 https://<DOMAINE>:<PORT WEB>/categories` | connexion refusée | |
| `sudo /root/.acme.sh/acme.sh --cron --force` sur le serveur | certificat renouvelé, Nginx rechargé | |
| `sudo crontab -l` sur le serveur | une ligne `acme.sh --cron` | |

Ne pas répéter le renouvellement forcé : Let's Encrypt limite le nombre de certificats par semaine.

## 6. Après la mise en service

- Les mots de passe ont circulé en clair avant le HTTPS : **changer ceux des comptes de test et `JWT_SECRET`**. Changer seulement `SEED_*_PASSWORD` dans `.env` peut ne pas modifier des comptes déjà créés : vérifier en se connectant.
- Mettre à jour l'adresse dans Postman et dans `RunBook-deploiement.md` (adresse publique, schéma, limites).
- Ajouter une capture du cadenas et des réponses 200 et 400.

## Revenir en arrière

```powershell
ssh -t wns-server 'sudo cp /root/nginx-avant-https.conf /etc/nginx/sites-available/default && sudo nginx -t && sudo systemctl reload nginx'
```

L'API repasse alors en clair. Un navigateur déjà venu en HTTPS refusera le HTTP pendant un jour (en-tête HSTS).
