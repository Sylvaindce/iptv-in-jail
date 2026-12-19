#import "DetailVC.h"
#import "Favorites.h"
#import "Library.h"
#import "Player.h"
#import "SourcesVC.h"
#import "UI.h"

void OpenChannel(UIViewController *from, Channel *ch) {
    if (ch.variants && (ch.variants[0].vodID || ch.variants[0].seriesID)) { // film ou série fusionné : on choisit la version
        UIAlertController *a = [UIAlertController alertControllerWithTitle:ch.name message:@"Choisir la version" preferredStyle:UIAlertControllerStyleActionSheet];
        for (Channel *v in ch.variants)
            [a addAction:[UIAlertAction actionWithTitle:v.name style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) { OpenChannel(from, v); }]];
        [a addAction:[UIAlertAction actionWithTitle:@"Annuler" style:UIAlertActionStyleCancel handler:nil]];
        a.popoverPresentationController.sourceView = from.view; // obligatoire sur iPad
        a.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(from.view.bounds), CGRectGetMidY(from.view.bounds), 0, 0);
        a.popoverPresentationController.permittedArrowDirections = 0;
        [from presentViewController:a animated:YES completion:nil];
        return;
    }
    if (ch.seriesID || ch.vodID) [from.navigationController pushViewController:[[DetailVC alloc] initWithChannel:ch] animated:YES];
    else PlayChannel(from, ch, YES);
}

static NSString *TimeText(NSTimeInterval t) {
    NSInteger s = (NSInteger)t, h = s / 3600, m = s % 3600 / 60;
    return h ? [NSString stringWithFormat:@"%ld:%02ld:%02ld", (long)h, (long)m, (long)s % 60]
             : [NSString stringWithFormat:@"%ld:%02ld", (long)m, (long)s % 60];
}

static NSString *DurationText(NSInteger secs) {
    NSInteger m = (secs + 30) / 60;
    return m >= 60 ? [NSString stringWithFormat:@"%ld h %02ld", (long)m / 60, (long)m % 60] : [NSString stringWithFormat:@"%ld min", (long)m];
}

// Ligne d'épisode : vignette, titre, puis durée / reprise et synopsis.
@interface EpisodeCell : UITableViewCell
@property (nonatomic, strong) NSURL *url;
@property (nonatomic, strong) NSURLSessionTask *task;
@end

@implementation EpisodeCell
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.contentView.bounds.size.width, h = self.contentView.bounds.size.height, x = 15 + 128 + 12, tw = w - x - 15;
    self.imageView.frame = CGRectMake(15, 8, 128, h - 16);
    self.textLabel.frame = CGRectMake(x, 8, tw, 22);
    CGFloat dh = MIN([self.detailTextLabel sizeThatFits:CGSizeMake(tw, h - 40)].height, h - 40);
    self.detailTextLabel.frame = CGRectMake(x, 32, tw, dh);
}
- (void)prepareForReuse {
    [super prepareForReuse];
    [self.task cancel];
    self.task = nil;
    self.url = nil;
    self.imageView.image = nil;
}
@end

static UIFont *SeasonPlotFont(void) { return [UIFont systemFontOfSize:14]; }
static const NSInteger kSeasonPlotLines = 4;

// En-tête de saison : titre sur une ligne, synopsis dessous. Le textLabel par défaut tronquait le titre ("Saison 1 (…") dès qu'il portait deux lignes.
@interface SeasonHeader : UITableViewHeaderFooterView
@property (nonatomic, strong) UILabel *title, *plot;
@end

