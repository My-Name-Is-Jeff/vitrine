#import "AlbumPreview.h"
#import "Core/SGCore.h"
#import "Settings/SGPageStyle.h"
#import "Shared/PreviewArtwork/SGPreviewArtwork.h"

typedef NS_ENUM(NSInteger, SGAlbumContext) { SGAlbumHeader, SGAlbumTracks, SGAlbumRelated };

static NSString *const SGAlbumSampleTitle = @"Starboy";
static NSString *const SGAlbumSampleArtist = @"The Weeknd";
static NSString *const SGAlbumSampleMetadata = @"R&B/Soul · Album · 2016";

static BOOL shown(SGModRow *row) {
    return row && (SGFlag(row.key, row.defaultOn) != row.inverted);
}
static SGAlbumContext contextForRole(SGAlbumPreviewRole role) {
    if (role == SGAlbumPreviewRelated) return SGAlbumRelated;
    if (role == SGAlbumPreviewNumbers || role == SGAlbumPreviewCounts || role == SGAlbumPreviewArtists) return SGAlbumTracks;
    return SGAlbumHeader;
}
static UILabel *text(NSString *value, CGFloat size, UIFontWeight weight, UIColor *color) {
    UILabel *label = [UILabel new];
    label.text = value;
    label.font = [UIFont systemFontOfSize:size weight:weight];
    label.textColor = color;
    label.adjustsFontSizeToFitWidth = YES;
    label.minimumScaleFactor = 0.72;
    label.lineBreakMode = NSLineBreakByTruncatingTail;
    label.isAccessibilityElement = NO;
    return label;
}
static UIStackView *stack(NSArray<UIView *> *views, UILayoutConstraintAxis axis, CGFloat spacing) {
    UIStackView *result = [[UIStackView alloc] initWithArrangedSubviews:views];
    result.axis = axis;
    result.spacing = spacing;
    result.alignment = axis == UILayoutConstraintAxisHorizontal ? UIStackViewAlignmentCenter : UIStackViewAlignmentFill;
    return result;
}
static void height(UIView *view, CGFloat h) { [view.heightAnchor constraintEqualToConstant:h].active = YES; }
static void width(UIView *view, CGFloat w) { [view.widthAnchor constraintEqualToConstant:w].active = YES; }
static UIColor *soft(void) { return [UIColor colorWithWhite:1 alpha:0.65]; }
static UIColor *surface(void) { return [UIColor colorWithWhite:1 alpha:0.085]; }
static UIImageView *icon(NSString *name, UIColor *color, CGFloat side) {
    UIImageView *view = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:name]];
    view.tintColor = color; view.contentMode = UIViewContentModeScaleAspectFit;
    width(view, side); height(view, side); return view;
}
static UIView *playCapsule(void) {
    UIView *plate = [UIView new];
    plate.backgroundColor = UIColor.whiteColor;
    plate.accessibilityIdentifier=@"album-preview-play-capsule";
    plate.layer.cornerRadius = 21.5;
    height(plate,43); width(plate,132);
    UIStackView *group = stack(@[icon(@"play.fill",UIColor.blackColor,15),
        text(SGL(@"Play"),15,UIFontWeightSemibold,UIColor.blackColor)],UILayoutConstraintAxisHorizontal,8);
    group.accessibilityIdentifier=@"album-preview-play-group";
    group.translatesAutoresizingMaskIntoConstraints=NO; [plate addSubview:group];
    [NSLayoutConstraint activateConstraints:@[
        [group.centerXAnchor constraintEqualToAnchor:plate.centerXAnchor],
        [group.centerYAnchor constraintEqualToAnchor:plate.centerYAnchor]
    ]];
    return plate;
}

