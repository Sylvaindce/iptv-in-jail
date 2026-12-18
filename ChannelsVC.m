#import "ChannelsVC.h"
#import "M3U.h"
#import "SourcesVC.h"
#import <AVKit/AVKit.h>

// Beaucoup de fournisseurs refusent le User-Agent par défaut d'iOS (CFNetwork / AppleCoreMedia).
static NSString *const kUA = @"VLC/3.0.20 LibVLC/3.0.20";

static NSURLSession *Session(void) {
    static NSURLSession *s;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSURLSessionConfiguration *c = NSURLSessionConfiguration.defaultSessionConfiguration;
        c.HTTPAdditionalHeaders = @{@"User-Agent": kUA};
        s = [NSURLSession sessionWithConfiguration:c];
    });
    return s;
}

// Un 403/404 renvoie du HTML que le parseur ignore : sans ça l'utilisateur ne verrait aucune cause.
static NSError *HTTPError(NSURLResponse *r) {
    NSInteger code = [r isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)r).statusCode : 200;
    if (code < 400) return nil;
    NSString *msg = [NSString stringWithFormat:@"Le serveur a répondu HTTP %ld (accès refusé ou adresse incorrecte).", (long)code];
    return [NSError errorWithDomain:@"HTTP" code:code userInfo:@{NSLocalizedDescriptionKey: msg}];
}

@interface ChannelsVC () <UISearchResultsUpdating>
@property (nonatomic, copy) NSArray<Channel *> *all;
@property (nonatomic, copy) NSArray<Channel *> *shown;
@property (nonatomic, strong) UISearchController *search;
@property (nonatomic, strong) UISegmentedControl *seg;                         // Direct / Films / Séries (Xtream seulement)
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSArray *> *lists; // cache par type, vidé au changement de source
@property (nonatomic, copy) NSArray<Channel *> *fixed;                          // écran d'épisodes : liste figée, pas de source
@property (nonatomic) BOOL asked;                                               // l'écran des sources s'ouvre d'office une seule fois
@end

static NSArray<NSString *> *Kinds(void) { return @[@"live", @"movie", @"series"]; }

@implementation ChannelsVC

- (instancetype)initWithChannels:(NSArray<Channel *> *)channels title:(NSString *)title {
    if ((self = [super initWithStyle:UITableViewStylePlain])) {
        _fixed = channels;
        self.title = title;
    }
    return self;
}

- (NSString *)kind { return Kinds()[self.seg.selectedSegmentIndex]; }