@implementation SeasonHeader
- (instancetype)initWithReuseIdentifier:(NSString *)r {
    if ((self = [super initWithReuseIdentifier:r])) {
        _title = [UILabel new];
        _title.font = [UIFont boldSystemFontOfSize:17];
        _title.textColor = UIColor.whiteColor;
        _plot = [UILabel new];
        _plot.font = SeasonPlotFont();
        _plot.textColor = [UIColor colorWithWhite:0.7 alpha:1];
        _plot.numberOfLines = kSeasonPlotLines;
        self.contentView.backgroundColor = [UIColor colorWithWhite:0.12 alpha:1];
        [self.contentView addSubview:_title];
        [self.contentView addSubview:_plot];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.contentView.bounds.size.width - 48, h = self.contentView.bounds.size.height;
    self.title.frame = CGRectMake(24, 0, w, 44);
    self.plot.frame = CGRectMake(24, 40, w, MAX(h - 48, 0)); // hauteur donnée par heightForHeaderInSection
}
@end

// Saisons = suites consécutives d'épisodes de même groupe (déjà triés par saison).
static NSArray<NSArray<Channel *> *> *Seasons(NSArray<Channel *> *eps) {
    NSMutableArray *out = [NSMutableArray array];
    NSMutableArray *cur = nil;
    NSString *g = nil;
    for (Channel *e in eps) {
        if (!cur || ![e.group isEqualToString:g]) { cur = [NSMutableArray array]; [out addObject:cur]; g = e.group; }
        [cur addObject:e];
    }
    return out;
}

#pragma mark - En-tête

static const CGFloat kFichePosterW = 200, kFichePosterH = 300; // affiche de la fiche (2:3)
static const CGFloat kHeaderHeight = 420; // hauteur de départ, ajustée ensuite par DetailVC (-viewDidLayoutSubviews) selon `fitHeight`

@interface DetailHeader : UIView
@property (nonatomic, strong) UIImageView *backdrop, *poster;
@property (nonatomic, strong) UILabel *titleL, *meta, *plot, *credits;
@property (nonatomic, copy) NSString *rating, *genre, *year;
@property (nonatomic) NSInteger secs;
@property (nonatomic) CGFloat fitHeight; // hauteur nécessaire, calculée par layoutSubviews
@property (nonatomic, strong) UISegmentedControl *picker;
@property (nonatomic, strong) UIButton *play, *resumeBtn, *trailer, *critic;
@end

@implementation DetailHeader

- (instancetype)initWithFrame:(CGRect)f {
    if ((self = [super initWithFrame:f])) {
        self.backgroundColor = AppBG();
        self.clipsToBounds = YES;
        _backdrop = [UIImageView new];
        _backdrop.contentMode = UIViewContentModeScaleAspectFill;
        _backdrop.alpha = 0.3;
        _poster = [UIImageView new];
        _poster.contentMode = UIViewContentModeScaleAspectFill;
        _poster.layer.cornerRadius = 6; // fond seulement (pas de clipsToBounds) : l'image est déjà arrondie
        _titleL = [UILabel new];
        _titleL.font = [UIFont boldSystemFontOfSize:28];
        _titleL.textColor = UIColor.whiteColor;
        _titleL.numberOfLines = 2;
        _meta = [UILabel new];
        _meta.font = [UIFont systemFontOfSize:14];
        _meta.textColor = UIColor.lightGrayColor;
        _plot = [UILabel new];
        _plot.font = [UIFont systemFontOfSize:15];
        _plot.textColor = [UIColor colorWithWhite:0.85 alpha:1];
        _plot.numberOfLines = 8;
        _credits = [UILabel new];
        _credits.font = [UIFont systemFontOfSize:13];
        _credits.textColor = UIColor.lightGrayColor;
        _credits.numberOfLines = 3;
        _picker = PlayerPicker();
        _play = Pill(@"▶  Lecture", YES);
        _resumeBtn = Pill(@"Reprendre la lecture", NO);
        _trailer = Pill(@"Bande-annonce", NO);
        _trailer.hidden = YES; // tant que le panel n'a pas fourni de lien
        _critic = Pill(@"SensCritique", NO);
        for (UIView *v in @[_backdrop, _poster, _titleL, _meta, _plot, _credits, _picker, _play, _resumeBtn, _trailer, _critic]) [self addSubview:v];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat x = 24 + kFichePosterW + 20, tw = MAX(self.bounds.size.width - x - 24, 100), y = 24;
    self.backdrop.frame = self.bounds;
    self.poster.frame = CGRectMake(24, 24, kFichePosterW, kFichePosterH);
    CGFloat th = [self.titleL sizeThatFits:CGSizeMake(tw, CGFLOAT_MAX)].height;
    self.titleL.frame = CGRectMake(x, y, tw, th);
    y += th + 4;
    self.meta.frame = CGRectMake(x, y, tw, 20);
    y += 28;
    CGFloat ph = [self.plot sizeThatFits:CGSizeMake(tw, CGFLOAT_MAX)].height;
    self.plot.frame = CGRectMake(x, y, tw, ph);
    y += ph + 8;
    CGFloat ch = self.credits.text.length ? [self.credits sizeThatFits:CGSizeMake(tw, CGFLOAT_MAX)].height : 0;
    self.credits.frame = CGRectMake(x, y, tw, ch);
    y += ch + 4;
    self.picker.frame = CGRectMake(x, y, MIN(tw, 300), 30);
    y += 42;
    self.play.frame = CGRectMake(x, y, [self.play intrinsicContentSize].width, 38);
    self.resumeBtn.frame = CGRectMake(self.play.hidden ? x : CGRectGetMaxX(self.play.frame) + 12, y, [self.resumeBtn intrinsicContentSize].width, 38);
    if (!self.play.hidden || !self.resumeBtn.hidden) y += 46; // série sans lecture entamée : la rangée des boutons est libre
    self.trailer.frame = CGRectMake(x, y, [self.trailer intrinsicContentSize].width, 38);
    CGFloat cx = self.trailer.hidden ? x : CGRectGetMaxX(self.trailer.frame) + 12;
    self.critic.frame = CGRectMake(cx, y, [self.critic intrinsicContentSize].width, 38);
    self.fitHeight = MAX(24 + kFichePosterH, CGRectGetMaxY(self.critic.frame)) + 24; // bas de l'affiche ou du dernier bouton
}

- (void)fill:(Channel *)c {
    self.titleL.text = c.name;
    self.plot.text = c.plot;
    self.rating = c.rating;
    self.secs = c.duration;
    [self showMeta:c.group];
    self.poster.backgroundColor = ColorForTitle(c.name);
    if (!c.image) return;
    __weak DetailHeader *w = self;
    LoadImage(c.image, kPosterPx, YES, ^(UIImage *i) {
        w.poster.image = i;
        if (i) w.poster.backgroundColor = UIColor.clearColor;
        if (!w.backdrop.image) w.backdrop.image = i; // sans fond dédié, l'affiche agrandie fait office de décor flou
    });
}

// Note, durée, genre et catégorie sur une ligne ; les infos arrivent en deux temps (liste, puis get_vod_info / get_series_info).
- (void)showMeta:(NSString *)g {
    NSMutableArray *parts = [NSMutableArray array];
    if (self.year.length) [parts addObject:self.year];
    if (RatingText(self.rating)) [parts addObject:RatingText(self.rating)];
    if (self.secs > 0) [parts addObject:DurationText(self.secs)];
    if (self.genre.length) [parts addObject:self.genre];
    if (g.length) [parts addObject:g];
    self.meta.text = [parts componentsJoinedByString:@"  ·  "];
}

// `info` : voir ParseXtreamInfo.
- (void)apply:(NSDictionary *)info group:(NSString *)g {
    if (info[@"plot"]) self.plot.text = info[@"plot"];
    if (info[@"rating"]) self.rating = info[@"rating"];
    if (info[@"duration"]) self.secs = [info[@"duration"] integerValue];
    if (info[@"genre"]) self.genre = info[@"genre"];
    if (info[@"year"]) self.year = info[@"year"];
    NSMutableArray *cr = [NSMutableArray array];
    if (info[@"director"]) [cr addObject:[@"De " stringByAppendingString:info[@"director"]]];
    if (info[@"cast"]) [cr addObject:[@"Avec " stringByAppendingString:info[@"cast"]]];
    self.credits.text = [cr componentsJoinedByString:@"\n"];
    [self showMeta:g];
    self.trailer.hidden = !info[@"trailer"];
    NSURL *b = info[@"backdrop"];
    if (!b) { [self setNeedsLayout]; return; }
    __weak DetailHeader *w = self;
    LoadImage(b, 900, NO, ^(UIImage *i) { if (i) w.backdrop.image = i; });
    [self setNeedsLayout];
}

// Film : Lecture, ou Recommencer + Reprendre la lecture. Série : seulement Reprendre la lecture (les épisodes sont dessous), si un épisode est entamé.
- (void)setResume:(NSTimeInterval)pos series:(BOOL)series {
    self.play.hidden = series;
    [self.play setTitle:pos > 0 ? @"▶  Recommencer" : @"▶  Lecture" forState:UIControlStateNormal];
    [self.play sizeToFit];
    self.resumeBtn.hidden = pos <= 0;
    [self setNeedsLayout];
}

@end

#pragma mark - Écran

@interface DetailVC ()
@property (nonatomic, strong) Channel *ch;
@property (nonatomic, strong) DetailHeader *head;
@property (nonatomic, strong) NSURL *trailerURL;
@property (nonatomic, copy) NSArray<NSArray<Channel *> *> *seasons;
@property (nonatomic, strong) NSMutableSet<NSString *> *collapsed; // saisons réduites, par titre ("Saison 2")
@property (nonatomic, copy) NSDictionary<NSNumber *, NSString *> *seasonPlots; // synopsis par numéro de saison (panel), affiché sous le titre quand la saison est dépliée
@property (nonatomic, strong) RowCell *similarRow; // film : rangée "même catégorie" en pied de table
@property (nonatomic, strong) NSURLSession *tmdb; // éphémère (pas de cache disque : la clé est dans l'URL), 3 connexions, annulée au départ de l'écran
@end

@implementation DetailVC

- (instancetype)initWithChannel:(Channel *)ch {
    if ((self = [super initWithStyle:UITableViewStylePlain])) {
        _ch = ch;
        _collapsed = [NSMutableSet set];
        self.title = ch.name;
    }
    return self;
}

- (void)open:(NSURL *)u { if (u) [UIApplication.sharedApplication openURL:u options:@{} completionHandler:nil]; }
- (void)openTrailer { [self open:self.trailerURL]; }
// Pas d'API SensCritique : on ouvre sa recherche avec le titre nettoyé (shortcut: il faut taper sur le bon résultat).
- (void)openCritic {
    NSURLComponents *c = [NSURLComponents componentsWithString:@"https://www.senscritique.com/search"];
    c.queryItems = @[[NSURLQueryItem queryItemWithName:@"query" value:SearchTitle(self.ch.name)]];
    [self open:c.URL];
}

- (BOOL)isSeries { return self.ch.seriesID != nil; }

- (void)viewDidLoad {
    [super viewDidLoad];
    self.tableView.backgroundColor = AppBG();
    self.tableView.separatorColor = [UIColor colorWithWhite:0.25 alpha:1];
    self.tableView.tableFooterView = [UIView new];
    self.tableView.rowHeight = 90;
    self.head = [[DetailHeader alloc] initWithFrame:CGRectMake(0, 0, self.tableView.bounds.size.width, kHeaderHeight)];
    self.head.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [self.head fill:self.ch];
    [self.head.play addTarget:self action:@selector(playFromStart) forControlEvents:UIControlEventTouchUpInside];
    [self.head.resumeBtn addTarget:self action:@selector(playResume) forControlEvents:UIControlEventTouchUpInside];
    [self.head.trailer addTarget:self action:@selector(openTrailer) forControlEvents:UIControlEventTouchUpInside];
    [self.head.critic addTarget:self action:@selector(openCritic) forControlEvents:UIControlEventTouchUpInside];
    self.tableView.tableHeaderView = self.head;
    UIBarButtonItem *fav = [[UIBarButtonItem alloc] initWithTitle:nil style:UIBarButtonItemStylePlain target:self action:@selector(toggleFav)];
    self.navigationItem.rightBarButtonItems = [self isSeries] ? @[fav] : @[fav, [[UIBarButtonItem alloc] initWithTitle:nil style:UIBarButtonItemStylePlain target:self action:@selector(toggleSeen)]];
    [self updateFav];
    if (![self isSeries]) [self showSimilar];
    [self fetch];
}

// Film : les autres films de sa catégorie, lus dans la liste déjà chargée (aucun appel réseau). Rien si la liste n'est pas en mémoire.
// shortcut: 30 premiers dans l'ordre de la liste, pas de tri par pertinence ; la liste est parcourue sur le thread principal (quelques ms pour des dizaines de milliers de titres).
- (void)showSimilar {
    NSArray<Channel *> *all = [Library.shared cached:@"movie"];
    NSString *vod = self.ch.vodID;
    BOOL (^mine)(Channel *) = ^BOOL(Channel *c) {
        if ([c.vodID isEqualToString:vod]) return YES;
        for (Channel *v in c.variants) if ([v.vodID isEqualToString:vod]) return YES;
        return NO;
    };
    NSString *g = self.ch.group; // vide quand on vient de la rangée "Reprendre" : on la retrouve dans la liste
    if (!g.length) for (Channel *c in all) if (mine(c)) { g = c.group; break; }
    if (!g.length) return;
    NSMutableArray<Channel *> *out = [NSMutableArray array];
    for (Channel *c in all) {
        if (out.count >= 30) break;
        if ([c.group isEqualToString:g] && !mine(c)) [out addObject:c];
    }
    if (!out.count) return;
    RowCell *row = [[RowCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    row.frame = CGRectMake(0, 0, self.tableView.bounds.size.width, kRowTop + PosterHeight(kPosterW) + 24);
    row.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    row.head.text = [NSString stringWithFormat:@"Dans la catégorie « %@ »", g];
    row.items = out;
    __weak DetailVC *w = self;
    row.onSelect = ^(Channel *ch) { OpenChannel(w, ch); };
    self.similarRow = row;
    self.tableView.tableFooterView = row;
}

// L'en-tête est placé à la main : la table ne le remesure pas, il faut lui réassigner un cadre à la bonne hauteur.
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    [self.head layoutIfNeeded];
    if (self.head.fitHeight <= 0 || fabs(self.head.fitHeight - self.head.frame.size.height) < 1) return;
    CGRect f = self.head.frame;
    f.size.height = self.head.fitHeight;
    self.head.frame = f;
    self.tableView.tableHeaderView = self.head;
}

// Au retour du lecteur : la position de reprise a changé.
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self refreshResume];
    [self updateFav];
    self.similarRow.items = self.similarRow.items; // progression et coches remises à jour
    [self.tableView reloadData];
}

- (void)updateFav {
    self.navigationItem.rightBarButtonItems[0].title = IsFavorite(self.ch) ? @"★ Favori" : @"☆ Favori";
    if (![self isSeries]) self.navigationItem.rightBarButtonItems[1].title = IsWatched(self.ch) ? @"✓ Vu" : @"Marquer vu";
}
- (void)toggleSeen { SetWatched(self.ch, !IsWatched(self.ch)); [self updateFav]; [self refreshResume]; }
- (void)toggleFav { ToggleFavorite(self.ch); [self updateFav]; }

// Série : l'épisode entamé (la position de reprise sert de marque), nil s'il n'y en a pas.
- (Channel *)resumeEpisode {
    for (NSArray<Channel *> *season in self.seasons) for (Channel *e in season) if (ResumePosition(e) > 0) return e;
    return nil;
}

- (void)refreshResume {
    [self.head setResume:[self isSeries] ? ResumePosition([self resumeEpisode]) : ResumePosition(self.ch) series:[self isSeries]];
}

- (void)playResume {
    Channel *e = [self isSeries] ? [self resumeEpisode] : self.ch;
    if (e && [self isSeries]) [self playEpisode:e]; else PlayChannel(self, e, YES);
}
- (void)playFromStart { PlayChannel(self, self.ch, NO); }

- (void)setMessage:(NSString *)m {
    if (!m) { self.tableView.tableFooterView = [UIView new]; return; }
    UILabel *l = [[UILabel alloc] initWithFrame:CGRectMake(0, 0, self.tableView.bounds.size.width, 80)];
    l.text = m;
    l.textColor = UIColor.lightGrayColor;
    l.textAlignment = NSTextAlignmentCenter;
    l.numberOfLines = 0;
    self.tableView.tableFooterView = l;
}

// Synopsis et fond pour un film ; synopsis, fond et épisodes pour une série.
- (void)fetch {
    NSDictionary *x = CurrentSource();
    BOOL series = [self isSeries];
    if (![x[@"type"] isEqualToString:@"xtream"]) return;
    NSString *action = series ? [NSString stringWithFormat:@"get_series_info&series_id=%ld", (long)self.ch.seriesID.integerValue]
                              : [NSString stringWithFormat:@"get_vod_info&vod_id=%ld", (long)self.ch.vodID.integerValue];
    NSURL *u = XtreamAPIURL(x[@"server"], x[@"user"], x[@"pass"], action);
    if (!u) return;
    if (series) [self setMessage:@"Chargement des épisodes…"];
    [[Session() dataTaskWithURL:u completionHandler:^(NSData *d, NSURLResponse *r, NSError *e) {
        id j = d ? [NSJSONSerialization JSONObjectWithData:d options:0 error:nil] : nil;
        NSArray<Channel *> *eps = series ? ParseXtreamEpisodes(j, x[@"server"], x[@"user"], x[@"pass"]) : nil;
        NSDictionary *info = ParseXtreamInfo(j);
        NSError *err = e ?: HTTPError(r);
        dispatch_async(dispatch_get_main_queue(), ^{
            self.trailerURL = info[@"trailer"];
            [self.head apply:info group:self.ch.group]; [self.view setNeedsLayout];
            if (series) {
                for (Channel *ep in eps) ep.series = self.ch;
                self.seasonPlots = ParseXtreamSeasons(j);
                self.seasons = Seasons(eps);
                [self foldSeasons];
                [self refreshResume];
                [self setMessage:eps.count ? nil : (err.localizedDescription ?: @"Aucun épisode trouvé pour cette série.")];
                [self.tableView reloadData];
            }
            [self loadTMDB:info];
        });
    }] resume];
}

// Optionnel (clé TMDB dans Paramètres) : complète ce que le panel ne donne pas, sans rien écraser.
// shortcut: pas de cache applicatif et les erreurs TMDB (clé refusée, id inconnu) sont ignorées, on garde ce que le panel a donné.
- (void)loadTMDB:(NSDictionary *)info {
    NSString *key = TMDBKey(), *tmdb = info[@"tmdb"];
    if (!TMDBEnabled() || !key.length || !tmdb.length) return;
    NSURLSessionConfiguration *cfg = NSURLSessionConfiguration.ephemeralSessionConfiguration;
    cfg.HTTPMaximumConnectionsPerHost = 3;
    self.tmdb = [NSURLSession sessionWithConfiguration:cfg];
    if ([self isSeries]) {
        dispatch_group_t g = dispatch_group_create();
        NSMutableDictionary<NSNumber *, NSDictionary *> *got = [NSMutableDictionary dictionary]; // saison -> réponse, touché sur la file principale seulement
        for (NSArray<Channel *> *season in self.seasons) {
            NSInteger n = season.firstObject.season;
            NSURLRequest *r = TMDBRequest([NSString stringWithFormat:@"tv/%@/season/%ld", tmdb, (long)n], key);
            if (!r) continue;
            dispatch_group_enter(g);
            [[self.tmdb dataTaskWithRequest:r completionHandler:^(NSData *d, NSURLResponse *resp, NSError *e) {
                NSDictionary *by = ParseTMDBSeason(d ? [NSJSONSerialization JSONObjectWithData:d options:0 error:nil] : nil);
                dispatch_async(dispatch_get_main_queue(), ^{ if (by.count) got[@(n)] = by; dispatch_group_leave(g); });
            }] resume];
        }
        dispatch_group_notify(g, dispatch_get_main_queue(), ^{ // un seul rechargement une fois toutes les saisons reçues
            if (!got.count) return;
            for (NSArray<Channel *> *season in self.seasons) ApplyTMDBSeason(season, season.firstObject.season, got[@(season.firstObject.season)]);
            [self.tableView reloadData];
        });
        return;
    }
    if (info[@"plot"] && info[@"duration"] && info[@"genre"]) return; // rien à compléter
    NSURLRequest *r = TMDBRequest([@"movie/" stringByAppendingString:tmdb], key);
    if (!r) return;
    [[self.tmdb dataTaskWithRequest:r completionHandler:^(NSData *d, NSURLResponse *resp, NSError *e) {
        NSDictionary *t = ParseTMDBInfo(d ? [NSJSONSerialization JSONObjectWithData:d options:0 error:nil] : nil);
        if (!t.count) return;
        NSMutableDictionary *merged = [info mutableCopy] ?: [NSMutableDictionary dictionary];
        for (NSString *k in t) if (!merged[k]) merged[k] = t[k];
        dispatch_async(dispatch_get_main_queue(), ^{ [self.head apply:merged group:self.ch.group]; [self.view setNeedsLayout]; });
    }] resume];
}

// Quitter la fiche abandonne les requêtes TMDB en cours.
- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    if (self.isMovingFromParentViewController) [self.tmdb invalidateAndCancel];
}

