#import "SourcesVC.h"
#import "Favorites.h"
#import "Library.h"
#import "M3U.h"
#import "Player.h"
#import "UI.h"

// shortcut: les mots de passe Xtream sont stockés en clair dans NSUserDefaults; passer au Keychain si l'appareil est partagé.
static NSString *const kSources = @"sources";
static NSString *const kCurrent = @"currentSource";

static NSUserDefaults *Defaults(void) { return NSUserDefaults.standardUserDefaults; }
static void SaveSources(NSArray *s) { [Defaults() setObject:s forKey:kSources]; }
static void SetCurrent(NSString *i) { if (i) [Defaults() setObject:i forKey:kCurrent]; else [Defaults() removeObjectForKey:kCurrent]; }

static NSString *HostOf(NSString *s) { return [NSURL URLWithString:s ?: @""].host; }

NSString *CurrentSourceID(void) { return [Defaults() stringForKey:kCurrent]; }

NSArray<NSDictionary *> *Sources(void) {
    NSArray *s = [Defaults() arrayForKey:kSources];
    if (s) return s;
    // Migration depuis la version à source unique (clés "xtream" / "playlistURL").
    NSMutableArray *m = [NSMutableArray array];
    NSDictionary *x = [Defaults() dictionaryForKey:@"xtream"];
    NSString *u = [Defaults() stringForKey:@"playlistURL"];
    if (x.count) {
        NSMutableDictionary *d = [x mutableCopy];
        d[@"type"] = @"xtream"; d[@"name"] = HostOf(x[@"server"]) ?: @"Xtream";
        [m addObject:d];
    } else if (u.length) {
        [m addObject:[@{@"type": @"m3u", @"url": u, @"name": HostOf(u) ?: @"Playlist"} mutableCopy]];
    }
    for (NSMutableDictionary *d in m) d[@"id"] = NSUUID.UUID.UUIDString;
    SaveSources(m);
    SetCurrent(m.firstObject[@"id"]);
    [Defaults() removeObjectForKey:@"xtream"];
    [Defaults() removeObjectForKey:@"playlistURL"];
    return m;
}

NSDictionary *CurrentSource(void) {
    NSString *i = CurrentSourceID();
    for (NSDictionary *s in Sources()) if ([s[@"id"] isEqualToString:i]) return s;
    return nil;
}

@interface SourcesVC ()
@property (nonatomic, copy) NSArray<NSDictionary *> *items;
@property (nonatomic) BOOL prompted; // l'invite d'ajout automatique n'est montrée qu'une fois
@end

@implementation SourcesVC

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Paramètres";
    self.tableView.backgroundColor = AppBG();
    self.tableView.separatorColor = [UIColor colorWithWhite:0.25 alpha:1];
    [self addPlayerFooter];
    self.tableView.allowsSelectionDuringEditing = YES; // en mode Modifier, un tap ouvre le formulaire
    self.navigationItem.rightBarButtonItems = @[
        [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemAdd target:self action:@selector(add:)],
        self.editButtonItem];
    [self reload];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (!self.items.count && !self.prompted) { self.prompted = YES; [self add:self.navigationItem.rightBarButtonItems.firstObject]; }
}

// Pastille GitHub simplifiée (disque blanc, tête de chat sombre) : pas d'asset dans le dépôt.
static UIImage *GitHubMark(void) {
    CGFloat d = 28;
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(d, d), NO, 0);
    [UIColor.whiteColor setFill];
    [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(0, 0, d, d)] fill];
    [UIColor.blackColor setFill];
    [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(6, 8, 16, 14)] fill];
    UIBezierPath *ears = [UIBezierPath bezierPath];
    [ears moveToPoint:CGPointMake(6.5, 14)]; [ears addLineToPoint:CGPointMake(7, 5)]; [ears addLineToPoint:CGPointMake(13, 9)];
    [ears moveToPoint:CGPointMake(21.5, 14)]; [ears addLineToPoint:CGPointMake(21, 5)]; [ears addLineToPoint:CGPointMake(15, 9)];
    [ears fill];
    UIImage *i = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return i;
}

