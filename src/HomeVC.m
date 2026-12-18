#import "HomeVC.h"
#import "DetailVC.h"
#import "Favorites.h"
#import "Library.h"
#import "Player.h"
#import "SourcesVC.h"
#import "UI.h"

static const CGFloat kPosterW = 130;
static const CGFloat kRowTop = 38;
static const NSUInteger kRowMax = 30; // affiches par rangée : au-delà, la grille de l'onglet est plus adaptée

#pragma mark - Rangée

@interface RowCell : UITableViewCell <UICollectionViewDataSource, UICollectionViewDelegate>
@property (nonatomic, strong) UILabel *head;
@property (nonatomic, strong) UICollectionView *cv;
@property (nonatomic, copy) NSArray<Channel *> *items;
@property (nonatomic, copy) void (^onSelect)(Channel *);
@end

@implementation RowCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)rid {
    if ((self = [super initWithStyle:style reuseIdentifier:rid])) {
        self.backgroundColor = UIColor.clearColor;
        self.selectionStyle = UITableViewCellSelectionStyleNone;
        _head = [UILabel new];
        _head.font = [UIFont boldSystemFontOfSize:18];
        _head.textColor = UIColor.whiteColor;
        UICollectionViewFlowLayout *l = [UICollectionViewFlowLayout new];
        l.scrollDirection = UICollectionViewScrollDirectionHorizontal;
        l.itemSize = CGSizeMake(kPosterW, PosterHeight(kPosterW));
        l.minimumLineSpacing = 12;
        l.sectionInset = UIEdgeInsetsMake(0, 24, 0, 24);
        _cv = [[UICollectionView alloc] initWithFrame:CGRectZero collectionViewLayout:l];
        _cv.backgroundColor = UIColor.clearColor;
        _cv.showsHorizontalScrollIndicator = NO;
        _cv.dataSource = self;
        _cv.delegate = self;
        [_cv registerClass:PosterCell.class forCellWithReuseIdentifier:@"p"];
        [self.contentView addSubview:_head];
        [self.contentView addSubview:_cv];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.contentView.bounds.size.width;
    self.head.frame = CGRectMake(24, 8, w - 48, 26);
    self.cv.frame = CGRectMake(0, kRowTop, w, PosterHeight(kPosterW));
}

- (void)setItems:(NSArray<Channel *> *)items {
    if (_items == items) { [self.cv reloadItemsAtIndexPaths:self.cv.indexPathsForVisibleItems]; return; } // mêmes données (liste immuable en cache) : position de défilement gardée, progression et coches remises à jour
    _items = [items copy];
    [self.cv reloadData];
    self.cv.contentOffset = CGPointZero;
}

- (NSInteger)collectionView:(UICollectionView *)cv numberOfItemsInSection:(NSInteger)s { return self.items.count; }

- (UICollectionViewCell *)collectionView:(UICollectionView *)cv cellForItemAtIndexPath:(NSIndexPath *)ip {
    PosterCell *c = [cv dequeueReusableCellWithReuseIdentifier:@"p" forIndexPath:ip];
    [c configure:self.items[ip.item] compact:NO];
    return c;
}

- (void)collectionView:(UICollectionView *)cv didSelectItemAtIndexPath:(NSIndexPath *)ip {
    if (self.onSelect) self.onSelect(self.items[ip.item]);
}

@end

#pragma mark - Bannière

@interface BannerView : UIView
@property (nonatomic, strong) UIImageView *bg, *poster;
@property (nonatomic, strong) UILabel *titleL, *meta;
@property (nonatomic, strong) UIButton *play, *info;
- (void)fill:(Channel *)c;
@end

@implementation BannerView

- (instancetype)initWithFrame:(CGRect)f {
    if ((self = [super initWithFrame:f])) {
        self.clipsToBounds = YES;
        self.backgroundColor = AppBG();
        _bg = [UIImageView new];
        _bg.contentMode = UIViewContentModeScaleAspectFill;
        _bg.alpha = 0.3;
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
        _play = Pill(@"▶  Lecture", YES);
        _info = Pill(@"ⓘ  Détails", NO);
        for (UIView *v in @[_bg, _poster, _titleL, _meta, _play, _info]) [self addSubview:v];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat h = self.bounds.size.height, x = 24 + round((h - 40) * 2 / 3) + 20, tw = MAX(self.bounds.size.width - x - 24, 100);
    self.bg.frame = self.bounds;
    self.poster.frame = CGRectMake(24, 20, round((h - 40) * 2 / 3), h - 40);
    CGFloat th = [self.titleL sizeThatFits:CGSizeMake(tw, CGFLOAT_MAX)].height;
    self.titleL.frame = CGRectMake(x, 40, tw, th);
    self.meta.frame = CGRectMake(x, 40 + th + 4, tw, 20);
    self.play.frame = CGRectMake(x, h - 20 - 38, [self.play intrinsicContentSize].width, 38);
    self.info.frame = CGRectMake(CGRectGetMaxX(self.play.frame) + 12, h - 20 - 38, [self.info intrinsicContentSize].width, 38);
}

- (void)fill:(Channel *)c {
    self.titleL.text = c.name;
    self.meta.text = RatingText(c.rating) ? [NSString stringWithFormat:@"%@  ·  %@", RatingText(c.rating), c.group] : c.group;
    self.poster.backgroundColor = ColorForTitle(c.name);
    self.poster.image = self.bg.image = nil;
    if (!c.image) return;
    __weak BannerView *w = self;
    LoadImage(c.image, kPosterPx, YES, ^(UIImage *i) {
        w.poster.image = w.bg.image = i;
        if (i) w.poster.backgroundColor = UIColor.clearColor;
    });
}

@end

#pragma mark - Écran

@interface HomeVC ()
@property (nonatomic, copy) NSArray<NSDictionary *> *rows; // @{title, items}
@property (nonatomic, copy) NSArray<NSDictionary *> *catalog; // rangées films/séries, calculées hors thread principal à chaque (re)chargement
@property (nonatomic) NSInteger catalogGen;
@property (nonatomic, strong) Channel *featured;
@property (nonatomic, strong) BannerView *banner;
@property (nonatomic, strong) UILabel *empty;
@property (nonatomic) BOOL dirty;
@property (nonatomic) BOOL force;   // tirer pour rafraîchir : le prochain chargement ignore le cache disque
@property (nonatomic, copy) NSString *loadError; // dernière erreur de chargement, affichée à la place de "Chargement…"
@end

@implementation HomeVC

- (instancetype)init {
    if ((self = [super initWithStyle:UITableViewStylePlain])) { _dirty = YES; _rows = @[]; _catalog = @[]; }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Accueil";
    self.tableView.backgroundColor = AppBG();
    self.tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
    self.tableView.rowHeight = kRowTop + PosterHeight(kPosterW) + 12;
    self.tableView.allowsSelection = NO;
    self.empty = [UILabel new];
    self.empty.textColor = UIColor.lightGrayColor;
    self.empty.textAlignment = NSTextAlignmentCenter;
    self.empty.numberOfLines = 0;
    self.tableView.backgroundView = self.empty;
    self.banner = [[BannerView alloc] initWithFrame:CGRectMake(0, 0, self.tableView.bounds.size.width, 260)];
    self.banner.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [self.banner.play addTarget:self action:@selector(playFeatured) forControlEvents:UIControlEventTouchUpInside];
    [self.banner.info addTarget:self action:@selector(openFeatured) forControlEvents:UIControlEventTouchUpInside];
    self.refreshControl = [UIRefreshControl new];
    [self.refreshControl addTarget:self action:@selector(refresh) forControlEvents:UIControlEventValueChanged];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(sourceReset) name:LibraryResetNotification object:nil];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self reloadIfNeeded];
    [self rebuild]; // la liste "Reprendre la lecture" a pu changer
}