#pragma mark - Épisodes

- (NSInteger)numberOfSectionsInTableView:(UITableView *)t { return self.seasons.count; }

- (NSString *)seasonTitle:(NSInteger)s { return self.seasons[s].firstObject.group; }

- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { return [self.collapsed containsObject:[self seasonTitle:s]] ? 0 : self.seasons[s].count; }

- (NSString *)headerTitle:(NSInteger)s {
    return [NSString stringWithFormat:@"%@  %@  (%lu)", [self.collapsed containsObject:[self seasonTitle:s]] ? @"▸" : @"▾", [self seasonTitle:s], (unsigned long)self.seasons[s].count];
}

// Synopsis de la saison, seulement quand elle est dépliée.
- (NSString *)seasonPlot:(NSInteger)s {
    if ([self.collapsed containsObject:[self seasonTitle:s]]) return nil;
    return self.seasonPlots[@(self.seasons[s].firstObject.season)];
}

- (CGFloat)tableView:(UITableView *)t heightForHeaderInSection:(NSInteger)s {
    NSString *p = [self seasonPlot:s];
    if (!p) return 44;
    UIFont *f = SeasonPlotFont();
    CGFloat h = ceil([p boundingRectWithSize:CGSizeMake(t.bounds.size.width - 48, CGFLOAT_MAX) options:NSStringDrawingUsesLineFragmentOrigin attributes:@{NSFontAttributeName: f} context:nil].size.height);
    return 44 + MIN(h, kSeasonPlotLines * ceil(f.lineHeight)) + 8;
}

