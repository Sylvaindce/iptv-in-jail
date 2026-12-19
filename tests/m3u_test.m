#import "../src/M3U.h"
#import "../src/History.h"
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
        NSArray<Channel *> *x = ParseXtream(@"live", st, ct, @"host:8080", @"u", @"p w");
        assert(x.count == 2);
        assert([x[0].name isEqualToString:@"TF1"] && [x[0].group isEqualToString:@"France"]);
        assert([x[0].url.absoluteString isEqualToString:@"http://host:8080/live/u/p%20w/12.m3u8"]);
        assert([x[1].group isEqualToString:@"Autres"]);
        assert(ParseXtream(@"live", @{@"user_info": @{@"auth": @0}}, nil, @"host", @"u", @"p").count == 0);

        // Panel dans un sous-dossier
        assert([XtreamAPIURL(@"http://h/panel", @"u", @"p", @"a").absoluteString hasPrefix:@"http://h/panel/player_api.php?"]);
        assert([ParseXtream(@"live", st, ct, @"http://h/panel", @"u", @"p")[0].url.absoluteString isEqualToString:@"http://h/panel/live/u/p/12.m3u8"]);

        // Saisie : URL get.php collée, identifiants explicites prioritaires, slash final
        NSDictionary *n = XtreamNormalize(@"http://h:80/get.php?username=u&password=p&type=m3u_plus", @"", @"");
        assert([n[@"server"] isEqualToString:@"http://h:80"] && [n[@"user"] isEqualToString:@"u"] && [n[@"pass"] isEqualToString:@"p"]);
        n = XtreamNormalize(@"h.tv/panel/player_api.php?username=u&password=p", @"x", @"y");
        assert([n[@"server"] isEqualToString:@"http://h.tv/panel"] && [n[@"user"] isEqualToString:@"x"] && [n[@"pass"] isEqualToString:@"y"]);
        assert([XtreamNormalize(@" h.tv/ ", @"a", @"b")[@"server"] isEqualToString:@"http://h.tv"]);
        assert(XtreamNormalize(@"", @"a", @"b") == nil);

        // Films : extension du conteneur conservée
        NSArray *vod = @[@{@"name": @"Film A", @"stream_id": @5, @"container_extension": @"mp4", @"category_id": @"3"},
                         @{@"name": @"Film B", @"stream_id": @6, @"container_extension": @"mkv"}];
        NSArray<Channel *> *m = ParseXtream(@"movie", vod, ct, @"h", @"u", @"p");
        assert([m[0].url.absoluteString isEqualToString:@"http://h/movie/u/p/5.mp4"] && [m[0].group isEqualToString:@"France"]);
        assert([m[1].url.absoluteString isEqualToString:@"http://h/movie/u/p/6.mkv"]);
        assert([XtreamActions(@"movie")[0] isEqualToString:@"get_vod_streams"]);
        assert([XtreamActions(@"series")[1] isEqualToString:@"get_series_categories"]);

        // Séries : pas d'URL, un seriesID
        NSArray<Channel *> *se = ParseXtream(@"series", @[@{@"name": @"Serie", @"series_id": @42}], nil, @"h", @"u", @"p");
        assert(se.count == 1 && se[0].url == nil && [se[0].seriesID isEqualToString:@"42"]);

        // Affiches, notes, ids et dates
        NSArray<Channel *> *fm = ParseXtream(@"movie", @[@{@"name": @"F", @"stream_id": @5, @"container_extension": @"mp4", @"stream_icon": @"http://i/p.jpg",
                                                            @"rating": @7.5, @"added": @"1700000000"},
                                                          @{@"name": @"G", @"stream_id": @6, @"stream_icon": @"nonsense"}], nil, @"h", @"u", @"p");
        assert([fm[0].image.absoluteString isEqualToString:@"http://i/p.jpg"] && [fm[0].rating isEqualToString:@"7.5"]);
        assert([fm[0].vodID isEqualToString:@"5"] && fm[0].added == 1700000000 && fm[1].image == nil && fm[1].added == 0);
        NSArray<Channel *> *fs = ParseXtream(@"series", @[@{@"name": @"S", @"series_id": @1, @"cover": @"http://i/c.jpg", @"plot": @"Synopsis"}], nil, @"h", @"u", @"p");
        assert([fs[0].image.absoluteString isEqualToString:@"http://i/c.jpg"] && [fs[0].plot isEqualToString:@"Synopsis"] && fs[0].vodID == nil);
        NSDictionary *vi = ParseXtreamInfo(@{@"info": @{@"plot": @"P", @"rating": @8, @"backdrop_path": @[@"http://i/b.jpg"]}});
        assert([vi[@"plot"] isEqualToString:@"P"] && [vi[@"rating"] isEqualToString:@"8"] && [[vi[@"backdrop"] absoluteString] isEqualToString:@"http://i/b.jpg"]);
        assert([ParseXtreamInfo(@{@"info": @{@"genre": @" Action, Drame \n"}})[@"genre"] isEqualToString:@"Action, Drame"] && ParseXtreamInfo(@{@"info": @{@"genre": @""}})[@"genre"] == nil);
        assert([ParseXtreamInfo(@{@"info": @{@"duration_secs": @5400}})[@"duration"] integerValue] == 5400);
        assert([ParseXtreamInfo(@{@"info": @{@"duration": @"01:30:00"}})[@"duration"] integerValue] == 5400 && ParseXtreamInfo(@{@"info": @{@"duration": @""}})[@"duration"] == nil);
        assert([[ParseXtreamInfo(@{@"info": @{@"youtube_trailer": @"dQw4w9WgXcQ"}})[@"trailer"] absoluteString] isEqualToString:@"https://www.youtube.com/watch?v=dQw4w9WgXcQ"]);
        assert([[ParseXtreamInfo(@{@"info": @{@"youtube_trailer": @"https://youtu.be/x"}})[@"trailer"] absoluteString] isEqualToString:@"https://youtu.be/x"]);
        assert(ParseXtreamInfo(@{@"info": @{@"youtube_trailer": @"pas un id !"}})[@"trailer"] == nil);
        assert([SearchTitle(@"FR - Le Film (2020) [4K]") isEqualToString:@"Le Film"] && [SearchTitle(@"Alien") isEqualToString:@"Alien"]);
        assert([SearchTitle(@"[4K]") isEqualToString:@"[4K]"]); // que des tags : jamais de recherche vide
        NSDictionary *cr = ParseXtreamInfo(@{@"info": @{@"releasedate": @"2026-12-03", @"director": @" John T. ", @"actors": @"A, B,, C, D, E, F"}});
        assert([cr[@"year"] isEqualToString:@"2026"] && [cr[@"director"] isEqualToString:@"John T."] && [cr[@"cast"] isEqualToString:@"A, B, C, D, E"]);
        assert([ParseXtreamInfo(@{@"info": @{@"releaseDate": @"1999"}})[@"year"] isEqualToString:@"1999"] && ParseXtreamInfo(@{@"info": @{@"releasedate": @"0000-00-00", @"cast": @"", @"director": @""}}).count == 0);
        assert(ParseXtreamInfo(@"x") == nil && ParseXtreamInfo(@{@"info": @{}}).count == 0);
        assert([ParseM3U(@"#EXTINF:-1 tvg-logo=\"http://i/l.png\",A\nhttp://h/a\n")[0].image.absoluteString isEqualToString:@"http://i/l.png"]);

        // Données brutes : lues objet par objet, accolades et guillemets dans les noms compris
        NSArray *raw = @[@{@"name": @"A}{ \"q\" ]", @"stream_id": @1}, @"intrus", @{@"name": @"B", @"stream_id": @2, @"extra": @{@"x": @[@1]}}];
        NSArray<Channel *> *rm = ParseXtream(@"movie", [NSJSONSerialization dataWithJSONObject:raw options:0 error:nil], nil, @"h", @"u", @"p");
        assert(rm.count == 2 && [rm[0].name isEqualToString:@"A}{ \"q\" ]"] && [rm[1].name isEqualToString:@"B"]);
        assert(ParseXtream(@"movie", [@"{\"user_info\":{\"auth\":0}}" dataUsingEncoding:NSUTF8StringEncoding], nil, @"h", @"u", @"p").count == 0);
        assert(ParseXtream(@"movie", [@"<html>" dataUsingEncoding:NSUTF8StringEncoding], nil, @"h", @"u", @"p").count == 0);

        // Épisodes : dict par saison, tri saison puis numéro
        NSDictionary *info = @{@"episodes": @{
            @"2": @[@{@"id": @"21", @"season": @2, @"episode_num": @1, @"title": @"Retour", @"container_extension": @"mp4"}],
            @"1": @[@{@"id": @"12", @"season": @1, @"episode_num": @2, @"title": @"Deux", @"container_extension": @"mkv", @"info": @{@"duration": @"01:05:30"}},
                    @{@"id": @"11", @"season": @1, @"episode_num": @1, @"title": @"Un", @"container_extension": @"mp4",
                        @"info": @{@"movie_image": @"http://i/1.jpg", @"plot": @"Début", @"duration_secs": @2700, @"duration": @"00:45:00"}}]}};
        NSArray<Channel *> *ep = ParseXtreamEpisodes(info, @"h", @"u", @"p");
        assert(ep.count == 3);
        assert([ep[0].name isEqualToString:@"1. Un"] && [ep[0].group isEqualToString:@"Saison 1"]);
        assert([ep[0].url.absoluteString isEqualToString:@"http://h/series/u/p/11.mp4"]);
        assert([ep[1].url.absoluteString isEqualToString:@"http://h/series/u/p/12.mkv"]);
        assert([ep[2].group isEqualToString:@"Saison 2"]);
        // Détails d'épisode : vignette, synopsis, durée (secondes ou "HH:MM:SS"), `info` absent ou vide
        assert([ep[0].image.absoluteString isEqualToString:@"http://i/1.jpg"] && [ep[0].plot isEqualToString:@"Début"] && ep[0].duration == 2700);
        assert(ep[1].duration == 3930 && !ep[1].image && !ep[1].plot);
        assert(ep[2].duration == 0 && !ep[2].image);
        // Titre du panel nettoyé, date, note, numéros ; TMDB complète sans écraser
        NSArray<Channel *> *ep2 = ParseXtreamEpisodes(@{@"episodes": @{@"1": @[
            @{@"id": @"1", @"season": @1, @"episode_num": @1, @"title": @"D'argent et de sang (FR) FHD - S01E01 - Fitoussi", @"info": @{@"air_date": @"2023-10-16", @"rating": @8, @"duration_secs": @3064}},
            @{@"id": @"2", @"season": @1, @"episode_num": @2, @"title": @"Sans motif", @"info": @[]}]}}, @"h", @"u", @"p");
        assert([ep2[0].name isEqualToString:@"1. Fitoussi"] && [ep2[1].name isEqualToString:@"2. Sans motif"]);
        assert([ep2[0].aired isEqualToString:@"16/10/2023"] && [ep2[0].rating isEqualToString:@"8"] && ep2[0].season == 1 && ep2[0].episode == 1 && ep2[1].aired == nil);
        NSDictionary *sp = ParseXtreamSeasons(@{@"seasons": @[@{@"season_number": @1, @"overview": @" Résumé "}, @{@"season_number": @"2", @"overview": @""}, @"x"]});
        assert(sp.count == 1 && [sp[@1] isEqualToString:@"Résumé"] && ParseXtreamSeasons(@{@"seasons": @{}}).count == 0 && ParseXtreamSeasons(nil).count == 0);
        NSDictionary *ts = ParseTMDBSeason(@{@"episodes": @[@{@"episode_number": @1, @"overview": @"Synopsis TMDB", @"still_path": @"/a.jpg", @"runtime": @50},
                                                            @{@"episode_number": @2, @"overview": @" ", @"still_path": [NSNull null], @"runtime": @0}]});
        assert(ts.count == 1 && [ts[@1][@"plot"] isEqualToString:@"Synopsis TMDB"] && [[ts[@1][@"image"] absoluteString] isEqualToString:@"https://image.tmdb.org/t/p/w300/a.jpg"] && [ts[@1][@"duration"] integerValue] == 3000);
        ApplyTMDBSeason(ep2, 1, ts);
        assert([ep2[0].plot isEqualToString:@"Synopsis TMDB"] && ep2[0].duration == 3064 && ep2[0].image != nil); // la durée du panel est gardée
        assert(ep2[1].plot == nil && ep2[1].image == nil);
        assert(ParseTMDBSeason(@{@"status_code": @7, @"status_message": @"Invalid API key"}).count == 0 && ParseTMDBSeason(nil).count == 0);
        // Date différente : l'épisode n'est pas complété ; titre : seul le premier SxxEyy est un préfixe
        NSArray<Channel *> *ep3 = ParseXtreamEpisodes(@{@"episodes": @{@"1": @[
            @{@"id": @"1", @"season": @1, @"episode_num": @1, @"title": @"Série S01E01 - Titre S02E03 - suite", @"info": @{@"air_date": @"2023-10-16"}}]}}, @"h", @"u", @"p");
        assert([ep3[0].name isEqualToString:@"1. Titre S02E03 - suite"]);
        ApplyTMDBSeason(ep3, 1, ParseTMDBSeason(@{@"episodes": @[@{@"episode_number": @1, @"overview": @"Autre", @"air_date": @"2020-01-01"}]}));
        assert(ep3[0].plot == nil);
        ApplyTMDBSeason(ep3, 1, ParseTMDBSeason(@{@"episodes": @[@{@"episode_number": @1, @"overview": @"Bon", @"air_date": @"2023-10-16"}]}));
        assert([ep3[0].plot isEqualToString:@"Bon"]);
        // "" n'est pas nil : cast vide, actors rempli
        assert([ParseXtreamInfo(@{@"info": @{@"cast": @"", @"actors": @"A, B", @"plot": @"", @"description": @"D"}})[@"cast"] isEqualToString:@"A, B"] && [ParseXtreamInfo(@{@"info": @{@"plot": @"", @"description": @"D"}})[@"plot"] isEqualToString:@"D"]);
        NSDictionary *ti = ParseTMDBInfo(@{@"overview": @"Résumé", @"runtime": @120, @"genres": @[@{@"id": @1, @"name": @"Drame"}, @{@"id": @2, @"name": @"Crime"}]});
        assert([ti[@"plot"] isEqualToString:@"Résumé"] && [ti[@"duration"] integerValue] == 7200 && [ti[@"genre"] isEqualToString:@"Drame, Crime"] && ParseTMDBInfo(@{@"overview": @""}).count == 0);
        assert([[TMDBRequest(@"movie/603", @"abc123").URL absoluteString] isEqualToString:@"https://api.themoviedb.org/3/movie/603?language=fr-FR&api_key=abc123"] && TMDBRequest(@"movie/603", @"") == nil);
        NSURLRequest *r4 = TMDBRequest(@"tv/1", [@"" stringByPaddingToLength:60 withString:@"x" startingAtIndex:0]);
        assert([r4.URL.absoluteString rangeOfString:@"api_key"].location == NSNotFound && [[r4 valueForHTTPHeaderField:@"Authorization"] hasPrefix:@"Bearer x"]);
        assert([ParseXtreamInfo(@{@"info": @{@"tmdb": @"203819"}})[@"tmdb"] isEqualToString:@"203819"] && [ParseXtreamInfo(@{@"info": @{@"tmdb": @"", @"tmdb_id": @603}})[@"tmdb"] isEqualToString:@"603"] && ParseXtreamInfo(@{@"info": @{@"tmdb": @"0"}})[@"tmdb"] == nil);
        // Forme "tableau de tableaux" et réponse sans épisodes
        assert(ParseXtreamEpisodes(@{@"episodes": @[@[info[@"episodes"][@"1"][1]]]}, @"h", @"u", @"p").count == 1);
        assert(ParseXtreamEpisodes(@{@"info": @{}}, @"h", @"u", @"p").count == 0);

        // Regroupement des qualités
        NSMutableArray<Channel *> *chs = [NSMutableArray array];
        for (NSString *nm in @[@"FR: TF1 FHD", @"FR: TF1 SD", @"BFM TV", @"HD1", @"FR: TF1 HD", @"Canal+ [4K]", @"Canal+ (HD)", @"Canal+", @"M6 HEVC 1080p"]) {
            Channel *c = [Channel new];
            c.name = nm; c.group = @"G"; c.url = [NSURL URLWithString:[@"http://h/" stringByAppendingString:[nm stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.alphanumericCharacterSet]]];
            [chs addObject:c];
        }
        NSArray<Channel *> *g = GroupByQuality(chs);
        assert(g.count == 5); // TF1, BFM TV, HD1, Canal+, M6 (ordre de première apparition)
        assert([g[0].name isEqualToString:@"FR: TF1"] && g[0].variants.count == 3);
        assert([g[0].variants[0].name isEqualToString:@"FR: TF1 SD"] && [g[0].variants[2].name isEqualToString:@"FR: TF1 FHD"]);
        assert(g[0].url == g[0].variants[0].url && [g[0].badges isEqualToString:@"SD · HD · FHD"]);
        assert([g[1].name isEqualToString:@"BFM TV"] && g[1].variants == nil);
        assert([g[2].name isEqualToString:@"HD1"] && g[2].variants == nil); // "HD1" n'est pas le tag HD
        assert([g[3].name isEqualToString:@"Canal+"] && g[3].variants.count == 3);
        assert([g[3].variants[0].name isEqualToString:@"Canal+"] && [g[3].badges isEqualToString:@"SD · HD · UHD"]);
        assert([g[4].name isEqualToString:@"M6 HEVC 1080p"] && g[4].variants == nil && g[4].rank == 3); // seule : nom inchangé

        // Films fusionnés : la ligne garde l'affiche, les ids restent sur les versions
        NSArray<Channel *> *fv = GroupByQuality(ParseXtream(@"movie", @[@{@"name": @"Dune (HD)", @"stream_id": @1, @"added": @"5"},
                                                                       @{@"name": @"Dune (4K)", @"stream_id": @2, @"stream_icon": @"http://i/d.jpg", @"added": @"9"}], nil, @"h", @"u", @"p"));
        assert(fv.count == 1 && [fv[0].name isEqualToString:@"Dune"] && fv[0].variants.count == 2 && fv[0].vodID == nil);
        assert([fv[0].image.absoluteString isEqualToString:@"http://i/d.jpg"] && fv[0].added == 9 && [fv[0].variants[1].vodID isEqualToString:@"2"]);

        // EPG : titres en base64, émission en cours choisie par l'heure ; texte en clair accepté
        NSDictionary *epg = @{@"epg_listings": @[
            @{@"title": @"Sm91cm5hbA==", @"start_timestamp": @"100", @"stop_timestamp": @"200"},
            @{@"title": @"TWV0ZW8=", @"start_timestamp": @"200", @"stop_timestamp": @"300"}]};
        assert([ParseXtreamEPG(epg, 150)[@"title"] isEqualToString:@"Journal"] && [ParseXtreamEPG(epg, 150)[@"stop"] intValue] == 200);
        assert([ParseXtreamEPG(epg, 250)[@"title"] isEqualToString:@"Meteo"]);
        assert(ParseXtreamEPG(epg, 400) == nil && ParseXtreamEPG(@{@"epg_listings": @[]}, 1) == nil && ParseXtreamEPG(@"x", 1) == nil);
        assert([ParseXtreamEPG(@{@"epg_listings": @[@{@"title": @"Le Journal"}]}, 1)[@"title"] isEqualToString:@"Le Journal"]);
        assert([ParseXtream(@"live", st, ct, @"h", @"u", @"p")[0].epgID length] > 0);
        // Panel qui renvoie un dictionnaire au lieu d'un tableau
        assert(ParseXtream(@"live", @{@"0": st[0]}, @{@"0": ct[0]}, @"h", @"u", @"p").count == 1);

        // Liste JSON précédée d'un BOM UTF-8 : lue quand même, objet par objet
        NSMutableData *bom = [NSMutableData dataWithBytes:"\xEF\xBB\xBF" length:3];
        [bom appendData:[@"[{\"stream_id\":7,\"name\":\"Chaine\",\"category_id\":\"1\"}]" dataUsingEncoding:NSUTF8StringEncoding]];
        assert(ParseXtream(@"live", bom, nil, @"h", @"u", @"p").count == 1);

        // Historique et "vu" : clé sans identifiants, seuil de 95 %, plafond de 20 lectures
        NSUserDefaults *ud = NSUserDefaults.standardUserDefaults;
        [ud removeObjectForKey:@"history"]; [ud removeObjectForKey:@"watched"];
        assert([MediaKey(@"http://h:80/movie/u/p/12.mp4") isEqualToString:@"http://h:80/movie/12.mp4"]);
        assert([MediaKey(@"http://h/live/u/p/3.ts") isEqualToString:MediaKey(@"http://h/live/u2/p2/3.ts")] && MediaKey(nil) == nil);
        assert(![MediaKey(@"http://c/live/bbc/hd/index.m3u8") isEqualToString:MediaKey(@"http://c/live/cnn/hd/index.m3u8")]); // M3U : chemins distincts, clés distinctes
        assert([MediaKey(@"http://h/live/u/p/3.m3u8") isEqualToString:@"http://h/live/3.m3u8"]);
        Channel *film = [Channel new]; film.name = @"Film"; film.url = [NSURL URLWithString:@"http://h/movie/u/p/12.mp4"];
        Channel *film2 = [Channel new]; film2.url = [NSURL URLWithString:@"http://h/movie/u/NEW/12.mp4"]; // mot de passe changé
        RememberPosition(film, 10, 7200);                       // trop tôt : rien à reprendre
        assert(ResumePosition(film) == 0 && !IsWatched(film));
        RememberPosition(film, 3600, 7200);
        assert(ResumePosition(film2) == 3600 && ResumeFraction(film2) == 0.5 && ResumeList().count == 1);
        assert([ResumeList().firstObject.vodID isEqualToString:@"12"]); // la rangée "Reprendre" ouvre la fiche du film
        {   // épisodes : une entrée par série, qui rouvre la fiche de la série
            Channel *s = [Channel new]; s.name = @"Série"; s.seriesID = @"77";
            Channel *e1 = [Channel new]; e1.name = @"1. Un"; e1.series = s; e1.url = [NSURL URLWithString:@"http://h/series/u/p/501.mkv"];
            Channel *e2 = [Channel new]; e2.name = @"2. Deux"; e2.series = s; e2.url = [NSURL URLWithString:@"http://h/series/u/p/502.mkv"];
            RememberPosition(e1, 600, 3000); RememberPosition(e2, 700, 3000);
            NSArray *l = ResumeList();
            assert(l.count == 2 && [[l[0] seriesID] isEqualToString:@"77"] && [[l[0] name] isEqualToString:@"Série"] && [[l[0] badges] isEqualToString:@"2. Deux"]);
            assert(ResumePosition(e1) == 0 && ResumePosition(e2) == 700);
            RememberPosition(e2, 2900, 3000); // fini : l'entrée de la série disparaît
            assert(ResumeList().count == 1);
            SetWatched(e2, NO); // la suite du test attend la liste "vu" sans cet épisode
        }
        RememberPosition(film, 100, 30);                        // durée < 60 s : ignoré (direct)
        assert(ResumePosition(film) == 3600);
        RememberPosition(film, 7000, 7200);                     // >= 95 % : vu, plus rien à reprendre
        assert(IsWatched(film2) && ResumePosition(film) == 0 && ResumeList().count == 0);
        SetWatched(film2, NO);                                  // retire aussi la marque posée avec l'ancien mot de passe
        assert(!IsWatched(film));
        [ud setObject:@[@"http://h/movie/u/p/12.mp4"] forKey:@"watched"]; // ancienne clé (URL complète), lue avant que le cache mémoire existe
        SetWatched(film2, NO); // remet le cache mémoire à zéro
        assert(!IsWatched(film)); // l'ancienne entrée était la même vidéo : retirée
        [ud setObject:@[@"http://h/movie/u/p/12.mp4"] forKey:@"watched"];
        SetWatched(film2, YES);
        assert(IsWatched(film) && [[ud arrayForKey:@"watched"] isEqualToArray:@[@"http://h/movie/12.mp4"]]); // migrée sans identifiants
        for (int i = 0; i < 25; i++) {
            Channel *e = [Channel new]; e.url = [NSURL URLWithString:[NSString stringWithFormat:@"http://h/movie/u/p/%d.mp4", 100 + i]];
            RememberPosition(e, 3600, 7200);
        }
        assert(ResumeList().count == 20);
        [ud removeObjectForKey:@"history"]; [ud removeObjectForKey:@"watched"];
    }
    return 0;
}
