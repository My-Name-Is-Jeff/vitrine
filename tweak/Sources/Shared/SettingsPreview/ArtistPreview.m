#import "ArtistPreview.h"
#import "Shared/PreviewArtwork/SGPreviewArtwork.h"
#import "Core/SGCore.h"
#import <math.h>

// Official Apple Music artist photo and album artwork, loaded as images only.
static NSString *const kDuaPhoto=@"https://is1-ssl.mzstatic.com/image/thumb/AMCArtistImages122/v4/fc/05/ea/fc05eaef-da77-d1a1-cccd-058d2668beaf/1fbd4b36-578b-4bad-be97-d4910f004da8_ami-identity-6a4cdfcea5ca482d082ae1239048d924-2024-03-13T19-39-37.988Z_cropped.png/600x600bb.jpg";
static NSString *const kRadicalOptimism=@"https://is1-ssl.mzstatic.com/image/thumb/Music211/v4/bd/d3/2c/bdd32c8c-bba7-def3-4e1f-2992550b2d16/5021732379115.jpg/600x600bb.jpg";

// Original offline fallback plates are used only until the real photos arrive.
static CGImageRef plate(BOOL sea) {
    static CGImageRef plates[2];
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        const size_t w = 448, h = 132;
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        for (int k = 0; k < 2; k++) {
            NSMutableData *data = [NSMutableData dataWithLength:w*h*4];
            unsigned char *p = data.mutableBytes;
            for (size_t y = 0; y < h; y++) for (size_t x = 0; x < w; x++, p += 4) {
                double u = (double)x / w, v = (double)y / h;
                double n = sin(u*27 + sin(v*10+u*5)) + .5*sin(u*55-v*7) + .25*sin(u*121+v*15);
                double l;
                int r, g, b;
                if (k) {
                    // Irregular glints on blue water; progressively deeper below the surface.
                    double wave = sin(27*v + 2.4*sin(u*12 + v*2) + .8*n);
                    double glint = pow(MAX(0.,wave), 9) * (.5+.5*sin(u*20 + sin(v*19)));
                    l = (.45+.2*n+1.6*glint) * exp(-v*2.7);
                    r = 5+25*l; g = 82+80*l; b = 108+69*l;
                } else {
                    // Warm layered sandstone. The two edges soften into the same flat ochre.
                    double curve = .16 + .22*sin(u*5.4+.3) + .09*sin(u*11-.8);
                    double ledge = .37 + .17*sin(u*4.8-1.) - .09*cos(u*9.);
                    l = (.24*sin(9*u+3*v) + .5*tanh((v-curve)*10)
                         + .52*exp(-pow((v-ledge)*12,2)) + .07*n)*exp(-v*1.6);
                    r = 113+62*l; g = 66+57*l; b = 40+50*l;
                }
                double t = MIN(1.,MAX(0.,(v-.25)/.72)); t = t*t*(3.-2.*t);
                p[0] = MIN(255,MAX(0,r*(1-t)+(k?5:113)*t));
                p[1] = MIN(255,MAX(0,g*(1-t)+(k?82:66)*t));
                p[2] = MIN(255,MAX(0,b*(1-t)+(k?108:40)*t));
                p[3] = 255;
            }
            CGDataProviderRef provider = CGDataProviderCreateWithCFData((__bridge CFDataRef)data);
            plates[k] = CGImageCreate(w,h,8,32,w*4,space,kCGBitmapByteOrder32Big|kCGImageAlphaNoneSkipLast,provider,NULL,NO,kCGRenderingIntentDefault);
            CGDataProviderRelease(provider);
        }
        CGColorSpaceRelease(space);
    });
    return plates[sea ? 1 : 0];
}

@interface SGArtistHeaderBackdrop : UIView
@property (nonatomic) BOOL active;
@property (nonatomic) BOOL fadePhoto;
@end

