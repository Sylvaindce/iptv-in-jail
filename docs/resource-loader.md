# Idée : `AVAssetResourceLoader` contre les HTTP 509

Note de conception, **rien n'est implémenté ni compilé**. À reprendre si le réessai en HLS (v0.4.22, `fail:` dans `src/Player.m`) ne suffit pas.

## Problème

Certains fournisseurs Xtream n'autorisent qu'une connexion par compte. Sur un mp4 dont l'index `moov` est à la fin du fichier (`mdat` avant `moov`), AVPlayer ouvre une 2e connexion `Range` pour aller lire la fin pendant que la 1re lit le début. Le serveur répond `HTTP 509` (`CoreMediaErrorDomain -16846`). Les mp4 « faststart » (`moov` au début) passent.

Vérifier un fichier : `curl -s -r 0-65535 "URL" | strings | grep -m1 -o -E "moov|mdat"` (`mdat` en premier = index à la fin).

## Principe

AVPlayer ne sait pas lire un schéma inconnu : il demande les octets à un délégué (`AVAssetResourceLoaderDelegate`). On sert alors **une requête à la fois**.

1. `PlayQueue` donne à `AVURLAsset` l'URL avec le schéma `iptvhttp://` (au lieu de `http://`).
2. Le délégué reçoit `resourceLoader:shouldWaitForLoadingOfRequestedResource:` pour chaque demande :
   - infos du contenu (`contentInformationRequest`) : type, longueur, `byte-range` accepté ;
   - données (`dataRequest`, `requestedOffset`, `requestedLength`).
3. Il les met dans une file série. Chaque demande est découpée en blocs de 1 à 2 Mo, chacun récupéré avec `Range: bytes=a-b` via `Session()` (User-Agent VLC). La connexion se ferme entre deux blocs, donc le serveur n'en voit jamais deux ouvertes.
4. Chaque bloc est passé à `dataRequest respondWithData:`, puis `finishLoading` à la fin de la demande.
5. `resourceLoader:didCancelLoadingRequest:` annule le bloc en cours (`NSURLSessionTask cancel`) et retire la demande de la file.

Garder une seule connexion ouverte en continu bloquerait : AVPlayer attend la fin du fichier pendant que le début garde la connexion. D'où les blocs courts.

## Points à traiter

- **Informations du contenu** : une 1re requête `Range: bytes=0-1` donne `Content-Range` (longueur totale) et `Content-Type`. Remplir `contentType` (UTI, par ex. `public.mpeg-4`), `contentLength`, `byteRangeAccessSupported = YES`.
- **Seek** : AVPlayer annule la demande en cours et en émet une autre ; la file doit suivre l'annulation.
- **Clés d'historique** : `MediaKey()` retire déjà `user/pass` ; le schéma `iptvhttp` doit être remis en `http(s)` avant de stocker l'URL (reprise, favoris). Garder `Channel.url` en `http`, ne changer le schéma que dans `ItemFor`.
- **Retenue du délégué** : `AVAssetResourceLoader` ne retient pas son délégué (faible). Le garder dans `PlayerVC`. La file de délégué (`setDelegate:queue:`) doit être une file série dédiée.
- **Mémoire** (1 Go) : ne jamais garder plus d'un bloc ; pas de cache disque.
- **Fermeture du lecteur** : annuler le bloc en cours dans `viewWillDisappear` (comme `unwatch`) pour libérer la connexion tout de suite.
- **HTTPS** : fonctionne pareil, le délégué refait la requête en `https`.
- **Quand l'utiliser** : seulement après un 509 (comme le réessai HLS), ou pour tous les mp4 si on veut un comportement uniforme. Le plus simple : le substituer au réessai HLS dans `fail:`.

## Taille estimée

Environ 100 lignes dans `src/Loader.m` (+ `Loader.h`), à ajouter à `iptv-in-jail_FILES` dans le `Makefile`. Non testable sur l'hôte (dépend d'AVFoundation), donc pas dans `tests/m3u_test.m`.

## Alternatives écartées

- Proxy HTTP local sur `127.0.0.1` : même effet, plus de code et de risques sur 1 Go de RAM.
- `httpMaximumConnectionsPerHost = 1` : sans effet, AVPlayer utilise sa propre pile réseau.
- MobileVLCKit : plusieurs dizaines de Mo, build compliqué.
- VLC externe (réglage « VLC ») : déjà disponible, une seule connexion.
