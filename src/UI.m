#import "UI.h"
#import "Library.h"
#import "Player.h"
#import <ImageIO/ImageIO.h>

UIColor *AppBG(void) { return [UIColor colorWithWhite:0.055 alpha:1]; }
UIColor *AppAccent(void) { return [UIColor colorWithRed:0.90 green:0.13 blue:0.20 alpha:1]; }

UIColor *ColorForTitle(NSString *s) {
    NSUInteger h = 0;
    for (NSUInteger i = 0; i < s.length; i++) h = h * 31 + [s characterAtIndex:i];
    return [UIColor colorWithHue:(h % 360) / 360.0 saturation:0.45 brightness:0.40 alpha:1];
}

NSString *RatingText(NSString *rating) {
    float v = rating.floatValue;
    return v > 0 ? [NSString stringWithFormat:@"★ %.1f", v] : nil;
}

UIImage *TabIcon(NSString *name) {
    UIGraphicsImageRenderer *r = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(28, 28)];
    UIImage *img = [r imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        UIBezierPath *p = [UIBezierPath bezierPath];
        p.lineWidth = 2;
        p.lineCapStyle = kCGLineCapRound;
        p.lineJoinStyle = kCGLineJoinRound;
        [UIColor.blackColor setStroke];
        [UIColor.blackColor setFill];
        if ([name isEqualToString:@"home"]) {
            [p moveToPoint:CGPointMake(4, 14)]; [p addLineToPoint:CGPointMake(14, 4)]; [p addLineToPoint:CGPointMake(24, 14)];
            [p moveToPoint:CGPointMake(7, 12)]; [p addLineToPoint:CGPointMake(7, 24)]; [p addLineToPoint:CGPointMake(21, 24)]; [p addLineToPoint:CGPointMake(21, 12)];
            [p stroke];
        } else if ([name isEqualToString:@"live"]) { // télé : écran + antenne
            UIBezierPath *tv = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(3, 8, 22, 15) cornerRadius:3];
            tv.lineWidth = 2;
            [tv stroke];
            [p moveToPoint:CGPointMake(9, 3)]; [p addLineToPoint:CGPointMake(14, 8)]; [p addLineToPoint:CGPointMake(19, 3)];
            [p stroke];
        } else if ([name isEqualToString:@"movie"]) { // pellicule : cadre + perforations
            UIBezierPath *f = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(4, 4, 20, 20) cornerRadius:3];
            f.lineWidth = 2;
            [f stroke];
            [p moveToPoint:CGPointMake(10, 4)]; [p addLineToPoint:CGPointMake(10, 24)];
            [p moveToPoint:CGPointMake(18, 4)]; [p addLineToPoint:CGPointMake(18, 24)];
            [p moveToPoint:CGPointMake(4, 11)]; [p addLineToPoint:CGPointMake(10, 11)];
            [p moveToPoint:CGPointMake(4, 17)]; [p addLineToPoint:CGPointMake(10, 17)];
            [p moveToPoint:CGPointMake(18, 11)]; [p addLineToPoint:CGPointMake(24, 11)];
            [p moveToPoint:CGPointMake(18, 17)]; [p addLineToPoint:CGPointMake(24, 17)];
            [p stroke];
        } else if ([name isEqualToString:@"series"]) { // deux cartes empilées
            UIBezierPath *a = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(3, 10, 18, 14) cornerRadius:3];
            a.lineWidth = 2;
            [a stroke];
            [p moveToPoint:CGPointMake(8, 6)]; [p addLineToPoint:CGPointMake(24, 6)]; [p addLineToPoint:CGPointMake(24, 19)];
            [p stroke];
        } else { // réglages : deux curseurs
            [p moveToPoint:CGPointMake(4, 10)]; [p addLineToPoint:CGPointMake(24, 10)];
            [p moveToPoint:CGPointMake(4, 19)]; [p addLineToPoint:CGPointMake(24, 19)];
            [p stroke];
            [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(15, 6, 8, 8)] fill];
            [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(5, 15, 8, 8)] fill];
        }
    }];
    return [img imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
}

UIButton *Pill(NSString *title, BOOL primary) {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    [b setTitle:title forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont boldSystemFontOfSize:15];
    b.backgroundColor = primary ? AppAccent() : [UIColor colorWithWhite:0.3 alpha:1];
    b.layer.cornerRadius = 6;
    b.contentEdgeInsets = UIEdgeInsetsMake(8, 16, 8, 16);
    [b sizeToFit];
    return b;
}

static NSCache *ImageCache(void) {
    static NSCache *c;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ c = [NSCache new]; c.totalCostLimit = 40 * 1024 * 1024; }); // 1 Go de RAM sur l'iPad mini 3
    return c;
}

