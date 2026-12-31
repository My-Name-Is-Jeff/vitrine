#import "SGAppearancePreview.h"
#import "Settings/SGPageStyle.h"
#import "Core/SGCore.h"
#import "Native/Appearance/Appearance.h"
#import "Redesigned/Kit/SGRAccent.h"
#import "Redesigned/Kit/SGRGlassLook.h"

static NSString *const kSampleTitle = @"Starboy", *const kSampleInfo = @"The Weeknd · 2016", *const kSampleArtists = @"The Weeknd, Daft Punk";
static UILabel *sampleLabel(NSString *text, CGFloat size, UIFontWeight weight, UIColor *color) {
    UILabel *label=[UILabel new]; label.text=text; label.font=[UIFont systemFontOfSize:size weight:weight];
    label.textColor=color; label.adjustsFontSizeToFitWidth=YES; label.minimumScaleFactor=.65; return label;
}
static UIImageView *sampleGlyph(NSString *name, UIColor *color) {
    UIImageView *view=[[UIImageView alloc] initWithImage:[UIImage systemImageNamed:name]];
    view.tintColor=color; view.contentMode=UIViewContentModeScaleAspectFit; return view;
}
@interface SGAppearancePreview : UIView
- (instancetype)initWithRedesign:(BOOL)redesigned;
- (void)reload;
@end

@implementation SGAppearancePreview {
    BOOL _redesigned, _hasSnapshot;
    NSInteger _color, _style;
    BOOL _tint, _touch, _black, _legacy, _reduced;
    UILabel *_heading, *_detail;
    UIView *_scene, *_orb, *_accentSwatch, *_back;
    UILabel *_metadata, *_song, *_artists;
    UIImageView *_play, *_shuffle, *_backGlyph, *_add, *_more;
    CAGradientLayer *_backdrop;
    UIView *_plainPane;
    UIVisualEffectView *_glassPane;
    UIButton *_sample;
}