// The authentic Starboy cover is cropped to the bottom of the header, as in the
// reference. It is an image-only public artwork request, never music playback.
@interface SGAlbumSampleArt : UIView
@property (nonatomic) BOOL motion;
@end
@implementation SGAlbumSampleArt {
    UIImageView *_cover;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.layer.cornerRadius = 10; self.layer.cornerCurve = kCACornerCurveContinuous; self.clipsToBounds = YES;
    self.backgroundColor=SGColorRGB(0x141631);
    _cover=[[UIImageView alloc] initWithImage:SGPreviewCachedArtwork(SGPreviewStarboyArtwork)];
    _cover.contentMode=UIViewContentModeScaleAspectFill;
    [self addSubview:_cover];
    __weak SGAlbumSampleArt *weakArt=self;
    SGPreviewLoadArtwork(SGPreviewStarboyArtwork,^(UIImage *artwork){
        SGAlbumSampleArt *art=weakArt; if(!art || !artwork) return;
        art->_cover.image=artwork; [art animateCover];
    });
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w=self.bounds.size.width,h=self.bounds.size.height;
    CGFloat side=MAX(w,h);
    _cover.frame=CGRectMake((w-side)/2,h-side,side,side);
}
- (void)animateCover {
    [_cover.layer removeAllAnimations];
    if (!self.window || !_cover.image || !_motion || UIAccessibilityIsReduceMotionEnabled() || NSProcessInfo.processInfo.lowPowerModeEnabled) return;
    CABasicAnimation *shift = [CABasicAnimation animationWithKeyPath:@"transform.scale"];
    shift.fromValue = @1.035; shift.toValue = @1;
    shift.duration = 0.85; shift.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
    [_cover.layer addAnimation:shift forKey:@"preview"];
}
- (void)didMoveToWindow { [super didMoveToWindow]; [self animateCover]; }
@end

