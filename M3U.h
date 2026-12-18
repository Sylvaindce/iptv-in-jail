#import <Foundation/Foundation.h>

@interface Channel : NSObject
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *group;
@property (nonatomic, strong) NSURL *url;
@property (nonatomic, copy) NSString *seriesID; // série Xtream : pas d'url, on ouvre la liste d'épisodes
@property (nonatomic) NSInteger rank;           // qualité : 1 SD (ou non indiquée), 2 HD, 3 FHD, 4 UHD/4K
@property (nonatomic, copy) NSArray<Channel *> *variants; // ligne regroupée : toutes les qualités, de la plus basse à la plus haute
@property (nonatomic, copy) NSString *badges;   // ligne regroupée : "SD · HD · FHD"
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

// `streams` et `cats` sont les JSON déjà décodés des deux actions de XtreamActions ; `cats` peut être nil.
// Retourne @[] si `streams` n'est pas une liste (ex. identifiants refusés).
// Séries : les Channel ont seriesID et pas d'url.
NSArray<Channel *> *ParseXtream(NSString *kind, id streams, id cats, NSString *server, NSString *user, NSString *pass);

// `info` : JSON de get_series_info. Épisodes triés par saison puis numéro.
NSArray<Channel *> *ParseXtreamEpisodes(id info, NSString *server, NSString *user, NSString *pass);
