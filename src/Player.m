#import "Player.h"
#import "Library.h"
#import <AVKit/AVKit.h>
#import <AVFoundation/AVFoundation.h>
#import <CoreMedia/CoreMedia.h>

static NSString *const kVLCKey = @"useVLC";
static NSString *const kHistory = @"history";
static const NSUInteger kHistoryMax = 20;

static NSUserDefaults *Defaults(void) { return NSUserDefaults.standardUserDefaults; }

// Schéma x-callback de VLC ; l'URL du flux doit être encodée entièrement (elle contient souvent ? & =).
static NSURL *VLCURL(NSURL *u) {
    NSMutableCharacterSet *ok = [[NSCharacterSet alphanumericCharacterSet] mutableCopy];
    [ok addCharactersInString:@"-._~"];
    NSString *e = [u.absoluteString stringByAddingPercentEncodingWithAllowedCharacters:ok];
    return [NSURL URLWithString:[@"vlc-x-callback://x-callback-url/stream?url=" stringByAppendingString:e ?: @""]];
}

static BOOL VLCAvailable(void) { return [UIApplication.sharedApplication canOpenURL:VLCURL([NSURL URLWithString:@"http://x"])]; }
static BOOL UseVLC(void) { return [Defaults() boolForKey:kVLCKey]; }

// --- Historique de reprise : @[@{url, name, image, pos, dur}], le plus récent en premier. ---

static void Remember(Channel *ch, double pos, double dur) {
    if (!ch.url || !isfinite(pos) || !isfinite(dur) || dur < 60) return; // direct : durée indéfinie
    NSMutableArray *h = [[Defaults() arrayForKey:kHistory] mutableCopy] ?: [NSMutableArray array];
    NSString *u = ch.url.absoluteString;
    for (NSDictionary *d in [h copy]) if ([d[@"url"] isEqualToString:u]) [h removeObject:d];
    if (pos >= 30 && pos < dur * 0.95) { // début ou fin de film : rien à reprendre
        [h insertObject:@{@"url": u, @"name": ch.name ?: @"", @"image": ch.image.absoluteString ?: @"", @"pos": @(pos), @"dur": @(dur)} atIndex:0];
        if (h.count > kHistoryMax) [h removeObjectsInRange:NSMakeRange(kHistoryMax, h.count - kHistoryMax)];
    }
    [Defaults() setObject:h forKey:kHistory];
    if (pos >= dur * 0.95 && !IsWatched(ch)) SetWatched(ch, YES);
}

// --- "Vu" : urls, les plus récentes en dernier. ---

static NSString *const kWatched = @"watched";
static const NSUInteger kWatchedMax = 2000;
static NSSet<NSString *> *gWatched; // copie en mémoire : IsWatched est appelé par chaque cellule affichée

BOOL IsWatched(Channel *ch) {
    if (!gWatched) gWatched = [NSSet setWithArray:[Defaults() arrayForKey:kWatched] ?: @[]];
    for (Channel *v in ch.variants ?: @[ch]) if (v.url && [gWatched containsObject:v.url.absoluteString]) return YES;
    return NO;
}

void SetWatched(Channel *ch, BOOL on) {
    NSString *u = ch.url.absoluteString;
    if (!u) return;
    NSMutableArray *a = [[Defaults() arrayForKey:kWatched] mutableCopy] ?: [NSMutableArray array];
    [a removeObject:u];
    if (on) {
        [a addObject:u];
        if (a.count > kWatchedMax) [a removeObjectsInRange:NSMakeRange(0, a.count - kWatchedMax)];
        NSMutableArray *h = [[Defaults() arrayForKey:kHistory] mutableCopy]; // vu : plus rien à reprendre
        for (NSDictionary *d in [h copy]) if ([d[@"url"] isEqualToString:u]) [h removeObject:d];
        if (h) [Defaults() setObject:h forKey:kHistory];
    }
    [Defaults() setObject:a forKey:kWatched];
    gWatched = nil;
}

