#import <Foundation/Foundation.h>
#import "M3U.h"

extern NSString *const FavoritesChangedNotification;

// Favoris de la source active (chaînes, films, séries), stockés dans NSUserDefaults.
BOOL IsFavorite(Channel *ch);
void ToggleFavorite(Channel *ch); // ajoute ou retire, puis notifie
// Films et séries favoris (le plus récent d'abord), reconstruits depuis ce qui a été enregistré : pour l'accueil.
// La liste est la même instance tant que les favoris ne changent pas.
NSArray<Channel *> *FavoriteList(void);
void ForgetFavorites(NSString *sourceID); // source supprimée : retire ses favoris
