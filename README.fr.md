# traefik-site-maintenance 1.0.0

*English version: [README.md](README.md)*

Interrupteur de maintenance pour les sites publiés par Traefik. Une commande suffit pour :

- **avertir** : bandeau et pop-up avec décompte en direct, le site continue de fonctionner ;
- **mettre en maintenance** : une page (503) remplace le site, vos adresses gardent l'accès ;
- **fermer en urgence** : tout ce qui passe par Traefik, pour tout le monde, en 2 secondes ;
- **ne jamais rester muet** : page automatique quand un site ne répond plus (502, 504).

Les routes existantes de Traefik ne sont pas modifiées : l'outil ajoute et retire ses
propres fichiers de routage, plus prioritaires. L'état tient dans ces fichiers, il survit
donc au redémarrage de Traefik et du serveur.

## Pourquoi cet outil

Les plugins de maintenance pour Traefik remplacent en général le site par une page 503, sans
préavis. Ici, **les visiteurs sont prévenus avant la coupure**, et rien ne s'exécute dans Traefik.

- **Prévenir, puis fermer** : le site continue de fonctionner sous un décompte en direct,
  puis la maintenance s'enclenche seule à l'heure dite (`auto`).
- **Compatible avec les sites durcis** : bandeau, pop-up et décompte sans JavaScript, sans
  modifier le site ni assouplir sa CSP.
- **Aucun code dans Traefik** : ni plugin tiers, ni page d'administration à protéger, ni port
  publié, ni accès au socket Docker.
- **Routes intactes** : aucun middleware ni label à ajouter site par site. L'authentification
  et le TLS d'origine restent appliqués pendant l'avertissement.
- **Portée précise** : un site, un groupe, un préfixe de chemin, un environnement ou tout.
- **Pensé pour les API** : réponse 503 en JSON avec `Retry-After`, et fermeture différée pour
  laisser finir les saisies en cours.
- **Résultat vérifié** : chaque commande contrôle l'effet à travers Traefik avant d'annoncer
  un succès.
- **Testé en conditions réelles** : toutes les commandes derrière un vrai Traefik, l'affichage
  sur Chromium, Firefox et WebKit.

Un autre outil conviendra mieux s'il vous faut une interface web, des créneaux récurrents ou
un filtrage par pays : celui-ci se pilote en ligne de commande.

## Fonctionnement

```
normal        visiteur --> Traefik --> site
avertissement visiteur --> Traefik --> relais (ajoute le bandeau) --> Traefik --> site
maintenance   visiteur --> Traefik --> page
```

- Le **relais** renvoie la requête à Traefik, qui applique la route d'origine :
  authentification, en-têtes et TLS vers le site sont conservés. Aucun backend à déclarer.
- Le bandeau, la pop-up et le décompte sont en HTML et CSS, **sans JavaScript** : ils
  s'affichent même avec une politique de sécurité (CSP) stricte, à condition qu'elle
  autorise les feuilles de style du site (`style-src 'self'`). L'heure est celle du serveur.

## Prérequis

- Traefik 3.7 ou plus récent, avec un fournisseur *file* sur un **dossier**
  (`providers.file.directory`, `watch: true`).
- Docker avec Compose v2, bash 4.3+, python3 (pour `detect`), sur le même hôte.
- Un réseau Docker commun avec Traefik, dont le sous-réseau est défini (adresses fixes).

## Installation

```bash
sudo ./install.sh          # pose les questions ; ./install.sh --help pour tout passer en options
cd /opt/traefik-site-maintenance
```

**1. Traefik fait confiance au relais.** Dans sa configuration statique, pour chaque point
d'entrée des sites (`172.20.0.253` = `TM_RELAY_IP`) :

```yaml
entryPoints:
  websecure:
    address: ":443"
    forwardedHeaders:
      trustedIPs: ["172.20.0.253/32"]     # ajouter aux adresses déjà présentes
      notAppendXForwardedFor: true        # SEULEMENT si Traefik est derrière un proxy
```

> `notAppendXForwardedFor` évite que l'adresse du relais s'ajoute à `X-Forwarded-For`.
> Ne le mettez que si un proxy (tunnel, CDN, répartiteur) placé devant Traefik remplit
> déjà cet en-tête. Si Traefik est exposé directement, les sites ne recevraient plus
> l'adresse des visiteurs.

Redémarrez Traefik.

**2. Configuration.** Adaptez `maintenance.conf` (chaque réglage y est expliqué) et
`envs.conf`, puis laissez l'outil proposer la liste des sites :

```bash
./maintenance.sh detect                 # lit les routes ; --api pour interroger l'API
cp apps.conf.detected apps.conf         # après relecture
./maintenance.sh check                  # contrôle tout, ne change rien
./maintenance.sh reload                 # crée les conteneurs et les fichiers
./maintenance.sh test                   # chaque site répond
```

**3. Page automatique (facultatif).** Mettez `TM_AUTO_PAGE="yes"`, lancez `reload`,
**puis seulement** ajoutez le middleware au point d'entrée et redémarrez Traefik :

```yaml
    http:
      middlewares:
        - maintenance-auto@file
```

> Un point d'entrée qui cite un middleware absent rend **tous** les sites inaccessibles
> (404). Retirez cette ligne avant de désinstaller. `check` et `uninstall.sh` le contrôlent.

## Utilisation

