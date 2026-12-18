#import "ChannelsVC.h"
#import "DetailVC.h"
#import "Favorites.h"
#import "Library.h"
#import "Player.h"
#import "SourcesVC.h"
#import "UI.h"

@interface ChannelsVC () <UISearchResultsUpdating>
@property (nonatomic, copy) NSString *kind;
@property (nonatomic, copy) NSArray<Channel *> *all;
@property (nonatomic, copy) NSArray<NSDictionary *> *sections; // @{title, items}, filtrées par la recherche
@property (nonatomic, copy) NSString *message;                 // texte affiché quand il n'y a rien à montrer
@property (nonatomic, strong) UISearchController *search;
@property (nonatomic, strong) UILabel *empty;
@property (nonatomic) BOOL dirty;                              // à (re)charger à la prochaine apparition
@property (nonatomic, strong) NSMutableSet<NSString *> *collapsed; // titres des catégories réduites
@property (nonatomic, strong) NSMutableSet<NSString *> *collapsedSearch; // idem pendant une recherche, remis à zéro à chaque frappe
@property (nonatomic, strong) UIBarButtonItem *toggleAll;
@property (nonatomic, strong) UIBarButtonItem *optionsBtn;     // films et séries : tri, format de fichier (debug), tout réduire
@property (nonatomic) BOOL favDirty;                           // un favori a changé ailleurs (fiche) : section ★ à refaire à la prochaine apparition
@property (nonatomic) NSInteger sortMode;                      // 0 catégories, 1 récents, 2 mieux notés, 3 A–Z
@property (nonatomic, copy) NSArray<Channel *> *sortedCache;   // `all` trié selon sortedMode, recalculé seulement si l'un des deux change
@property (nonatomic, copy) NSArray<Channel *> *sortedBase;
@property (nonatomic) NSInteger sortedMode;
@property (nonatomic, copy) NSString *format;                  // extension filtrée, nil = toutes
@property (nonatomic) CGFloat lastWidth;                       // largeur pour laquelle la taille des cellules a été calculée
@end

@implementation ChannelsVC

- (instancetype)initWithKind:(NSString *)kind {
    UICollectionViewFlowLayout *l = [UICollectionViewFlowLayout new];
    l.minimumInteritemSpacing = 12;
    l.minimumLineSpacing = 16;
    l.sectionInset = UIEdgeInsetsMake(4, 16, 16, 16);
    if ((self = [super initWithCollectionViewLayout:l])) {
        _kind = kind;
        _dirty = YES;
        _all = @[];
        _sections = @[];
        _collapsed = [NSMutableSet set];
        _collapsedSearch = [NSMutableSet set];
    }
    return self;
}

- (BOOL)live { return [self.kind isEqualToString:@"live"]; }

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @{@"live": @"Direct", @"movie": @"Films", @"series": @"Séries"}[self.kind];
    self.definesPresentationContext = YES;
    UICollectionView *cv = self.collectionView;
    cv.backgroundColor = AppBG();
    cv.alwaysBounceVertical = YES;
    [cv registerClass:PosterCell.class forCellWithReuseIdentifier:@"p"];
    [cv registerClass:SectionHeader.class forSupplementaryViewOfKind:UICollectionElementKindSectionHeader withReuseIdentifier:@"h"];

    self.empty = [UILabel new];
    self.empty.textColor = UIColor.lightGrayColor;
    self.empty.textAlignment = NSTextAlignmentCenter;
    self.empty.numberOfLines = 0;
    cv.backgroundView = self.empty;

    self.search = [[UISearchController alloc] initWithSearchResultsController:nil];
    self.search.searchResultsUpdater = self;
    self.search.obscuresBackgroundDuringPresentation = NO;
    self.search.searchBar.barStyle = UIBarStyleBlack;
    self.navigationItem.searchController = self.search;
    self.toggleAll = [[UIBarButtonItem alloc] initWithTitle:@"Tout réduire" style:UIBarButtonItemStylePlain target:self action:@selector(toggleAllSections)];
    self.navigationItem.rightBarButtonItem = self.toggleAll;
    if (![self live]) {
        self.optionsBtn = [[UIBarButtonItem alloc] initWithTitle:@"Options" style:UIBarButtonItemStylePlain target:self action:@selector(options:)];
        self.navigationItem.rightBarButtonItem = self.optionsBtn;
    }

    cv.refreshControl = [UIRefreshControl new];
    [cv.refreshControl addTarget:self action:@selector(refresh) forControlEvents:UIControlEventValueChanged];
    [cv addGestureRecognizer:[[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(longPress:)]];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(sourceReset) name:LibraryResetNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(favoritesChanged) name:FavoritesChangedNotification object:nil];
}

