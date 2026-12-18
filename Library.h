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

// Nom sans casse ni accents, pour la recherche (voir Channel.key).
NSString *FoldedKey(NSString *name);
