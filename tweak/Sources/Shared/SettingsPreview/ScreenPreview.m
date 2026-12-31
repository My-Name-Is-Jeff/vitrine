#import "ScreenPreview.h"
#import "Shared/PreviewArtwork/SGPreviewArtwork.h"
#import "Core/SGCore.h"
#import "Settings/SGPageStyle.h"

BOOL SGPreviewShown(NSArray<SGModRow *> *rows, NSString *key, BOOL fallback) {
    for (SGModRow *row in rows) if ([row.key isEqualToString:key] && !row.flag)
        return SGFlag(key, row.defaultOn) != row.inverted;
    return fallback;
}
UIColor *SGPreviewSecondary(void) { return [UIColor colorWithWhite:1 alpha:0.65]; }
UIColor *SGPreviewSurface(void) { return [UIColor colorWithWhite:1 alpha:0.09]; }
UILabel *SGPreviewLabel(NSString *value, CGFloat size, UIFontWeight weight, UIColor *color) {
    UILabel *label = [UILabel new];
    label.text = value;
    label.textColor = color;
    label.font = [UIFont systemFontOfSize:size weight:weight];
    label.minimumScaleFactor = 0.7;
    label.adjustsFontSizeToFitWidth = YES;
    label.lineBreakMode = NSLineBreakByTruncatingTail;
    label.isAccessibilityElement = NO;
    return label;
}
void SGPreviewHeight(UIView *view, CGFloat value) { [view.heightAnchor constraintEqualToConstant:value].active = YES; }
void SGPreviewWidth(UIView *view, CGFloat value) { [view.widthAnchor constraintEqualToConstant:value].active = YES; }
UIImageView *SGPreviewIcon(NSString *symbol, UIColor *color, CGFloat side) {
    UIImageView *view = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:symbol]];
    view.tintColor = color; view.contentMode = UIViewContentModeScaleAspectFit;
    SGPreviewWidth(view, side); SGPreviewHeight(view, side); return view;
}
UIStackView *SGPreviewStack(NSArray<UIView *> *views, UILayoutConstraintAxis axis, CGFloat spacing) {
    UIStackView *s = [[UIStackView alloc] initWithArrangedSubviews:views];
    s.axis = axis; s.spacing = spacing; s.alignment = axis == UILayoutConstraintAxisHorizontal ? UIStackViewAlignmentCenter : UIStackViewAlignmentFill;
    return s;
}
@interface SGPreviewArtwork : UIView
@end
@implementation SGPreviewArtwork {
    CAGradientLayer *_gradient;
}
- (instancetype)initWithColor:(NSInteger)color symbol:(NSString *)symbol {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    self.layer.cornerRadius = 9; self.layer.cornerCurve = kCACornerCurveContinuous; self.clipsToBounds = YES;
    _gradient = [CAGradientLayer layer];
    _gradient.colors = @[(id)SGColorRGB(color).CGColor, (id)SGColorRGB(0x23233A).CGColor];
    _gradient.startPoint = CGPointMake(0, 0); _gradient.endPoint = CGPointMake(1, 1);
    [self.layer addSublayer:_gradient];
    UIImageView *mark = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:symbol ?: @"music.note"]];
    mark.contentMode = UIViewContentModeScaleAspectFit; mark.tintColor = [UIColor colorWithWhite:1 alpha:0.8];
    mark.translatesAutoresizingMaskIntoConstraints = NO; [self addSubview:mark];
    [NSLayoutConstraint activateConstraints:@[
        [mark.centerXAnchor constraintEqualToAnchor:self.centerXAnchor], [mark.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
        [mark.widthAnchor constraintEqualToAnchor:self.widthAnchor multiplier:0.48],
        [mark.heightAnchor constraintEqualToAnchor:self.heightAnchor multiplier:0.48]
    ]];
    return self;
}
- (void)layoutSubviews { [super layoutSubviews]; _gradient.frame = self.bounds; }
@end
UIView *SGPreviewArt(CGFloat side, NSInteger variant, NSString *symbol) {
    static const NSInteger colors[] = {0x8B6BAA, 0x327B92, 0xB67A61, 0x4D856A, 0xA66488};
    UIView *view = [[SGPreviewArtwork alloc] initWithColor:colors[(NSUInteger)variant % 5] symbol:symbol];
    SGPreviewWidth(view, side); SGPreviewHeight(view, side); return view;
}
// Image-only official artwork, in the same inert sample as the local options.
static UIImageView *realArtwork(NSString *url) {
    UIImageView *v=[UIImageView new]; v.contentMode=UIViewContentModeScaleAspectFill; v.clipsToBounds=YES;
    v.backgroundColor=SGColorRGB(0x15182D); v.image=SGPreviewCachedArtwork(url);
    __weak UIImageView *weak=v; SGPreviewLoadArtwork(url,^(UIImage *image){ weak.image=image; });
    return v;
}
UIView *SGPreviewRealArt(CGFloat side, NSString *url) {
    UIImageView *v=realArtwork(url); v.layer.cornerRadius=4; SGPreviewHeight(v,side); SGPreviewWidth(v,side); return v;
}
UIView *SGPlaylistPreviewTrack(NSString *title) {
    UIView *art=SGPreviewRealArt(31,SGPreviewStarboyArtwork);
    UIStackView *words=SGPreviewStack(@[SGPreviewLabel(title,13,UIFontWeightSemibold,UIColor.whiteColor),
        SGPreviewLabel(@"The Weeknd",10,UIFontWeightRegular,SGPreviewSecondary())],UILayoutConstraintAxisVertical,1);
    UIImageView *more=SGPreviewIcon(@"ellipsis",SGPreviewSecondary(),16);
    more.preferredSymbolConfiguration=[UIImageSymbolConfiguration configurationWithPointSize:12 weight:UIImageSymbolWeightMedium];
    return SGPreviewStack(@[art,words,more],UILayoutConstraintAxisHorizontal,8);
}
@interface SGPlaylistHero : UIView
- (instancetype)initWithArtwork:(BOOL)artwork style:(NSInteger)style backdrop:(BOOL)backdrop creator:(BOOL)creator length:(BOOL)length description:(BOOL)description plus:(BOOL)plus keys:(NSDictionary *)keys;
@end
@implementation SGPlaylistHero {
    NSInteger _style;
    UIView *_coverClip,*_controls,*_play,*_shuffle,*_plus;
    UIImageView *_cover,*_record,*_playIcon,*_creatorIcon;
    UILabel *_title,*_creator,*_stats,*_description,*_playTitle;
}
static UIView *roundPlaylistControl(NSString *symbol) {
    UIView *circle=[UIView new]; circle.backgroundColor=[UIColor colorWithWhite:1 alpha:.08];
    UIImageView *icon=[[UIImageView alloc] initWithImage:[UIImage systemImageNamed:symbol]];
    icon.tintColor=UIColor.whiteColor; icon.contentMode=UIViewContentModeCenter;
    icon.preferredSymbolConfiguration=[UIImageSymbolConfiguration configurationWithPointSize:18 weight:UIImageSymbolWeightMedium];
    icon.frame=circle.bounds; icon.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
    [circle addSubview:icon]; return circle;
}
- (instancetype)initWithArtwork:(BOOL)artwork style:(NSInteger)style backdrop:(BOOL)backdrop creator:(BOOL)creator length:(BOOL)length description:(BOOL)description plus:(BOOL)plus keys:(NSDictionary *)keys {
    if (!(self=[super initWithFrame:CGRectZero])) return nil;
    _style=style; self.accessibilityIdentifier=keys[@"backdrop"];
    self.backgroundColor=backdrop?SGColorRGB(0x171C35):SGColorRGB(0x333333);
    if (artwork) {
        _coverClip=[UIView new]; _coverClip.layer.cornerRadius=5; _coverClip.clipsToBounds=YES;
        _coverClip.accessibilityIdentifier=keys[@"artwork"] ?: @"Album and playlist covers";
        // The reference playlist uses a custom cover. An actual Starboy release image
        // is the identifiable example artwork, without presenting it as that custom image.
        _cover=realArtwork(SGPreviewStarboyArtwork); [_coverClip addSubview:_cover];
        if (style>=2) {
            _record=[[UIImageView alloc] initWithImage:[UIImage systemImageNamed:style==3?@"record.circle":@"opticaldisc"]];
            _record.tintColor=[UIColor colorWithWhite:1 alpha:.7]; _record.contentMode=UIViewContentModeScaleAspectFit; [self addSubview:_record];
        }
        [self addSubview:_coverClip];
    }
    _title=SGPreviewLabel(@"Late night drive",20,UIFontWeightBold,UIColor.whiteColor); _title.textAlignment=NSTextAlignmentCenter; [self addSubview:_title];
    if (creator) {
        _creator=SGPreviewLabel(@"The Weeknd",15,UIFontWeightRegular,SGPreviewSecondary()); _creator.accessibilityIdentifier=keys[@"creator"]; [self addSubview:_creator];
        _creatorIcon=[[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"person.crop.circle.fill"]];
        _creatorIcon.tintColor=[UIColor colorWithWhite:1 alpha:.42]; _creatorIcon.contentMode=UIViewContentModeScaleAspectFit; [self addSubview:_creatorIcon];
    }
    if (length) { _stats=SGPreviewLabel(@"5 songs · 19 min · 1,204 saves",12,UIFontWeightRegular,[UIColor colorWithWhite:1 alpha:.48]); _stats.textAlignment=NSTextAlignmentCenter; _stats.accessibilityIdentifier=keys[@"length"]; [self addSubview:_stats]; }
    if (description) { _description=SGPreviewLabel(@"For the drive home after midnight.",13,UIFontWeightRegular,SGPreviewSecondary()); _description.accessibilityIdentifier=keys[@"description"]; [self addSubview:_description]; }
    _controls=[UIView new]; [self addSubview:_controls];
    _shuffle=roundPlaylistControl(@"shuffle"); [_controls addSubview:_shuffle];
    _play=[UIView new]; _play.backgroundColor=UIColor.whiteColor; [_controls addSubview:_play];
    _playIcon=[[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"play.fill"]];
    _playIcon.tintColor=SGColorRGB(0x181818); _playIcon.contentMode=UIViewContentModeScaleAspectFit; [_play addSubview:_playIcon];
    _playTitle=SGPreviewLabel(SGL(@"Play"),16,UIFontWeightSemibold,SGColorRGB(0x181818)); [_play addSubview:_playTitle];
    if (plus) { _plus=roundPlaylistControl(@"plus"); [_controls addSubview:_plus]; }
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews]; CGFloat w=self.bounds.size.width,h=self.bounds.size.height;
    if (w<=0||h<=0) return;
    BOOL rtl=self.effectiveUserInterfaceLayoutDirection==UIUserInterfaceLayoutDirectionRightToLeft;
    CGRect (^place)(CGFloat,CGFloat,CGFloat,CGFloat)=^CGRect(CGFloat x,CGFloat y,CGFloat width,CGFloat height){return CGRectMake(rtl?w-x-width:x,y,width,height);};
    CGFloat artW=_style==1?w*.66:MIN(w*.42,h*.36), artH=_style==1?h*.33:artW;
    CGFloat artX=(w-artW)/2-(_style>=2?w*.085:0);
    _coverClip.frame=place(artX,0,artW,artH);
    _cover.frame=CGRectMake(0,artH-artW,artW,artW);
    _record.frame=place(artX+artW*.62,0,artW,artH);
    CGFloat y=_coverClip?h*.40:h*.19;
    _title.frame=CGRectMake(w*.05,y,w*.9,h*.09);
    y+=h*.09;
    if (_creator) {
        CGFloat icon=w*.048, gap=w*.018, line=h*.07;
        CGFloat tw=MIN(w*.65,ceil([_creator.text sizeWithAttributes:@{NSFontAttributeName:_creator.font}].width));
        CGFloat left=(w-icon-gap-tw)/2;
        _creatorIcon.frame=place(left,y+(line-icon)/2,icon,icon);
        _creator.frame=place(left+icon+gap,y,tw,line); y+=line;
    }
    if (_stats) { _stats.frame=CGRectMake(w*.05,y,w*.9,h*.06); y+=h*.06; }
    CGFloat side=MIN(w*.112,h*.15),playW=w*.37,gap=w*.04;
    CGFloat cluster=side+gap+playW+(_plus?gap+side:0);
    CGFloat cy=MAX(y+h*.045,h*.65);
    _controls.frame=CGRectMake((w-cluster)/2,cy,cluster,side);
    _shuffle.frame=CGRectMake(rtl?cluster-side:0,0,side,side); _shuffle.layer.cornerRadius=side/2;
    _play.frame=CGRectMake(rtl?cluster-side-gap-playW:side+gap,0,playW,side); _play.layer.cornerRadius=side/2;
    CGFloat icon=13, gapText=8, titleW=[_playTitle.text sizeWithAttributes:@{NSFontAttributeName:_playTitle.font}].width;
    CGFloat group=icon+gapText+titleW;
    _playIcon.frame=CGRectMake(rtl?(playW-group)/2+titleW+gapText:(playW-group)/2,(side-icon)/2,icon,icon);
    _playTitle.frame=CGRectMake(rtl?(playW-group)/2:(playW-group)/2+icon+gapText,0,ceil(titleW)+1,side);
    _plus.frame=CGRectMake(rtl?0:side+gap+playW+gap,0,side,side); _plus.layer.cornerRadius=side/2;
    _description.textAlignment=rtl?NSTextAlignmentRight:NSTextAlignmentLeft;
    _description.frame=place(w*.05,MIN(h*.88,cy+side+h*.025),w*.9,h*.065);
}
@end
UIView *SGPlaylistPreviewHero(BOOL artwork,NSInteger style,BOOL backdrop,BOOL creator,BOOL length,BOOL description,BOOL plus,NSDictionary<NSString *,NSString *> *keys) {
    return [[SGPlaylistHero alloc] initWithArtwork:artwork style:style backdrop:backdrop creator:creator length:length description:description plus:plus keys:keys];
}
UIView *SGPreviewTile(NSString *title, NSString *symbol, NSString *identifier) {
    UIStackView *line = SGPreviewStack(@[SGPreviewIcon(symbol ?: @"square.stack", SGPreviewSecondary(), 16),
        SGPreviewLabel(title, 13, UIFontWeightSemibold, UIColor.whiteColor)], UILayoutConstraintAxisHorizontal, 8);
    line.layoutMarginsRelativeArrangement = YES; line.layoutMargins = UIEdgeInsetsMake(2, 8, 2, 8);
    line.backgroundColor = SGPreviewSurface(); line.layer.cornerRadius = 7; SGPreviewHeight(line, 24);
    line.accessibilityIdentifier = identifier; return line;
}

