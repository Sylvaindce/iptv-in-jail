#import "History.h"

static NSString *const kHistory = @"history"; // @[@{url, name, image, pos, dur}], le plus récent en premier
static NSString *const kWatched = @"watched"; // clés (MediaKey), les plus récentes en dernier
static const NSUInteger kHistoryMax = 20;
static const NSUInteger kWatchedMax = 2000;
static NSSet<NSString *> *gWatched; // copie en mémoire : IsWatched est appelé par chaque cellule affichée

static NSUserDefaults *Defaults(void) { return NSUserDefaults.standardUserDefaults; }

NSString *MediaKey(NSString *url) {
    if (!url) return nil;
    return [url stringByReplacingOccurrencesOfString:@"/(live|movie|series)/[^/]+/[^/]+/" withString:@"/$1/" options:NSRegularExpressionSearch range:NSMakeRange(0, url.length)];
}

// Les entrées de l'historique gardent l'URL complète (la rangée "Reprendre" doit pouvoir la lire) ; on les compare par clé.
static BOOL SameMedia(NSDictionary *d, NSString *key) { return [MediaKey(d[@"url"]) isEqualToString:key]; }

void RememberPosition(Channel *ch, double pos, double dur) {
    if (!ch.url || !isfinite(pos) || !isfinite(dur) || dur < 60) return; // direct : durée indéfinie
    NSMutableArray *h = [[Defaults() arrayForKey:kHistory] mutableCopy] ?: [NSMutableArray array];
    NSString *u = ch.url.absoluteString, *key = MediaKey(u);
    for (NSDictionary *d in [h copy]) if (SameMedia(d, key)) [h removeObject:d];
    if (pos >= 30 && pos < dur * 0.95) { // début ou fin de film : rien à reprendre
        [h insertObject:@{@"url": u, @"name": ch.name ?: @"", @"image": ch.image.absoluteString ?: @"", @"pos": @(pos), @"dur": @(dur)} atIndex:0];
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

NSArray<Channel *> *ResumeList(void) {
    NSMutableArray *out = [NSMutableArray array];
    for (NSDictionary *d in [Defaults() arrayForKey:kHistory]) {
        Channel *c = [Channel new];
        c.name = d[@"name"];
        c.url = [NSURL URLWithString:d[@"url"]];
        c.image = [d[@"image"] length] ? [NSURL URLWithString:d[@"image"]] : nil;
        c.group = @"";
        if (c.url) [out addObject:c];
    }
    return out;
}
