#import "History.h"

static NSString *const kHistory = @"history"; // @[@{url, name, image, pos, dur}], le plus récent en premier
static NSString *const kWatched = @"watched"; // clés (MediaKey), les plus récentes en dernier
static const NSUInteger kHistoryMax = 20;
static const NSUInteger kWatchedMax = 2000;
static NSSet<NSString *> *gWatched; // copie en mémoire : IsWatched est appelé par chaque cellule affichée

static NSUserDefaults *Defaults(void) { return NSUserDefaults.standardUserDefaults; }

// Seul le schéma Xtream (/<type>/<user>/<pass>/<id numérique>.<ext>) est réduit : une URL M3U comme /live/bbc/hd/index.m3u8 garde son chemin, sinon deux chaînes auraient la même clé.
NSString *MediaKey(NSString *url) {
    if (!url) return nil;
    static NSRegularExpression *re;
    static NSCache *memo; // appelée par chaque cellule, par chaque chaîne du direct (10 à 30 000) et par chaque entrée d'historique : la regex ne tourne qu'une fois par URL
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        re = [NSRegularExpression regularExpressionWithPattern:@"/(live|movie|series)/[^/]+/[^/]+/(\\d+\\.[A-Za-z0-9]+)$" options:0 error:nil];
        memo = [NSCache new];
        memo.countLimit = 40000;
    });
    NSString *k = [memo objectForKey:url];
    if (!k) { k = [re stringByReplacingMatchesInString:url options:0 range:NSMakeRange(0, url.length) withTemplate:@"/$1/$2"]; [memo setObject:k forKey:url]; }
    return k;
}

// Les entrées de l'historique gardent l'URL complète (la rangée "Reprendre" doit pouvoir la lire) ; on les compare par clé.
static BOOL SameMedia(NSDictionary *d, NSString *key) { return [MediaKey(d[@"url"]) isEqualToString:key]; }

void RememberPosition(Channel *ch, double pos, double dur) {
    if (!ch.url || !isfinite(pos) || !isfinite(dur) || dur < 60) return; // direct : durée indéfinie
    NSMutableArray *h = [[Defaults() arrayForKey:kHistory] mutableCopy] ?: [NSMutableArray array];
    NSString *u = ch.url.absoluteString, *key = MediaKey(u);
    NSString *sid = ch.series.seriesID;
    for (NSDictionary *d in [h copy]) if (SameMedia(d, key) || (sid && [d[@"sid"] isEqualToString:sid])) [h removeObject:d]; // une série = une seule entrée : son dernier épisode
    if (pos >= 30 && pos < dur * 0.95) { // début ou fin de film : rien à reprendre
        NSMutableDictionary *e = [@{@"url": u, @"name": ch.name ?: @"", @"image": ch.image.absoluteString ?: @"", @"pos": @(pos), @"dur": @(dur)} mutableCopy];
        if (sid) { e[@"sid"] = sid; e[@"sname"] = ch.series.name ?: @""; e[@"simage"] = ch.series.image.absoluteString ?: @""; }
        [h insertObject:e atIndex:0];
        if (h.count > kHistoryMax) [h removeObjectsInRange:NSMakeRange(kHistoryMax, h.count - kHistoryMax)];
    }
    [Defaults() setObject:h forKey:kHistory];
    if (pos >= dur * 0.95 && !IsWatched(ch)) SetWatched(ch, YES);
}

BOOL IsWatched(Channel *ch) {
    if (!gWatched) {
        NSMutableSet *s = [NSMutableSet set];
        for (NSString *u in [Defaults() arrayForKey:kWatched] ?: @[]) [s addObject:MediaKey(u)]; // migre les anciennes URL complètes
        gWatched = s;
    }
    for (Channel *v in ch.variants ?: @[ch]) if (v.url && [gWatched containsObject:MediaKey(v.url.absoluteString)]) return YES;
    return NO;
}

void SetWatched(Channel *ch, BOOL on) {
    NSString *key = MediaKey(ch.url.absoluteString);
    if (!key) return;
    NSMutableArray *a = [NSMutableArray array];
    for (NSString *u in [Defaults() arrayForKey:kWatched] ?: @[]) if (![MediaKey(u) isEqualToString:key]) [a addObject:MediaKey(u)];
    if (on) {
        [a addObject:key];
        if (a.count > kWatchedMax) [a removeObjectsInRange:NSMakeRange(0, a.count - kWatchedMax)];
        NSMutableArray *h = [[Defaults() arrayForKey:kHistory] mutableCopy]; // vu : plus rien à reprendre
        for (NSDictionary *d in [h copy]) if (SameMedia(d, key)) [h removeObject:d];
        if (h) [Defaults() setObject:h forKey:kHistory];
    }
    [Defaults() setObject:a forKey:kWatched];
    gWatched = nil;
}

static NSDictionary *Entry(Channel *ch) {
    NSString *key = MediaKey(ch.url.absoluteString);
    if (!key) return nil;
    for (NSDictionary *d in [Defaults() arrayForKey:kHistory]) if (SameMedia(d, key)) return d;
    return nil;
}

double ResumeFraction(Channel *ch) {
    NSDictionary *d = Entry(ch);
    return [d[@"dur"] doubleValue] > 0 ? MIN([d[@"pos"] doubleValue] / [d[@"dur"] doubleValue], 1) : 0;
}

NSTimeInterval ResumePosition(Channel *ch) { return [Entry(ch)[@"pos"] doubleValue]; }

// Film Xtream : l'identifiant du flux est celui de get_vod_info.
static NSRegularExpression *VODRegex(void) {
    static NSRegularExpression *re;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ re = [NSRegularExpression regularExpressionWithPattern:@"/movie/[^/]+/[^/]+/(\\d+)\\.[A-Za-z0-9]+$" options:0 error:nil]; });
    return re;
}

NSArray<Channel *> *ResumeList(void) {
    NSMutableArray *out = [NSMutableArray array];
    for (NSDictionary *d in [Defaults() arrayForKey:kHistory]) {
        Channel *c = [Channel new];
        c.name = d[@"name"];
        c.url = [NSURL URLWithString:d[@"url"]];
        c.image = [d[@"image"] length] ? [NSURL URLWithString:d[@"image"]] : nil;
        c.group = @"";
        NSTextCheckingResult *m = [VODRegex() firstMatchInString:d[@"url"] options:0 range:NSMakeRange(0, [d[@"url"] length])];
        if (m) c.vodID = [d[@"url"] substringWithRange:[m rangeAtIndex:1]]; // un film rouvre sa fiche
        if ([d[@"sid"] length]) { // un épisode : la fiche de sa série, avec l'épisode en sous-titre ; sans identifiant (ancienne entrée) il se lance directement
            c.seriesID = d[@"sid"];
            c.name = [d[@"sname"] length] ? d[@"sname"] : c.name;
            c.image = [d[@"simage"] length] ? [NSURL URLWithString:d[@"simage"]] : c.image;
            c.badges = d[@"name"];
        }
        if (c.url) [out addObject:c];
    }
    return out;
}