@interface SGScreenPreview : UIView
- (instancetype)initWithTitle:(NSString *)title contexts:(NSArray<NSString *> *)contexts drawing:(SGScreenPreviewDrawing)drawing hero:(BOOL)hero;
- (void)showContext:(NSInteger)context row:(SGModRow *)row rows:(NSArray<SGModRow *> *)rows;
@property (nonatomic, copy) void (^selected)(NSInteger context);
@property (nonatomic, readonly) NSInteger context;
@property (nonatomic, readonly) UIView *focusedPart;
@end
@implementation SGScreenPreview {
    NSString *_title;
    UISegmentedControl *_selector;
    UIView *_card, *_content;
    UILabel *_status;
    SGScreenPreviewDrawing _drawing;
    NSString *_focusIdentifier;
    BOOL _hero;
}
- (instancetype)initWithTitle:(NSString *)title contexts:(NSArray<NSString *> *)contexts drawing:(SGScreenPreviewDrawing)drawing hero:(BOOL)hero {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    _hero=hero; _title = title; _drawing = [drawing copy]; self.accessibilityIdentifier = @"contextual-screen-preview";
    NSMutableArray *names = [NSMutableArray array];
    for (NSString *context in contexts) [names addObject:SGL(context)];
    _selector = [[UISegmentedControl alloc] initWithItems:names];
    _selector.selectedSegmentIndex = 0; _selector.accessibilityLabel = SGL(title); _selector.accessibilityIdentifier = @"contextual-screen-selector";
    [_selector addTarget:self action:@selector(selectedContext) forControlEvents:UIControlEventValueChanged];
    _selector.hidden=hero; [self addSubview:_selector];
    _card = [UIView new]; _card.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    _card.backgroundColor = SGColorRGB(0x252529); _card.layer.cornerRadius = 22;
    _card.layer.cornerCurve = kCACornerCurveContinuous; _card.clipsToBounds = YES;
    _card.isAccessibilityElement = YES; _card.accessibilityTraits = UIAccessibilityTraitImage;
    _card.accessibilityLabel = SGL(title); _card.accessibilityIdentifier = @"contextual-screen-card";
    [self addSubview:_card];
    if (hero) {
        _card.isAccessibilityElement=NO; self.isAccessibilityElement=YES; self.accessibilityTraits=UIAccessibilityTraitButton;
        self.accessibilityLabel=SGL(title); self.accessibilityHint=SGL(@"Shows the next step");
        [self addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(nextContext)]];
    }
    return self;
}
- (CGSize)sizeThatFits:(CGSize)size { return CGSizeMake(size.width, _hero?304:272); }
- (void)layoutSubviews {
    [super layoutSubviews];
    UIEdgeInsets m = self.layoutMargins; CGFloat w = MAX(1, self.bounds.size.width - m.left - m.right);
    _selector.frame = CGRectMake(m.left, 5, w, 32);
    _card.frame = CGRectMake(m.left, _hero?12:45, w, MAX(1, self.bounds.size.height - (_hero?18:51)));
}
- (NSInteger)context { return _selector.selectedSegmentIndex; }
- (void)selectedContext { if (self.selected) self.selected(self.context); }
- (void)nextContext { if (_selector.numberOfSegments) { _selector.selectedSegmentIndex=(self.context+1)%_selector.numberOfSegments; [self selectedContext]; } }
- (BOOL)accessibilityActivate { if (!_hero) return [super accessibilityActivate]; [self nextContext]; return YES; }
- (void)showContext:(NSInteger)context row:(SGModRow *)row rows:(NSArray<SGModRow *> *)rows {
    _selector.selectedSegmentIndex = context; [_content removeFromSuperview]; [_status removeFromSuperview];
    _focusIdentifier = row.key ?: row.menuKey ?: row.title;
    _content = _drawing(context, rows);
    if (!_content) _content = [UIView new];
    _content.translatesAutoresizingMaskIntoConstraints = NO; [_card addSubview:_content];
    NSString *status = row ? SGL(row.title) : SGL(_title);
    if (row && row.key && !row.flag) status = [NSString stringWithFormat:@"%@  ·  %@", status,
        SGL(SGFlag(row.key, row.defaultOn) != row.inverted ? @"On" : @"Off")];
    else if (row.value) { NSString *value = row.value(); if (value.length) status = [NSString stringWithFormat:@"%@  ·  %@", status, value]; }
    _status = SGPreviewLabel(status, 12, UIFontWeightMedium, SGPreviewSecondary());
    _status.accessibilityIdentifier = @"contextual-screen-status"; _status.translatesAutoresizingMaskIntoConstraints = NO;
    _status.hidden=_hero; [_card addSubview:_status];
    [NSLayoutConstraint activateConstraints:@[
        [_status.leadingAnchor constraintEqualToAnchor:_card.leadingAnchor constant:12],
        [_status.trailingAnchor constraintEqualToAnchor:_card.trailingAnchor constant:-12],
        [_status.bottomAnchor constraintEqualToAnchor:_card.bottomAnchor constant:-7],
        [_status.heightAnchor constraintEqualToConstant:22],
    ]];
    BOOL fills=_hero&&context==0;
    [NSLayoutConstraint activateConstraints:@[
        [_content.leadingAnchor constraintEqualToAnchor:_card.leadingAnchor constant:fills?0:12],
        [_content.trailingAnchor constraintEqualToAnchor:_card.trailingAnchor constant:fills?0:-12],
        [_content.topAnchor constraintEqualToAnchor:_card.topAnchor constant:fills?0:12],
        fills?[_content.bottomAnchor constraintEqualToAnchor:_card.bottomAnchor]:[_content.bottomAnchor constraintLessThanOrEqualToAnchor:(_hero?_card.bottomAnchor:_status.topAnchor) constant:-5]
    ]];
    [_content setContentHuggingPriority:UILayoutPriorityDefaultHigh forAxis:UILayoutConstraintAxisVertical];
    _card.accessibilityValue = status; if (_hero) self.accessibilityValue=status;
}
- (UIView *)focusedPart {
    if (!_focusIdentifier.length) return nil;
    return SGFirstView(_content, ^BOOL(UIView *v) { return [v.accessibilityIdentifier isEqualToString:self->_focusIdentifier]; }) ?: (_hero?_card:_status);
}
@end

