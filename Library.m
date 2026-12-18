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
        [[Session() dataTaskWithURL:m3u completionHandler:^(NSData *d, NSURLResponse *r, NSError *e) {
            NSString *text = d ? ([[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding]
                                  ?: [[NSString alloc] initWithData:d encoding:NSISOLatin1StringEncoding]) : nil;
            NSArray *list = text ? Keyed(GroupByQuality(ParseM3U(text))) : @[];
            NSError *err = e ?: HTTPError(r);
            dispatch_async(dispatch_get_main_queue(), ^{ finish(list, err); });
        }] resume];
        return;
    }

    // Contenu et catégories en parallèle ; les catégories sont facultatives (sinon groupe "Autres").
    NSArray<NSString *> *names = XtreamActions(kind);
    NSDictionary<NSString *, NSString *> *actions = @{@"streams": names[0], @"cats": names[1]};
    NSMutableDictionary *json = [NSMutableDictionary dictionary];
    __block NSError *err = nil;
    dispatch_group_t g = dispatch_group_create();
    for (NSString *k in actions) {
        NSURL *u = XtreamAPIURL(src[@"server"], src[@"user"], src[@"pass"], actions[k]);
        if (!u) continue;
        dispatch_group_enter(g);
        [[Session() dataTaskWithURL:u completionHandler:^(NSData *d, NSURLResponse *r, NSError *e) {
            // Le contenu reste en données brutes : ParseXtream le lit objet par objet (mémoire du 1 Go de l'iPad mini).
            id j = !d.length ? nil : [k isEqualToString:@"streams"] ? d : [NSJSONSerialization JSONObjectWithData:d options:0 error:nil];
            NSError *he = e ?: HTTPError(r);
            @synchronized (json) { if (j) json[k] = j; if (he) err = he; }
            dispatch_group_leave(g);
        }] resume];
    }
    dispatch_group_notify(g, dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSArray *list;
        @autoreleasepool {
            list = ParseXtream(kind, json[@"streams"], json[@"cats"], src[@"server"], src[@"user"], src[@"pass"]);
            [json removeAllObjects]; // libère les données brutes avant la suite
            if ([kind isEqualToString:@"live"]) list = GroupByQuality(list); // films/séries : un titre n'a pas de variantes SD/HD
            Keyed(list);
        }
        dispatch_async(dispatch_get_main_queue(), ^{ finish(list, err); });
    });
}

@end