static NSURLSession *ImageSession(void) {
    static NSURLSession *s;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSURLSessionConfiguration *c = NSURLSessionConfiguration.defaultSessionConfiguration;
        c.HTTPAdditionalHeaders = @{@"User-Agent": kUA};
        c.HTTPMaximumConnectionsPerHost = 4;
        c.timeoutIntervalForRequest = 20;
        c.requestCachePolicy = NSURLRequestReturnCacheDataElseLoad; // les affiches changent rarement
        c.URLCache = [[NSURLCache alloc] initWithMemoryCapacity:4 * 1024 * 1024 diskCapacity:200 * 1024 * 1024 diskPath:@"images"];
        s = [NSURLSession sessionWithConfiguration:c];
    });
    return s;
}

// Recadre `cg` en 2:3 (remplissage) de `h` pixels de haut, coins arrondis.
static UIImage *RoundedPoster(CGImageRef cg, CGFloat h) {
    CGFloat w = round(h * 2 / 3), iw = CGImageGetWidth(cg), ih = CGImageGetHeight(cg), s = MAX(w / iw, h / ih);
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(w, h), NO, 1);
    [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, w, h) cornerRadius:12] addClip];
    [[UIImage imageWithCGImage:cg] drawInRect:CGRectMake((w - iw * s) / 2, (h - ih * s) / 2, iw * s, ih * s)];
    UIImage *r = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return r;
}

static NSMutableDictionary<NSURL *, NSDate *> *gFailed; // URL en échec -> date (thread principal) : un hôte d'images en panne ne bloque pas les 4 connexions à chaque défilement
static const NSTimeInterval kFailedTTL = 600; // puis on réessaie (réseau revenu)

NSURLSessionTask *LoadImage(NSURL *url, CGFloat maxPixel, BOOL poster, void (^done)(UIImage *)) {
    NSString *key = [NSString stringWithFormat:@"%@|%d|%d", url.absoluteString, (int)maxPixel, poster];
    UIImage *hit = [ImageCache() objectForKey:key];
    if (hit) { done(hit); return nil; }
    NSDate *bad = gFailed[url];
    if (bad && -bad.timeIntervalSinceNow < kFailedTTL) { done(nil); return nil; }
    NSURLSessionTask *t = [ImageSession() dataTaskWithURL:url completionHandler:^(NSData *d, NSURLResponse *r, NSError *e) {
        UIImage *img = nil;
        CGImageSourceRef src = d ? CGImageSourceCreateWithData((__bridge CFDataRef)d, NULL) : NULL;
        if (src) {
            // Décodage à la taille d'affichage : une affiche de 2000 px décodée en entier coûterait ~16 Mo.
            NSDictionary *o = @{(id)kCGImageSourceCreateThumbnailFromImageAlways: @YES,
                                (id)kCGImageSourceCreateThumbnailWithTransform: @YES,
                                (id)kCGImageSourceThumbnailMaxPixelSize: @(maxPixel)};
            CGImageRef cg = CGImageSourceCreateThumbnailAtIndex(src, 0, (__bridge CFDictionaryRef)o);
            if (cg) {
                img = poster ? RoundedPoster(cg, maxPixel) : [UIImage imageWithCGImage:cg];
                if (img) [ImageCache() setObject:img forKey:key cost:img.size.width * img.size.height * 4]; // échelle 1 : points = pixels
                CGImageRelease(cg);
            }
            CFRelease(src);
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!img && e.code != NSURLErrorCancelled) { // une cellule réutilisée annule sa tâche : pas un échec
                if (!gFailed) gFailed = [NSMutableDictionary dictionary];
                gFailed[url] = NSDate.date;
            }
            done(img);
        });
    }];
    [t resume];
    return t;
}

static NSString *Initials(NSString *s) {
    NSMutableString *o = [NSMutableString string];
    for (NSString *w in [s componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet])
        if (w.length && o.length < 2) [o appendString:[[w substringToIndex:1] uppercaseString]];
    return o;
}

CGFloat PosterHeight(CGFloat width) { return ceil(width * 1.5) + 56; }

@interface PosterCell ()
@property (nonatomic, strong) UIView *ph; // fond coloré + initiales tant que l'affiche manque (arrondi sans découpe)
@property (nonatomic, strong) UIImageView *img;
@property (nonatomic, strong) UILabel *initials, *title, *sub, *seen; // seen : coche "vu"
@property (nonatomic, strong) UIView *bar;                          // progression d'une lecture entamée
@property (nonatomic) double frac;
@property (nonatomic, strong) NSURL *url;
@property (nonatomic, strong) NSURLSessionTask *task;
@property (nonatomic) BOOL compact;
@end

@implementation PosterCell

