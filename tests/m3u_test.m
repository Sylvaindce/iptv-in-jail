#import "../M3U.h"
#import <assert.h>

int main(void) {
    @autoreleasepool {
        NSString *t = @"#EXTM3U\r\n"
                      @"#EXTINF:-1 tvg-id=\"a\" group-title=\"News, FR\",Chaîne \"1\"\r\n"
                      @"http://h/1.m3u8\r\n"
                      @"#EXTINF:-1,Sans groupe\r\n"
                      @"#EXTVLCOPT:http-user-agent=x\r\n"
                      @"http://h/2.m3u8\r\n"
                      @"#EXTINF:-1,Pas une URL\r\n"
                      @"notaurl\r\n";
        NSArray<Channel *> *c = ParseM3U(t);
        assert(c.count == 2);
        assert([c[0].name isEqualToString:@"Chaîne \"1\""]);
        assert([c[0].group isEqualToString:@"News, FR"]);
        assert([c[0].url.absoluteString isEqualToString:@"http://h/1.m3u8"]);
        assert([c[1].name isEqualToString:@"Sans groupe"]);
        assert([c[1].group isEqualToString:@"Autres"]);
        assert(ParseM3U(@"<html>404</html>").count == 0);

        assert([XtreamAPIURL(@"host:8080", @"u", @"p+w&x=é", @"get_live_streams").absoluteString isEqualToString:
                @"http://host:8080/player_api.php?username=u&password=p%2Bw%26x%3D%C3%A9&action=get_live_streams"]);
        assert([XtreamAPIURL(@"https://h.tv", @"u", @"p", @"a").absoluteString hasPrefix:@"https://h.tv/player_api.php?"]);
        assert(XtreamAPIURL(@"", @"u", @"p", @"a") == nil);
        assert(XtreamAPIURL(@"ftp://h", @"u", @"p", @"a") == nil);

        NSArray *st = @[@{@"name": @"TF1", @"stream_id": @12, @"category_id": @"3"},
                        @{@"name": @"Inconnue", @"stream_id": @"7", @"category_id": @"99"},
                        @{@"name": @"sans id"}, @"intrus"];
        NSArray *ct = @[@{@"category_id": @"3", @"category_name": @"France"}];
        NSArray<Channel *> *x = ParseXtreamLive(st, ct, @"host:8080", @"u", @"p w");
        assert(x.count == 2);
        assert([x[0].name isEqualToString:@"TF1"] && [x[0].group isEqualToString:@"France"]);
        assert([x[0].url.absoluteString isEqualToString:@"http://host:8080/live/u/p%20w/12.m3u8"]);
        assert([x[1].group isEqualToString:@"Autres"]);
        assert(ParseXtreamLive(@{@"user_info": @{@"auth": @0}}, nil, @"host", @"u", @"p").count == 0);

        // Panel dans un sous-dossier
        assert([XtreamAPIURL(@"http://h/panel", @"u", @"p", @"a").absoluteString hasPrefix:@"http://h/panel/player_api.php?"]);
        assert([ParseXtreamLive(st, ct, @"http://h/panel", @"u", @"p")[0].url.absoluteString isEqualToString:@"http://h/panel/live/u/p/12.m3u8"]);

        // Saisie : URL get.php collée, identifiants explicites prioritaires, slash final
        NSDictionary *n = XtreamNormalize(@"http://h:80/get.php?username=u&password=p&type=m3u_plus", @"", @"");
        assert([n[@"server"] isEqualToString:@"http://h:80"] && [n[@"user"] isEqualToString:@"u"] && [n[@"pass"] isEqualToString:@"p"]);
        n = XtreamNormalize(@"h.tv/panel/player_api.php?username=u&password=p", @"x", @"y");
        assert([n[@"server"] isEqualToString:@"http://h.tv/panel"] && [n[@"user"] isEqualToString:@"x"] && [n[@"pass"] isEqualToString:@"y"]);
        assert([XtreamNormalize(@" h.tv/ ", @"a", @"b")[@"server"] isEqualToString:@"http://h.tv"]);
        assert(XtreamNormalize(@"", @"a", @"b") == nil);

        // Panel qui renvoie un dictionnaire au lieu d'un tableau
        assert(ParseXtreamLive(@{@"0": st[0]}, @{@"0": ct[0]}, @"h", @"u", @"p").count == 1);
    }
    return 0;
}