@interface SGContextSettingsPage : SGModPage
@property (nonatomic, copy) NSArray<NSString *> *contextNames;
@property (nonatomic, copy) NSArray<NSNumber *> *sectionContexts;
@property (nonatomic, copy) SGScreenPreviewDrawing drawing;
@property (nonatomic, strong) SGScreenPreview *screenPreview;
@property (nonatomic) BOOL hero;
@end
@implementation SGContextSettingsPage
- (NSArray<SGModRow *> *)previewRows {
    NSMutableArray *rows = [NSMutableArray array];
    for (SGModSection *section in self.settingsSections) [rows addObjectsFromArray:section.rows];
    return rows;
}
- (void)showContext:(NSInteger)context focus:(SGModRow *)row {
    if (context < 0 || context >= (NSInteger)self.contextNames.count) return;
    [self.screenPreview showContext:context row:row rows:[self previewRows]];
    if (row && !UIAccessibilityIsReduceMotionEnabled()) {
        __weak typeof(self) weak = self;
        [self ringInPreview:^UIView *{ return weak.screenPreview.focusedPart; }];
    }
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.screenPreview = [[SGScreenPreview alloc] initWithTitle:self.title contexts:self.contextNames drawing:self.drawing hero:self.hero];
    [self leadWithPreview:self.screenPreview below:@[]];
    __weak typeof(self) weak = self;
    self.screenPreview.selected = ^(NSInteger context) { [weak showContext:context focus:nil]; };
    [self showContext:0 focus:nil];
    [self.settingsSections enumerateObjectsUsingBlock:^(SGModSection *section, NSUInteger index, BOOL *stop) {
        if (index >= self.sectionContexts.count) return;
        NSInteger context = self.sectionContexts[index].integerValue;
        if (context < 0 || context >= (NSInteger)self.contextNames.count) return;
        for (SGModRow *row in section.rows) {
            if (row.flag) continue;  // no forcing remote capabilities from the preview
            __weak SGModRow *weakRow = row;
            if (row.key) {
                void (^original)(BOOL) = row.changed;
                row.changed = ^(BOOL on) { if (original) original(on); [weak showContext:context focus:weakRow]; };
            }
            if (row.chosen || row.menuKey) {
                void (^original)(NSInteger) = row.chosen;
                row.chosen = ^(NSInteger choice) { if (original) original(choice); [weak showContext:context focus:weakRow]; };
            }
            if (row.setSegmentIndex) {
                void (^original)(NSInteger) = row.setSegmentIndex;
                row.setSegmentIndex = ^(NSInteger choice) { original(choice); [weak showContext:context focus:weakRow]; };
            }
            if (row.setNumber) {
                void (^original)(double) = row.setNumber;
                row.setNumber = ^(double value) { original(value); [weak showContext:context focus:weakRow]; };
            }
        }
    }];
}
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; [self showContext:self.screenPreview.context focus:nil]; }
@end

UIViewController *SGScreenPreviewPage(NSString *title, NSString *intro, NSArray<SGModSection *> *sections,
    NSString *footer, NSArray<NSString *> *contexts, NSArray<NSNumber *> *sectionContexts, SGScreenPreviewDrawing drawing) {
    SGContextSettingsPage *page = [[SGContextSettingsPage alloc] initWithTitle:title intro:intro sections:sections footer:footer];
    page.contextNames = contexts; page.sectionContexts = sectionContexts; page.drawing = drawing; return page;
}

UIViewController *SGScreenPreviewHeroPage(NSString *title,NSString *intro,NSArray<SGModSection *> *sections,NSString *footer,NSArray<NSString *> *contexts,NSArray<NSNumber *> *sectionContexts,SGScreenPreviewDrawing drawing) {
    SGContextSettingsPage *page=(SGContextSettingsPage *)SGScreenPreviewPage(title,intro,sections,footer,contexts,sectionContexts,drawing);
    page.hero=YES; return page;
}