- (void)reloadIfNeeded {
    if (!self.dirty) return;
    self.dirty = NO;
    BOOL refresh = self.force;
    self.force = NO;
    self.loadError = nil;
    dispatch_group_t g = dispatch_group_create(); // un seul calcul une fois films et séries chargés
    for (NSString *k in @[@"movie", @"series"]) {
        dispatch_group_enter(g);
        [Library.shared loadKind:k refresh:refresh done:^(NSArray<Channel *> *l, NSError *e) { if (e && !l.count) self.loadError = e.localizedDescription; dispatch_group_leave(g); }];
    }
    dispatch_group_notify(g, dispatch_get_main_queue(), ^{ [self.refreshControl endRefreshing]; [self recompute]; });
}

- (void)sourceReset {
    self.dirty = YES;
    self.catalogGen++; // ignore un calcul en cours
    self.loadError = nil;
    self.catalog = @[];
    self.featured = nil;
    [self rebuild];
    if (self.isViewLoaded && self.view.window) [self reloadIfNeeded];
}

- (void)refresh {
    self.force = YES; // reset recharge tout de suite (cet écran est visible) : le drapeau doit être posé avant
    [Library.shared reset]; // recharge aussi les autres onglets, à leur prochaine apparition
}

// Les plus récentes d'abord.
static NSArray<Channel *> *Recent(NSArray<Channel *> *list) {
    NSArray *s = [list sortedArrayUsingComparator:^NSComparisonResult(Channel *a, Channel *b) {
        return a.added > b.added ? NSOrderedAscending : a.added < b.added ? NSOrderedDescending : NSOrderedSame;
    }];
    return s.count > kRowMax ? [s subarrayWithRange:NSMakeRange(0, kRowMax)] : s;
}