- (void)favoritesChanged { self.favDirty = YES; }

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self reloadIfNeeded];
    if (self.favDirty) [self rebuild];
    else [self.collectionView reloadItemsAtIndexPaths:self.collectionView.indexPathsForVisibleItems]; // progression et coches après un retour du lecteur
}

- (void)reloadIfNeeded {
    if (!self.dirty) return;
    self.dirty = NO;
    [self load:NO];
}

// Taille fixe des cellules, recalculée seulement quand la largeur change (rotation) : pas d'appel par cellule à chaque mise en page.
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat width = self.collectionView.bounds.size.width;
    if (width == self.lastWidth) return;
    self.lastWidth = width;
    BOOL wide = width > 900; // iPad en paysage
    NSInteger n = [self live] ? (wide ? 2 : 1) : (wide ? 6 : 4);
    CGFloat w = floor((width - 32 - (n - 1) * 12) / n);
    UICollectionViewFlowLayout *l = (UICollectionViewFlowLayout *)self.collectionView.collectionViewLayout;
    l.itemSize = CGSizeMake(w, [self live] ? 64 : PosterHeight(w));
    l.headerReferenceSize = CGSizeMake(width, 36);
}

// Source changée : on vide l'écran ; le rechargement attend l'apparition de l'onglet (inutile pour les onglets cachés).
- (void)sourceReset {
    self.all = @[];
    self.format = nil;
    [self.collapsed removeAllObjects];
    [self.collapsedSearch removeAllObjects];
    self.dirty = YES;
    self.message = nil;
    [self rebuild];
    if (self.isViewLoaded && self.view.window) [self reloadIfNeeded];
}

- (void)refresh { [self load:YES]; }

- (NSString *)emptyText:(NSError *)err {
    NSDictionary *s = CurrentSource();
    if (!s) return @"Aucune source.\nAjoutez-en une dans Paramètres.";
    if (![self live] && ![s[@"type"] isEqualToString:@"xtream"]) return @"Films et séries : disponibles avec un compte Xtream Codes.";
    return err.localizedDescription ?: @"Aucun contenu trouvé. Vérifiez l'adresse, les identifiants ou l'abonnement.";
}

- (void)load:(BOOL)refresh {
    self.message = @"Chargement…";
    [self rebuild];
    [Library.shared loadKind:self.kind refresh:refresh done:^(NSArray<Channel *> *list, NSError *err) {
        [self.collectionView.refreshControl endRefreshing];
        self.all = list;
        self.message = list.count ? nil : [self emptyText:err];
        [self rebuild];
    }];
}

// Extensions d'un élément : celles de ses versions s'il est fusionné, sinon la sienne.
static NSArray<NSString *> *Exts(Channel *c) {
    NSMutableArray *r = [NSMutableArray array];
    for (Channel *v in c.variants ?: @[c]) [r addObject:v.url.pathExtension.lowercaseString ?: @""];
    return r;
}

static NSArray<NSString *> *SortTitles(void) { return @[@"Catégories", @"Récents", @"Mieux notés", @"A–Z"]; }

// `all` trié ; mis en cache car trier des dizaines de milliers de lignes à chaque frappe de la recherche serait lent.
- (NSArray<Channel *> *)sortedAll {
    if (self.sortedBase == self.all && self.sortedMode == self.sortMode) return self.sortedCache;
    NSInteger m = self.sortMode;
    self.sortedCache = [self.all sortedArrayWithOptions:NSSortStable usingComparator:^NSComparisonResult(Channel *a, Channel *b) {
        if (m == 1) return a.added == b.added ? NSOrderedSame : a.added > b.added ? NSOrderedAscending : NSOrderedDescending;
        if (m == 2) { double x = a.rating.doubleValue, y = b.rating.doubleValue; return x == y ? NSOrderedSame : x > y ? NSOrderedAscending : NSOrderedDescending; }
        return [a.key compare:b.key];
    }];
    self.sortedBase = self.all;
    self.sortedMode = m;
    return self.sortedCache;
}

- (void)options:(UIBarButtonItem *)sender {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Options" message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    NSArray *t = SortTitles();
    for (NSInteger i = 0; i < (NSInteger)t.count; i++)
        [a addAction:[UIAlertAction actionWithTitle:[NSString stringWithFormat:@"Tri : %@%@", t[i], i == self.sortMode ? @" ✓" : @""] style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
            self.sortMode = i;
            [self rebuild];
            [self.collectionView setContentOffset:CGPointMake(0, -self.collectionView.adjustedContentInset.top) animated:NO];
        }]];
    if ([self.kind isEqualToString:@"movie"])
        [a addAction:[UIAlertAction actionWithTitle:self.format ? [NSString stringWithFormat:@"Format de fichier : %@", self.format] : @"Format de fichier (debug)…" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) { [self pickFormat:sender]; }]];
    if (!self.sortMode)
        [a addAction:[UIAlertAction actionWithTitle:[self allCollapsed] ? @"Tout déplier" : @"Tout réduire" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) { [self toggleAllSections]; }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Annuler" style:UIAlertActionStyleCancel handler:nil]];
    a.popoverPresentationController.barButtonItem = sender;
    [self presentViewController:a animated:YES completion:nil];
}

