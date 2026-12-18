#import <Foundation/Foundation.h>
#import "M3U.h"

extern NSString *const kUA;
extern NSString *const LibraryResetNotification; // la source active a changé : les écrans doivent se recharger

// Session HTTP partagée (User-Agent VLC : beaucoup de fournisseurs refusent celui d'iOS).
NSURLSession *Session(void);
// Un 403/404 renvoie du HTML que les parseurs ignorent : sans ça l'utilisateur ne verrait aucune cause.
NSError *HTTPError(NSURLResponse *r);

typedef void (^LibraryDone)(NSArray<Channel *> *list, NSError *err);

// Contenu de la source active, chargé une fois par type (@"live", @"movie", @"series") puis gardé en cache.
@interface Library : NSObject
@property (class, nonatomic, readonly) Library *shared;
- (NSArray<Channel *> *)cached:(NSString *)kind; // nil si pas encore chargé
// `done` est appelé sur le thread principal (liste vide = échec ou type non géré par la source).
// Les demandes simultanées pour un même type partagent une seule requête.
- (void)loadKind:(NSString *)kind refresh:(BOOL)refresh done:(LibraryDone)done;
// Source changée / modifiée / supprimée : vide le cache, ignore les réponses en vol, puis notifie.
- (void)reset;
@end

// Programme en cours d'une chaîne Xtream (Channel.epgID), chargé à la demande. À appeler depuis le thread principal.
// CachedEPG : texte déjà connu (@"" = pas de guide pour cette chaîne), nil si à charger.
NSString *CachedEPG(NSString *epgID);
// Réglage « Programme en cours » (activé par défaut) : désactivé, Direct n'envoie plus aucune requête de guide.
BOOL EPGEnabled(void);
void SetEPGEnabled(BOOL on);
// Clé API TMDB saisie dans Paramètres (vide : aucune requête vers TMDB). Stockée en clair dans NSUserDefaults, comme les mots de passe Xtream.
NSString *TMDBKey(void);
void SetTMDBKey(NSString *key);
// Interrupteur de Paramètres (activé par défaut) : désactivé, aucune requête vers TMDB même si une clé est saisie.
BOOL TMDBEnabled(void);
void SetTMDBEnabled(BOOL on);
// `done` reçoit le texte (@"" si rien). Au plus 3 requêtes à la fois, la plus récente d'abord.
void LoadEPG(NSString *epgID, void (^done)(NSString *text));
// Abandonne la demande si elle n'est pas encore partie (cellule sortie de l'écran).
void CancelEPG(NSString *epgID);

// Nom sans casse ni accents, pour la recherche (voir Channel.key).
NSString *FoldedKey(NSString *name);