@implementation SGArtistHeaderBackdrop {
    CALayer *_warm, *_cool;
}
- (CALayer *)layerForSea:(BOOL)sea {
    CALayer *layer = [CALayer layer]; layer.backgroundColor = SGColorRGB(sea ? 0x05526C : 0x714228).CGColor;
    CALayer *band = [CALayer layer]; band.contents = (__bridge id)plate(sea);
    band.contentsGravity = kCAGravityResize; [layer addSublayer:band];
    [self.layer addSublayer:layer]; return layer;
}
// Composite the crop and fade once into the same opaque color as the field.
// This avoids a visible layer seam at the lower edge of the photo band.
static UIImage *photoBand(UIImage *image,BOOL sea) {
    if (!image.CGImage || image.size.width<=0 || image.size.height<=0) return nil;
    CGSize size=CGSizeMake(448,156); UIColor *base=SGColorRGB(sea?0x05526C:0x714228);
    UIGraphicsImageRendererFormat *format=[UIGraphicsImageRendererFormat preferredFormat]; format.scale=1; format.opaque=YES;
    return [[[UIGraphicsImageRenderer alloc] initWithSize:size format:format] imageWithActions:^(UIGraphicsImageRendererContext *context){
        [base setFill]; UIRectFill((CGRect){CGPointZero,size});
        CGFloat scale=size.width/image.size.width, fullH=image.size.height*scale;
        [image drawInRect:CGRectMake(0,-fullH*(sea?.58:.64),size.width,fullH)];
        NSArray *colors=@[(id)[base colorWithAlphaComponent:.05].CGColor,(id)[base colorWithAlphaComponent:.30].CGColor,(id)base.CGColor];
        CGFloat positions[]={0,.25,1}; CGColorSpaceRef space=CGColorSpaceCreateDeviceRGB();
        CGGradientRef gradient=CGGradientCreateWithColors(space,(__bridge CFArrayRef)colors,positions);
        CGContextDrawLinearGradient(context.CGContext,gradient,CGPointZero,CGPointMake(0,size.height*.68),kCGGradientDrawsAfterEndLocation);
        CGGradientRelease(gradient); CGColorSpaceRelease(space);
    }];
}
- (void)photoForLayer:(CALayer *)field sea:(BOOL)sea {
    CALayer *photo=[CALayer layer]; photo.hidden=YES; photo.contentsGravity=kCAGravityResize;
    [field addSublayer:photo];
    __weak CALayer *weakPhoto=photo; __weak CALayer *fallback=field.sublayers.firstObject;
    SGPreviewLoadArtwork(sea?kRadicalOptimism:kDuaPhoto,^(UIImage *image){
        UIImage *band=photoBand(image,sea); if (!band.CGImage) return;
        [CATransaction begin]; [CATransaction setDisableActions:YES];
        weakPhoto.contents=(__bridge id)band.CGImage; weakPhoto.hidden=NO; fallback.hidden=YES;
        [CATransaction commit];
    });
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.layer.cornerCurve = kCACornerCurveContinuous; self.clipsToBounds = YES;
    _warm = [self layerForSea:NO]; _cool = [self layerForSea:YES]; _cool.opacity = 0;
    [self photoForLayer:_warm sea:NO];
    [self photoForLayer:_cool sea:YES];
    for (NSNotificationName name in @[UIAccessibilityReduceMotionStatusDidChangeNotification,
            UIApplicationDidBecomeActiveNotification, UIApplicationWillResignActiveNotification])
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(motionChanged:) name:name object:nil];
    return self;
}
- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; }
- (void)layoutSubviews {
    [super layoutSubviews];
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    for (CALayer *layer in @[_warm,_cool]) {
        layer.frame = self.bounds; CGRect band=CGRectMake(0,0,self.bounds.size.width,self.bounds.size.height*(_fadePhoto ? .34 : .48));
        for (CALayer *part in layer.sublayers) part.frame=band;
    }
    [CATransaction commit];
}
- (void)setFadePhoto:(BOOL)fadePhoto { _fadePhoto = fadePhoto; [self setNeedsLayout]; }
- (void)setActive:(BOOL)active { _active = active; [self updateMotion]; }
- (void)didMoveToWindow { [super didMoveToWindow]; [self updateMotion]; }
- (void)motionChanged:(NSNotification *)note {
    if ([note.name isEqualToString:UIApplicationWillResignActiveNotification]) [_cool removeAnimationForKey:@"artist-field"];
    else [self updateMotion];
}
- (void)updateMotion {
    if (!_active || !self.window || UIAccessibilityIsReduceMotionEnabled() || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) {
        [_cool removeAnimationForKey:@"artist-field"]; return;
    }
    if ([_cool animationForKey:@"artist-field"]) return;
    CAKeyframeAnimation *a = [CAKeyframeAnimation animationWithKeyPath:@"opacity"];
    a.values = @[@0,@0,@1,@1,@0]; a.keyTimes = @[@0,@.38,@.49,@.88,@1];
    a.duration = 8; a.repeatCount = HUGE_VALF; [_cool addAnimation:a forKey:@"artist-field"];
}
@end

