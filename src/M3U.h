#import <Foundation/Foundation.h>

@interface Channel : NSObject
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *group;
@property (nonatomic, strong) NSURL *url;
@property (nonatomic, copy) NSString *seriesID; // série Xtream : pas d'url, on ouvre la liste d'épisodes
@property (nonatomic) NSInteger rank;           // qualité : 1 SD (ou non indiquée), 2 HD, 3 FHD, 4 UHD/4K
@property (nonatomic, copy) NSArray<Channel *> *variants; // ligne regroupée : toutes les qualités, de la plus basse à la plus haute
@property (nonatomic, copy) NSString *badges;   // ligne regroupée : "SD · HD · FHD"
@property (nonatomic, strong) NSURL *image;     // affiche / logo (stream_icon, cover, tvg-logo), nil si absent
@property (nonatomic, copy) NSString *plot;     // synopsis (séries : fourni par la liste ; films : voir ParseXtreamInfo)
@property (nonatomic, copy) NSString *rating;   // note brute du panel ("7.5"), peut valoir "0" ou nil
@property (nonatomic, copy) NSString *epgID;    // chaîne Xtream : stream_id, sert à get_short_epg (nil pour M3U, films, séries)
@property (nonatomic, copy) NSString *vodID;    // film Xtream : stream_id, sert à get_vod_info
@property (nonatomic, copy) NSString *key;     // nom sans casse ni accents, pour la recherche (rempli par Library)
@property (nonatomic) NSInteger duration;       // épisode : durée en secondes, 0 si inconnue
@property (nonatomic) NSInteger season, episode; // épisode : saison et numéro (0 si inconnus)
@property (nonatomic, strong) Channel *series;  // épisode : la série dont il vient (posée par DetailVC), pour l'historique
@property (nonatomic, copy) NSString *aired;    // épisode : date de diffusion "16/10/2023", nil si inconnue
@property (nonatomic) NSInteger added;          // film / série Xtream : date d'ajout (timestamp), 0 si inconnue
@end

// Regroupe les chaînes qui ne diffèrent que par leur tag de qualité (SD/HD/FHD/UHD/4K/720p/1080p...).
// Une ligne regroupée a pour nom le nom sans tag, pour url celle de la plus basse qualité, et `variants` renseigné.
// Une chaîne sans doublon est renvoyée telle quelle. L'ordre de première apparition est conservé.
NSArray<Channel *> *GroupByQuality(NSArray<Channel *> *list);

// Parse une playlist M3U/M3U8 étendue. Les entrées sans URL valide sont ignorées.
NSArray<Channel *> *ParseM3U(NSString *text);

// Nettoie la saisie Xtream : `server` peut être "hote:port", l'URL du panel (avec sous-dossier) ou
// une URL get.php/player_api.php complète ; si user/pass sont vides, ils sont lus dans cette URL.
// Retourne @{server, user, pass}, ou nil si le serveur est invalide.
NSDictionary *XtreamNormalize(NSString *server, NSString *user, NSString *pass);

// Xtream Codes (server déjà normalisé). nil si le serveur est invalide.
// action : un nom d'action, éventuellement suivi de paramètres ("get_series_info&series_id=12").
NSURL *XtreamAPIURL(NSString *server, NSString *user, NSString *pass, NSString *action);

// kind : @"live", @"movie" ou @"series". Retourne les actions @[chaînes/films/séries, catégories].
NSArray<NSString *> *XtreamActions(NSString *kind);

// `streams` et `cats` sont les deux actions de XtreamActions ; `cats` peut être nil. `streams` est soit le JSON déjà décodé,
// soit les données brutes (NSData) : elles sont alors lues objet par objet, sans construire tout le tableau en mémoire
// (un catalogue de films peut peser des dizaines de Mo).
// Retourne @[] si `streams` n'est pas une liste (ex. identifiants refusés).
// Séries : les Channel ont seriesID et pas d'url.
NSArray<Channel *> *ParseXtream(NSString *kind, id streams, id cats, NSString *server, NSString *user, NSString *pass);

// `info` : JSON de get_series_info. Épisodes triés par saison puis numéro.
NSArray<Channel *> *ParseXtreamEpisodes(id info, NSString *server, NSString *user, NSString *pass);

// TMDB (facultatif, clé de l'utilisateur) : complète les synopsis, vignettes et durées que le panel ne donne pas.
// `path` : "tv/203819/season/1" ou "movie/603". Clé v3 (32 caractères, `api_key=`) ou jeton v4 (plus long, en-tête Bearer). nil si la clé est vide.
NSURLRequest *TMDBRequest(NSString *path, NSString *key);
// Réponse de tv/{id}/season/{n} : numéro d'épisode (NSNumber) -> @{plot, image (NSURL), duration (secondes)} (clés absentes si vides).
NSDictionary<NSNumber *, NSDictionary *> *ParseTMDBSeason(id json);
// Réponse de movie/{id} : @{plot, genre, duration} (clés absentes si vides), mêmes clés que ParseXtreamInfo.
NSDictionary *ParseTMDBInfo(id json);
// Complète les épisodes de la saison `season` avec ParseTMDBSeason, sans écraser ce que le panel a donné.
// shortcut: appariement par numéro ; seule une date de diffusion différente écarte un épisode (sans date des deux côtés, on fait confiance au numéro).
void ApplyTMDBSeason(NSArray<Channel *> *eps, NSInteger season, NSDictionary<NSNumber *, NSDictionary *> *byEpisode);

// `json` : réponse de get_vod_info ou get_series_info. Retourne @{plot, rating, backdrop (NSURL), trailer (NSURL), duration (NSNumber, secondes), genre, tmdb (identifiant, chaîne)} (clés absentes si vides),
// ou nil si la réponse n'a pas de bloc "info".
NSDictionary *ParseXtreamInfo(id json);
// Réponse de get_series_info : @{numéro de saison (NSNumber) : synopsis de la saison} (saisons sans synopsis absentes).
NSDictionary<NSNumber *, NSString *> *ParseXtreamSeasons(id json);
// Clé "trailer" (NSURL YouTube) en plus si le panel en fournit un. SearchTitle : "FR - Titre (2020) [4K]" -> "Titre".
NSString *SearchTitle(NSString *name);

// `json` : réponse de get_short_epg. Retourne @{title, stop (NSNumber, timestamp, 0 si inconnu)} pour l'émission en cours à `now`
// (les titres sont en base64 chez Xtream, en clair chez certains panels), ou nil s'il n'y en a pas.
NSDictionary *ParseXtreamEPG(id json, NSTimeInterval now);
