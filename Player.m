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

@interface PlayerVC : AVPlayerViewController
@property (nonatomic, strong) Channel *channel;
@property (nonatomic, strong) id ticker;
@end

@implementation PlayerVC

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
}

@end

void PlayChannel(UIViewController *from, Channel *ch, BOOL resume) {
    if (!ch.url) return;
    if (UseVLC()) {
        NSURL *v = VLCURL(ch.url);
        if ([UIApplication.sharedApplication canOpenURL:v]) { [UIApplication.sharedApplication openURL:v options:@{} completionHandler:nil]; return; }
        // VLC désinstallé depuis : on retombe sur le lecteur intégré.
    }
    PlayerVC *p = [PlayerVC new];
    p.channel = ch;
    // Clé non documentée mais stable depuis iOS 5 : fait suivre le User-Agent aux requêtes HLS.
    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:ch.url options:@{@"AVURLAssetHTTPHeaderFieldsKey": @{@"User-Agent": kUA}}];
    p.player = [AVPlayer playerWithPlayerItem:[AVPlayerItem playerItemWithAsset:asset]];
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