// A cut-out, not a brown triangle on top of a white disc: the play
// glyph tracks the field underneath during the entire cross-fade.
@interface SGArtistPlayDisc : UIView
@end
@implementation SGArtistPlayDisc
- (void)drawRect:(CGRect)dirty {
    CGRect b = self.bounds; CGFloat d = MIN(b.size.width,b.size.height);
    [UIColor.whiteColor setFill]; [[UIBezierPath bezierPathWithOvalInRect:b] fill];
    UIImageSymbolConfiguration *configuration = [UIImageSymbolConfiguration configurationWithPointSize:d*.43 weight:UIImageSymbolWeightBold];
    UIImage *play = [UIImage systemImageNamed:@"play.fill" withConfiguration:configuration];
    CGSize s = play.size;
    [play drawInRect:CGRectMake((d-s.width)/2+d*.02,(d-s.height)/2,s.width,s.height)
           blendMode:kCGBlendModeDestinationOut alpha:1];
}
@end

static UIView *roundControl(NSString *symbol, BOOL primary) {
    if (primary) {
        SGArtistPlayDisc *disc = [SGArtistPlayDisc new]; disc.opaque = NO;
        disc.backgroundColor = UIColor.clearColor; disc.contentMode = UIViewContentModeRedraw; return disc;
    }
    UIView *circle = [UIView new]; circle.backgroundColor = [UIColor colorWithWhite:1 alpha:.09];
    circle.layer.borderWidth = .65; circle.layer.borderColor = [UIColor colorWithWhite:1 alpha:.15].CGColor;
    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:15 weight:UIImageSymbolWeightSemibold];
    UIImageView *icon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:symbol withConfiguration:cfg]];
    icon.contentMode = UIViewContentModeCenter; icon.autoresizingMask = UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
    icon.tintColor = UIColor.whiteColor;
    icon.frame = circle.bounds; [circle addSubview:icon]; return circle;
}

// The recording uses this display name for the illustrative artist, not as UI copy.
static NSString *const kSampleArtist = @"Dua Lipa";

