#import "M3U.h"

@implementation Channel
@end

static NSString *Attr(NSString *line, NSString *key) {
    NSRange r = [line rangeOfString:[key stringByAppendingString:@"=\""]];
    if (r.location == NSNotFound) return nil;
    NSUInteger s = NSMaxRange(r);
    NSRange e = [line rangeOfString:@"\"" options:0 range:NSMakeRange(s, line.length - s)];
    return e.location == NSNotFound ? nil : [line substringWithRange:NSMakeRange(s, e.location - s)];
}

// Le nom suit la première virgule hors guillemets (les attributs peuvent en contenir).
static NSString *TitleOf(NSString *line) {
    BOOL quoted = NO;
    for (NSUInteger i = 0; i < line.length; i++) {
        unichar c = [line characterAtIndex:i];
        if (c == '"') quoted = !quoted;
        else if (c == ',' && !quoted)
            return [[line substringFromIndex:i + 1] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    }
    return @"";
}

// Encodage strict (ASCII sûr) : un "+", "&" ou "=" dans le mot de passe casserait la requête.
static NSString *Enc(NSString *s) {
    NSCharacterSet *ok = [NSCharacterSet characterSetWithCharactersInString:
        @"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"];
    return [s stringByAddingPercentEncodingWithAllowedCharacters:ok];
}

// Ramène n'importe quelle saisie (hote:port, URL de panel, get.php?username=..., player_api.php...)
// à scheme://hote[:port][/sous-dossier]. `query` reçoit les paramètres d'origine (username, password).
static NSURLComponents *XtreamBase(NSString *server, NSDictionary **query) {
    server = [(server ?: @"") stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (![server containsString:@"://"]) server = [@"http://" stringByAppendingString:server];
    NSURLComponents *c = [NSURLComponents componentsWithString:server];
    if (!c.host.length || ![c.scheme hasPrefix:@"http"]) return nil;
    if (query) {
        NSMutableDictionary *q = [NSMutableDictionary dictionary];
        for (NSURLQueryItem *i in c.queryItems) if (i.value) q[i.name] = i.value;
        *query = q;
    }
    NSString *p = c.percentEncodedPath;
    if ([p.pathExtension isEqualToString:@"php"]) p = p.stringByDeletingLastPathComponent;
    while ([p hasSuffix:@"/"]) p = [p substringToIndex:p.length - 1];
    c.percentEncodedPath = p;
    c.query = nil;
    c.fragment = nil;
    return c;
}

NSDictionary *XtreamNormalize(NSString *server, NSString *user, NSString *pass) {
    NSDictionary *q = nil;
    NSURLComponents *c = XtreamBase(server, &q);
    if (!c) return nil;
    if (!user.length) user = q[@"username"] ?: @"";
    if (!pass.length) pass = q[@"password"] ?: @"";
    return @{@"server": c.URL.absoluteString, @"user": user, @"pass": pass};
}

// Certains panels renvoient un dictionnaire {"0":{...},"1":{...}} au lieu d'un tableau.
static NSArray *Items(id v) {
    return [v isKindOfClass:NSArray.class] ? v : [v isKindOfClass:NSDictionary.class] ? [v allValues] : nil;
}

// Le JSON Xtream mélange nombres et chaînes selon les panels.
static NSString *Str(id v) {
    return [v isKindOfClass:NSString.class] ? v : [v isKindOfClass:NSNumber.class] ? [v stringValue] : nil;
}

// Premier texte non vide : `Str(a) ?: Str(b)` ne suffit pas, "" n'est pas nil.
static NSString *First(id a, id b) {
    NSString *x = Str(a);
    return x.length ? x : Str(b);
}

static NSURL *ImageURL(id v) {
    NSString *s = Str(v);
    NSURL *u = s.length ? [NSURL URLWithString:s] : nil;
    return [u.scheme hasPrefix:@"http"] ? u : nil;
}

NSURL *XtreamAPIURL(NSString *server, NSString *user, NSString *pass, NSString *action) {
    NSURLComponents *c = XtreamBase(server, NULL);
    if (!c) return nil;
    c.percentEncodedPath = [c.percentEncodedPath stringByAppendingString:@"/player_api.php"];
    c.percentEncodedQuery = [NSString stringWithFormat:@"username=%@&password=%@&action=%@", Enc(user), Enc(pass), action];
    return c.URL;
}

NSArray<NSString *> *XtreamActions(NSString *kind) {
    if ([kind isEqualToString:@"movie"]) return @[@"get_vod_streams", @"get_vod_categories"];
    if ([kind isEqualToString:@"series"]) return @[@"get_series", @"get_series_categories"];
    return @[@"get_live_streams", @"get_live_categories"];
}

// Extension du conteneur telle que déclarée par le panel (mp4 si absente). Player.m décide comment lire mkv/avi.
static NSString *VODExt(NSString *ext) { return ext.length ? ext.lowercaseString : @"mp4"; }

// type : live / movie / series ; file : "<id>.<ext>" déjà encodé.
static NSURL *MediaURL(NSURLComponents *base, NSString *prefix, NSString *type, NSString *user, NSString *pass, NSString *file) {
    base.percentEncodedPath = [NSString stringWithFormat:@"%@/%@/%@/%@/%@", prefix, type, Enc(user), Enc(pass), file];
    return base.URL;
}

// Appelle `each` pour chaque objet d'un tableau JSON, un par un, en libérant chacun aussitôt.
// Retourne NO si `data` n'est pas un tableau : l'appelant retombe alors sur le décodage complet.
static BOOL EachJSONObject(NSData *data, void (^each)(NSDictionary *)) {
    const unsigned char *b = data.bytes; // non signé : isspace() est indéfini pour les octets négatifs
    NSUInteger n = data.length, i = 0, start = 0;
    if (n >= 3 && b[0] == 0xEF && b[1] == 0xBB && b[2] == 0xBF) i = 3; // BOM UTF-8 que certains panels ajoutent
    while (i < n && isspace(b[i])) i++;
    if (i >= n || b[i] != '[') return NO;
    int depth = 0;
    BOOL inString = NO, escaped = NO;
    for (i++; i < n; i++) {
        char c = b[i];
        if (inString) {
            if (escaped) escaped = NO;
            else if (c == '\\') escaped = YES;
            else if (c == '"') inString = NO;
            continue;
        }
        if (c == '"') inString = YES;
        else if (c == '{' || c == '[') { if (depth++ == 0) start = i; }
        else if (c == '}' || c == ']') {
            if (--depth < 0) break; // "]" final
            if (depth > 0) continue;
            @autoreleasepool {
                NSData *piece = [NSData dataWithBytesNoCopy:(void *)(b + start) length:i - start + 1 freeWhenDone:NO];
                id o = [NSJSONSerialization JSONObjectWithData:piece options:0 error:nil];
                if ([o isKindOfClass:NSDictionary.class]) each(o);
            }
        }
    }
    return YES;
}

NSArray<Channel *> *ParseXtream(NSString *kind, id streams, id cats, NSString *server, NSString *user, NSString *pass) {
    NSURLComponents *base = XtreamBase(server, NULL);
    if (!base) return @[];
    BOOL series = [kind isEqualToString:@"series"], movie = [kind isEqualToString:@"movie"];
    NSString *prefix = base.percentEncodedPath;
    NSMutableDictionary *names = [NSMutableDictionary dictionary];
    for (id c in Items(cats) ?: @[]) {
        if (![c isKindOfClass:NSDictionary.class]) continue;
        NSString *i = Str(c[@"category_id"]), *n = Str(c[@"category_name"]);
        if (i && n) names[i] = n;
    }
    NSMutableArray *out = [NSMutableArray array];
    void (^add)(id) = ^(id s) {
        if (![s isKindOfClass:NSDictionary.class]) return;
        NSString *sid = Str(s[series ? @"series_id" : @"stream_id"]);
        if (!sid.length) return;
        Channel *ch = [Channel new];
        ch.name = Str(s[@"name"]) ?: sid;
        ch.group = names[Str(s[@"category_id"]) ?: @""] ?: @"Autres";
        ch.image = ImageURL(s[series ? @"cover" : @"stream_icon"]);
        ch.rating = Str(s[@"rating"]);
        ch.plot = Str(s[@"plot"]);
        ch.added = Str(s[series ? @"last_modified" : @"added"]).integerValue;
        if (movie) ch.vodID = sid;
        else if (!series) ch.epgID = sid;
        if (series) ch.seriesID = sid;
        else {
            NSString *ext = movie ? VODExt(Str(s[@"container_extension"])) : @"m3u8";
            ch.url = MediaURL(base, prefix, movie ? @"movie" : @"live", user, pass, [NSString stringWithFormat:@"%@.%@", Enc(sid), ext]);
        }
        [out addObject:ch];
    };
    if ([streams isKindOfClass:NSData.class]) {
        if (EachJSONObject(streams, add)) return out;
        streams = [NSJSONSerialization JSONObjectWithData:streams options:0 error:nil];
    }
    NSArray *list = Items(streams);
    if (!list) return @[];
    for (id s in list) add(s);
    return out;
}

static NSString *Decode64(NSString *s) {
    NSData *d = s.length ? [[NSData alloc] initWithBase64EncodedString:s options:0] : nil;
    NSString *t = d ? [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding] : nil;
    return t.length ? t : s; // pas du base64 valide : texte en clair
}

NSDictionary *ParseXtreamEPG(id json, NSTimeInterval now) {
    NSArray *l = [json isKindOfClass:NSDictionary.class] ? json[@"epg_listings"] : nil;
    if (![l isKindOfClass:NSArray.class]) return nil;
    for (id e in l) {
        if (![e isKindOfClass:NSDictionary.class]) continue;
        NSString *title = Decode64(Str(e[@"title"]));
        double start = Str(e[@"start_timestamp"]).doubleValue, stop = Str(e[@"stop_timestamp"]).doubleValue;
        if (!title.length) continue;
        if (stop > 0 ? (start <= now && now < stop) : start == 0) return @{@"title": title, @"stop": @(stop)};
    }
    return nil;
}

// Durée d'un épisode ou d'un film : `duration_secs`, sinon "HH:MM:SS" ou "MM:SS" dans `duration`.
static NSInteger EpisodeSeconds(NSDictionary *info) {
    NSInteger n = Str(info[@"duration_secs"]).integerValue;
    if (n > 0) return n;
    for (NSString *p in [Str(info[@"duration"]) componentsSeparatedByString:@":"]) n = n * 60 + p.integerValue;
    return n;
}

NSDictionary<NSNumber *, NSString *> *ParseXtreamSeasons(id json) {
    id list = [json isKindOfClass:NSDictionary.class] ? json[@"seasons"] : nil;
    NSMutableDictionary *o = [NSMutableDictionary dictionary];
    if (![list isKindOfClass:NSArray.class]) return o;
    for (id s in list) {
        if (![s isKindOfClass:NSDictionary.class]) continue;
        NSString *ov = [Str(s[@"overview"]) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (ov.length && s[@"season_number"]) o[@(Str(s[@"season_number"]).integerValue)] = ov;
    }
    return o;
}

NSDictionary *ParseXtreamInfo(id json) {
    id i = [json isKindOfClass:NSDictionary.class] ? json[@"info"] : nil;
    if (![i isKindOfClass:NSDictionary.class]) return nil;
    id bd = i[@"backdrop_path"]; // tableau ou chaîne selon le panel
    if ([bd isKindOfClass:NSArray.class]) bd = [bd firstObject];
    NSMutableDictionary *o = [NSMutableDictionary dictionary];
    NSString *plot = First(i[@"plot"], i[@"description"]), *rating = Str(i[@"rating"]);
    NSURL *b = ImageURL(bd);
    if (plot.length) o[@"plot"] = plot;
    if (rating.length) o[@"rating"] = rating;
    if (b) o[@"backdrop"] = b;
    NSInteger secs = EpisodeSeconds(i);
    if (secs > 0) o[@"duration"] = @(secs);
    for (NSString *k in @[@"tmdb", @"tmdb_id"]) { // identifiant TMDB : numérique, "0" ou vide = inconnu
        NSString *t = Str(i[k]);
        if (t.integerValue > 0) { o[@"tmdb"] = [NSString stringWithFormat:@"%ld", (long)t.integerValue]; break; }
    }
    NSString *genre = [Str(i[@"genre"]) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (genre.length) o[@"genre"] = genre;
    for (NSString *k in @[@"releasedate", @"releaseDate", @"release_date"]) { // "2026-12-03" : on garde l'année
        NSString *d = Str(i[k]);
        if (d.length >= 4 && [d substringToIndex:4].integerValue > 1800) { o[@"year"] = [d substringToIndex:4]; break; }
    }
    NSString *dir = [Str(i[@"director"]) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (dir.length) o[@"director"] = dir;
    NSMutableArray *names = [NSMutableArray array]; // distribution : les 5 premiers noms
    for (NSString *n in [First(i[@"cast"], i[@"actors"]) componentsSeparatedByString:@","]) {
        NSString *nm = [n stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (nm.length && names.count < 5) [names addObject:nm];
    }
    if (names.count) o[@"cast"] = [names componentsJoinedByString:@", "];
    NSString *t = First(i[@"youtube_trailer"], i[@"trailer"]); // identifiant de vidéo, ou lien complet selon le panel
    if ([t hasPrefix:@"http"]) o[@"trailer"] = [NSURL URLWithString:t];
    else if (t.length && [t rangeOfString:@"^[A-Za-z0-9_-]{6,20}$" options:NSRegularExpressionSearch].location != NSNotFound) // t.length : sur nil, rangeOfString: renvoie {0,0}, pas NSNotFound
        o[@"trailer"] = [NSURL URLWithString:[@"https://www.youtube.com/watch?v=" stringByAppendingString:t]];
    return o;
}

NSURLRequest *TMDBRequest(NSString *path, NSString *key) {
    if (!key.length) return nil;
    BOOL v4 = key.length > 40;
    NSString *q = v4 ? @"" : [@"&api_key=" stringByAppendingString:[key stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.URLQueryAllowedCharacterSet]];
    NSURL *u = [NSURL URLWithString:[NSString stringWithFormat:@"https://api.themoviedb.org/3/%@?language=fr-FR%@", path, q]];
    if (!u) return nil;
    NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:u cachePolicy:NSURLRequestUseProtocolCachePolicy timeoutInterval:15];
    if (v4) [r setValue:[@"Bearer " stringByAppendingString:key] forHTTPHeaderField:@"Authorization"];
    return r;
}

static NSString *Trimmed(id v) {
    NSString *s = [Str(v) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return s.length ? s : nil;
}

static NSString *FrenchDate(NSString *d);

NSDictionary<NSNumber *, NSDictionary *> *ParseTMDBSeason(id json) {
    NSArray *eps = [json isKindOfClass:NSDictionary.class] ? json[@"episodes"] : nil;
    if (![eps isKindOfClass:NSArray.class]) return @{};
    NSMutableDictionary *out = [NSMutableDictionary dictionary];
    for (NSDictionary *e in eps) {
        if (![e isKindOfClass:NSDictionary.class]) continue;
        NSMutableDictionary *o = [NSMutableDictionary dictionary];
        NSString *plot = Trimmed(e[@"overview"]), *still = Trimmed(e[@"still_path"]);
        if (plot) o[@"plot"] = plot;
        if ([still hasPrefix:@"/"]) o[@"image"] = [NSURL URLWithString:[@"https://image.tmdb.org/t/p/w300" stringByAppendingString:still]];
        NSInteger min = Str(e[@"runtime"]).integerValue;
        if (min > 0) o[@"duration"] = @(min * 60);
        if (!o.count) continue;
        NSString *aired = FrenchDate(Trimmed(e[@"air_date"])); // sert à écarter un épisode qui ne correspond pas à celui du panel
        if (aired) o[@"aired"] = aired;
        out[@(Str(e[@"episode_number"]).integerValue)] = o;
    }
    return out;
}

NSDictionary *ParseTMDBInfo(id json) {
    if (![json isKindOfClass:NSDictionary.class]) return @{};
    NSMutableDictionary *o = [NSMutableDictionary dictionary];
    NSString *plot = Trimmed(json[@"overview"]);
    if (plot) o[@"plot"] = plot;
    NSInteger min = Str(json[@"runtime"]).integerValue;
    if (min > 0) o[@"duration"] = @(min * 60);
    NSMutableArray *names = [NSMutableArray array];
    if ([json[@"genres"] isKindOfClass:NSArray.class])
        for (id g in json[@"genres"]) if ([g isKindOfClass:NSDictionary.class] && Trimmed(g[@"name"])) [names addObject:Trimmed(g[@"name"])];
    if (names.count) o[@"genre"] = [names componentsJoinedByString:@", "];
    return o;
}

void ApplyTMDBSeason(NSArray<Channel *> *eps, NSInteger season, NSDictionary<NSNumber *, NSDictionary *> *by) {
    for (Channel *e in eps) {
        NSDictionary *t = e.season == season ? by[@(e.episode)] : nil;
        if (e.aired && t[@"aired"] && ![e.aired isEqualToString:t[@"aired"]]) continue; // numérotation différente : on ne mélange pas les synopsis
        if (!e.plot.length) e.plot = t[@"plot"];
        if (!e.image) e.image = t[@"image"];
        if (!e.duration) e.duration = [t[@"duration"] integerValue];
    }
}

// Titre débarrassé des préfixes de langue ("FR - ") et des tags entre parenthèses ou crochets, pour une recherche.
NSString *SearchTitle(NSString *name) {
    NSString *s = [name stringByReplacingOccurrencesOfString:@"\\s*[\\(\\[][^\\)\\]]*[\\)\\]]" withString:@"" options:NSRegularExpressionSearch range:NSMakeRange(0, name.length)];
    s = [s stringByReplacingOccurrencesOfString:@"^\\s*[A-Z]{2,3}\\s*[-:|]\\s*" withString:@"" options:NSRegularExpressionSearch range:NSMakeRange(0, s.length)];
    s = [s stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    // shortcut: un titre réel de 2-3 majuscules suivi d'un tiret ("UP - Là-haut") perd son début, indiscernable d'un préfixe de langue.
    return s.length ? s : [name stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]; // rien que des tags : on garde le nom
}

// Les épisodes sont dans {"1":[ep,...],"2":[...]} ou [[ep,...],...] selon le panel : on aplatit.
static void Flatten(id v, NSMutableArray *out) {
    if ([v isKindOfClass:NSArray.class]) for (id i in v) Flatten(i, out);
    else if ([v isKindOfClass:NSDictionary.class]) {
        if (v[@"id"]) [out addObject:v];
        else for (id i in [v allValues]) Flatten(i, out);
    }
}

static NSInteger EpisodeKey(NSDictionary *e) {
    return Str(e[@"season"]).integerValue * 100000 + Str(e[@"episode_num"]).integerValue;
}

// "2023-10-16" -> "16/10/2023" ; autre forme ou vide : nil.
static NSString *FrenchDate(NSString *d) {
    NSArray *p = [d componentsSeparatedByString:@"-"];
    BOOL ok = p.count == 3 && [d rangeOfString:@"^\\d{4}-\\d{2}-\\d{2}$" options:NSRegularExpressionSearch].location != NSNotFound;
    return ok ? [NSString stringWithFormat:@"%@/%@/%@", p[2], p[1], p[0]] : nil;
}

// "Série (FR) FHD - S01E01 - Titre" -> "Titre" : le panel répète le nom de la série et la qualité devant chaque épisode.
static NSString *EpisodeTitle(NSString *t) {
    NSRange r = [t rangeOfString:@"^.*?\\bS\\d{1,2}E\\d{1,3}\\s*[-:]\\s*" options:NSRegularExpressionSearch | NSCaseInsensitiveSearch];
    NSString *c = r.location == NSNotFound ? t : [t substringFromIndex:NSMaxRange(r)];
    return c.length ? c : t;
}

NSArray<Channel *> *ParseXtreamEpisodes(id info, NSString *server, NSString *user, NSString *pass) {
    NSURLComponents *base = XtreamBase(server, NULL);
    if (!base || ![info isKindOfClass:NSDictionary.class]) return @[];
    NSString *prefix = base.percentEncodedPath;
    NSMutableArray *eps = [NSMutableArray array];
    Flatten(info[@"episodes"], eps);
    [eps sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        NSInteger x = EpisodeKey(a), y = EpisodeKey(b);
        return x < y ? NSOrderedAscending : x > y ? NSOrderedDescending : NSOrderedSame;
    }];
    NSMutableArray *out = [NSMutableArray array];
    for (NSDictionary *e in eps) {
        NSString *eid = Str(e[@"id"]);
        if (!eid.length) continue;
        NSString *num = Str(e[@"episode_num"]) ?: @"", *title = EpisodeTitle(Str(e[@"title"]));
        Channel *ch = [Channel new];
        ch.name = title.length ? (num.length ? [NSString stringWithFormat:@"%@. %@", num, title] : title)
                               : [NSString stringWithFormat:@"Épisode %@", num];
        ch.group = [NSString stringWithFormat:@"Saison %@", Str(e[@"season"]) ?: @"1"];
        NSDictionary *inf = [e[@"info"] isKindOfClass:NSDictionary.class] ? e[@"info"] : nil; // [] chez certains panels quand il est vide
        ch.season = (Str(e[@"season"]) ?: @"1").integerValue;
        ch.episode = num.integerValue;
        ch.aired = FrenchDate(Str(inf[@"air_date"]));
        ch.rating = Str(inf[@"rating"]);
        ch.image = ImageURL(inf[@"movie_image"]);
        ch.plot = Str(inf[@"plot"]);
        ch.duration = EpisodeSeconds(inf);
        ch.url = MediaURL(base, prefix, @"series", user, pass, [NSString stringWithFormat:@"%@.%@", Enc(eid), VODExt(Str(e[@"container_extension"]))]);
        [out addObject:ch];
    }
    return out;
}

// Retourne la qualité (1 à 4) et `base`, le nom sans tags de qualité. "HD1" n'est pas un tag (\b).
// shortcut: seuls les tags ASCII courants sont reconnus (pas les exposants ᴴᴰ), à étendre au besoin.
static NSInteger Quality(NSString *name, NSString **base) {
    static NSRegularExpression *tags, *empty;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        tags = [NSRegularExpression regularExpressionWithPattern:@"\\b(?:UHD|4K|2160P?|FHD|FULL ?HD|1080[PI]?|HD|720P?|SD|576[PI]?|480[PI]?|LQ|HEVC|H\\.?26[45]|[56]0 ?FPS)\\b"
                                                         options:NSRegularExpressionCaseInsensitive error:nil];
        empty = [NSRegularExpression regularExpressionWithPattern:@"[\\(\\[\\{]\\s*[\\)\\]\\}]" options:0 error:nil];
    });
    NSRange all = NSMakeRange(0, name.length);
    NSInteger rank = 0;
    for (NSTextCheckingResult *m in [tags matchesInString:name options:0 range:all]) {
        NSString *t = [name substringWithRange:m.range].uppercaseString;
        NSInteger r = [t containsString:@"UHD"] || [t containsString:@"4K"] || [t hasPrefix:@"2160"] ? 4
                    : [t containsString:@"FHD"] || [t hasPrefix:@"FULL"] || [t hasPrefix:@"1080"] ? 3
                    : [t isEqualToString:@"HD"] || [t hasPrefix:@"720"] ? 2
                    : [t isEqualToString:@"SD"] || [t isEqualToString:@"LQ"] || [t hasPrefix:@"576"] || [t hasPrefix:@"480"] ? 1 : 0;
        rank = MAX(rank, r);
    }
    NSString *b = [tags stringByReplacingMatchesInString:name options:0 range:all withTemplate:@" "];
    b = [empty stringByReplacingMatchesInString:b options:0 range:NSMakeRange(0, b.length) withTemplate:@" "];
    static NSPredicate *nonEmpty; // appelé pour chaque chaîne : on ne ré-analyse pas le format à chaque fois
    static dispatch_once_t once;
    dispatch_once(&once, ^{ nonEmpty = [NSPredicate predicateWithFormat:@"length > 0"]; });
    b = [[[b componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] filteredArrayUsingPredicate:nonEmpty] componentsJoinedByString:@" "];
    *base = [b stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@" -|:/"]];
    return rank ?: 1;
}

NSArray<Channel *> *GroupByQuality(NSArray<Channel *> *list) {
    NSMutableArray<NSString *> *order = [NSMutableArray array];
    NSMutableDictionary<NSString *, NSMutableArray<Channel *> *> *by = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSString *, NSString *> *bases = [NSMutableDictionary dictionary];
    for (Channel *c in list) {
        NSString *b = nil;
        c.rank = Quality(c.name, &b);
        if (!b.length) b = c.name; // nom entièrement fait de tags : on ne fusionne pas n'importe quoi
        NSString *k = [b stringByFoldingWithOptions:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch locale:nil];
        if (!by[k]) { by[k] = [NSMutableArray array]; bases[k] = b; [order addObject:k]; }
        [by[k] addObject:c];
    }
    NSArray *labels = @[@"", @"SD", @"HD", @"FHD", @"UHD"];
    NSMutableArray *out = [NSMutableArray array];
    for (NSString *k in order) {
        NSMutableArray<Channel *> *v = by[k];
        if (v.count == 1) { [out addObject:v[0]]; continue; }
        [v sortWithOptions:NSSortStable usingComparator:^NSComparisonResult(Channel *a, Channel *b) {
            return a.rank < b.rank ? NSOrderedAscending : a.rank > b.rank ? NSOrderedDescending : NSOrderedSame;
        }];
        NSMutableOrderedSet *seen = [NSMutableOrderedSet orderedSet];
        for (Channel *c in v) [seen addObject:labels[MIN(MAX(c.rank, 1), 4)]];
        Channel *row = [Channel new];
        row.name = bases[k];
        row.group = v[0].group;
        row.url = v[0].url;
        row.rank = v[0].rank;
        // Films et séries : la ligne fusionnée garde de quoi s'afficher (affiche, note, date) ; vodID/seriesID restent sur les variantes.
        row.rating = v[0].rating;
        row.plot = v[0].plot;
        for (Channel *c in v) {
            if (!row.image) row.image = c.image;
            row.added = MAX(row.added, c.added);
        }
        row.variants = v;
        row.badges = [seen.array componentsJoinedByString:@" · "];
        [out addObject:row];
    }
    return out;
}

NSArray<Channel *> *ParseM3U(NSString *text) {
    NSMutableArray *out = [NSMutableArray array];
    Channel *pending = nil;
    for (NSString *raw in [text componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]) {
        NSString *line = [raw stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if ([line hasPrefix:@"#EXTINF"]) {
            pending = [Channel new];
            pending.name = TitleOf(line);
            if (!pending.name.length) pending.name = Attr(line, @"tvg-name") ?: @"";
            pending.group = Attr(line, @"group-title") ?: @"Autres";
            pending.image = ImageURL(Attr(line, @"tvg-logo"));
        } else if (line.length && ![line hasPrefix:@"#"] && pending) {
            NSURL *url = [NSURL URLWithString:line];
            if (url.scheme.length) {
                pending.url = url;
                if (!pending.name.length) pending.name = line;
                [out addObject:pending];
            }
            pending = nil;
        }
    }
    return out;
}