@interface SGAlbumPreviewView : UIView
- (instancetype)initWithRedesigned:(BOOL)redesigned rows:(NSArray<SGModRow *> *)rows roles:(NSDictionary<NSString *, NSNumber *> *)roles;
- (void)refreshFocus:(SGModRow *)row;
- (UIView *)focusedPart;
@end
@implementation SGAlbumPreviewView {
    BOOL _redesigned;
    NSArray<SGModRow *> *_rows;
    NSDictionary<NSString *, NSNumber *> *_roles;
    UISegmentedControl *_contexts;
    UIView *_card;
    UIStackView *_body;
    UILabel *_status;
    SGAlbumContext _context;
    SGModRow *_focus;
    NSMutableDictionary<NSString *, UIView *> *_parts;
}
- (instancetype)initWithRedesigned:(BOOL)redesigned rows:(NSArray<SGModRow *> *)rows roles:(NSDictionary<NSString *, NSNumber *> *)roles {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    _redesigned = redesigned; _rows = rows; _roles = roles;
    self.accessibilityIdentifier = @"album-preview";
    NSArray *names = redesigned ? @[SGL(@"Header"), SGL(@"Tracks"), SGL(@"On the page")] : @[SGL(@"Header"), SGL(@"On the page")];
    _contexts = [[UISegmentedControl alloc] initWithItems:names];
    _contexts.selectedSegmentIndex = 0; _contexts.accessibilityLabel = SGL(@"Album preview");
    _contexts.accessibilityIdentifier = @"album-preview-context";
    [_contexts addTarget:self action:@selector(contextChanged) forControlEvents:UIControlEventValueChanged];
    _contexts.hidden=YES; [self addSubview:_contexts];
    self.isAccessibilityElement=YES; self.accessibilityLabel=SGL(@"Album preview");
    self.accessibilityTraits=UIAccessibilityTraitButton; self.accessibilityHint=SGL(@"Shows the next step");
    [self addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(nextContext)]];
    _card = [UIView new]; _card.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    _card.layer.cornerRadius = 22; _card.layer.cornerCurve = kCACornerCurveContinuous; _card.clipsToBounds = YES;
    _card.isAccessibilityElement = YES; _card.accessibilityTraits = UIAccessibilityTraitImage;
    _card.accessibilityLabel = SGL(@"Album preview"); _card.accessibilityIdentifier = @"album-preview-card";
    [self addSubview:_card];
    [self refreshFocus:nil]; return self;
}
- (CGSize)sizeThatFits:(CGSize)size {
    CGFloat w=MAX(1,size.width-self.layoutMargins.left-self.layoutMargins.right);
    return CGSizeMake(size.width, 18+MAX(244,MIN(280,round(w*.66))));
}
- (void)layoutSubviews {
    [super layoutSubviews];
    UIEdgeInsets margin = self.layoutMargins;
    CGFloat w = MAX(1, self.bounds.size.width - margin.left - margin.right);
    _card.frame = CGRectMake(margin.left, 12, w, MAX(1, self.bounds.size.height - 18));
}
- (SGModRow *)rowForRole:(SGAlbumPreviewRole)role {
    for (SGModRow *row in _rows) if ([_roles[row.key] isEqual:@(role)]) return row;
    return nil;
}
- (BOOL)shows:(SGAlbumPreviewRole)role { return shown([self rowForRole:role]); }
- (void)remember:(UIView *)view role:(SGAlbumPreviewRole)role {
    SGModRow *row = [self rowForRole:role];
    if (row.key) {
        UIView *old = _parts[row.key];
        if (old != view && [old.accessibilityIdentifier isEqualToString:row.key]) old.accessibilityIdentifier = nil;
        _parts[row.key] = view; view.accessibilityIdentifier = row.key;
    }
}
- (void)nextContext {
    _contexts.selectedSegmentIndex=(_contexts.selectedSegmentIndex+1)%_contexts.numberOfSegments;
    [self contextChanged];
}
- (BOOL)accessibilityActivate { [self nextContext]; return YES; }
- (void)contextChanged {
    _context = _contexts.selectedSegmentIndex == 0 ? SGAlbumHeader : (_redesigned && _contexts.selectedSegmentIndex == 1 ? SGAlbumTracks : SGAlbumRelated);
    _focus = nil; [self refreshFocus:nil];
}
- (UIView *)header {
    SGAlbumSampleArt *art=[SGAlbumSampleArt new]; height(art,82);
    art.motion=_redesigned && [self shows:SGAlbumPreviewMotion]; [self remember:art role:SGAlbumPreviewMotion];
    UILabel *title=text(SGAlbumSampleTitle,20,UIFontWeightBold,UIColor.whiteColor);
    UILabel *artist=text(SGAlbumSampleArtist,15,UIFontWeightRegular,soft());
    UILabel *meta=text(SGAlbumSampleMetadata,12,UIFontWeightRegular,[UIColor colorWithWhite:1 alpha:.45]);
    for(UILabel *label in @[title,artist,meta]) label.textAlignment=NSTextAlignmentCenter;
    UIView *shuffle=icon(@"shuffle",UIColor.whiteColor,20);
    UIView *shuffleDisc=[UIView new]; shuffleDisc.backgroundColor=surface(); shuffleDisc.layer.cornerRadius=20;
    width(shuffleDisc,40); height(shuffleDisc,40); shuffle.translatesAutoresizingMaskIntoConstraints=NO; [shuffleDisc addSubview:shuffle];
    [NSLayoutConstraint activateConstraints:@[[shuffle.centerXAnchor constraintEqualToAnchor:shuffleDisc.centerXAnchor],[shuffle.centerYAnchor constraintEqualToAnchor:shuffleDisc.centerYAnchor]]];
    UIView *plus=icon(@"plus",UIColor.whiteColor,20);
    UIView *plusDisc=[UIView new]; plusDisc.backgroundColor=surface(); plusDisc.layer.cornerRadius=20;
    width(plusDisc,40); height(plusDisc,40); plus.translatesAutoresizingMaskIntoConstraints=NO; [plusDisc addSubview:plus];
    [NSLayoutConstraint activateConstraints:@[[plus.centerXAnchor constraintEqualToAnchor:plusDisc.centerXAnchor],[plus.centerYAnchor constraintEqualToAnchor:plusDisc.centerYAnchor]]];
    UIView *play=playCapsule();
    NSMutableArray *actions=[NSMutableArray arrayWithObjects:shuffleDisc,play,nil];
    if(_redesigned || [self shows:SGAlbumPreviewAdd]) { [actions addObject:plusDisc]; [self remember:plusDisc role:SGAlbumPreviewAdd]; }
    UIStackView *buttons=stack(actions,UILayoutConstraintAxisHorizontal,12);
    UIStackView *top=stack(@[art,title,artist,meta,buttons],UILayoutConstraintAxisVertical,4); top.alignment=UIStackViewAlignmentCenter;
    [art.widthAnchor constraintEqualToAnchor:top.widthAnchor multiplier:.70].active=YES;
    [top setCustomSpacing:16 afterView:art]; [top setCustomSpacing:13 afterView:meta];
    [self remember:top role:SGAlbumPreviewBackdrop];
    if(_redesigned) {
        if([self shows:SGAlbumPreviewNotes]) [self remember:meta role:SGAlbumPreviewNotes];
        [self remember:art role:SGAlbumPreviewRestingMotion];
        [self remember:art role:SGAlbumPreviewLowData];
    } else {
        SGAlbumPreviewRole roles[]={SGAlbumPreviewExplore,SGAlbumPreviewDownload,SGAlbumPreviewMore};
        NSArray *icons=@[@"play.rectangle",@"arrow.down.circle",@"ellipsis"];
        // A focused native option may showcase its glyph within the cover.
        // The resting hero retains only the three reference transport controls.
        for(NSUInteger i=0;i<3;i++) if([self rowForRole:roles[i]] == _focus && [self shows:roles[i]]) {
            UIView *v=icon(icons[i],UIColor.whiteColor,17); [self remember:v role:roles[i]];
            v.translatesAutoresizingMaskIntoConstraints=NO; [art addSubview:v];
            [NSLayoutConstraint activateConstraints:@[
                [v.topAnchor constraintEqualToAnchor:art.topAnchor constant:8],
                [v.trailingAnchor constraintEqualToAnchor:art.trailingAnchor constant:-8]
            ]];
        }
    }
    return top;
}
- (UIView *)tracks {
    NSMutableArray *list = [NSMutableArray array];
    NSArray *titles = @[SGAlbumSampleTitle, @"Party Monster", @"False Alarm"];
    // Illustrative sample play counts; not live album statistics.
    NSArray *counts = @[@1248, @892, @591];
    for (NSUInteger i = 0; i < titles.count; i++) {
        NSMutableArray *row = [NSMutableArray array];
        if ([self shows:SGAlbumPreviewNumbers]) {
            UILabel *number = text([NSString stringWithFormat:@"%lu", (unsigned long)i + 1], 13, UIFontWeightRegular, soft());
            number.textAlignment = NSTextAlignmentCenter; width(number, 19);
            if (i == 0) [self remember:number role:SGAlbumPreviewNumbers]; [row addObject:number];
        }
        UILabel *title = text(titles[i], 15, UIFontWeightSemibold, UIColor.whiteColor);
        NSMutableArray *labels = [NSMutableArray arrayWithObject:title];
        NSMutableArray<NSString *> *parts = [NSMutableArray array];
        if (i == 0 || [self shows:SGAlbumPreviewArtists]) [parts addObject:i == 0 ? @"The Weeknd, Daft Punk" : SGAlbumSampleArtist];
        if ([self shows:SGAlbumPreviewCounts]) [parts addObject:[NSNumberFormatter localizedStringFromNumber:counts[i] numberStyle:NSNumberFormatterDecimalStyle]];
        if (parts.count) {
            UILabel *detail = text([parts componentsJoinedByString:@"  ·  "], 12, UIFontWeightRegular, soft());
            if (i == 0) { [self remember:detail role:SGAlbumPreviewCounts]; [self remember:detail role:SGAlbumPreviewArtists]; }
            [labels addObject:detail];
        }
        [row addObject:stack(labels, UILayoutConstraintAxisVertical, 2)];
        [row addObject:icon(@"ellipsis", soft(), 17)];
        UIStackView *line = stack(row, UILayoutConstraintAxisHorizontal, 9); height(line, 46);
        [list addObject:line];
        if (i < titles.count - 1) { UIView *separator = [UIView new]; separator.backgroundColor = surface(); height(separator, 0.5); [list addObject:separator]; }
    }
    return stack(list, UILayoutConstraintAxisVertical, 2);
}
- (UIView *)related {
    NSArray *icons = @[@"square.stack.fill", @"play.rectangle", @"calendar", @"bag", @"music.note.list", @"ellipsis"];
    NSMutableArray *list = [NSMutableArray array];
    NSUInteger index = 0;
    for (SGModRow *row in _rows) {
        if (![_roles[row.key] isEqual:@(SGAlbumPreviewRelated)]) continue;
        NSString *glyph = icons[MIN(index++, icons.count - 1)];
        if (!shown(row)) continue;
        UIStackView *line = stack(@[icon(glyph, soft(), 15), text(SGL(row.title), 13, UIFontWeightSemibold, UIColor.whiteColor)], UILayoutConstraintAxisHorizontal, 10);
        line.layoutMarginsRelativeArrangement = YES; line.layoutMargins = UIEdgeInsetsMake(2, 8, 2, 8);
        line.backgroundColor = surface(); line.layer.cornerRadius = 6; height(line, 23);
        line.accessibilityIdentifier = row.key; _parts[row.key] = line; [list addObject:line];
    }
    if (!list.count) {
        UIView *empty = stack(@[icon(@"rectangle.dashed", soft(), 32), text(SGL(@"None"), 14, UIFontWeightMedium, soft())], UILayoutConstraintAxisHorizontal, 10);
        height(empty, 48); [list addObject:empty];
    }
    return stack(list, UILayoutConstraintAxisVertical, 5);
}
- (void)refreshFocus:(SGModRow *)row {
    if (row && _roles[row.key]) {
        _focus = row; _context = contextForRole([_roles[row.key] integerValue]);
        _contexts.selectedSegmentIndex = _context == SGAlbumHeader ? 0 : _context == SGAlbumTracks ? 1 : (_redesigned ? 2 : 1);
    }
    [_body removeFromSuperview]; _parts = [NSMutableDictionary dictionary];
    BOOL artBackground = _context == SGAlbumHeader && (_redesigned || [self shows:SGAlbumPreviewBackdrop]);
    _card.backgroundColor = _context == SGAlbumHeader ? (artBackground ? SGColorRGB(0x141631) : SGColorRGB(0x111329)) : SGColorRGB(0x242427);
    UIView *content = _context == SGAlbumHeader ? [self header] : _context == SGAlbumTracks ? [self tracks] : [self related];
    // Reserve room for the context and status, even when the last visible row disappears.
    UIView *filler = [UIView new];
    [filler setContentHuggingPriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisVertical];
    NSString *status = _focus ? [NSString stringWithFormat:@"%@  ·  %@", SGL(_focus.title), SGL(shown(_focus) ? @"On" : @"Off")] : SGL(@"Album preview");
    _status = text(status, 12, UIFontWeightMedium, soft()); height(_status, 23);
    _status.accessibilityIdentifier = @"album-preview-status"; _status.hidden=YES;
    _body = stack(@[content, filler, _status], UILayoutConstraintAxisVertical, 5); _body.translatesAutoresizingMaskIntoConstraints = NO;
    [_card addSubview:_body];
    [NSLayoutConstraint activateConstraints:@[
        [_body.topAnchor constraintEqualToAnchor:_card.topAnchor constant:_context==SGAlbumHeader?0:12],
        [_body.bottomAnchor constraintEqualToAnchor:_card.bottomAnchor constant:-6],
        [_body.leadingAnchor constraintEqualToAnchor:_card.leadingAnchor constant:12],
        [_body.trailingAnchor constraintEqualToAnchor:_card.trailingAnchor constant:-12]
    ]];
    NSMutableArray *states = [NSMutableArray array];
    for (SGModRow *r in _rows) if (_roles[r.key] && contextForRole([_roles[r.key] integerValue]) == _context)
        [states addObject:[NSString stringWithFormat:@"%@: %@", SGL(r.title), SGL(shown(r) ? @"On" : @"Off")]];
    _card.accessibilityValue = [states componentsJoinedByString:@"; "];
    self.accessibilityValue=_card.accessibilityValue;
}
- (UIView *)focusedPart { return _focus ? _parts[_focus.key] ?: _card : nil; }
@end

