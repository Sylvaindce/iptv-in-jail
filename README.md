# iptv-in-jail

<p align="center"><img src="assets/logo.png" width="160" alt="Logo"></p>

Client IPTV pour iPad jailbreakés sous **iOS 12** (jailbreak rootful) et **iOS 15 à 17** (jailbreak rootless), en arm64, avec une interface sombre façon Netflix :
accueil avec bannière et rangées, chaînes en direct, films, séries, reprise de lecture.

Application Objective-C (UIKit, ARC) construite avec [Theos](https://theos.dev) et distribuée en paquet `.deb`
(`com.sylvaindce.iptv-in-jail`) via un dépôt Sileo / Zebra, et aussi en **`.ipa`** (TrollStore, AltStore, Sideloadly : voir Installation).

**Version actuelle : 0.4.46**

> Depuis la 0.4.11 l'identifiant du paquet est `com.sylvaindce.iptv-in-jail` (avant : `com.local.iptv-in-jail`). Sileo le voit comme un autre paquet :
> désinstallez l'ancien, puis ressaisissez vos sources (les réglages étaient stockés sous l'ancien identifiant).

> L'application ne fournit **aucun contenu**. Elle lit les playlists et comptes que vous possédez déjà.

---

## Sommaire

- [Fonctionnalités](#fonctionnalités)
- [Appareils compatibles](#appareils-compatibles)
- [Installation](#installation)
- [Configurer une source](#configurer-une-source)
- [Utilisation](#utilisation)
- [Lecteurs : intégré ou VLC](#lecteurs--intégré-ou-vlc)
- [Dépannage](#dépannage)
- [Compiler soi-même](#compiler-soi-même)
- [Appels réseau](#appels-réseau)
- [Architecture](#architecture)
- [Tests et CI](#tests-et-ci)
- [Limites connues](#limites-connues)

---

## Fonctionnalités

**Sources**
- Plusieurs sources enregistrées, une seule active à la fois : playlist **M3U** (URL) ou compte **Xtream Codes**.
- Saisie souple pour Xtream : on peut coller une URL `get.php?username=…&password=…` ou `player_api.php`, le serveur et les
  identifiants en sont extraits.

**Écrans** (barre d'onglets)

| Onglet | Contenu |
|--------|---------|
| **Accueil** | Bannière mise en avant, rangée « Reprendre la lecture », films et séries ajoutés récemment, puis une rangée par catégorie. Tirer pour rafraîchir. |
| **Direct** | Chaînes en liste avec logo, groupées par catégorie. Sous Xtream, le programme en cours s'affiche sous le nom (guide `get_short_epg`, chargé pour les chaînes visibles ; absent si le fournisseur n'en a pas ; désactivable dans Paramètres, « Programme en cours »). |
| **Films** | Grille d'affiches par catégorie. |
| **Séries** | Grille d'affiches par catégorie. |
| **Paramètres** | Gestion des sources, choix du lecteur, interrupteur du programme en cours, interrupteur et clé TMDB facultatifs. |

**Catalogue**
- **Recherche** instantanée (insensible à la casse et aux accents, avec anti-rebond).
- **Catégories repliables** : toucher un en-tête les réduit ; « Tout réduire / Tout déplier » permet de sauter d'une
  catégorie à l'autre (bouton en Direct, menu « Options » en Films et Séries).
- **Favoris** : appui long sur une chaîne, un film ou une série (ou bouton ☆ sur la fiche). Ils apparaissent dans la section « ★ Favoris »
  en tête de chaque onglet et dans la rangée « Mes favoris » de l'accueil. Ils sont propres à chaque source.
- **Tri** (Films et Séries, menu « Options ») : catégories, récents, mieux notés ou A–Z. Les trois derniers affichent une liste
  unique. Les films ont aussi un filtre par extension de fichier (mp4, mkv…), pratique pour tester un format.
- **Fusion des versions** : « TF1 SD / HD / FHD » ou « Film (HD) / Film (4K) » forment une seule ligne ou affiche. Un appui long
  (ou un tap, pour un film ou une série) propose le choix de la version.
- **Fiche film / série** : affiche, synopsis, année, note, durée, genre, réalisateur et distribution (si le panel les donne), décor, boutons *Lecture* (ou *Recommencer* et *Reprendre la lecture* si une lecture est entamée ; pour une série, seul *Reprendre la lecture* apparaît, quand un épisode est entamé). Une fiche film se termine par une rangée des autres films de sa catégorie. Pour une série, les épisodes
  sont regroupés par saison (toucher le titre d'une saison la réduit ou la déplie ; à l'ouverture, seule reste dépliée la saison de l'épisode en cours de lecture, sinon la première), avec vignette, durée, date de diffusion, note et synopsis quand le panel les fournit (le nom de la série et la
  qualité répétés devant chaque titre sont retirés). Avec une clé API **TMDB** saisie dans Paramètres (facultative, gratuite sur themoviedb.org),
  les synopsis, vignettes et durées manquants des épisodes, et le synopsis, la durée et le genre manquants d'un film, sont complétés depuis TMDB
  (sans jamais écraser ce que le panel donne). L'interrupteur « Compléter via TMDB » de Paramètres coupe tout appel vers TMDB, clé conservée. Un jeton v4 (long) est accepté comme une clé v3.

**Lecture**
- Lecteur intégré (`AVPlayerViewController`) avec Picture-in-Picture, ou **VLC** si l'application est installée.
- **Bande-annonce et SensCritique** : sur la fiche d'un film ou d'une série, « Bande-annonce » ouvre le lien YouTube fourni par le panel
  (le bouton n'apparaît que s'il en fournit un) et « SensCritique » ouvre la recherche du site avec le titre (pas d'API : il faut taper sur le bon résultat).
- **Reprise** : la position est enregistrée toutes les 10 secondes (20 titres gardés). Dans la rangée « Reprendre la lecture » de l'accueil, un film ou une série rouvre sa fiche (pour une série, une seule carte avec le dernier épisode regardé en sous-titre ; boutons *Recommencer* / *Reprendre la lecture* pour un film).
- **Vu** : un film ou un épisode passe en « vu » à 95 % avec le lecteur intégré (coche sur l'affiche, « ✓ » devant l'épisode). On peut aussi
  le marquer à la main (bouton « Marquer vu » d'un film, balayage vers la gauche sur un épisode). Une barre rouge sous l'affiche montre la
  progression d'une lecture entamée. À la fin d'un épisode, le lecteur propose le suivant. VLC n'est pas suivi : pour les mkv, marquage manuel seulement.
- Le son reste actif même avec le commutateur silencieux.
- Si le lecteur intégré échoue, une alerte détaille l'erreur (code, réponse HTTP, adresse sans identifiants) et propose VLC.

**Pensé pour un petit iPad** (mini 2 / 3, 1 Go de RAM)
- Affiches décodées à la taille d'affichage (ImageIO), cache mémoire de 40 Mo et cache disque de 200 Mo.
- Listes (direct, films, séries) gardées sur disque 6 h (`Caches/lists`) : le lancement suivant n'attend plus le réseau. Tirer vers le bas force le rechargement.
- Coins arrondis dessinés dans l'image plutôt qu'en `cornerRadius` + découpe sur chaque cellule.
- Réponse Xtream lue **objet par objet** plutôt que décodée en entier.
- Recherche sur un nom pré-calculé, taille de cellule fixe, catalogue de l'accueil calculé en tâche de fond.

---

## Appareils compatibles

| Système | Jailbreak | Paquet | Statut |
|---|---|---|---|
| **iOS 12**, arm64 (iPad mini 2 et suivants, iPad Air et suivants, iPad 5 et suivants) | classique (**rootful**) | `iphoneos-arm` | cible principale, testé sur iPad mini 3 |
| **iOS 15 à 17** (iPad Pro, Air, mini récents...) | **rootless** (palera1n, Dopamine...) | `iphoneos-arm64`, installé sous `/var/jb` | construit par la CI, **non testé sur appareil** |

iOS 13 et 14 ne sont pas visés (ni testés, ni construits spécialement).

- Appareil **jailbreaké** (installation via Sileo ou Zebra).
- Les iPad 2 / 3 / 4 (32 bits, iOS ≤ 10) ne sont **pas** pris en charge.
- **iPhone** : l'`.ipa` (et le `.deb`) déclarent aussi l'iPhone (`UIDeviceFamily` 1 et 2), pour pouvoir le sideloader. L'interface est conçue pour iPad ; **non testée sur iPhone**, l'affichage peut y être mal proportionné.

---

## Installation

1. Dans Sileo (ou Zebra), ajouter la source :

   ```
   https://sylvaindce.github.io/iptv-in-jail/
   ```

2. Installer le paquet **iptv-in-jail**. Le dépôt contient deux paquets de même nom ; le gestionnaire de paquets garde celui de son architecture (`iphoneos-arm` pour iOS 12, `iphoneos-arm64` pour un jailbreak rootless).
3. Si l'icône n'apparaît pas, lancer `uicache` ou redémarrer le SpringBoard (le script `postinst` le fait normalement).

**IPA** (sans jailbreak, ou pour TrollStore / AltStore / Sideloadly) : `https://sylvaindce.github.io/iptv-in-jail/iptv-in-jail.ipa`. C'est le même `.app` que celui du `.deb`, signé seulement par `ldid` (pas par Apple) : il faut un outil qui le signe ou l'installe (TrollStore ne demande rien de plus). Non testé sur appareil.

Le dépôt est regénéré et publié sur GitHub Pages à chaque push sur `main`. Ouvert dans un navigateur, il affiche une page d'accueil (`pages/index.html`) avec l'adresse à copier. Pour recevoir une mise à jour, la version de
`control` doit avoir été incrémentée.

---

## Configurer une source

Au premier lancement, l'application s'ouvre sur **Paramètres**.

**Compte Xtream Codes** (recommandé : donne accès aux films, séries, affiches et synopsis)
- Serveur : `http://hote:port` (ou une URL `get.php` collée en entier).
- Identifiant et mot de passe.

**Playlist M3U**
- URL de la playlist (`http://…/liste.m3u`).
- Seul l'onglet **Direct** est alimenté : une M3U ne distingue pas films et séries.

Plusieurs sources peuvent coexister ; en changer recharge tous les onglets.

---

## Utilisation

- **Lire** : toucher une chaîne, ou ouvrir la fiche d'un film / d'une série puis *Lecture*.
- **Choisir la qualité** : appui long sur une chaîne regroupée.
- **Chercher** : tirer la liste vers le bas pour faire apparaître la barre de recherche.
- **Rafraîchir** : tirer vers le bas (ignore le cache mémoire et disque de la source et recharge).
- **Reprendre** : depuis la rangée de l'accueil ou le bouton de la fiche.

---

## Lecteurs : intégré ou VLC

Le choix se fait dans **Paramètres** (pied de page) et sur chaque fiche.

| | Intégré | VLC |
|---|---|---|
| Formats | mp4, m4v, mov, HLS | pratiquement tous (mkv, avi, HEVC, AC3…) |
| Picture-in-Picture | oui | selon VLC |
| Reprise de lecture | oui | non suivie |

AVPlayer ne lit pas mkv ni avi : pour ces films, l'application demande au panel sa sortie HLS (`.m3u8`). Ce n'est pas
proposé par tous les fournisseurs. Dans ce cas, l'alerte d'erreur propose « Ouvrir dans VLC » (VLC n'est jamais lancé tout seul : seul le réglage le décide).

VLC est lancé par `vlc-x-callback://` (déclaré dans `LSApplicationQueriesSchemes`). S'il n'est pas installé, le choix est
désactivé (« VLC (absent) »).

---

## Dépannage

| Symptôme | Piste |
|----------|-------|
| « Le serveur a répondu HTTP 403/404 » | Adresse ou identifiants incorrects, abonnement expiré, ou fournisseur qui bloque l'application. |
| Films / séries vides | Source M3U (seul Direct est géré), ou compte Xtream sans VOD. |
| Écran noir puis alerte « Lecture impossible » | Lire le code et l'extension de l'adresse : `.m3u8` sur un film signale un format non servi en HLS, un 403 un accès refusé. Essayer VLC. |
| Posters qui ne s'affichent pas | Réseau, ou hébergeur d'images qui refuse l'application ; ils se chargent à la volée. |
| Source introuvable dans Sileo | Le déploiement GitHub Pages n'a pas abouti : vérifier l'onglet *Actions* du dépôt. |

Le User-Agent envoyé est celui de VLC : de nombreux fournisseurs refusent celui d'iOS.

---

## Compiler soi-même

Prérequis : **macOS**, [Theos](https://theos.dev) (`$THEOS` défini), `ldid`, `dpkg`, les outils Xcode (`xcrun ibtool` compile
l'écran de lancement, c'est ce qui interdit le build sous Linux).

```sh
make package          # iOS 12, rootful : packages/com.sylvaindce.iptv-in-jail_<version>_iphoneos-arm.deb
```

Pour le paquet rootless (iOS 15 à 17), `Architecture` de `control` doit valoir `iphoneos-arm64` (la CI le réécrit avant de construire) :

```sh
make clean && make package THEOS_PACKAGE_SCHEME=rootless   # ..._iphoneos-arm64.deb
```

Puis installer le `.deb` sur l'appareil (`dpkg -i`, Filza, ou le dépôt apt).

Les sources Objective-C sont dans `src/` ; tout nouveau fichier doit être ajouté à `iptv-in-jail_FILES` dans le `Makefile`.

---

## Appels réseau

L'app ne contacte que le serveur de la source, les serveurs d'images, et ouvre quelques liens hors de l'app. Pas de télémétrie. Un seul service tiers, **facultatif et désactivé par défaut** : TMDB, seulement si vous saisissez une clé dans Paramètres et que l'interrupteur « Compléter via TMDB » est activé (voir plus bas).

**Serveur IPTV de la source** (`player_api.php`, User-Agent VLC) :

| Appel | Quand |
|---|---|
| `get_live_streams` + `get_live_categories` | Onglet Direct |
| `get_vod_streams` + `get_vod_categories` | Films, Accueil |
| `get_series` + `get_series_categories` | Séries, Accueil |
| `get_vod_info&vod_id=N` | Fiche d'un film (synopsis, fond, bande-annonce) |
| `get_series_info&series_id=N` | Fiche d'une série (épisodes, synopsis) |
| `get_short_epg&stream_id=N&limit=4` | Direct : programme en cours des chaînes visibles (3 requêtes en parallèle au plus, cache 5 min, désactivable dans Paramètres) |
| URL de la liste M3U | Source de type M3U (Direct seulement) |

**TMDB** (`api.themoviedb.org`, seulement si une clé est saisie et l'interrupteur activé dans Paramètres) : `tv/<id>/season/<n>` à l'ouverture d'une série (un appel par saison) et
`movie/<id>` à l'ouverture d'un film auquel il manque le synopsis, la durée ou le genre. L'identifiant TMDB vient du panel (`info.tmdb` / `tmdb_id`) ;
TMDB reçoit cet identifiant, la clé et l'adresse IP de l'appareil, jamais les identifiants du fournisseur. Les vignettes complétées viennent de `image.tmdb.org`.

Les listes (flux et catégories) partent en parallèle et sont gardées 6 h sur disque ; tirer pour rafraîchir ignore ce cache.

**Lecture** : le flux `/live/`, `/movie/` ou `/series/<user>/<pass>/<id>.<ext>` est lu par AVPlayer (un mkv ou avi sans VLC est réécrit en `.m3u8`). Le bouton « Détails » d'une erreur de lecture envoie une requête `Range: bytes=0-511` sur le flux, qui ouvre une connexion de plus.

**Images** : affiches, logos et fonds viennent des URL données par le panel (4 connexions par hôte au plus, cache disque de 200 Mo).

**Liens ouverts hors de l'app** : VLC (`vlc-x-callback://`), recherche SensCritique (`https://www.senscritique.com/search?query=<titre>`), bande-annonce YouTube fournie par le panel, page GitHub du projet.

---

## Architecture

```
src/
  main.m        AppDelegate, barre d'onglets, session audio
  M3U.{h,m}     Foundation pur : modèle Channel, parseur M3U, API Xtream, regroupement par qualité
  Library.{h,m} Données partagées : chargement et cache par type, session HTTP, notification de reset
  SourcesVC     Sources (NSUserDefaults) et écran Paramètres
  HomeVC        Accueil : bannière et rangées horizontales
  ChannelsVC    Direct / Films / Séries : grille ou liste, recherche, catégories repliables
  DetailVC      Fiche film / série, épisodes par saison, point d'entrée OpenChannel()
  Player        Lecteur intégré, VLC
  History.{h,m} Foundation pur : historique de reprise et marques « vu » (testé)
  UI            Couleurs, icônes d'onglets, chargement et cache d'images, cellules
Resources/Info.plist, LaunchScreen.storyboard, layout/DEBIAN/postinst, control, Makefile
tests/m3u_test.m
```

Points clés :

- `M3U.m` n'importe pas UIKit : tout le parsing y vit pour être testable sur l'hôte.
- `Library` fusionne les demandes simultanées d'un même type et ignore les réponses obsolètes après un changement de source
  (compteur de génération). Un `-reset` notifie les écrans, qui se rechargent à leur prochaine apparition.
- `OpenChannel()` est l'unique entrée de tout tap : film ou série → fiche, sinon lecture directe.
- Les icônes d'onglets sont dessinées en code (pas d'assets, pas de SF Symbols avant iOS 13).

Le détail des conventions (commentaires et textes d'interface en français) est dans [`CLAUDE.md`](CLAUDE.md).

---

## Tests et CI

Seul le parseur (`M3U.m`) est testé, sur l'hôte (macOS, Foundation) :

```sh
clang -fobjc-arc -framework Foundation tests/m3u_test.m src/M3U.m src/History.m -o /tmp/m3u_test && /tmp/m3u_test
```

Le fichier est un unique `main()` avec des `assert` : ajouter des cas dans `tests/m3u_test.m`.

La CI (`.github/workflows/build.yml`, à chaque push sur `main`) :
1. exécute ces tests ;
2. compile les `.deb` (rootful et rootless) avec Theos, et un `.ipa` à partir du `.app` rootful ;
3. génère le dépôt apt (`Packages`, `Release`) ;
4. le déploie sur GitHub Pages (avec l'`.ipa`).

---

## Limites connues

- Les mots de passe Xtream sont stockés **en clair** dans `NSUserDefaults` (à remplacer par le Keychain si l'appareil est partagé).
- Les interfaces (écrans, lecteur, cache d'images) ne sont pas testées automatiquement : seul le parseur l'est.
- Le lecteur intégré ne suit pas les films en `mkv` / `avi` si le fournisseur ne sert pas de HLS.
- La lecture via VLC n'alimente pas l'historique de reprise.
- Le regroupement par qualité reconnaît les tags ASCII courants (SD, HD, FHD, UHD, 4K, 720p, 1080p…).
- Guide des programmes limité au programme en cours (Direct, Xtream), pas d'enregistrement, pas de téléchargement hors ligne.