// Une rangée par catégorie, dans l'ordre d'apparition, jusqu'à `max` rangées.
static void AddGroups(NSMutableArray *rows, NSArray<Channel *> *list, NSUInteger max) {
    NSMutableArray<NSString *> *order = [NSMutableArray array];
    NSMutableDictionary<NSString *, NSMutableArray *> *by = [NSMutableDictionary dictionary];
    for (Channel *c in list) {
        NSString *g = c.group ?: @"Autres";
        if (!by[g]) { if (order.count >= max) continue; by[g] = [NSMutableArray array]; [order addObject:g]; }
        if (by[g].count < kRowMax) [by[g] addObject:c];
    }
    for (NSString *g in order) [rows addObject:@{@"title": g, @"items": [by[g] copy]}]; // immuable : RowCell ne recharge pas si inchangé
}

// Tri et regroupement de tout le catalogue : une fois par chargement, sur une file de fond (jusqu'à des dizaines de milliers de titres).
- (void)recompute {
    NSArray<Channel *> *movies = [Library.shared cached:@"movie"] ?: @[], *series = [Library.shared cached:@"series"] ?: @[];
    NSInteger gen = ++self.catalogGen;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSMutableArray *rows = [NSMutableArray array];
        NSArray *recentMovies = Recent(movies);
        if (recentMovies.count) [rows addObject:@{@"title": @"Films ajoutés récemment", @"items": recentMovies}];
        if (series.count) [rows addObject:@{@"title": @"Séries ajoutées récemment", @"items": Recent(series)}];
        AddGroups(rows, movies, 5);
        AddGroups(rows, series, 3);
        Channel *featured = nil;
        for (Channel *c in recentMovies) if (c.image) { featured = c; break; }
        dispatch_async(dispatch_get_main_queue(), ^{
            if (gen != self.catalogGen) return;
            self.catalog = rows;
            self.featured = featured;
            [self rebuild];
        });
    });
}

// Léger : "Reprendre" + catalogue déjà calculé. Appelé à chaque apparition.
- (void)rebuild {
    NSMutableArray *rows = [NSMutableArray array];
    NSArray *resume = ResumeList();
    if (resume.count) [rows addObject:@{@"title": @"Reprendre la lecture", @"items": resume}];
    NSArray *favs = FavoriteList();
    if (favs.count) [rows addObject:@{@"title": @"Mes favoris", @"items": favs}];
    [rows addObjectsFromArray:self.catalog];
    self.rows = rows;

    if (self.featured) [self.banner fill:self.featured];
    UIView *header = self.featured ? self.banner : nil;
    if (self.tableView.tableHeaderView != header) self.tableView.tableHeaderView = header;

    self.empty.text = rows.count ? nil
        : !CurrentSource() ? @"Aucune source.\nAjoutez-en une dans Paramètres."
        : ![CurrentSource()[@"type"] isEqualToString:@"xtream"] ? @"L'accueil présente les films et séries d'un compte Xtream Codes.\nLes chaînes sont dans Direct."
        : self.loadError ? [self.loadError stringByAppendingString:@"\nTirez vers le bas pour réessayer."]
        : @"Chargement…";
    [self.tableView reloadData];
}

- (void)playFeatured { if (self.featured) PlayChannel(self, self.featured, YES); }
- (void)openFeatured { if (self.featured) OpenChannel(self, self.featured); }

- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { return self.rows.count; }

- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)ip {
    RowCell *c = [t dequeueReusableCellWithIdentifier:@"r"] ?: [[RowCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"r"];
    c.head.text = self.rows[ip.row][@"title"];
    c.items = self.rows[ip.row][@"items"];
    __weak HomeVC *w = self;
    c.onSelect = ^(Channel *ch) { OpenChannel(w, ch); };
    return c;
}

@end