// À l'ouverture : seules restent dépliées les saisons d'un épisode de l'historique, sinon la première (hors saison 0, les bonus).
- (void)foldSeasons {
    NSMutableSet<NSString *> *open = [NSMutableSet set];
    for (NSArray<Channel *> *season in self.seasons)
        for (Channel *e in season) if (ResumePosition(e) > 0) { [open addObject:season.firstObject.group]; break; }
    if (!open.count) for (NSArray<Channel *> *season in self.seasons) if (season.firstObject.season > 0) { [open addObject:season.firstObject.group]; break; }
    if (!open.count && self.seasons.count) [open addObject:self.seasons[0].firstObject.group];
    [self.collapsed removeAllObjects];
    for (NSArray<Channel *> *season in self.seasons) if (![open containsObject:season.firstObject.group]) [self.collapsed addObject:season.firstObject.group];
}

// Toucher l'en-tête d'une saison la réduit ou la déplie.
- (void)toggleSeason:(UITapGestureRecognizer *)g {
    NSInteger s = g.view.tag - 1;
    if (s < 0 || s >= (NSInteger)self.seasons.count) return;
    NSString *title = [self seasonTitle:s];
    if ([self.collapsed containsObject:title]) [self.collapsed removeObject:title]; else [self.collapsed addObject:title];
    [self.tableView reloadSections:[NSIndexSet indexSetWithIndex:s] withRowAnimation:UITableViewRowAnimationNone];
}