@interface SGAlbumPreviewPage : SGModPage
@property (nonatomic) BOOL redesigned;
@property (nonatomic, copy) NSDictionary<NSString *, NSNumber *> *roles;
@property (nonatomic, strong) SGAlbumPreviewView *albumPreview;
@end
@implementation SGAlbumPreviewPage
- (void)viewDidLoad {
    [super viewDidLoad];
    NSMutableArray *rows = [NSMutableArray array];
    for (SGModSection *section in self.settingsSections) [rows addObjectsFromArray:section.rows];
    self.albumPreview = [[SGAlbumPreviewView alloc] initWithRedesigned:self.redesigned rows:rows roles:self.roles];
    [self leadWithPreview:self.albumPreview below:@[]];
    __weak typeof(self) weak = self;
    for (SGModRow *row in rows) {
        if (!self.roles[row.key]) continue;
        void (^previous)(BOOL) = row.changed;
        __weak SGModRow *weakRow = row;
        row.changed = ^(BOOL on) {
            if (previous) previous(on);
            SGAlbumPreviewPage *page = weak;
            [page.albumPreview refreshFocus:weakRow];
            if (!UIAccessibilityIsReduceMotionEnabled()) [page ringInPreview:^UIView *{ return weak.albumPreview.focusedPart; }];
        };
    }
}
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; [self.albumPreview refreshFocus:nil]; }
@end

UIViewController *SGAlbumPreviewSettings(BOOL redesigned, NSString *intro,
    NSArray<SGModSection *> *sections, NSDictionary<NSString *, NSNumber *> *roles) {
    SGAlbumPreviewPage *page = [[SGAlbumPreviewPage alloc] initWithTitle:@"Albums" intro:intro sections:sections footer:nil];
    page.redesigned = redesigned; page.roles = roles; return page;
}