- (instancetype)initWithRedesign:(BOOL)redesigned {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    _redesigned = redesigned;
    self.accessibilityIdentifier = @"appearance-preview";
    self.backgroundColor = UIColor.clearColor;
    self.layer.cornerRadius = 24;
    self.layer.cornerCurve = kCACornerCurveContinuous;
    self.clipsToBounds = YES;

    _heading = [UILabel new];
    _heading.text = kSampleTitle;
    _heading.textAlignment = NSTextAlignmentCenter;
    _heading.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    _heading.adjustsFontForContentSizeCategory = YES;
    _heading.textColor = UIColor.whiteColor;
    _heading.numberOfLines = 1;
    _heading.accessibilityTraits |= UIAccessibilityTraitHeader;
    _detail = [UILabel new];
    _detail.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    _detail.adjustsFontForContentSizeCategory = YES;
    _detail.numberOfLines = 0;
    _detail.textColor = SGGrey();
    _detail.accessibilityIdentifier = @"appearance-preview-detail";
    [self addSubview:_heading];
    [self addSubview:_detail]; _detail.hidden=YES;

    _scene = [UIView new];
    _scene.backgroundColor = UIColor.blackColor;
    _scene.layer.cornerRadius = 26;
    _scene.layer.borderWidth = 1; _scene.layer.borderColor = [UIColor colorWithWhite:1 alpha:.14].CGColor;
    _scene.layer.cornerCurve = kCACornerCurveContinuous;
    _scene.clipsToBounds = YES;
    [self addSubview:_scene];
    _backdrop = [CAGradientLayer layer];
    _backdrop.startPoint = CGPointMake(.5,0);
    _backdrop.endPoint = CGPointMake(.5,1);
    _backdrop.actions = @{@"colors": NSNull.null, @"bounds": NSNull.null, @"position": NSNull.null};
    [_scene.layer addSublayer:_backdrop];
    // An original, purely decorative shape gives the clear and regular glass something to refract.
    _orb = [UIView new];
    _orb.backgroundColor = UIColor.clearColor;
    [_scene addSubview:_orb];

    _accentSwatch = [UIView new];
    _accentSwatch.accessibilityIdentifier = @"appearance-preview-accent";
    _accentSwatch.accessibilityLabel = SGL(@"Accent color");
    _accentSwatch.isAccessibilityElement = YES;
    [_scene addSubview:_accentSwatch];
    _play=sampleGlyph(@"play.fill",UIColor.blackColor); [_accentSwatch addSubview:_play];
    _back=[UIView new]; _back.backgroundColor=[UIColor colorWithWhite:1 alpha:.13]; [_scene addSubview:_back];
    _backGlyph=sampleGlyph(@"chevron.left",UIColor.whiteColor); [_back addSubview:_backGlyph];
    [_heading removeFromSuperview]; [_scene addSubview:_heading];
    _metadata=sampleLabel(kSampleInfo,14,UIFontWeightRegular,SGGrey());
    _song=sampleLabel(kSampleTitle,16,UIFontWeightMedium,UIColor.whiteColor);
    _artists=sampleLabel(kSampleArtists,13,UIFontWeightRegular,SGGrey());
    _shuffle=sampleGlyph(@"shuffle",UIColor.greenColor);
    _add=sampleGlyph(@"plus.circle",SGGrey()); _more=sampleGlyph(@"ellipsis",SGGrey());
    for (UIView *part in @[_metadata,_song,_artists,_shuffle,_add,_more]) [_scene addSubview:part];

    _plainPane = [UIView new];
    _plainPane.backgroundColor = [UIColor colorWithWhite:1 alpha:.13];
    _plainPane.clipsToBounds = YES;
    [_scene addSubview:_plainPane];
    _glassPane = [[UIVisualEffectView alloc] initWithEffect:nil];
    _glassPane.accessibilityIdentifier = @"appearance-preview-material";
    [_scene addSubview:_glassPane];
    _sample = [UIButton buttonWithType:UIButtonTypeSystem];

    _sample.accessibilityLabel = SGL(@"Preview");
    _sample.accessibilityHint = nil;
    _sample.accessibilityIdentifier = @"appearance-preview-touch";
    _sample.userInteractionEnabled = YES;   // only a material demonstration; it performs no action
    _sample.titleLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
    _sample.titleLabel.adjustsFontForContentSizeCategory = YES;
    _sample.titleLabel.adjustsFontSizeToFitWidth = YES;
    _sample.titleLabel.minimumScaleFactor = 0.6;
    [_sample setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    [_sample setImage:[UIImage systemImageNamed:@"ellipsis"] forState:UIControlStateNormal];
    _sample.tintColor = UIColor.whiteColor;
    [self reload];
    return self;
}

- (void)reload {
    NSInteger color = _redesigned ? SGRAccentRGB() : SGAccentRGB(), style = SGRGlassStyle();
    BOOL modern = _redesigned && !SGBelowiOS26();
    BOOL tint = modern && SGFlag(SGRKeyGlassTint, NO);
    BOOL touch = modern && SGFlag(SGRKeyGlassTouch, NO);
    BOOL black = !_redesigned && SGFlag(SGKeyAmoled, NO);
    BOOL legacy = _redesigned && !modern && SGLegacyGlassAvailable() && SGFlag(SGKeyLegacyGlass, NO);
    BOOL reduced = UIAccessibilityIsReduceMotionEnabled();
    if (_hasSnapshot && _color == color && _style == style && _tint == tint && _touch == touch && _black == black && _legacy == legacy && _reduced == reduced) return;
    _hasSnapshot = YES;
    _color = color; _style = style; _tint = tint; _touch = touch; _black = black; _legacy = legacy; _reduced = reduced;

    UIColor *accent = SGColorRGB(color);
    _accentSwatch.backgroundColor = accent; _shuffle.tintColor=accent;
    _accentSwatch.accessibilityValue = [NSString stringWithFormat:@"#%06lX", (unsigned long)color & 0xFFFFFF];
    UIColor *base = (_redesigned || black) ? UIColor.blackColor : [UIColor colorWithWhite:0.13 alpha:1];
    _backdrop.colors = _redesigned
        ? @[(id)[UIColor colorWithWhite:.13 alpha:1].CGColor, (id)base.CGColor, (id)base.CGColor]
        : @[(id)base.CGColor, (id)base.CGColor];
    _orb.hidden = YES;
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    UIVisualEffect *effect = nil;
#if __IPHONE_OS_VERSION_MAX_ALLOWED >= 260000
    if (@available(iOS 26.0, *)) {
        if (modern) {
            UIGlassEffect *glass = [UIGlassEffect effectWithStyle:style == 1 ? UIGlassEffectStyleClear : UIGlassEffectStyleRegular];
            glass.tintColor = tint ? [accent colorWithAlphaComponent:0.2] : nil;
            glass.interactive = touch && !reduced;
            effect = glass;
            _glassPane.cornerConfiguration = UICornerConfiguration.capsuleConfiguration;
            [parts addObject:SGL(style == 1 ? @"Clear" : @"Regular")];
            if (tint) [parts addObject:SGL(@"Tint glass")];
            if (touch) [parts addObject:SGL(reduced ? @"Reduce Motion" : @"Glass reacts to touch")];
        }
    }
#endif
    // Older iOS gets a simple material sample, not the private implementation of the app's legacy approximation.
    if (!effect && legacy) {
        effect = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemMaterialDark];
        [parts addObject:SGL(@"Liquid Glass")];
    }
    if (!parts.count) [parts addObject:SGL(black ? @"Black background" : @"Accent color")];
    _detail.text = [parts componentsJoinedByString:@" · "];
    self.accessibilityValue=_detail.text;
    _sample.accessibilityHint = touch && !reduced ? SGL(@"Glass reacts to touch") : nil;
    _glassPane.hidden = effect == nil;
    _plainPane.hidden = effect != nil;
    _glassPane.effect = effect;
    // Keep an actual control within the system material. There is intentionally no target/action.
    UIView *content = effect ? _glassPane.contentView : _plainPane;
    if (_sample.superview != content) [content addSubview:_sample];
    [self setNeedsLayout];
}