// Appui long : le synopsis en entier (l'en-tête le coupe à 4 lignes).
- (void)showSeasonPlot:(UILongPressGestureRecognizer *)g {
    NSInteger s = g.view.tag - 1;
    if (g.state != UIGestureRecognizerStateBegan || s < 0 || s >= (NSInteger)self.seasons.count) return;
    NSString *plot = self.seasonPlots[@(self.seasons[s].firstObject.season)];
    if (!plot) return;
    UIAlertController *a = [UIAlertController alertControllerWithTitle:[self seasonTitle:s] message:plot preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}

- (UIView *)tableView:(UITableView *)t viewForHeaderInSection:(NSInteger)s {
    SeasonHeader *h = [t dequeueReusableHeaderFooterViewWithIdentifier:@"s"] ?: [[SeasonHeader alloc] initWithReuseIdentifier:@"s"];
    h.tag = s + 1; // la vue est réutilisée : le numéro de saison suit
    if (!h.gestureRecognizers.count) {
        [h addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(toggleSeason:)]];
        [h addGestureRecognizer:[[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(showSeasonPlot:)]];
    }
    h.title.text = [self headerTitle:s];
    NSString *plot = [self seasonPlot:s];
    h.plot.text = plot;
    h.plot.hidden = !plot;
    return h;
}

- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)ip {
    EpisodeCell *c = [t dequeueReusableCellWithIdentifier:@"e"]
        ?: [[EpisodeCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"e"];
    Channel *e = self.seasons[ip.section][ip.row];
    NSTimeInterval p = ResumePosition(e);
    c.backgroundColor = UIColor.clearColor;
    c.textLabel.textColor = UIColor.whiteColor;
    c.textLabel.text = IsWatched(e) ? [@"✓ " stringByAppendingString:e.name] : e.name;
    c.imageView.contentMode = UIViewContentModeScaleAspectFill;
    c.imageView.clipsToBounds = YES;
    c.imageView.backgroundColor = [UIColor colorWithWhite:0.15 alpha:1];
    c.detailTextLabel.textColor = UIColor.lightGrayColor;
    c.detailTextLabel.font = [UIFont systemFontOfSize:13];
    c.detailTextLabel.numberOfLines = 3;
    NSMutableArray *meta = [NSMutableArray array];
    if (e.duration) [meta addObject:DurationText(e.duration)];
    if (e.aired) [meta addObject:e.aired];
    if (RatingText(e.rating)) [meta addObject:RatingText(e.rating)];
    if (p > 0) [meta addObject:[NSString stringWithFormat:@"Reprendre à %@", TimeText(p)]];
    NSString *line = [meta componentsJoinedByString:@" · "];
    c.detailTextLabel.text = e.plot.length ? (line.length ? [line stringByAppendingFormat:@"\n%@", e.plot] : e.plot) : (line.length ? line : nil);
    c.url = e.image;
    if (e.image) {
        NSURL *u = e.image;
        __weak EpisodeCell *w = c;
        c.task = LoadImage(u, 256, NO, ^(UIImage *i) { if (i && [w.url isEqual:u]) w.imageView.image = i; });
    }
    return c;
}

// Tous les épisodes dans l'ordre : le lecteur propose le suivant.
- (void)playEpisode:(Channel *)e {
    NSMutableArray *all = [NSMutableArray array];
    for (NSArray<Channel *> *season in self.seasons) [all addObjectsFromArray:season];
    PlayQueue(self, all, [all indexOfObject:e], YES);
}

- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [t deselectRowAtIndexPath:ip animated:YES];
    [self playEpisode:self.seasons[ip.section][ip.row]];
}

- (UISwipeActionsConfiguration *)tableView:(UITableView *)t trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)ip {
    Channel *e = self.seasons[ip.section][ip.row];
    BOOL w = IsWatched(e);
    UIContextualAction *a = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleNormal title:w ? @"Non vu" : @"Vu" handler:^(UIContextualAction *act, UIView *v, void (^done)(BOOL)) {
        SetWatched(e, !w);
        [t reloadRowsAtIndexPaths:@[ip] withRowAnimation:UITableViewRowAnimationNone];
        done(YES);
    }];
    a.backgroundColor = AppAccent();
    return [UISwipeActionsConfiguration configurationWithActions:@[a]];
}

@end