- (void)pickFormat:(UIBarButtonItem *)sender {
    NSCountedSet *n = [NSCountedSet set];
    for (Channel *c in self.all) for (NSString *e in [NSSet setWithArray:Exts(c)]) [n addObject:e];
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Format (debug)" message:@"Filtre les films par extension de fichier" preferredStyle:UIAlertControllerStyleActionSheet];
    [a addAction:[UIAlertAction actionWithTitle:@"Tous" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) { self.format = nil; [self rebuild]; }]];
    for (NSString *e in [n.allObjects sortedArrayUsingSelector:@selector(compare:)])
        [a addAction:[UIAlertAction actionWithTitle:[NSString stringWithFormat:@"%@ (%lu)", e.length ? e : @"?", (unsigned long)[n countForObject:e]] style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) { self.format = e; [self rebuild]; }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Annuler" style:UIAlertActionStyleCancel handler:nil]];
    a.popoverPresentationController.barButtonItem = sender;
    [self presentViewController:a animated:YES completion:nil];
}

// Regroupe `all` par catégorie (ordre de première apparition) après filtrage par la recherche.
- (void)rebuild {
    NSString *text = self.search.searchBar.text ?: @"";
    NSString *q = text.length ? FoldedKey(text) : @"";
    NSMutableArray<NSString *> *order = [NSMutableArray array];
    NSMutableDictionary<NSString *, NSMutableArray *> *by = [NSMutableDictionary dictionary];
    NSMutableArray<Channel *> *favs = [NSMutableArray array];
    BOOL grouped = !self.sortMode;
    self.favDirty = NO;
    for (Channel *c in (self.sortMode ? [self sortedAll] : self.all)) {
        if (q.length && ![c.key containsString:q]) continue;
        if (self.format && ![Exts(c) containsObject:self.format]) continue;
        NSString *g = self.sortMode ? SortTitles()[self.sortMode] : (c.group ?: @"Autres");
        if (!by[g]) { by[g] = [NSMutableArray array]; [order addObject:g]; }
        [by[g] addObject:c];
        if (grouped && IsFavorite(c)) [favs addObject:c];
    }
    NSMutableArray *s = [NSMutableArray array];
    if (favs.count) [s addObject:@{@"title": @"★ Favoris", @"items": favs}]; // même objets que dans leur catégorie
    for (NSString *g in order) [s addObject:@{@"title": g, @"items": by[g]}];
    self.sections = s;
    self.optionsBtn.title = self.sortMode || self.format ? @"Options •" : @"Options";
    self.toggleAll.title = s.count && [self allCollapsed] ? @"Tout déplier" : @"Tout réduire";
    self.empty.text = s.count ? nil : (q.length && self.all.count ? @"Aucun résultat." : self.message);
    [self.collectionView reloadData];
}

// Anti-rebond : on filtre quand la frappe s'arrête, pas à chaque touche.
- (void)updateSearchResultsForSearchController:(UISearchController *)s {
    [self.collapsedSearch removeAllObjects];
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(rebuild) object:nil];
    [self performSelector:@selector(rebuild) withObject:nil afterDelay:0.25];
}

// Pendant une recherche, l'état de réduction est à part : une catégorie réduite avant ne cache pas de résultat.
- (NSMutableSet<NSString *> *)folded { return self.search.searchBar.text.length ? self.collapsedSearch : self.collapsed; }

- (BOOL)isCollapsed:(NSInteger)section { return [[self folded] containsObject:self.sections[section][@"title"]]; }

- (BOOL)allCollapsed { return [self folded].count >= self.sections.count; }

- (void)toggleAllSections {
    if ([self allCollapsed]) [[self folded] removeAllObjects];
    else for (NSDictionary *s in self.sections) [[self folded] addObject:s[@"title"]];
    [self rebuild];
    [self.collectionView setContentOffset:CGPointMake(0, -self.collectionView.adjustedContentInset.top) animated:NO];
}

- (Channel *)channelAt:(NSIndexPath *)ip { return self.sections[ip.section][@"items"][ip.item]; }

#pragma mark - Collection