| Commande | Effet |
|---|---|
| `auto [site] [QUAND]` | avertissement avec décompte, puis maintenance |
| `auto-bg [site] [QUAND]` | la même chose en arrière-plan |
| `warning-on` / `warning-off [site]` | avertissement seul |
| `maintenance-on` / `maintenance-off [site]` | page de maintenance |
| `all-off` | retour à la normale (sauf urgence) |
| `urgence-on [site]` / `urgence-off` | fermeture immédiate, sans exception |
| `status`, `test` | état, réponse réelle de chaque site |
| `check`, `reload` | après tout changement de configuration |
| `logs relay\|page\|auto` | journaux |

Sans `site`, la commande porte sur tous les sites. `QUAND` est une durée en minutes (`15`)
ou une heure (`22:30`). Avec plusieurs environnements, ajoutez `-e nom`.

```bash
# Mise à jour ce soir : avertir à partir de maintenant, couper à 22:30, retour vers 23:00
./maintenance.sh auto-bg boutique 22:30 --return 23:00 --message "Passage en version 2"
./maintenance.sh maintenance-off boutique

# Faille découverte : tout fermer, puis rouvrir
./maintenance.sh urgence-on
./maintenance.sh urgence-off
```

`auto-bg` ne survit pas à un redémarrage du serveur : l'avertissement reste affiché, mais la
maintenance ne se déclenche pas. Vérifiez avec `status`.

### Qui passe pendant une maintenance

Les adresses de `TM_BYPASS_IPS` (ou de `--ip`) voient le site normal, pour vérifier une mise
à jour avant de rouvrir. En urgence, personne ne passe.

Derrière un proxy, l'adresse vient d'un en-tête (`TM_CLIENT_IP_HEADER`, par exemple
`Cf-Connecting-Ip`). **Ne le réglez que si ce proxy est le seul chemin d'accès**, sinon
n'importe qui peut forger l'en-tête.

### Sites

`apps.conf`, une ligne par site : `nom|cible(s)|description|options`.

```
boutique|shop.{domain}|Boutique|group=shop
api|api.{domain}|API de la boutique|group=shop;grace=yes
intranet|{domain}/Intranet|Intranet|
```

- `group` : les sites d'un groupe basculent ensemble.
- `grace=yes` : ferme `TM_GRACE_MINUTES` après les autres, le temps que les saisies en cours
  soient enregistrées.
- `envs=a,b` : limité à ces environnements. `varnish=yes` : cache redémarré avant réouverture.

Des exemples complets sont dans `examples/`.

### Apparence

Nom, logo, couleurs et contact se règlent dans `maintenance.conf`, les textes dans
`lang/fr.sh`. Les gabarits sont dans `templates/`. Lancez ensuite `reload`.

## Sécurité

- Conteneurs nginx sans privilège (utilisateur 101, aucune capacité, système de fichiers en
  lecture seule, mémoire limitée), sans port publié ni accès au socket Docker.
- Image nginx officielle figée par empreinte. Mise à jour : changez `TM_NGINX_IMAGE`, puis `reload`.
- Le relais n'accepte que Traefik si `TM_TRAEFIK_IP` est renseigné.
- Les fichiers de configuration sont analysés, jamais exécutés. Messages et descriptions
  sont échappés dans les pages.
- L'avertissement n'est pas une protection : un visiteur averti peut l'éviter. La
  maintenance et l'urgence, elles, ne se contournent pas par un en-tête du navigateur
  (hors `TM_CLIENT_IP_HEADER` mal réglé, voir plus haut).
- Seuls les sites qui passent par Traefik sont concernés, pas un service publié à côté.

## Limites

- Traefik arrêté : aucune page ne peut s'afficher.
- Le décompte s'arrête à zéro sans recharger la page : une saisie en cours n'est pas perdue.
- Le bandeau s'ajoute aux pages HTML contenant `</body>`. Les API et les fichiers ne sont
  pas modifiés.
- Navigateur trop ancien pour le décompte : l'heure de début reste affichée.
- Fermer un service d'authentification ferme aussi les sites qui en dépendent.

## Désinstallation

```bash
sudo ./uninstall.sh            # rouvre les sites, garde la configuration
sudo ./uninstall.sh --purge    # supprime aussi la configuration et les journaux
```

Retirez ensuite l'adresse du relais de `trustedIPs`.

## Dépannage

| Symptôme | Cause probable |
|---|---|
| Tous les sites en 404 | `maintenance-auto@file` cité par Traefik mais absent : `reload`, ou retirer la ligne |
| `check` : relais non approuvé | adresse absente de `trustedIPs`, ou Traefik pas redémarré |
| Avertissement actif, bandeau absent | page sans `</body>`, ou CSP sans `style-src 'self'` |
| 502 pendant un avertissement | `TM_RELAY_URL` faux, ou certificat refusé (`TM_RELAY_TLS_VERIFY`) |
| Vous êtes bloqué malgré `TM_BYPASS_IPS` | `TM_CLIENT_IP_HEADER` à régler, ou adresse IPv6 |

## Tests

```bash
sudo tests/run.sh --coverage   # toutes les commandes derrière un vrai Traefik, 100 % des lignes
sudo tests/browsers.sh         # Chromium, Firefox et WebKit (moteur de Safari)
```

Les tests créent leurs propres conteneurs. Ne les lancez pas sur un serveur où l'outil est installé.

## Licence

Libre et gratuit, sous licence [MIT](LICENSE).
