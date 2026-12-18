#import "Favorites.h"
#import "History.h"
#import "SourcesVC.h"

NSString *const FavoritesChangedNotification = @"FavoritesChanged";
static NSString *const kFav = @"favorites"; // @[@{src, id, name, group, image, url, vodID, seriesID}], le plus récent en premier

static NSUserDefaults *Defaults(void) { return NSUserDefaults.standardUserDefaults; }

// Une ligne fusionnée est identifiée par sa version la plus basse.
// shortcut: si le fournisseur ajoute une version plus basse plus tard, le favori est perdu ; on ne le recolle pas.
static NSString *FavKey(Channel *c) {
    Channel *x = c.variants.firstObject ?: c;
    return x.vodID ? [@"m" stringByAppendingString:x.vodID] : x.seriesID ? [@"s" stringByAppendingString:x.seriesID] : MediaKey(x.url.absoluteString); // sans identifiants : changer le mot de passe ne perd pas les favoris du direct
}

static NSSet<NSString *> *gKeys;     // identifiants de la source active
static NSString *gKeysSrc;
static NSArray<Channel *> *gList;

static NSSet<NSString *> *Keys(void) {
    NSString *src = CurrentSourceID() ?: @"";
    if (gKeys && [gKeysSrc isEqualToString:src]) return gKeys;
    NSMutableSet *s = [NSMutableSet set];
    for (NSDictionary *d in [Defaults() arrayForKey:kFav]) if ([d[@"src"] isEqualToString:src]) [s addObject:MediaKey(d[@"id"])];
    gKeys = s; gKeysSrc = src; gList = nil;
    return s;
}

void ForgetFavorites(NSString *src) {
    NSArray *all = [Defaults() arrayForKey:kFav];
    NSArray *kept = [all filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"src != %@", src]];
    if (kept.count == all.count) return;
    [Defaults() setObject:kept forKey:kFav];
    gKeys = nil; gList = nil;
}

BOOL IsFavorite(Channel *ch) {
    NSSet *k = Keys();
    return k.count && [k containsObject:FavKey(ch) ?: @""];
}

void ToggleFavorite(Channel *ch) {
    NSString *id_ = FavKey(ch), *src = CurrentSourceID();
    if (!id_ || !src) return;
    NSMutableArray *a = [[Defaults() arrayForKey:kFav] mutableCopy] ?: [NSMutableArray array];
    BOOL removed = NO;
    for (NSDictionary *d in [a copy])
        if ([d[@"src"] isEqualToString:src] && [MediaKey(d[@"id"]) isEqualToString:id_]) { [a removeObject:d]; removed = YES; }
    if (!removed) {
        Channel *x = ch.variants.firstObject ?: ch;
        [a insertObject:@{@"src": src, @"id": id_, @"name": ch.name ?: @"", @"group": ch.group ?: @"", @"image": ch.image.absoluteString ?: @"",
                          @"url": x.url.absoluteString ?: @"", @"vodID": x.vodID ?: @"", @"seriesID": x.seriesID ?: @""} atIndex:0];
    }
    [Defaults() setObject:a forKey:kFav];
    gKeys = nil; gList = nil;
    [NSNotificationCenter.defaultCenter postNotificationName:FavoritesChangedNotification object:nil];
}

NSArray<Channel *> *FavoriteList(void) {
    Keys();
    if (gList) return gList;
    NSMutableArray *out = [NSMutableArray array];
    for (NSDictionary *d in [Defaults() arrayForKey:kFav]) {
        if (![d[@"src"] isEqualToString:gKeysSrc] || !([d[@"vodID"] length] || [d[@"seriesID"] length])) continue;
        Channel *c = [Channel new];
        c.name = d[@"name"];
        c.group = d[@"group"];
        c.image = [d[@"image"] length] ? [NSURL URLWithString:d[@"image"]] : nil;
        c.url = [d[@"url"] length] ? [NSURL URLWithString:d[@"url"]] : nil;
        c.vodID = [d[@"vodID"] length] ? d[@"vodID"] : nil;
        c.seriesID = [d[@"seriesID"] length] ? d[@"seriesID"] : nil;
        [out addObject:c];
    }
    gList = out;
    return out;
}
