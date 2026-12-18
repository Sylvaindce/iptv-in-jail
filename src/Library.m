#import "Library.h"
#import "SourcesVC.h"

NSString *const kUA = @"VLC/3.0.20 LibVLC/3.0.20";
NSString *const LibraryResetNotification = @"LibraryReset";

NSURLSession *Session(void) {
    static NSURLSession *s;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSURLSessionConfiguration *c = NSURLSessionConfiguration.defaultSessionConfiguration;
        c.HTTPAdditionalHeaders = @{@"User-Agent": kUA};
        c.URLCache = nil; // les URL portent user et mot de passe : pas de copie sur disque (les listes ont leur propre cache, CacheRead)
        s = [NSURLSession sessionWithConfiguration:c];
    });
    return s;
}

NSError *HTTPError(NSURLResponse *r) {
    NSInteger code = [r isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)r).statusCode : 200;
    if (code < 400) return nil;
    NSString *msg = [NSString stringWithFormat:@"Le serveur a répondu HTTP %ld (accès refusé ou adresse incorrecte).", (long)code];
    return [NSError errorWithDomain:@"HTTP" code:code userInfo:@{NSLocalizedDescriptionKey: msg}];
}

// Nom replié (casse et accents) calculé une fois ici, hors du thread principal : la recherche ne fait plus que containsString.
NSString *FoldedKey(NSString *name) {
    return [name stringByFoldingWithOptions:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch locale:nil];
}

static NSArray<Channel *> *Keyed(NSArray<Channel *> *list) {
    for (Channel *c in list) c.key = FoldedKey(c.name);
    return list;
}

// --- Cache disque des réponses brutes : un lancement n'a plus à retélécharger ni reparser depuis le réseau. ---
// Clé = serveur + identifiants + action : changer de compte ne ressert jamais l'ancienne liste.
// shortcut: un mot de passe change => nouvelle clé, mais l'ancien fichier reste jusqu'à 7 jours ; purge au premier accès.

static const NSTimeInterval kCacheTTL = 6 * 3600;

static NSString *CachePath(NSString *key) {
    static NSString *dir;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        dir = [NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES).firstObject stringByAppendingPathComponent:@"lists"];
        NSFileManager *fm = NSFileManager.defaultManager;
        [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
        for (NSString *f in [fm contentsOfDirectoryAtPath:dir error:nil]) {
            NSString *p = [dir stringByAppendingPathComponent:f];
            if ([[[fm attributesOfItemAtPath:p error:nil] fileModificationDate] timeIntervalSinceNow] < -7 * 86400) [fm removeItemAtPath:p error:nil];
        }
    });
    uint64_t h = 5381; // djb2 : stable d'un lancement à l'autre, contrairement à -[NSString hash]
    for (const char *c = key.UTF8String; *c; c++) h = h * 33 + (unsigned char)*c;
    return [dir stringByAppendingPathComponent:[NSString stringWithFormat:@"%016llx", h]];
}

// Fichier mappé en mémoire : pas de copie de plusieurs dizaines de Mo dans le tas.
static NSData *CacheRead(NSString *key) {
    NSString *p = CachePath(key);
    NSDate *d = [[NSFileManager.defaultManager attributesOfItemAtPath:p error:nil] fileModificationDate];
    if (!d || -[d timeIntervalSinceNow] > kCacheTTL) return nil;
    return [NSData dataWithContentsOfFile:p options:NSDataReadingMappedIfSafe error:nil];
}

static void CacheWrite(NSString *key, NSData *d) { [d writeToFile:CachePath(key) atomically:YES]; }

// --- Programme en cours (get_short_epg), à la demande pour les cellules visibles. Thread principal uniquement. ---

static const NSTimeInterval kEPGTTL = 300;
static const NSInteger kEPGMax = 3; // beaucoup de fournisseurs limitent les connexions simultanées
static NSCache<NSString *, NSDictionary *> *gEPG;                     // id -> @{text, at}
static NSMutableArray<NSString *> *gEPGQueue;                         // en attente, le plus récent à la fin
static NSMutableDictionary<NSString *, NSMutableArray *> *gEPGWaiters;
static NSInteger gEPGRunning, gEPGGen;

static void EPGSetup(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{ gEPG = [NSCache new]; gEPGQueue = [NSMutableArray array]; gEPGWaiters = [NSMutableDictionary dictionary]; });
}