double ResumeFraction(Channel *ch) {
    NSString *u = ch.url.absoluteString;
    if (!u) return 0;
    for (NSDictionary *d in [Defaults() arrayForKey:kHistory])
        if ([d[@"url"] isEqualToString:u]) return [d[@"dur"] doubleValue] > 0 ? MIN([d[@"pos"] doubleValue] / [d[@"dur"] doubleValue], 1) : 0;
    return 0;
}

NSTimeInterval ResumePosition(Channel *ch) {
    NSString *u = ch.url.absoluteString;
    for (NSDictionary *d in [Defaults() arrayForKey:kHistory]) if ([d[@"url"] isEqualToString:u]) return [d[@"pos"] doubleValue];
    return 0;
}

NSArray<Channel *> *ResumeList(void) {
    NSMutableArray *out = [NSMutableArray array];
    for (NSDictionary *d in [Defaults() arrayForKey:kHistory]) {
        Channel *c = [Channel new];
        c.name = d[@"name"];
        c.url = [NSURL URLWithString:d[@"url"]];
        c.image = [d[@"image"] length] ? [NSURL URLWithString:d[@"image"]] : nil;
        c.group = @"";
        if (c.url) [out addObject:c];
    }
    return out;
}

// --- Lecteur intégré ---

// AVPlayer ne lit pas mkv/avi.
static BOOL IsNative(NSURL *u) {
    NSString *e = u.pathExtension.lowercaseString;
    return !e.length || [@[@"mp4", @"m4v", @"mov", @"m3u8", @"ts"] containsObject:e];
}

static AVPlayerItem *ItemFor(Channel *ch) {
    // Sans VLC, on tente la sortie HLS du panel pour un mkv/avi (non garanti selon le fournisseur).
    NSURL *play = IsNative(ch.url) ? ch.url : [[ch.url URLByDeletingPathExtension] URLByAppendingPathExtension:@"m3u8"];
    // Clé non documentée mais stable depuis iOS 5 : fait suivre le User-Agent aux requêtes HLS.
    return [AVPlayerItem playerItemWithAsset:[AVURLAsset URLAssetWithURL:play options:@{@"AVURLAssetHTTPHeaderFieldsKey": @{@"User-Agent": kUA}}]];
}

@interface PlayerVC : AVPlayerViewController
@property (nonatomic, strong) Channel *channel;
@property (nonatomic, copy) NSArray<Channel *> *queue;
@property (nonatomic) NSInteger index;
@property (nonatomic, strong) id ticker;
@property (nonatomic, strong) AVPlayerItem *watched;
@end

@implementation PlayerVC

// URL sans identifiants (ils sont dans le chemin chez Xtream) : on garde l'hôte et le nom du fichier, de quoi diagnostiquer.
static NSString *SafeURL(NSURL *u) {
    return [NSString stringWithFormat:@"%@://%@%@/…/%@", u.scheme, u.host, u.port ? [NSString stringWithFormat:@":%@", u.port] : @"", u.lastPathComponent];
}

// Sans ça, un flux illisible laisse un écran noir sans explication.
- (void)watch:(AVPlayerItem *)item {
    [self unwatch];
    self.watched = item;
    [item addObserver:self forKeyPath:@"status" options:0 context:NULL];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(failedToEnd:) name:AVPlayerItemFailedToPlayToEndTimeNotification object:item];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(ended:) name:AVPlayerItemDidPlayToEndTimeNotification object:item];
}

- (void)unwatch {
    if (!self.watched) return;
    [self.watched removeObserver:self forKeyPath:@"status"];
    [NSNotificationCenter.defaultCenter removeObserver:self name:nil object:self.watched];
    self.watched = nil;
}

- (void)dealloc { [self unwatch]; }

// Fin d'un épisode : on propose le suivant s'il y en a un.
- (void)ended:(NSNotification *)n {
    [self save];
    NSInteger i = self.index + 1;
    if (i >= (NSInteger)self.queue.count || self.presentedViewController) return;
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Épisode suivant" message:self.queue[i].name preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"Lire" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        self.index = i;
        self.channel = self.queue[i];
        AVPlayerItem *item = ItemFor(self.channel);
        [self watch:item];
        [self.player replaceCurrentItemWithPlayerItem:item];
        [self.player play];
    }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Fermer le lecteur" style:UIAlertActionStyleCancel handler:^(UIAlertAction *x) { [self dismissViewControllerAnimated:YES completion:nil]; }]];
    [self presentViewController:a animated:YES completion:nil];
}

