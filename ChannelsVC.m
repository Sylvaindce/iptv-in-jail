#import "ChannelsVC.h"
#import "M3U.h"
#import <AVKit/AVKit.h>

static NSString *const kURLKey = @"playlistURL";
static NSString *const kXtreamKey = @"xtream"; // @{server, user, pass}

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
@end

@implementation ChannelsVC

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Chaînes";
    self.all = self.shown = @[];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Playlist" style:UIBarButtonItemStylePlain target:self action:@selector(choose)];
    self.search = [[UISearchController alloc] initWithSearchResultsController:nil];
    self.search.searchResultsUpdater = self;
    self.search.obscuresBackgroundDuringPresentation = NO;
    self.navigationItem.searchController = self.search;
    self.definesPresentationContext = YES;
    self.refreshControl = [UIRefreshControl new];
    [self.refreshControl addTarget:self action:@selector(load) forControlEvents:UIControlEventValueChanged];
    [self load];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    // Première ouverture : on ne peut présenter une alerte qu'une fois la vue affichée.
    if (!self.all.count && ![self savedURL] && ![self savedXtream]) [self choose];
}

- (NSURL *)savedURL {
    NSURL *u = [NSURL URLWithString:[NSUserDefaults.standardUserDefaults stringForKey:kURLKey] ?: @""];
    return [u.scheme hasPrefix:@"http"] ? u : nil;
}

- (NSDictionary *)savedXtream { return [NSUserDefaults.standardUserDefaults dictionaryForKey:kXtreamKey]; }

// Appelé sur le thread principal avec le résultat d'un chargement (liste vide = échec).
- (void)finish:(NSArray<Channel *> *)list error:(NSError *)e {
    [self.refreshControl endRefreshing];
    if (!list.count) { [self alert:e.localizedDescription ?: @"Aucune chaîne trouvée. Vérifiez l'adresse, les identifiants ou l'abonnement."]; return; }
    self.all = list;
    [self filter];
}

- (void)load {
    NSDictionary *x = [self savedXtream];
    NSURL *url = [self savedURL];
    if (x) { [self loadXtream:x]; return; }
    if (!url) { [self.refreshControl endRefreshing]; return; }
    [[Session() dataTaskWithURL:url completionHandler:^(NSData *d, NSURLResponse *r, NSError *e) {
        NSString *text = d ? ([[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding]
                              ?: [[NSString alloc] initWithData:d encoding:NSISOLatin1StringEncoding]) : nil;
        NSArray *list = text ? ParseM3U(text) : nil;
        NSError *err = e ?: HTTPError(r);
        dispatch_async(dispatch_get_main_queue(), ^{ [self finish:list error:err]; });
    }] resume];
}

// Chaînes et catégories en parallèle ; les catégories sont facultatives (sinon groupe "Autres").
- (void)loadXtream:(NSDictionary *)x {
    NSDictionary<NSString *, NSString *> *actions = @{@"streams": @"get_live_streams", @"cats": @"get_live_categories"};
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
        NSArray *list = ParseXtreamLive(json[@"streams"], json[@"cats"], x[@"server"], x[@"user"], x[@"pass"]);
        dispatch_async(dispatch_get_main_queue(), ^{ [self finish:list error:err]; });
    });
}

// Enregistre l'URL M3U (si valide) puis recharge.
- (void)setURL:(NSString *)s {
    if (![[NSURL URLWithString:s ?: @""].scheme hasPrefix:@"http"]) {
        [self alert:@"Adresse invalide : elle doit commencer par http:// ou https://"];
        return;
    }
    [NSUserDefaults.standardUserDefaults setObject:s forKey:kURLKey];
    [NSUserDefaults.standardUserDefaults removeObjectForKey:kXtreamKey];
    [self load];
}