@interface SGArtistHeader : UIView
- (instancetype)initWithHeaderKeys:(NSDictionary<NSString *,NSString *> *)keys rows:(NSArray<SGModRow *> *)rows;
- (void)refresh;
@property (nonatomic) BOOL active;
@end
@implementation SGArtistHeader {
    BOOL _redesigned, _logo;
    NSDictionary<NSString *,NSString *> *_keys;
    NSArray<SGModRow *> *_rows;
    SGArtistHeaderBackdrop *_banner;
    UILabel *_name, *_listeners;
    UIView *_actions, *_badge;
}
- (instancetype)initWithHeaderKeys:(NSDictionary<NSString *,NSString *> *)keys rows:(NSArray<SGModRow *> *)rows {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    _keys = [keys copy]; _redesigned = keys[@"logo"] != nil; _rows = [rows copy]; self.accessibilityIdentifier = @"artist-preview";
    _banner = [SGArtistHeaderBackdrop new]; _banner.accessibilityIdentifier = @"artist-banner";
    _banner.isAccessibilityElement = YES; _banner.accessibilityTraits = UIAccessibilityTraitImage;
    [self addSubview:_banner];
    _name = SGPreviewLabel(@"",20,UIFontWeightBold,UIColor.whiteColor); _name.textAlignment = NSTextAlignmentCenter;
    _listeners = SGPreviewLabel(@"",12,UIFontWeightRegular,[UIColor colorWithWhite:1 alpha:.46]); _listeners.textAlignment = NSTextAlignmentCenter;
    _actions = [UIView new]; _actions.accessibilityIdentifier = @"artist-banner-actions";
    for (UIView *v in @[_name, _listeners, _actions]) [_banner addSubview:v];
    _badge = SGPreviewIcon(@"checkmark.seal.fill",UIColor.systemCyanColor,15); [_banner addSubview:_badge];
    [self refresh]; return self;
}
- (void)setActive:(BOOL)active { _active = active; _banner.active = active; }
- (BOOL)shows:(NSString *)key fallback:(BOOL)fallback { return SGPreviewShown(_rows,key,fallback); }
- (void)addControl:(NSString *)symbol key:(NSString *)key primary:(BOOL)primary {
    UIView *v = roundControl(symbol,primary); v.accessibilityIdentifier = key; [_actions addSubview:v];
}
- (void)refresh {
    _logo = _redesigned && [self shows:_keys[@"logo"] fallback:YES];
    _name.text = _logo ? kSampleArtist.lowercaseString : kSampleArtist;
    _name.accessibilityIdentifier = _redesigned ? _keys[@"logo"] : @"artist-name";
    _listeners.text = SGL(@"78.6M monthly listeners");
    _listeners.hidden = !_redesigned && ![self shows:_keys[@"listeners"] fallback:YES];
    _listeners.accessibilityIdentifier = _keys[@"listeners"];
    _badge.hidden = _redesigned || ![self shows:_keys[@"verified"] fallback:YES]; _badge.accessibilityIdentifier = _keys[@"verified"];
    _banner.fadePhoto = !_redesigned && [self shows:_keys[@"fade"] fallback:NO];
    for (UIView *v in _actions.subviews) [v removeFromSuperview];
    if (_redesigned) [self addControl:@"info" key:@"artist-info" primary:NO];
    else {
        if ([self shows:_keys[@"explore"] fallback:YES]) [self addControl:@"play.rectangle" key:_keys[@"explore"] primary:NO];
        if ([self shows:_keys[@"more"] fallback:YES]) [self addControl:@"ellipsis" key:_keys[@"more"] primary:NO];
    }
    [self addControl:@"play.fill" key:@"artist-play" primary:YES];
    if (_redesigned || [self shows:_keys[@"follow"] fallback:YES]) [self addControl:@"person.badge.plus" key:_keys[@"follow"] ?: @"artist-follow" primary:NO];
    if (!_redesigned && [self shows:_keys[@"shuffle"] fallback:YES]) [self addControl:@"shuffle" key:_keys[@"shuffle"] primary:NO];
    _banner.accessibilityLabel = [NSString stringWithFormat:@"%@, %@", SGL(@"Artists"),_name.text];
    _banner.accessibilityValue = _listeners.hidden ? nil : _listeners.text;
    [self setNeedsLayout];
}
- (CGSize)sizeThatFits:(CGSize)size {
    CGFloat w = MAX(1,size.width-self.layoutMargins.left-self.layoutMargins.right);
    return CGSizeMake(size.width, 12+MIN(270,round(w*268./407.))+6);
}
- (void)layoutSubviews {
    [super layoutSubviews]; UIEdgeInsets m = self.layoutMargins;
    CGFloat w = MAX(1,self.bounds.size.width-m.left-m.right), h = MAX(1,self.bounds.size.height-18);
    _banner.frame = CGRectMake(m.left,12,w,h);
    _banner.layer.cornerRadius = MIN(29,round(w*.074));
    CGFloat fontSize = _logo ? w*.195 : MAX(17,MIN(24,w*.055));
    UIFont *font = [UIFont systemFontOfSize:fontSize weight:_logo ? UIFontWeightBlack : UIFontWeightBold];
    if (_logo) {
        UIFontDescriptor *italic = [font.fontDescriptor fontDescriptorWithSymbolicTraits:font.fontDescriptor.symbolicTraits|UIFontDescriptorTraitItalic];
        if (italic) font = [UIFont fontWithDescriptor:italic size:fontSize];
        CGFloat measured = [_name.text sizeWithAttributes:@{NSFontAttributeName:font}].width;
        if (measured>0) font = [font fontWithSize:fontSize*w*.73/measured];
    }
    _name.font = font;
    CGFloat line = ceil(font.lineHeight), titleY = h*(_logo ? .398 : .525);
    _name.frame = CGRectMake(w*.04,titleY-line/2,w*.92,line);
    CGFloat measured = [_name.text sizeWithAttributes:@{NSFontAttributeName:font}].width;
    _badge.frame = CGRectMake(w*.5+MIN(w*.4,measured/2)+4,titleY-7.5,15,15);
    _listeners.frame = CGRectMake(8,h*.615-10,w-16,20);
    CGFloat small = round(h*.165), big = round(h*.243), gap = round(h*.075);
    NSUInteger count = _actions.subviews.count;
    CGFloat total = big+(count-1)*(gap+small);
    _actions.frame = CGRectMake((w-total)/2,h*.831-big/2,total,big);
    CGFloat x = 0;
    for (UIView *v in _actions.subviews) {
        CGFloat side = [v.accessibilityIdentifier isEqualToString:@"artist-play"] ? big : small;
        v.frame = CGRectMake(x,(big-side)/2,side,side); v.layer.cornerRadius = side/2; x += side+gap;
    }
}
@end