- (void)observeValueForKeyPath:(NSString *)k ofObject:(id)o change:(NSDictionary *)c context:(void *)ctx {
    if (self.watched.status == AVPlayerItemStatusFailed) [self fail:self.watched.error];
}

- (void)failedToEnd:(NSNotification *)n { [self fail:n.userInfo[AVPlayerItemFailedToPlayToEndTimeErrorKey]]; }

- (void)fail:(NSError *)e {
    if (self.presentedViewController) return;
    [self showFailure:e];
}

// Message simple d'abord ; le détail technique est derrière un bouton (une alerte ne se déroule pas, on en ouvre une seconde).
- (void)showFailure:(NSError *)e {
    NSString *ext = self.channel.url.pathExtension.lowercaseString;
    NSURL *v = VLCURL(self.channel.url);
    BOOL vlc = [UIApplication.sharedApplication canOpenURL:v];
    BOOL container = ext.length && ![@[@"mp4", @"m4v", @"mov", @"m3u8", @"ts"] containsObject:ext];
    NSString *msg = container
        ? [NSString stringWithFormat:@"Le format %@ n'est pas pris en charge par le lecteur intégré.%@", ext.uppercaseString, vlc ? @"" : @" Installez VLC pour lire cette vidéo."]
        : @"Cette vidéo ne peut pas être lue. Le serveur n'a pas répondu ou le format n'est pas pris en charge.";
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Lecture impossible" message:msg preferredStyle:UIAlertControllerStyleAlert];
    if (vlc)
        [a addAction:[UIAlertAction actionWithTitle:@"Ouvrir dans VLC" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
            [UIApplication.sharedApplication openURL:v options:@{} completionHandler:nil];
        }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Détails techniques" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) { [self showDetails:e]; }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Fermer le lecteur" style:UIAlertActionStyleCancel handler:^(UIAlertAction *x) { [self dismissViewControllerAnimated:YES completion:nil]; }]];
    [self presentViewController:a animated:YES completion:nil];
}

- (void)showDetails:(NSError *)e {
    NSMutableString *m = [NSMutableString stringWithFormat:@"%@\n(%@ %ld)", e.localizedDescription ?: @"Erreur inconnue", e.domain, (long)e.code];
    if (e.localizedFailureReason) [m appendFormat:@"\n%@", e.localizedFailureReason];
    NSError *u = e.userInfo[NSUnderlyingErrorKey];
    if (u) [m appendFormat:@"\nCause : %@ (%@ %ld)", u.localizedDescription, u.domain, (long)u.code];
    AVPlayerItemErrorLogEvent *ev = self.watched.errorLog.events.lastObject;
    if (ev) [m appendFormat:@"\nServeur : HTTP %ld %@", (long)ev.errorStatusCode, ev.errorComment ?: @""];
    [m appendFormat:@"\n\n%@", SafeURL(self.channel.url)];
    // AVPlayer ne donne ni le corps ni la phrase de la réponse : on redemande les premiers octets pour les lire (une connexion de plus, à la demande seulement).
    NSString *base = [m stringByAppendingString:@"\n\nRéponse du serveur : …"];
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Détails techniques" message:base preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"Retour" style:UIAlertActionStyleCancel handler:^(UIAlertAction *x) { [self showFailure:e]; }]];
    [self presentViewController:a animated:YES completion:nil];
    NSURL *u2 = [(AVURLAsset *)self.watched.asset URL] ?: self.channel.url;
    NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:u2 cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:8];
    [r setValue:@"bytes=0-511" forHTTPHeaderField:@"Range"];
    [[Session() dataTaskWithRequest:r completionHandler:^(NSData *d, NSURLResponse *resp, NSError *err) {
        NSHTTPURLResponse *h = [resp isKindOfClass:NSHTTPURLResponse.class] ? (NSHTTPURLResponse *)resp : nil;
        NSMutableString *t = [NSMutableString string];
        if (h) [t appendFormat:@"HTTP %ld", (long)h.statusCode];
        if (h.allHeaderFields[@"Content-Type"]) [t appendFormat:@" · %@", h.allHeaderFields[@"Content-Type"]];
        NSString *body = [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding]; // nil si c'est de la vidéo
        body = [body stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (body.length) [t appendFormat:@"\n%@", body.length > 300 ? [body substringToIndex:300] : body];
        else if (d.length) [t appendString:@"\n(contenu binaire)"];
        if (err) [t appendFormat:@"\n%@", err.localizedDescription];
        dispatch_async(dispatch_get_main_queue(), ^{ a.message = [m stringByAppendingFormat:@"\n\nRéponse du serveur : %@", t.length ? t : @"aucune"]; });
    }] resume];
}