- (instancetype)initWithFrame:(CGRect)f {
    if ((self = [super initWithFrame:f])) {
        _ph = [UIView new];
        _ph.layer.cornerRadius = 6;
        _img = [UIImageView new];
        _img.clipsToBounds = YES; // simple rectangle : l'arrondi est déjà dans l'image
        _initials = [UILabel new];
        _initials.font = [UIFont boldSystemFontOfSize:28];
        _initials.textColor = [UIColor colorWithWhite:1 alpha:0.7];
        _initials.textAlignment = NSTextAlignmentCenter;
        _title = [UILabel new];
        _title.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
        _title.textColor = UIColor.whiteColor;
        _title.numberOfLines = 2;
        _sub = [UILabel new];
        _sub.font = [UIFont systemFontOfSize:11];
        _sub.textColor = UIColor.lightGrayColor;
        _bar = [UIView new];
        _bar.backgroundColor = AppAccent();
        _seen = [UILabel new];
        _seen.text = @"✓";
        _seen.font = [UIFont boldSystemFontOfSize:12];
        _seen.textColor = UIColor.whiteColor;
        _seen.textAlignment = NSTextAlignmentCenter;
        _seen.backgroundColor = [UIColor colorWithWhite:0 alpha:0.65];
        _seen.layer.cornerRadius = 10;
        _seen.layer.masksToBounds = YES; // 20x20 : coût négligeable
        for (UIView *v in @[_ph, _img, _title, _sub, _bar, _seen]) [self.contentView addSubview:v];
        [_ph addSubview:_initials];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.contentView.bounds.size.width, h = self.contentView.bounds.size.height;
    if (self.compact) {
        self.ph.frame = CGRectMake(0, 8, 48, 48);
        self.title.font = [UIFont systemFontOfSize:16 weight:UIFontWeightMedium];
        self.title.numberOfLines = 1;
        self.title.frame = CGRectMake(60, 12, w - 60, 22);
        self.sub.frame = CGRectMake(60, 36, w - 60, 16);
    } else {
        CGFloat ih = h - 56;
        self.ph.frame = CGRectMake(0, 0, w, ih);
        self.title.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
        self.title.numberOfLines = 2;
        self.title.frame = CGRectMake(0, ih + 4, w, 34);
        self.sub.frame = CGRectMake(0, ih + 38, w, 14);
    }
    self.img.frame = self.ph.frame;
    self.initials.frame = self.ph.bounds;
    CGRect p = self.ph.frame;
    self.bar.frame = CGRectMake(p.origin.x, CGRectGetMaxY(p) - 3, p.size.width * self.frac, 3);
    self.seen.frame = CGRectMake(CGRectGetMaxX(p) - 26, p.origin.y + 6, 20, 20);
}

- (void)configure:(Channel *)ch compact:(BOOL)compact {
    self.compact = compact;
    self.title.text = ch.name;
    self.sub.text = ch.badges ?: RatingText(ch.rating);
    BOOL media = !compact && !ch.seriesID; // films : progression et coche "vu"
    self.frac = media ? ResumeFraction(ch) : 0;
    self.bar.hidden = self.frac <= 0;
    self.seen.hidden = !media || !IsWatched(ch);
    self.img.image = nil;
    self.img.contentMode = compact ? UIViewContentModeScaleAspectFit : UIViewContentModeScaleAspectFill;
    self.ph.hidden = NO;
    self.ph.backgroundColor = compact ? [UIColor colorWithWhite:0.15 alpha:1] : ColorForTitle(ch.name);
    self.initials.text = Initials(ch.name);
    self.initials.hidden = compact && ch.image; // un logo manquant garde ses initiales
    self.url = ch.image;
    [self setNeedsLayout];
    if (!ch.image) return;
    NSURL *u = ch.image;
    __weak PosterCell *w = self;
    self.task = LoadImage(u, compact ? 120 : kPosterPx, !compact, ^(UIImage *i) {
        if (!i || ![w.url isEqual:u]) return; // cellule réutilisée entre-temps
        w.img.image = i;
        w.initials.hidden = YES;
        w.ph.hidden = !compact; // un logo transparent reste sur son fond sombre
    });
}

- (void)showEPG:(NSString *)text { if (text.length) self.sub.text = text; }

- (void)prepareForReuse {
    [super prepareForReuse];
    self.epgID = nil;
    [self.task cancel];
    self.task = nil;
    self.url = nil;
}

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

@implementation SectionHeader
- (instancetype)initWithFrame:(CGRect)f {
    if ((self = [super initWithFrame:f])) {
        _label = [UILabel new];
        _label.font = [UIFont boldSystemFontOfSize:18];
        _label.textColor = UIColor.whiteColor;
        [self addSubview:_label];
        [self addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(tapped)]];
    }
    return self;
}
- (void)tapped { if (self.onTap) self.onTap(); }
- (void)layoutSubviews {
    [super layoutSubviews];
    self.label.frame = CGRectMake(16, 0, self.bounds.size.width - 32, self.bounds.size.height);
}
@end