@interface SGArtistPreviewController : SGModPage
@property (nonatomic, copy) NSDictionary<NSString *,NSString *> *headerKeys;
@end
@implementation SGArtistPreviewController {
    SGArtistHeader *_header;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    NSMutableArray *rows = [NSMutableArray array];
    for (SGModSection *s in self.settingsSections) [rows addObjectsFromArray:s.rows];
    _header = [[SGArtistHeader alloc] initWithHeaderKeys:self.headerKeys rows:rows]; [self leadWithPreview:_header below:@[]];
    NSSet *headerKeys = [NSSet setWithArray:self.headerKeys.allValues];
    __weak SGArtistHeader *header = _header;
    for (SGModRow *row in rows) if (row.key && [headerKeys containsObject:row.key]) {
        void (^original)(BOOL) = row.changed;
        row.changed = ^(BOOL value) { if (original) original(value); [header refresh]; };
    }
}
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; [_header refresh]; }
- (void)viewDidAppear:(BOOL)animated { [super viewDidAppear:animated]; _header.active = YES; }
- (void)viewWillDisappear:(BOOL)animated { [super viewWillDisappear:animated]; _header.active = NO; }
@end

UIViewController *SGArtistPreviewPage(NSString *intro, NSArray<SGModSection *> *sections, NSDictionary<NSString *,NSString *> *headerKeys) {
    SGArtistPreviewController *page = [[SGArtistPreviewController alloc] initWithTitle:@"Artists" intro:intro sections:sections footer:nil];
    page.headerKeys = headerKeys; return page;
}
