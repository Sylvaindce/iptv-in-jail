#import <Foundation/Foundation.h>

@interface Channel : NSObject
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *group;
@property (nonatomic, strong) NSURL *url;
@end

// Parse une playlist M3U/M3U8 étendue. Les entrées sans URL valide sont ignorées.
NSArray<Channel *> *ParseM3U(NSString *text);

// Nettoie la saisie Xtream : `server` peut être "hote:port", l'URL du panel (avec sous-dossier) ou
// une URL get.php/player_api.php complète ; si user/pass sont vides, ils sont lus dans cette URL.
// Retourne @{server, user, pass}, ou nil si le serveur est invalide.
NSDictionary *XtreamNormalize(NSString *server, NSString *user, NSString *pass);

// Xtream Codes (server déjà normalisé). nil si le serveur est invalide.
// action : get_live_streams, get_live_categories...
NSURL *XtreamAPIURL(NSString *server, NSString *user, NSString *pass, NSString *action);

// `streams` et `cats` sont les JSON déjà décodés des deux actions ci-dessus ; `cats` peut être nil.
// Retourne @[] si `streams` n'est pas un tableau (ex. identifiants refusés).
NSArray<Channel *> *ParseXtreamLive(id streams, id cats, NSString *server, NSString *user, NSString *pass);