- (void)save {
    Remember(self.channel, CMTimeGetSeconds(self.player.currentTime), CMTimeGetSeconds(self.player.currentItem.duration));
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (self.ticker) return;
    __weak PlayerVC *w = self;
    self.ticker = [self.player addPeriodicTimeObserverForInterval:CMTimeMakeWithSeconds(10, 1) queue:dispatch_get_main_queue()
                                                       usingBlock:^(CMTime t) { [w save]; }];
}

// Pas de pause ici : fermer l'écran pour passer en Picture-in-Picture doit laisser la lecture continuer.
- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    if (!self.isBeingDismissed) return;
    [self save];
    if (self.ticker) { [self.player removeTimeObserver:self.ticker]; self.ticker = nil; }
    // Ferme la connexion tout de suite : un fournisseur à une seule connexion refuse (509) la lecture suivante sinon.
    [self unwatch];
    [self.player pause];
    [self.player replaceCurrentItemWithPlayerItem:nil];
}

@end

void PlayChannel(UIViewController *from, Channel *ch, BOOL resume) { if (ch) PlayQueue(from, @[ch], 0, resume); }

void PlayQueue(UIViewController *from, NSArray<Channel *> *queue, NSInteger i, BOOL resume) {
    Channel *ch = i >= 0 && i < (NSInteger)queue.count ? queue[i] : nil;
    if (!ch.url) return;
    // VLC : choisi dans les réglages, ou obligatoire pour un format que AVPlayer ne lit pas. Absent, on retombe sur le lecteur intégré.
    NSURL *v = VLCURL(ch.url);
    if ((UseVLC() || !IsNative(ch.url)) && [UIApplication.sharedApplication canOpenURL:v]) { [UIApplication.sharedApplication openURL:v options:@{} completionHandler:nil]; return; }
    PlayerVC *p = [PlayerVC new];
    p.channel = ch;
    p.queue = queue;
    p.index = i;
    AVPlayerItem *item = ItemFor(ch);
    [p watch:item];
    p.player = [AVPlayer playerWithPlayerItem:item];
    NSTimeInterval pos = resume ? ResumePosition(ch) : 0;
    [from presentViewController:p animated:YES completion:^{
        if (pos > 0) [p.player seekToTime:CMTimeMakeWithSeconds(pos, 600)];
        [p.player play];
    }];
}

// --- Réglage ---

@interface PickerTarget : NSObject
- (void)changed:(UISegmentedControl *)s;
@end

@implementation PickerTarget
- (void)changed:(UISegmentedControl *)s { [Defaults() setBool:s.selectedSegmentIndex == 1 forKey:kVLCKey]; }
@end

UISegmentedControl *PlayerPicker(void) {
    static PickerTarget *t; // UIControl ne retient pas sa cible
    static dispatch_once_t once;
    dispatch_once(&once, ^{ t = [PickerTarget new]; });
    UISegmentedControl *s = [[UISegmentedControl alloc] initWithItems:@[@"Lecteur intégré", @"VLC"]];
    BOOL ok = VLCAvailable();
    [s setEnabled:ok forSegmentAtIndex:1];
    if (!ok) [s setTitle:@"VLC (absent)" forSegmentAtIndex:1];
    s.selectedSegmentIndex = ok && UseVLC() ? 1 : 0;
    [s addTarget:t action:@selector(changed:) forControlEvents:UIControlEventValueChanged];
    return s;
}