// Réglage du lecteur sous la liste des sources.
- (void)addPlayerFooter {
    UIView *f = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 100, 312)];
    UILabel *l = [[UILabel alloc] initWithFrame:CGRectMake(16, 16, 300, 22)];
    l.text = @"Lecteur de lecture";
    l.textColor = UIColor.lightGrayColor;
    UISegmentedControl *p = PlayerPicker();
    p.frame = CGRectMake(16, 48, 320, 32);
    [f addSubview:l];
    [f addSubview:p];
    UIButton *g = [UIButton buttonWithType:UIButtonTypeSystem];
    UILabel *el = [[UILabel alloc] initWithFrame:CGRectMake(16, 96, 260, 31)];
    el.text = @"Programme en cours (Direct)";
    el.textColor = UIColor.lightGrayColor;
    UISwitch *es = [UISwitch new];
    es.frame = CGRectMake(285, 96, 51, 31);
    es.on = EPGEnabled();
    [es addTarget:self action:@selector(epgChanged:) forControlEvents:UIControlEventValueChanged];
    [f addSubview:el];
    [f addSubview:es];
    UILabel *tl = [[UILabel alloc] initWithFrame:CGRectMake(16, 144, 260, 31)];
    tl.text = @"Compléter via TMDB";
    tl.textColor = UIColor.lightGrayColor;
    UISwitch *ts = [UISwitch new];
    ts.frame = CGRectMake(285, 144, 51, 31);
    ts.on = TMDBEnabled();
    [ts addTarget:self action:@selector(tmdbSwitched:) forControlEvents:UIControlEventValueChanged];
    [f addSubview:tl];
    [f addSubview:ts];
    UITextField *tk = [[UITextField alloc] initWithFrame:CGRectMake(16, 192, 320, 36)];
    tk.placeholder = @"Clé API TMDB (facultatif)";
    tk.text = TMDBKey();
    tk.textColor = UIColor.whiteColor;
    tk.attributedPlaceholder = [[NSAttributedString alloc] initWithString:tk.placeholder attributes:@{NSForegroundColorAttributeName: UIColor.grayColor}];
    tk.backgroundColor = [UIColor colorWithWhite:0.15 alpha:1];
    tk.borderStyle = UITextBorderStyleRoundedRect;
    tk.autocapitalizationType = UITextAutocapitalizationTypeNone;
    tk.autocorrectionType = UITextAutocorrectionTypeNo;
    tk.clearButtonMode = UITextFieldViewModeWhileEditing;
    tk.returnKeyType = UIReturnKeyDone;
    [tk addTarget:self action:@selector(tmdbChanged:) forControlEvents:UIControlEventEditingDidEnd];
    [tk addTarget:tk action:@selector(resignFirstResponder) forControlEvents:UIControlEventEditingDidEndOnExit];
    [f addSubview:tk];
    UILabel *th = [[UILabel alloc] initWithFrame:CGRectMake(16, 232, 320, 32)];
    th.text = @"Synopsis, vignettes et durées manquants des fiches (themoviedb.org)";
    th.font = [UIFont systemFontOfSize:12];
    th.numberOfLines = 2;
    th.textColor = UIColor.grayColor;
    [f addSubview:th];
    g.frame = CGRectMake(16, 268, 320, 40);
    g.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
    [g setImage:[GitHubMark() imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal] forState:UIControlStateNormal];
    [g setTitle:@"  Sylvaindce/iptv-in-jail" forState:UIControlStateNormal];
    [g addTarget:self action:@selector(openGitHub) forControlEvents:UIControlEventTouchUpInside];
    [f addSubview:g];
    self.tableView.tableFooterView = f;
}

- (void)tmdbSwitched:(UISwitch *)s { SetTMDBEnabled(s.on); } // pris en compte à la prochaine ouverture d'une fiche

- (void)tmdbChanged:(UITextField *)f { SetTMDBKey(f.text); }

- (void)epgChanged:(UISwitch *)s { SetEPGEnabled(s.on); } // Direct recharge ses cellules visibles à sa prochaine apparition

- (void)openGitHub {
    [UIApplication.sharedApplication openURL:[NSURL URLWithString:@"https://github.com/Sylvaindce/iptv-in-jail"] options:@{} completionHandler:nil];
}

- (void)reload { self.items = Sources(); [self.tableView reloadData]; }
- (void)changed { if (self.onChange) self.onChange(); }

- (void)add:(UIBarButtonItem *)sender {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Nouvelle source" message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    [a addAction:[UIAlertAction actionWithTitle:@"URL M3U / M3U8" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) { [self form:nil type:@"m3u"]; }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Xtream Codes" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) { [self form:nil type:@"xtream"]; }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Annuler" style:UIAlertActionStyleCancel handler:nil]];
    a.popoverPresentationController.barButtonItem = sender; // obligatoire sur iPad
    [self presentViewController:a animated:YES completion:nil];
}