- (void)viewDidLoad {
    [super viewDidLoad];
    self.definesPresentationContext = YES;
    [self.tableView addGestureRecognizer:[[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(longPress:)]];
    if (self.fixed) { self.all = self.shown = self.fixed; return; }
    self.title = @"Chaînes";
    self.all = self.shown = @[];
    self.lists = [NSMutableDictionary dictionary];
    self.seg = [[UISegmentedControl alloc] initWithItems:@[@"Direct", @"Films", @"Séries"]];
    self.seg.selectedSegmentIndex = 0;
    [self.seg addTarget:self action:@selector(switchKind) forControlEvents:UIControlEventValueChanged];
    self.navigationItem.rightBarButtonItems = @[
        [[UIBarButtonItem alloc] initWithTitle:@"Sources" style:UIBarButtonItemStylePlain target:self action:@selector(openSources)],
        [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemRefresh target:self action:@selector(refreshAll)]];
    self.search = [[UISearchController alloc] initWithSearchResultsController:nil];
    self.search.searchResultsUpdater = self;
    self.search.obscuresBackgroundDuringPresentation = NO;
    self.navigationItem.searchController = self.search;
    self.refreshControl = [UIRefreshControl new];
    [self.refreshControl addTarget:self action:@selector(refreshAll) forControlEvents:UIControlEventValueChanged];
    [self load];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    // Première ouverture sans source : on ouvre l'écran des sources (une seule fois, sinon boucle au retour).
    if (!self.fixed && !self.asked && !CurrentSource()) { self.asked = YES; [self openSources]; }
}

- (NSURL *)savedURL {
    NSDictionary *s = CurrentSource();
    if (![s[@"type"] isEqualToString:@"m3u"]) return nil;
    NSURL *u = [NSURL URLWithString:s[@"url"] ?: @""];
    return [u.scheme hasPrefix:@"http"] ? u : nil;
}

// La source active si c'est un compte Xtream (porte server/user/pass), sinon nil.
- (NSDictionary *)savedXtream {
    NSDictionary *s = CurrentSource();
    return [s[@"type"] isEqualToString:@"xtream"] ? s : nil;
}

- (void)openSources {
    SourcesVC *v = [SourcesVC new];
    __weak ChannelsVC *w = self;
    v.onChange = ^{ [w sourceChanged]; };
    [self.navigationController pushViewController:v animated:YES];
}

// Autre source (ou source modifiée / supprimée) : on oublie tout et on revient sur "Direct".
- (void)sourceChanged {
    [self.lists removeAllObjects];
    self.seg.selectedSegmentIndex = 0;
    self.all = @[];
    [self filter];
    [self.refreshControl beginRefreshing];
    [self load];
}

// Bouton ↻ et tirer-pour-rafraîchir : vide le cache des trois onglets, recharge l'onglet affiché
// (les deux autres se rechargent à leur ouverture).
- (void)refreshAll {
    [self.lists removeAllObjects];
    [self.refreshControl beginRefreshing];
    [self load];
}

// Appelé sur le thread principal avec le résultat d'un chargement (liste vide = échec).
// `sid` : source qui a lancé la requête ; si l'utilisateur en a changé entre-temps, la réponse est ignorée.
- (void)finish:(NSArray<Channel *> *)list kind:(NSString *)kind source:(NSString *)sid error:(NSError *)e {
    if (![sid isEqualToString:CurrentSourceID()]) return; // le chargement de la nouvelle source arrêtera le spinner
    [self.refreshControl endRefreshing];
    if (!list.count) { [self alert:e.localizedDescription ?: @"Aucun contenu trouvé. Vérifiez l'adresse, les identifiants ou l'abonnement."]; return; }
    self.lists[kind] = list;
    if ([kind isEqualToString:self.kind]) { // l'utilisateur a peut-être changé d'onglet pendant le chargement
        self.all = list;
        [self filter];
    }
}

- (void)switchKind {
    NSArray *cached = self.lists[self.kind];
    self.all = cached ?: @[];
    [self filter];
    if (!cached) { [self.refreshControl beginRefreshing]; [self load]; }
}

- (void)load {
    NSDictionary *x = [self savedXtream];
    NSURL *url = [self savedURL];
    NSString *sid = CurrentSourceID();
    self.title = CurrentSource()[@"name"] ?: @"Chaînes";
    self.navigationItem.titleView = x ? self.seg : nil;
    if (x) { [self loadXtream:x kind:self.kind]; return; }
    if (!url) { [self.refreshControl endRefreshing]; return; }
    [[Session() dataTaskWithURL:url completionHandler:^(NSData *d, NSURLResponse *r, NSError *e) {
        NSString *text = d ? ([[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding]
                              ?: [[NSString alloc] initWithData:d encoding:NSISOLatin1StringEncoding]) : nil;
        NSArray *list = text ? GroupByQuality(ParseM3U(text)) : nil;
        NSError *err = e ?: HTTPError(r);
        dispatch_async(dispatch_get_main_queue(), ^{ [self finish:list kind:@"live" source:sid error:err]; });
    }] resume];
}

// Contenu et catégories en parallèle ; les catégories sont facultatives (sinon groupe "Autres").
- (void)loadXtream:(NSDictionary *)x kind:(NSString *)kind {
    NSArray<NSString *> *names = XtreamActions(kind);
    NSDictionary<NSString *, NSString *> *actions = @{@"streams": names[0], @"cats": names[1]};
    NSMutableDictionary *json = [NSMutableDictionary dictionary];
    __block NSError *err = nil;
    dispatch_group_t g = dispatch_group_create();
    for (NSString *k in actions) {
        NSURL *u = XtreamAPIURL(x[@"server"], x[@"user"], x[@"pass"], actions[k]);
        if (!u) continue;
        dispatch_group_enter(g);
        [[Session() dataTaskWithURL:u completionHandler:^(NSData *d, NSURLResponse *r, NSError *e) {
            id j = d ? [NSJSONSerialization JSONObjectWithData:d options:0 error:nil] : nil;
            NSError *he = e ?: HTTPError(r);
            @synchronized (json) { if (j) json[k] = j; if (he) err = he; }
            dispatch_group_leave(g);
        }] resume];
    }
    dispatch_group_notify(g, dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSArray *list = ParseXtream(kind, json[@"streams"], json[@"cats"], x[@"server"], x[@"user"], x[@"pass"]);
        if ([kind isEqualToString:@"live"]) list = GroupByQuality(list); // films/séries : un titre n'a pas de variantes SD/HD
        dispatch_async(dispatch_get_main_queue(), ^{ [self finish:list kind:kind source:x[@"id"] error:err]; });
    });
}

- (void)alert:(NSString *)msg {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Erreur" message:msg preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}

- (void)filter {
    NSString *q = self.search.searchBar.text;
    self.shown = q.length
        ? [self.all filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"name CONTAINS[cd] %@ OR group CONTAINS[cd] %@", q, q]]
        : self.all;
    [self.tableView reloadData];
}

- (void)updateSearchResultsForSearchController:(UISearchController *)s { [self filter]; }

- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { return self.shown.count; }

- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *c = [t dequeueReusableCellWithIdentifier:@"c"]
        ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"c"];
    Channel *ch = self.shown[ip.row];
    c.textLabel.text = ch.name;
    c.detailTextLabel.text = ch.badges ? [NSString stringWithFormat:@"%@ · %@", ch.group, ch.badges] : ch.group;
    return c;
}

- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [t deselectRowAtIndexPath:ip animated:YES];
    Channel *ch = self.shown[ip.row];
    if (ch.seriesID) { [self openSeries:ch]; return; }
    [self play:ch]; // ligne regroupée : son url est celle de la plus basse qualité
}

- (void)play:(Channel *)ch {
    AVPlayerViewController *p = [AVPlayerViewController new];
    // Clé non documentée mais stable depuis iOS 5 : fait suivre le User-Agent aux requêtes HLS.
    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:ch.url options:@{@"AVURLAssetHTTPHeaderFieldsKey": @{@"User-Agent": kUA}}];
    p.player = [AVPlayer playerWithPlayerItem:[AVPlayerItem playerItemWithAsset:asset]];
    [self presentViewController:p animated:YES completion:^{ [p.player play]; }];
}

// Appui long sur une chaîne regroupée : choix de la qualité. Sans effet sur les autres lignes.
- (void)longPress:(UILongPressGestureRecognizer *)g {
    if (g.state != UIGestureRecognizerStateBegan) return;
    NSIndexPath *ip = [self.tableView indexPathForRowAtPoint:[g locationInView:self.tableView]];
    Channel *ch = ip ? self.shown[ip.row] : nil;
    if (!ch.variants) return;
    UIAlertController *a = [UIAlertController alertControllerWithTitle:ch.name message:@"Choisir la qualité" preferredStyle:UIAlertControllerStyleActionSheet];
    for (Channel *v in ch.variants)
        [a addAction:[UIAlertAction actionWithTitle:v.name style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) { [self play:v]; }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Annuler" style:UIAlertActionStyleCancel handler:nil]];
    UITableViewCell *cell = [self.tableView cellForRowAtIndexPath:ip];
    a.popoverPresentationController.sourceView = cell; // obligatoire sur iPad
    a.popoverPresentationController.sourceRect = cell.bounds;
    [self presentViewController:a animated:YES completion:nil];
}

// Charge les épisodes d'une série et les affiche dans un écran dédié.
- (void)openSeries:(Channel *)s {
    NSDictionary *x = [self savedXtream];
    NSString *action = [NSString stringWithFormat:@"get_series_info&series_id=%ld", (long)s.seriesID.integerValue];
    NSURL *u = XtreamAPIURL(x[@"server"], x[@"user"], x[@"pass"], action);
    if (!u) return;
    [[Session() dataTaskWithURL:u completionHandler:^(NSData *d, NSURLResponse *r, NSError *e) {
        id j = d ? [NSJSONSerialization JSONObjectWithData:d options:0 error:nil] : nil;
        NSArray *eps = ParseXtreamEpisodes(j, x[@"server"], x[@"user"], x[@"pass"]);
        NSError *err = e ?: HTTPError(r);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!eps.count) { [self alert:err.localizedDescription ?: @"Aucun épisode trouvé pour cette série."]; return; }
            [self.navigationController pushViewController:[[ChannelsVC alloc] initWithChannels:eps title:s.name] animated:YES];
        });
    }] resume];
}

@end