- (CGSize)sizeThatFits:(CGSize)size {
    return CGSizeMake(size.width, 12+round(size.width*.48)+8);
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width=MAX(1,self.bounds.size.width), height=MAX(1,self.bounds.size.height-20);
    _scene.frame=CGRectMake(0,12,width,height);
    _backdrop.frame=_scene.bounds; _backdrop.locations=@[@0,@.51,@1];
    CGFloat inset=width*.038, circle=height*.23, play=height*.25;
    BOOL rtl=self.effectiveUserInterfaceLayoutDirection==UIUserInterfaceLayoutDirectionRightToLeft;
    CGFloat lead=rtl?width-inset-circle:inset, tail=rtl?inset:width-inset-circle;
    _back.frame=CGRectMake(lead,height*.06,circle,circle); _back.layer.cornerRadius=circle/2;
    _backGlyph.frame=CGRectInset(_back.bounds,circle*.32,circle*.23);
    CGRect pane=CGRectMake(tail,height*.06,circle,circle);
    _glassPane.frame=_plainPane.frame=pane; _plainPane.layer.cornerRadius=circle/2;
    _glassPane.layer.cornerRadius=circle/2; _sample.frame=_sample.superview.bounds;
    _heading.frame=CGRectMake(inset+circle,height*.06,width-2*(inset+circle),circle);
    _accentSwatch.frame=CGRectMake(rtl?inset:width-inset-play,height*.38,play,play); _accentSwatch.layer.cornerRadius=play/2;
    _play.frame=CGRectInset(_accentSwatch.bounds,play*.31,play*.28);
    _shuffle.frame=CGRectMake(rtl?inset+play+10:width-inset-play-36,height*.42,26,height*.15);
    CGFloat textWidth=MAX(1,width-2*inset-play-44);
    _metadata.frame=CGRectMake(rtl?width-inset-textWidth:inset,height*.43,textWidth,height*.13);
    _song.frame=CGRectMake(rtl?width-inset-textWidth:inset,height*.70,textWidth,height*.13);
    _artists.frame=CGRectMake(rtl?width-inset-textWidth:inset,height*.83,textWidth,height*.105);
    _metadata.textAlignment=_song.textAlignment=_artists.textAlignment=rtl?NSTextAlignmentRight:NSTextAlignmentLeft;
    _add.frame=CGRectMake(rtl?inset+33:width-inset-50,height*.78,15,15);
    _more.frame=CGRectMake(rtl?inset:width-inset-20,height*.78,18,15);
}

@end

@interface SGAppearancePreviewPage : SGModPage
@property (nonatomic) BOOL redesigned;
@property (nonatomic, strong) SGAppearancePreview *appearancePreview;
@end

@implementation SGAppearancePreviewPage
- (void)viewDidLoad {
    [super viewDidLoad];
    self.appearancePreview = [[SGAppearancePreview alloc] initWithRedesign:self.redesigned];
    [self leadWithPreview:self.appearancePreview below:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(defaultsChanged:) name:NSUserDefaultsDidChangeNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(defaultsChanged:) name:UIAccessibilityReduceMotionStatusDidChangeNotification object:nil];
}
- (void)defaultsChanged:(NSNotification *)note {
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        SGAppearancePreviewPage *page = weakSelf;
        if (!page.isViewLoaded || !page.view.window) return;
        [page.appearancePreview reload];
        [page.view setNeedsLayout];
    });
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.appearancePreview reload];
}
- (void)readValues {
    [super readValues];
    [self.appearancePreview reload];
}
- (CGFloat)layOutHeaderForWidth:(CGFloat)width {
    UIEdgeInsets margins = self.tableView.layoutMargins;
    CGFloat inner = MAX(1, width - margins.left - margins.right);
    CGFloat height = [self.appearancePreview sizeThatFits:CGSizeMake(inner, CGFLOAT_MAX)].height;
    self.appearancePreview.frame = CGRectMake(margins.left, 0, inner, height);
    return height;
}
@end

SGModPage *SGAppearancePageWithPreview(BOOL redesigned, NSArray<SGModSection *> *sections) {
    SGAppearancePreviewPage *page = [[SGAppearancePreviewPage alloc] initWithTitle:@"Appearance" intro:SGRestartNote sections:sections footer:nil];
    page.redesigned = redesigned;
    return page;
}