// shortcut: le mot de passe est stocké en clair dans NSUserDefaults; passer au Keychain si l'appareil est partagé.
- (void)setXtream:(NSDictionary *)input {
    NSDictionary *x = XtreamNormalize(input[@"server"], input[@"user"], input[@"pass"]);
    if (!x) {
        [self alert:@"Serveur invalide : il doit être de la forme http://hote:port"];
        return;
    }
    [NSUserDefaults.standardUserDefaults setObject:x forKey:kXtreamKey];
    [NSUserDefaults.standardUserDefaults removeObjectForKey:kURLKey];
    [self load];
}

- (void)choose {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Source des chaînes" message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    [a addAction:[UIAlertAction actionWithTitle:@"URL M3U / M3U8" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) { [self askURL]; }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Xtream Codes" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) { [self askXtream]; }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Annuler" style:UIAlertActionStyleCancel handler:nil]];
    a.popoverPresentationController.barButtonItem = self.navigationItem.rightBarButtonItem; // obligatoire sur iPad
    [self presentViewController:a animated:YES completion:nil];
}

- (void)askXtream {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Xtream Codes" message:nil preferredStyle:UIAlertControllerStyleAlert];
    NSArray *holders = @[@"Serveur ou URL complète (http://hote:port)", @"Utilisateur", @"Mot de passe"];
    NSArray *keys = @[@"server", @"user", @"pass"];
    for (NSUInteger i = 0; i < holders.count; i++)
        [a addTextFieldWithConfigurationHandler:^(UITextField *f) {
            f.placeholder = holders[i];
            f.text = [self savedXtream][keys[i]];
            f.keyboardType = i == 0 ? UIKeyboardTypeURL : UIKeyboardTypeDefault;
            f.secureTextEntry = i == 2;
            f.autocapitalizationType = UITextAutocapitalizationTypeNone;
            f.autocorrectionType = UITextAutocorrectionTypeNo;
        }];
    __weak UIAlertController *w = a;
    [a addAction:[UIAlertAction actionWithTitle:@"Annuler" style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:@"Charger" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        NSCharacterSet *ws = NSCharacterSet.whitespaceAndNewlineCharacterSet;
        [self setXtream:@{@"server": [w.textFields[0].text stringByTrimmingCharactersInSet:ws],
                          @"user": [w.textFields[1].text stringByTrimmingCharactersInSet:ws],
                          @"pass": w.textFields[2].text ?: @""}];
    }]];
    [self presentViewController:a animated:YES completion:nil];
}

- (void)askURL {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"URL de la playlist" message:@"Adresse http(s) d'un fichier M3U / M3U8" preferredStyle:UIAlertControllerStyleAlert];
    [a addTextFieldWithConfigurationHandler:^(UITextField *f) {
        f.text = [NSUserDefaults.standardUserDefaults stringForKey:kURLKey];
        f.keyboardType = UIKeyboardTypeURL;
        f.autocapitalizationType = UITextAutocapitalizationTypeNone;
        f.autocorrectionType = UITextAutocorrectionTypeNo;
        f.clearButtonMode = UITextFieldViewModeWhileEditing;
    }];
    __weak UIAlertController *w = a;
    [a addAction:[UIAlertAction actionWithTitle:@"Annuler" style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:@"Charger" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        NSString *s = [w.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        [self setURL:s];
    }]];
    [self presentViewController:a animated:YES completion:nil];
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
    c.detailTextLabel.text = ch.group;
    return c;
}

- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [t deselectRowAtIndexPath:ip animated:YES];
    AVPlayerViewController *p = [AVPlayerViewController new];
    // Clé non documentée mais stable depuis iOS 5 : fait suivre le User-Agent aux requêtes HLS.
    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:self.shown[ip.row].url options:@{@"AVURLAssetHTTPHeaderFieldsKey": @{@"User-Agent": kUA}}];
    p.player = [AVPlayer playerWithPlayerItem:[AVPlayerItem playerItemWithAsset:asset]];
    [self presentViewController:p animated:YES completion:^{ [p.player play]; }];
}

@end