// Formulaire d'ajout (src == nil) ou de modification.
- (void)form:(NSDictionary *)src type:(NSString *)type {
    BOOL x = [type isEqualToString:@"xtream"];
    NSArray *keys = x ? @[@"name", @"server", @"user", @"pass"] : @[@"name", @"url"];
    NSArray *holders = x ? @[@"Nom", @"Serveur ou URL complète (http://hote:port)", @"Utilisateur", @"Mot de passe"]
                         : @[@"Nom", @"URL M3U / M3U8 (http://...)"];
    UIAlertController *a = [UIAlertController alertControllerWithTitle:src ? @"Modifier la source" : x ? @"Source Xtream Codes" : @"Source M3U"
                                                               message:nil preferredStyle:UIAlertControllerStyleAlert];
    for (NSUInteger i = 0; i < keys.count; i++)
        [a addTextFieldWithConfigurationHandler:^(UITextField *f) {
            f.placeholder = holders[i];
            f.text = src[keys[i]];
            f.keyboardType = (i == 1) ? UIKeyboardTypeURL : UIKeyboardTypeDefault;
            f.secureTextEntry = [keys[i] isEqualToString:@"pass"];
            f.autocapitalizationType = UITextAutocapitalizationTypeNone;
            f.autocorrectionType = UITextAutocorrectionTypeNo;
        }];
    __weak UIAlertController *w = a;
    [a addAction:[UIAlertAction actionWithTitle:@"Annuler" style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:@"Enregistrer" style:UIAlertActionStyleDefault handler:^(UIAlertAction *act) {
        NSCharacterSet *ws = NSCharacterSet.whitespaceAndNewlineCharacterSet;
        NSMutableDictionary *n = [@{@"type": type} mutableCopy];
        for (NSUInteger i = 0; i < keys.count; i++) {
            NSString *t = w.textFields[i].text ?: @"";
            n[keys[i]] = [keys[i] isEqualToString:@"pass"] ? t : [t stringByTrimmingCharactersInSet:ws]; // un mot de passe peut contenir des espaces
        }
        [self save:n replacing:src];
    }]];
    [self presentViewController:a animated:YES completion:nil];
}

- (void)save:(NSMutableDictionary *)n replacing:(NSDictionary *)old {
    if ([n[@"type"] isEqualToString:@"xtream"]) {
        NSDictionary *c = XtreamNormalize(n[@"server"], n[@"user"], n[@"pass"]);
        if (!c) { [self alert:@"Serveur invalide : il doit être de la forme http://hote:port"]; return; }
        [n addEntriesFromDictionary:c];
    } else if (![[NSURL URLWithString:n[@"url"] ?: @""].scheme hasPrefix:@"http"]) {
        [self alert:@"Adresse invalide : elle doit commencer par http:// ou https://"];
        return;
    }
    if (![n[@"name"] length]) n[@"name"] = HostOf(n[@"url"] ?: n[@"server"]) ?: @"Source";
    n[@"id"] = old[@"id"] ?: NSUUID.UUID.UUIDString;

    NSMutableArray *all = [self.items mutableCopy];
    NSUInteger i = old ? [all indexOfObject:old] : NSNotFound;
    if (i != NSNotFound) all[i] = n; else [all addObject:n];
    SaveSources(all);
    if (!CurrentSource()) SetCurrent(n[@"id"]); // première source : active d'office
    [self reload];
    if ([n[@"id"] isEqualToString:CurrentSourceID()]) [self changed];
}

- (void)alert:(NSString *)msg {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Erreur" message:msg preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}

- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { return self.items.count; }

- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *c = [t dequeueReusableCellWithIdentifier:@"s"]
        ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"s"];
    NSDictionary *s = self.items[ip.row];
    BOOL x = [s[@"type"] isEqualToString:@"xtream"];
    c.backgroundColor = [UIColor colorWithWhite:0.12 alpha:1];
    c.textLabel.textColor = UIColor.whiteColor;
    c.detailTextLabel.textColor = UIColor.lightGrayColor;
    c.textLabel.text = s[@"name"];
    c.detailTextLabel.text = [NSString stringWithFormat:@"%@ · %@", x ? @"Xtream" : @"M3U", HostOf(x ? s[@"server"] : s[@"url"]) ?: @""];
    c.accessoryType = [s[@"id"] isEqualToString:CurrentSourceID()] ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    return c;
}

- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)ip {
    NSDictionary *s = self.items[ip.row];
    if (t.isEditing) { [t deselectRowAtIndexPath:ip animated:YES]; [self form:s type:s[@"type"]]; return; }
    if (![s[@"id"] isEqualToString:CurrentSourceID()]) { SetCurrent(s[@"id"]); [self changed]; }
    [t reloadData]; // la coche suit la source active (l'écran est la racine d'un onglet : plus de retour en arrière)
}

- (void)tableView:(UITableView *)t commitEditingStyle:(UITableViewCellEditingStyle)style forRowAtIndexPath:(NSIndexPath *)ip {
    if (style != UITableViewCellEditingStyleDelete) return;
    NSMutableArray *all = [self.items mutableCopy];
    NSDictionary *gone = all[ip.row];
    [all removeObjectAtIndex:ip.row];
    SaveSources(all);
    ForgetFavorites(gone[@"id"]);
    BOOL wasCurrent = [gone[@"id"] isEqualToString:CurrentSourceID()];
    if (wasCurrent) SetCurrent(all.firstObject[@"id"]); // la suivante, ou aucune
    [self reload];
    if (wasCurrent) [self changed];
}

@end