BOOL EPGEnabled(void) { return ![NSUserDefaults.standardUserDefaults boolForKey:@"epgOff"]; }
void SetEPGEnabled(BOOL on) { [NSUserDefaults.standardUserDefaults setBool:!on forKey:@"epgOff"]; }
BOOL TMDBEnabled(void) { return ![NSUserDefaults.standardUserDefaults boolForKey:@"tmdbOff"]; }
void SetTMDBEnabled(BOOL on) { [NSUserDefaults.standardUserDefaults setBool:!on forKey:@"tmdbOff"]; }
NSString *TMDBKey(void) { return [NSUserDefaults.standardUserDefaults stringForKey:@"tmdbKey"] ?: @""; }
void SetTMDBKey(NSString *key) { [NSUserDefaults.standardUserDefaults setObject:[key stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] forKey:@"tmdbKey"]; }

NSString *CachedEPG(NSString *eid) {
    EPGSetup();
    NSDictionary *e = [gEPG objectForKey:eid];
    return e && -[e[@"at"] timeIntervalSinceNow] < kEPGTTL ? e[@"text"] : nil;
}

static void EPGPump(void) {
    while (gEPGRunning < kEPGMax && gEPGQueue.count) {
        NSString *eid = gEPGQueue.lastObject;
        [gEPGQueue removeLastObject];
        NSDictionary *src = CurrentSource();
        NSURL *u = XtreamAPIURL(src[@"server"], src[@"user"], src[@"pass"], [NSString stringWithFormat:@"get_short_epg&stream_id=%ld&limit=4", (long)eid.integerValue]);
        void (^finish)(NSString *, NSInteger) = ^(NSString *text, NSInteger gen) {
            gEPGRunning--;
            if (gen == gEPGGen) {
                if (text) [gEPG setObject:@{@"text": text, @"at": NSDate.date} forKey:eid]; // nil = erreur réseau : on ne la garde pas 5 min
                NSArray *ws = gEPGWaiters[eid];
                [gEPGWaiters removeObjectForKey:eid];
                for (void (^w)(NSString *) in ws) w(text ?: @"");
            }
            EPGPump();
        };
        gEPGRunning++;
        NSInteger gen = gEPGGen;
        if (!u) { finish(@"", gen); return; }
        [[Session() dataTaskWithURL:u completionHandler:^(NSData *d, NSURLResponse *r, NSError *e) {
            NSDictionary *p = d && !e ? ParseXtreamEPG([NSJSONSerialization JSONObjectWithData:d options:0 error:nil], NSDate.date.timeIntervalSince1970) : nil;
            NSString *text = e || HTTPError(r) ? nil : @"";
            if (p) {
                NSTimeInterval stop = [p[@"stop"] doubleValue];
                if (stop > 0) {
                    NSDateFormatter *f = [NSDateFormatter new];
                    f.dateFormat = @"HH:mm";
                    text = [NSString stringWithFormat:@"%@ · jusqu'à %@", p[@"title"], [f stringFromDate:[NSDate dateWithTimeIntervalSince1970:stop]]];
                } else text = p[@"title"];
            }
            dispatch_async(dispatch_get_main_queue(), ^{ finish(text, gen); });
        }] resume];
    }
}

void LoadEPG(NSString *eid, void (^done)(NSString *)) {
    EPGSetup();
    if (!eid.length) return;
    NSMutableArray *w = gEPGWaiters[eid];
    if (w) { [w addObject:[done copy]]; return; } // déjà en file ou en cours
    gEPGWaiters[eid] = [NSMutableArray arrayWithObject:[done copy]];
    [gEPGQueue addObject:eid];
    EPGPump();
}

void CancelEPG(NSString *eid) {
    EPGSetup();
    NSUInteger i = eid ? [gEPGQueue indexOfObject:eid] : NSNotFound;
    if (i == NSNotFound) return; // déjà partie : la réponse remplira le cache
    [gEPGQueue removeObjectAtIndex:i];
    [gEPGWaiters removeObjectForKey:eid];
}

@interface Library ()
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSArray<Channel *> *> *lists;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSMutableArray *> *waiting; // type -> LibraryDone en attente
@property (nonatomic) NSInteger gen; // incrémenté à chaque reset : une réponse d'une génération passée est ignorée
@end

@implementation Library

+ (Library *)shared {
    static Library *l;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        l = [Library new];
        l.lists = [NSMutableDictionary dictionary];
        l.waiting = [NSMutableDictionary dictionary];
    });
    return l;
}

- (NSArray<Channel *> *)cached:(NSString *)kind { return self.lists[kind]; }

- (void)reset {
    self.gen++;
    [self.lists removeAllObjects];
    [self.waiting removeAllObjects];
    EPGSetup();
    gEPGGen++; // les réponses en vol de l'ancienne source sont ignorées
    [gEPG removeAllObjects]; [gEPGQueue removeAllObjects]; [gEPGWaiters removeAllObjects];
    [NSNotificationCenter.defaultCenter postNotificationName:LibraryResetNotification object:nil];
}

