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

NSURL *XtreamAPIURL(NSString *server, NSString *user, NSString *pass, NSString *action) {
    NSURLComponents *c = XtreamBase(server, NULL);
    if (!c) return nil;
    c.percentEncodedPath = [c.percentEncodedPath stringByAppendingString:@"/player_api.php"];
    c.percentEncodedQuery = [NSString stringWithFormat:@"username=%@&password=%@&action=%@", Enc(user), Enc(pass), action];
    return c.URL;
}

NSArray<Channel *> *ParseXtreamLive(id streams, id cats, NSString *server, NSString *user, NSString *pass) {
    NSURLComponents *base = XtreamBase(server, NULL);
    NSArray *list = Items(streams);
    if (!base || !list) return @[];
    NSString *prefix = base.percentEncodedPath;
    NSMutableDictionary *names = [NSMutableDictionary dictionary];
    for (id c in Items(cats) ?: @[]) {
        if (![c isKindOfClass:NSDictionary.class]) continue;
        NSString *i = Str(c[@"category_id"]), *n = Str(c[@"category_name"]);
        if (i && n) names[i] = n;
    }
    NSMutableArray *out = [NSMutableArray array];
    for (id s in list) {
        if (![s isKindOfClass:NSDictionary.class]) continue;
        NSString *sid = Str(s[@"stream_id"]);
        if (!sid.length) continue;
        Channel *ch = [Channel new];
        ch.name = Str(s[@"name"]) ?: sid;
        ch.group = names[Str(s[@"category_id"]) ?: @""] ?: @"Autres";
        base.percentEncodedPath = [NSString stringWithFormat:@"%@/live/%@/%@/%@.m3u8", prefix, Enc(user), Enc(pass), Enc(sid)];
        ch.url = base.URL;
        [out addObject:ch];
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