- (NSInteger)numberOfSectionsInCollectionView:(UICollectionView *)cv { return self.sections.count; }

- (NSInteger)collectionView:(UICollectionView *)cv numberOfItemsInSection:(NSInteger)s { return [self isCollapsed:s] ? 0 : [self.sections[s][@"items"] count]; }

- (UICollectionViewCell *)collectionView:(UICollectionView *)cv cellForItemAtIndexPath:(NSIndexPath *)ip {
    PosterCell *c = [cv dequeueReusableCellWithReuseIdentifier:@"p" forIndexPath:ip];
    [c configure:[self channelAt:ip] compact:[self live]];
    return c;
}

- (UICollectionReusableView *)collectionView:(UICollectionView *)cv viewForSupplementaryElementOfKind:(NSString *)kind atIndexPath:(NSIndexPath *)ip {
    SectionHeader *h = [cv dequeueReusableSupplementaryViewOfKind:kind withReuseIdentifier:@"h" forIndexPath:ip];
    NSString *title = self.sections[ip.section][@"title"];
    h.label.text = [NSString stringWithFormat:@"%@  %@  (%lu)", [self isCollapsed:ip.section] ? @"▸" : @"▾", title, (unsigned long)[self.sections[ip.section][@"items"] count]];
    __weak ChannelsVC *w = self;
    h.onTap = ^{
        NSMutableSet *f = [w folded];
        if ([f containsObject:title]) [f removeObject:title]; else [f addObject:title];
        w.toggleAll.title = [w allCollapsed] ? @"Tout déplier" : @"Tout réduire";
        [w.collectionView reloadSections:[NSIndexSet indexSetWithIndex:ip.section]]; // pas de re-regroupement de toute la liste
    };
    return h;
}

// Direct : programme en cours, demandé seulement pour les cellules visibles.
- (void)collectionView:(UICollectionView *)cv willDisplayCell:(UICollectionViewCell *)cell forItemAtIndexPath:(NSIndexPath *)ip {
    if (![self live]) return;
    PosterCell *c = (PosterCell *)cell;
    c.epgID = nil;
    if (!EPGEnabled()) return;
    Channel *ch = [self channelAt:ip];
    NSString *eid = (ch.variants.firstObject ?: ch).epgID; // shortcut: la version la plus basse porte le guide ; si elle n'en a pas, rien ne s'affiche
    c.epgID = eid;
    if (!eid) return;
    NSString *t = CachedEPG(eid);
    if (t) { [c showEPG:t]; return; }
    __weak PosterCell *w = c;
    LoadEPG(eid, ^(NSString *text) { if ([w.epgID isEqualToString:eid]) [w showEPG:text]; });
}

- (void)collectionView:(UICollectionView *)cv didEndDisplayingCell:(UICollectionViewCell *)cell forItemAtIndexPath:(NSIndexPath *)ip {
    NSString *eid = [(PosterCell *)cell epgID];
    if (!eid) return;
    for (PosterCell *o in cv.visibleCells) if (o != cell && [o.epgID isEqualToString:eid]) return; // encore affichée ailleurs (ex. ★ Favoris)
    CancelEPG(eid);
}

- (void)collectionView:(UICollectionView *)cv didSelectItemAtIndexPath:(NSIndexPath *)ip {
    OpenChannel(self, [self channelAt:ip]);
}

// Appui long : favori et, pour une ligne regroupée, choix de la qualité / version.
- (void)longPress:(UILongPressGestureRecognizer *)g {
    if (g.state != UIGestureRecognizerStateBegan) return;
    NSIndexPath *ip = [self.collectionView indexPathForItemAtPoint:[g locationInView:self.collectionView]];
    Channel *ch = ip ? [self channelAt:ip] : nil;
    if (!ch) return;
    UIAlertController *a = [UIAlertController alertControllerWithTitle:ch.name message:ch.variants ? @"Choisir la qualité" : nil preferredStyle:UIAlertControllerStyleActionSheet];
    for (Channel *v in ch.variants)
        [a addAction:[UIAlertAction actionWithTitle:v.name style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) { OpenChannel(self, v); }]];
    [a addAction:[UIAlertAction actionWithTitle:IsFavorite(ch) ? @"★ Retirer des favoris" : @"☆ Ajouter aux favoris" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        ToggleFavorite(ch);
        [self rebuild];
    }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Annuler" style:UIAlertActionStyleCancel handler:nil]];
    UICollectionViewCell *cell = [self.collectionView cellForItemAtIndexPath:ip];
    a.popoverPresentationController.sourceView = cell; // obligatoire sur iPad
    a.popoverPresentationController.sourceRect = cell.bounds;
    [self presentViewController:a animated:YES completion:nil];
}

@end