- (void)loadKind:(NSString *)kind refresh:(BOOL)refresh done:(LibraryDone)done {
    if (refresh) [self.lists removeObjectForKey:kind];
    NSArray *hit = self.lists[kind];
    if (hit) { done(hit, nil); return; }
    NSMutableArray *w = self.waiting[kind];
    if (w) { [w addObject:[done copy]]; return; }

    NSDictionary *src = CurrentSource();
    BOOL xtream = [src[@"type"] isEqualToString:@"xtream"];
    NSURL *m3u = [src[@"type"] isEqualToString:@"m3u"] ? [NSURL URLWithString:src[@"url"] ?: @""] : nil;
    if (!xtream && !([m3u.scheme hasPrefix:@"http"] && [kind isEqualToString:@"live"])) { done(@[], nil); return; } // pas de source, ou film/série en M3U

    self.waiting[kind] = [NSMutableArray arrayWithObject:[done copy]];
    NSInteger gen = self.gen;
    void (^finish)(NSArray<Channel *> *, NSError *) = ^(NSArray<Channel *> *list, NSError *err) { // thread principal
        if (gen != self.gen) return;
        NSArray *ws = self.waiting[kind];
        [self.waiting removeObjectForKey:kind];
        if (list.count) self.lists[kind] = list;
        for (LibraryDone b in ws) b(list, err);
    };

    if (!xtream) {
        NSString *ck = m3u.absoluteString;
        void (^handle)(NSData *, NSURLResponse *, NSError *) = ^(NSData *d, NSURLResponse *r, NSError *e) {
            NSString *text = d ? ([[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding]
                                  ?: [[NSString alloc] initWithData:d encoding:NSISOLatin1StringEncoding]) : nil;
            NSArray *list = text ? Keyed(GroupByQuality(ParseM3U(text))) : @[];
            NSError *err = e ?: HTTPError(r);
            if (r && !err && list.count) CacheWrite(ck, d); // r nul = lu depuis le cache
            dispatch_async(dispatch_get_main_queue(), ^{ finish(list, err); });
        };
        NSData *hit = refresh ? nil : CacheRead(ck);
        if (hit) dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{ handle(hit, nil, nil); });
        else [[Session() dataTaskWithURL:m3u completionHandler:handle] resume];
        return;
    }

    // Contenu et catégories en parallèle ; les catégories sont facultatives (sinon groupe "Autres").
    NSArray<NSString *> *names = XtreamActions(kind);
    NSDictionary<NSString *, NSString *> *actions = @{@"streams": names[0], @"cats": names[1]};
    NSMutableDictionary *json = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSString *, NSData *> *fresh = [NSMutableDictionary dictionary]; // réponses réseau valides, à mettre en cache si le parsing réussit
    __block NSError *err = nil;
    dispatch_group_t g = dispatch_group_create();
    for (NSString *k in actions) {
        NSURL *u = XtreamAPIURL(src[@"server"], src[@"user"], src[@"pass"], actions[k]);
        if (!u) continue;
        NSString *ck = [NSString stringWithFormat:@"%@|%@|%@|%@", src[@"server"], src[@"user"], src[@"pass"], actions[k]];
        NSData *hit = refresh ? nil : CacheRead(ck);
        if (hit) {
            id j = [k isEqualToString:@"streams"] ? hit : [NSJSONSerialization JSONObjectWithData:hit options:0 error:nil];
            if (j) { json[k] = j; continue; }
        }
        dispatch_group_enter(g);
        [[Session() dataTaskWithURL:u completionHandler:^(NSData *d, NSURLResponse *r, NSError *e) {
            // Le contenu reste en données brutes : ParseXtream le lit objet par objet (mémoire du 1 Go de l'iPad mini).
            id j = !d.length ? nil : [k isEqualToString:@"streams"] ? d : [NSJSONSerialization JSONObjectWithData:d options:0 error:nil];
            NSError *he = e ?: HTTPError(r);
            // Seule l'erreur des flux compte : un refus sur les catégories (connexion limitée) ne doit ni bloquer le cache ni masquer la liste.
            @synchronized (json) { if (j) json[k] = j; if (he) { if ([k isEqualToString:@"streams"]) err = he; } else if (j) fresh[ck] = d; }
            dispatch_group_leave(g);
        }] resume];
    }
    dispatch_group_notify(g, dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSArray *list;
        @autoreleasepool {
            list = ParseXtream(kind, json[@"streams"], json[@"cats"], src[@"server"], src[@"user"], src[@"pass"]);
            if (list.count && !err) for (NSString *ck in fresh) CacheWrite(ck, fresh[ck]);
            [fresh removeAllObjects];
            [json removeAllObjects]; // libère les données brutes avant la suite
            list = GroupByQuality(list); // "Film (HD)" et "Film (4K)" deviennent une seule affiche
            Keyed(list);
        }
        dispatch_async(dispatch_get_main_queue(), ^{ finish(list, err); });
    });
}

@end
