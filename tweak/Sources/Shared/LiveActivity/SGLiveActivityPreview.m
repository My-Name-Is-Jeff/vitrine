// The card is built again for every step, from stack views that follow the widget's SwiftUI stacks one for one
// (FamilyView, LyricsView, QueueView, PanelView and its pages), at the sizes its text styles have on this iPhone; the
// date and the clock keep theirs. The new card crossfades over the old one. The step timer runs only while the page
// shows and Spotify is in front.
#import "Core/SGCore.h"
#import "LiveActivity.h"
#import "SGLiveActivityPreview.h"
#import "Shared/PreviewArtwork/SGPreviewArtwork.h"

static const NSTimeInterval kStep = 3, kFade = 0.35;
static const CGFloat kTop = 12, kBottom = 8;           // around the slice, inside the table's header
static const CGFloat kCorner = 26, kDateTop = 10, kCardGap = 2, kCardInset = 10, kSliceBottom = 10;
// iOS clips a lock screen Live Activity at this height, and the card here with it.
static const CGFloat kClip = 160;

// The widget's colors: Spotify's green, the chips' idle fill, and the made-up cover's color as LiveActivity.x
// works it out: darkened behind the card, lightened as Colors' Artwork accent.
static UIColor *green(void) { return [UIColor colorWithRed:0.12 green:0.84 blue:0.38 alpha:1]; }
static UIColor *idle(void) { return [UIColor colorWithWhite:1 alpha:0.08]; }
static UIColor *dim(CGFloat alpha) { return [UIColor colorWithWhite:1 alpha:alpha]; }
static UIColor *sampleTint(void) { return [UIColor colorWithRed:0x54 / 255.0 green:0x2C / 255.0 blue:0x32 / 255.0 alpha:1]; }
static UIColor *sampleAccent(void) { return [UIColor colorWithRed:0xD7 / 255.0 green:0xB0 / 255.0 blue:0xB5 / 255.0 alpha:1]; }

// The text styles the widget uses, at the size the iPhone's text size gives them. The widget stops growing at xxxLarge,
// as the card has 160 points whatever the text size, and so does this.
static CGFloat styleSize(UIFontTextStyle style) {
    UIContentSizeCategory category = UIApplication.sharedApplication.preferredContentSizeCategory;
    if (UIContentSizeCategoryCompareToCategory(category, UIContentSizeCategoryExtraExtraExtraLarge) == NSOrderedDescending)
        category = UIContentSizeCategoryExtraExtraExtraLarge;
    UITraitCollection *traits = [UITraitCollection traitCollectionWithPreferredContentSizeCategory:category];
    return [UIFont preferredFontForTextStyle:style compatibleWithTraitCollection:traits].pointSize;
}
#define kHeadline styleSize(UIFontTextStyleHeadline)
#define kTitle3 styleSize(UIFontTextStyleTitle3)
#define kTitle2 styleSize(UIFontTextStyleTitle2)
#define kSubheadline styleSize(UIFontTextStyleSubheadline)
#define kFootnote styleSize(UIFontTextStyleFootnote)
#define kCaption styleSize(UIFontTextStyleCaption1)
#define kCaption2 styleSize(UIFontTextStyleCaption2)
static UIFont *font(CGFloat size, UIFontWeight weight) { return [UIFont systemFontOfSize:size weight:weight]; }

static NSString *const kTitle = @"Starboy", *const kArtist = @"The Weeknd, Daft Punk";
static NSString *const kQuietArtist = @"The Quiet Harbor";
static NSString *const kQuietTitle = @"Low Tide (Interlude)";
typedef struct { __unsafe_unretained NSString *line, *next, *translation; } Line;
// Original illustration text for the settings demo, not lyrics from Starboy.
static const Line kLines[] = {
    {@"Neon on the water", @"A quiet street at dawn", @"Neón sobre el agua"},
    {@"A quiet street at dawn", @"Little sparks in motion", @"Una calle tranquila al alba"},
    {@"Little sparks in motion", @"A spark before the sun", @"Pequeñas chispas en movimiento"},
};
static const NSInteger kLineCount = 3;
static NSString *const kQueue[][2] = {
    {@"Salt and Static", @"Mira Vale"},
    {@"Northbound Lights", @"The Quiet Harbor"},
    {@"Glasshouse", @"Juniper & Cole"},
};

// The parts -partFor: finds in a card.
enum { PartCover = 1, PartWords, PartTranslation, PartBar };

typedef NS_ENUM(NSInteger, Tab) { TabControls, TabQueue, TabTimer, TabCount };

static NSInteger stepsIn(NSInteger view) {
    switch (view) {
        case SGLiveActivityLyrics: return kLineCount + 1;   // the lines, then a track with no lyrics
        case SGLiveActivityPanel: return TabCount;
        default: return 1;
    }
}

#pragma mark - pieces

static UILabel *label(NSString *text, UIFont *font, UIColor *color, NSInteger lines, NSTextAlignment alignment) {
    UILabel *label = [UILabel new];
    label.text = text;
    label.font = font;
    label.textColor = color;
    label.numberOfLines = lines;
    label.textAlignment = alignment;
    label.lineBreakMode = NSLineBreakByTruncatingTail;
    return label;
}

static UIStackView *stack(NSArray<UIView *> *views, UILayoutConstraintAxis axis, CGFloat spacing) {
    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:views];
    stack.axis = axis;
    stack.spacing = spacing;
    return stack;
}

static UIImageView *symbol(NSString *name, CGFloat size, UIFontWeight weight, UIColor *color) {
    UIImageSymbolWeight symbolWeight = weight >= UIFontWeightSemibold ? UIImageSymbolWeightSemibold : UIImageSymbolWeightRegular;
    UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithPointSize:size weight:symbolWeight];
    UIImageView *view = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:name withConfiguration:config]];
    view.tintColor = color;
    view.contentMode = UIViewContentModeCenter;
    [view setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [view setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    return view;
}

static void pin(UIView *view, CGFloat height) {
    [view.heightAnchor constraintEqualToConstant:height].active = YES;
}

// A rounded fill holding `content`, centered, or along its leading edge when `inset` is above 0.
static UIView *filled(UIView *content, UIColor *fill, CGFloat corner, CGFloat height, CGFloat inset) {
    UIView *box = [UIView new];
    box.backgroundColor = fill;
    box.layer.cornerRadius = corner;
    box.layer.cornerCurve = kCACornerCurveContinuous;
    content.translatesAutoresizingMaskIntoConstraints = NO;
    [box addSubview:content];
    pin(box, height);
    [content.centerYAnchor constraintEqualToAnchor:box.centerYAnchor].active = YES;
    if (inset > 0) {
        [content.leadingAnchor constraintEqualToAnchor:box.leadingAnchor constant:inset].active = YES;
        [content.trailingAnchor constraintEqualToAnchor:box.trailingAnchor constant:-inset].active = YES;
    } else {
        [content.centerXAnchor constraintEqualToAnchor:box.centerXAnchor].active = YES;
        [content.leadingAnchor constraintGreaterThanOrEqualToAnchor:box.leadingAnchor constant:2].active = YES;
    }
    return box;
}

// The actual release artwork, loaded asynchronously and shared by each widget step.
static UIView *cover(CGFloat side) {
    UIImageView *view = [[UIImageView alloc] initWithImage:SGPreviewCachedArtwork(SGPreviewStarboyArtwork)];
    view.backgroundColor = [UIColor colorWithWhite:.1 alpha:1];
    view.contentMode = UIViewContentModeScaleAspectFill;
    view.layer.cornerRadius = side / 6;
    view.layer.cornerCurve = kCACornerCurveContinuous;
    view.clipsToBounds = YES;
    [view.widthAnchor constraintEqualToConstant:side].active = YES;
    pin(view, side);
    __weak UIImageView *weakView=view;
    SGPreviewLoadArtwork(SGPreviewStarboyArtwork,^(UIImage *artwork){ if(artwork) weakView.image=artwork; });
    return view;
}

// The widget's ProgressBar: SwiftUI's linear bar tinted white, held a little further on at each step.
static UIView *progressBar(CGFloat share, UIColor *accent) {
    UIView *track = [UIView new];
    track.backgroundColor = dim(0.22);
    track.layer.cornerRadius = 2;
    pin(track, 4);
    UIView *fill = [UIView new];
    fill.backgroundColor = accent;
    fill.layer.cornerRadius = 2;
    fill.translatesAutoresizingMaskIntoConstraints = NO;
    [track addSubview:fill];
    [NSLayoutConstraint activateConstraints:@[
        [fill.leadingAnchor constraintEqualToAnchor:track.leadingAnchor],
        [fill.topAnchor constraintEqualToAnchor:track.topAnchor],
        [fill.bottomAnchor constraintEqualToAnchor:track.bottomAnchor],
        [fill.widthAnchor constraintEqualToAnchor:track.widthAnchor multiplier:share],
    ]];
    return track;
}

#pragma mark - the card's views

// What the page's settings ask of the card.
typedef struct {
    NSInteger view, textSize, withoutLyrics, colors;
    BOOL centered, translation, artwork, progress;
} Look;

static UIColor *accentOf(Look look) {
    switch (look.colors) {
        case SGLiveActivityColorsArtwork: return sampleAccent();
        case SGLiveActivityColorsPlain: return UIColor.whiteColor;
        default: return green();
    }
}

static UIFont *lineFont(Look look) {
    CGFloat size = look.textSize == SGLiveActivityTextSmall ? kHeadline : look.textSize == SGLiveActivityTextLarge ? kTitle2 : kTitle3;
    return font(size, UIFontWeightBold);
}

static UIView *lyricsView(Look look, NSInteger step) {
    NSTextAlignment edge = look.centered ? NSTextAlignmentCenter : NSTextAlignmentNatural;
    if (step < kLineCount) {
        Line line = kLines[step];
        UILabel *sung = label(line.line, lineFont(look), UIColor.whiteColor, 2, edge);
        sung.adjustsFontSizeToFitWidth = YES;
        sung.minimumScaleFactor = 0.7;
        // With large text the three do not fit the card's height: SwiftUI cuts the translation to one line first.
        [sung setContentCompressionResistancePriority:UILayoutPriorityDefaultHigh + 1 forAxis:UILayoutConstraintAxisVertical];
        NSMutableArray<UIView *> *views = [NSMutableArray arrayWithObject:sung];
        if (look.translation) {
            [views addObject:label(line.translation, font(kSubheadline, UIFontWeightMedium), dim(0.7), 2, edge)];
            views.lastObject.tag = PartTranslation;
            [views.lastObject setContentCompressionResistancePriority:UILayoutPriorityDefaultHigh - 1 forAxis:UILayoutConstraintAxisVertical];
        }
        [views addObject:label(line.next, font(kSubheadline, UIFontWeightSemibold), dim(0.6), 1, edge)];
        return stack(views, UILayoutConstraintAxisVertical, 4);
    }
    // A track with no lyrics: under Note, the track at its own size over a line saying so; under Track, the
    // track in the lines' size.
    if (look.withoutLyrics == SGLiveActivityWithoutLyricsNote) {
        UIStackView *note = stack(@[label(kQuietTitle, font(kHeadline, UIFontWeightSemibold), UIColor.whiteColor, 1, edge),
                                    label(kQuietArtist, font(kSubheadline, UIFontWeightMedium), dim(0.6), 1, edge),
                                    label(@"No synced lyrics for this song", font(kCaption, UIFontWeightMedium), dim(0.6), 1, edge)],
                                  UILayoutConstraintAxisVertical, 2);
        [note setCustomSpacing:6 afterView:note.arrangedSubviews[1]];
        return note;
    }
    return stack(@[label(kQuietTitle, lineFont(look), UIColor.whiteColor, 1, edge),
                   label(kQuietArtist, font(kSubheadline, UIFontWeightMedium), dim(0.6), 1, edge)],
                 UILayoutConstraintAxisVertical, 2);
}

static NSAttributedString *trackLine(NSString *title, NSString *artist, CGFloat size) {
    NSMutableAttributedString *text = [[NSMutableAttributedString alloc] initWithString:title
        attributes:@{NSFontAttributeName: font(size, UIFontWeightSemibold), NSForegroundColorAttributeName: UIColor.whiteColor}];
    [text appendAttributedString:[[NSAttributedString alloc] initWithString:[@"  " stringByAppendingString:artist]
        attributes:@{NSFontAttributeName: font(size, UIFontWeightRegular), NSForegroundColorAttributeName: dim(0.6)}]];
    return text;
}

static UIView *queueView(void) {
    NSMutableArray<UIView *> *views = [NSMutableArray arrayWithObject:label(@"Up next", font(kCaption, UIFontWeightSemibold), dim(0.6), 1, NSTextAlignmentNatural)];
    for (NSInteger i = 0; i < 3; i++) {
        UILabel *row = label(nil, nil, nil, 1, NSTextAlignmentNatural);
        row.attributedText = trackLine(kQueue[i][0], kQueue[i][1], kSubheadline);
        [row.heightAnchor constraintGreaterThanOrEqualToConstant:28].active = YES;
        [views addObject:row];
    }
    return stack(views, UILayoutConstraintAxisVertical, 4);
}

static UIView *chip(NSString *name, NSString *text, BOOL lit, Look look) {
    UIColor *color = lit ? accentOf(look) : UIColor.whiteColor;
    UIStackView *content = stack(@[symbol(name, kHeadline, UIFontWeightSemibold, color),
                                   label(text, font(kCaption2, UIFontWeightMedium), color, 1, NSTextAlignmentCenter)],
                                 UILayoutConstraintAxisVertical, 3);
    content.alignment = UIStackViewAlignmentCenter;
    return filled(content, lit ? [accentOf(look) colorWithAlphaComponent:0.22] : idle(), 12, 56, 0);
}

static UIStackView *chipRow(NSArray<UIView *> *chips, CGFloat spacing) {
    UIStackView *row = stack(chips, UILayoutConstraintAxisHorizontal, spacing);
    row.distribution = UIStackViewDistributionFillEqually;
    return row;
}

static UIView *panelView(Look look, NSInteger tab) {
    NSArray<NSString *> *symbols = @[@"slider.horizontal.3", @"list.bullet", @"moon.zzz"];
    NSArray<NSString *> *titles = @[@"Controls", @"Queue", @"Timer"];
    NSMutableArray<UIView *> *tabs = [NSMutableArray array];
    for (NSInteger i = 0; i < TabCount; i++) {
        BOOL on = i == tab;
        UIColor *color = on ? accentOf(look) : dim(0.7);
        NSMutableArray<UIView *> *parts = [NSMutableArray arrayWithObject:symbol(symbols[i], kCaption, UIFontWeightSemibold, color)];
        if (on) [parts addObject:label(titles[i], font(kCaption, UIFontWeightSemibold), color, 1, NSTextAlignmentCenter)];
        UIView *capsule = filled(stack(parts, UILayoutConstraintAxisHorizontal, 4), on ? [accentOf(look) colorWithAlphaComponent:0.22] : idle(), 16, 32, 0);
        [tabs addObject:capsule];
    }
    UIView *page;
    switch (tab) {
        case TabControls: {
            UILabel *track = label(nil, nil, nil, 1, NSTextAlignmentNatural);
            track.attributedText = trackLine(kTitle, kArtist, kSubheadline);
            page = stack(@[track, chipRow(@[chip(@"backward.fill", @"Previous", NO, look), chip(@"pause.fill", @"Pause", NO, look),
                                             chip(@"forward.fill", @"Next", NO, look), chip(@"shuffle", @"Shuffle", YES, look),
                                             chip(@"repeat", @"Repeat", NO, look)], 10)],
                         UILayoutConstraintAxisVertical, 8);
            break;
        }
        case TabQueue: {
            NSMutableArray<UIView *> *rows = [NSMutableArray array];
            for (NSInteger i = 0; i < 3; i++) {
                UILabel *title = label(kQueue[i][0], font(kFootnote, UIFontWeightSemibold), UIColor.whiteColor, 1, NSTextAlignmentNatural);
                UILabel *artist = label(kQueue[i][1], font(kFootnote, UIFontWeightRegular), dim(0.6), 1, NSTextAlignmentNatural);
                [title setContentCompressionResistancePriority:UILayoutPriorityDefaultHigh + 1 forAxis:UILayoutConstraintAxisHorizontal];
                [artist setContentHuggingPriority:UILayoutPriorityDefaultLow - 1 forAxis:UILayoutConstraintAxisHorizontal];
                UIStackView *line = stack(@[symbol(@"play.fill", kCaption, UIFontWeightRegular, accentOf(look)), title, artist], UILayoutConstraintAxisHorizontal, 10);
                [rows addObject:filled(line, idle(), 10, 28, 10)];
            }
            page = stack(rows, UILayoutConstraintAxisVertical, 4);
            break;
        }
        default:
            page = chipRow(@[chip(@"moon", @"15m", NO, look), chip(@"moon", @"30m", NO, look), chip(@"moon", @"1h", NO, look),
                             chip(@"music.note", @"Track", NO, look), chip(@"square.stack", @"Album", NO, look)], 8);
    }
    UIStackView *tabRow = chipRow(tabs, 6);
    return stack(@[tabRow, page], UILayoutConstraintAxisVertical, 6);
}

// FamilyView: the cover beside what the view shows, the bar under both; the control menu without the cover.
static UIView *card(Look look, NSInteger step) {
    BOOL panel = look.view == SGLiveActivityPanel;
    UIView *content = look.view == SGLiveActivityLyrics ? lyricsView(look, step) : panel ? panelView(look, step) : queueView();
    content.tag = PartWords;
    NSMutableArray<UIView *> *rows = [NSMutableArray array];
    BOOL lyricSample = look.view == SGLiveActivityLyrics && step < kLineCount;
    if (lyricSample) {
        NSMutableArray<UIView *> *header = [NSMutableArray array];
        if(look.artwork) { UIView *art=cover(22); art.tag=PartCover; [header addObject:art]; }
        UILabel *track=label(nil,font(kCaption,UIFontWeightRegular),UIColor.whiteColor,1,NSTextAlignmentNatural);
        track.attributedText=trackLine(kTitle,kArtist,kCaption);
        track.adjustsFontSizeToFitWidth=YES; track.minimumScaleFactor=.75;
        [header addObject:track];
        [rows addObject:stack(header,UILayoutConstraintAxisHorizontal,6)];
        [rows addObject:content];
    } else {
        NSMutableArray<UIView *> *top = [NSMutableArray array];
        if (look.artwork && !panel) {
            [top addObject:cover(52)]; top.lastObject.tag = PartCover;
        }
        [top addObject:content];
        UIStackView *row = stack(top, UILayoutConstraintAxisHorizontal, 12);
        row.alignment = UIStackViewAlignmentCenter; [rows addObject:row];
    }
    if (look.progress) {
        UIView *bar = progressBar(0.3 + 0.06 * step, accentOf(look));
        if(lyricSample) {
            UILabel *remaining=label(@"-2:30",font(kCaption2,UIFontWeightRegular),dim(.65),1,NSTextAlignmentRight);
            UIStackView *progressRow=stack(@[bar,remaining],UILayoutConstraintAxisHorizontal,8);
            progressRow.alignment=UIStackViewAlignmentCenter;
            [remaining setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
            bar=progressRow;
        }
        bar.tag=PartBar; [rows addObject:bar];
    }
    UIStackView *family = stack(rows, UILayoutConstraintAxisVertical, lyricSample ? 4 : panel ? 6 : 10);
    family.layoutMarginsRelativeArrangement = YES;
    family.directionalLayoutMargins = lyricSample ? NSDirectionalEdgeInsetsMake(8, 12, 8, 12) : panel ? NSDirectionalEdgeInsetsMake(8, 12, 8, 12) : NSDirectionalEdgeInsetsMake(12, 16, 12, 16);

    UIView *background;
    if (look.colors == SGLiveActivityColorsPlain) {
        background = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemMaterialDark]];
    } else {
        background = [UIView new];
        background.backgroundColor = look.colors == SGLiveActivityColorsSpotify ? [UIColor colorWithRed:4./255 green:6./255 blue:16./255 alpha:1] : sampleTint();
    }
    background.layer.cornerRadius = 22;
    background.layer.cornerCurve = kCACornerCurveContinuous;
    background.clipsToBounds = YES;
    family.translatesAutoresizingMaskIntoConstraints = NO;
    UIView *holder = [background isKindOfClass:UIVisualEffectView.class] ? ((UIVisualEffectView *)background).contentView : background;
    [holder addSubview:family];
    [NSLayoutConstraint activateConstraints:@[
        [family.leadingAnchor constraintEqualToAnchor:holder.leadingAnchor],
        [family.trailingAnchor constraintEqualToAnchor:holder.trailingAnchor],
        [family.topAnchor constraintEqualToAnchor:holder.topAnchor],
    ]];
    // Fitted at its width, the card's own height is the stack's; past the clip the stack runs on under it.
    NSLayoutConstraint *bottom = [family.bottomAnchor constraintEqualToAnchor:holder.bottomAnchor];
    bottom.priority = UILayoutPriorityDefaultHigh;
    bottom.active = YES;
    return background;
}

static NSString *stepName(NSInteger view, NSInteger step) {
    switch (view) {
        case SGLiveActivityLyrics:
            return step < kLineCount ? [NSString stringWithFormat:SGL(@"Lyrics, line %ld of %ld"), (long)step + 1, (long)kLineCount]
                                     : SGL(@"Lyrics, a track with no synced lyrics");
        case SGLiveActivityPanel:
            return [NSString stringWithFormat:SGL(@"Control menu, %@"), SGL(step == 0 ? @"Controls tab" : step == 1 ? @"Queue tab" : @"Timer tab")];
        default:
            return SGL(@"Queue, the tracks up next");
    }
}

#pragma mark - the preview

@implementation SGLiveActivityPreview {
    UIView *_slice;
    CAGradientLayer *_wallpaper;
    UILabel *_date, *_clock;
    UIView *_card, *_island;
    UISegmentedControl *_scene;
    NSTimer *_timer;
    NSInteger _view, _step;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _scene = [[UISegmentedControl alloc] initWithItems:@[SGL(@"Lock screen"), SGL(@"Dynamic Island")]];
    _scene.selectedSegmentIndex = 0; _scene.accessibilityIdentifier = @"live-preview-scene";
    [_scene addTarget:self action:@selector(changeScene) forControlEvents:UIControlEventValueChanged];
    _scene.hidden=YES; [self addSubview:_scene];
    _slice = [UIView new];
    _slice.layer.cornerRadius = kCorner;
    _slice.layer.cornerCurve = kCACornerCurveContinuous;
    _slice.clipsToBounds = YES;
    _slice.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    [self addSubview:_slice];
    // A dusk wallpaper, for the Plain card's material to have something to blur.
    _wallpaper = [CAGradientLayer layer];
    _wallpaper.colors = @[(id)[UIColor colorWithRed:11./255 green:18./255 blue:41./255 alpha:1].CGColor, (id)[UIColor colorWithRed:16./255 green:25./255 blue:48./255 alpha:1].CGColor];
    [_slice.layer addSublayer:_wallpaper];
    _date = label(nil, font(17, UIFontWeightSemibold), dim(0.85), 1, NSTextAlignmentCenter);
    _clock = label(nil, font(78, UIFontWeightLight), dim(0.9), 1, NSTextAlignmentCenter);
    [_slice addSubview:_date];
    [_slice addSubview:_clock];

    _view = -1;
    [_slice addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(advance)]];
    [_slice addGestureRecognizer:[[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(chooseScene:)]];
    _slice.isAccessibilityElement = YES;
    _slice.accessibilityLabel = SGL(@"Preview of the Live Activity on the lock screen");
    [self reload];
    return self;
}

- (CGFloat)sliceHeightForWidth:(CGFloat)width {
    // Match the compact lock-screen sample while keeping enough room for larger
    // Dynamic Type and the full control-menu card. Fixed across demo steps.
    CGFloat header = kDateTop + ceil(_date.font.lineHeight) + ceil(_clock.font.lineHeight) + kCardGap;
    CGFloat cardRoom = UIContentSizeCategoryCompareToCategory(self.traitCollection.preferredContentSizeCategory, UIContentSizeCategoryExtraLarge) == NSOrderedDescending ? kClip : 126;
    return MAX(round(width * .67), header + cardRoom + kSliceBottom);
}

- (CGSize)sizeThatFits:(CGSize)size {
    CGFloat width = MAX(1, size.width-self.layoutMargins.left-self.layoutMargins.right);
    return CGSizeMake(size.width, kTop + [self sliceHeightForWidth:width] + kBottom);
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat inset = self.layoutMargins.left, width = self.bounds.size.width - inset - self.layoutMargins.right;
    _scene.frame = CGRectMake(inset, kTop, width, 32);
    _slice.frame = CGRectMake(inset, kTop, width, [self sliceHeightForWidth:width]);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _wallpaper.frame = _slice.bounds;
    [CATransaction commit];
    _date.frame = CGRectMake(0, kDateTop, width, ceil(_date.font.lineHeight));
    _clock.frame = CGRectMake(0, CGRectGetMaxY(_date.frame), width, ceil(_clock.font.lineHeight));
    [self placeCard:_card];
    CGFloat iw = MAX(0, width - 24);
    _island.frame = CGRectMake(12, 12, iw, MAX(0, _slice.bounds.size.height - 24));
}

- (void)placeCard:(UIView *)card {
    CGFloat width = _slice.bounds.size.width - 2 * kCardInset;
    if (!card || width <= 0) return;
    CGSize fits = [card systemLayoutSizeFittingSize:CGSizeMake(width, UILayoutFittingCompressedSize.height)
                      withHorizontalFittingPriority:UILayoutPriorityRequired verticalFittingPriority:UILayoutPriorityFittingSizeLevel];
    card.frame = CGRectMake(kCardInset, CGRectGetMaxY(_clock.frame) + kCardGap, width, MIN(MAX(1, _slice.bounds.size.height - CGRectGetMaxY(_clock.frame) - kCardGap - kSliceBottom), MIN(kClip, ceil(fits.height))));
}

- (Look)look {
    NSInteger colors = SGInt(SGKeyLiveActivityColors, SGLiveActivityColorsSpotify);
    return (Look){
        .view = _view,
        .textSize = SGInt(SGKeyLiveActivityTextSize, SGLiveActivityTextMedium),
        .withoutLyrics = SGInt(SGKeyLiveActivityWithoutLyrics, SGLiveActivityWithoutLyricsNote),
        .colors = colors,
        .centered = SGInt(SGKeyLiveActivityAlignment, SGLiveActivityAlignCenter) == SGLiveActivityAlignCenter,
        .translation = SGFlag(SGKeyLiveActivityTranslation, NO),
        .artwork = SGEnabled(SGKeyLiveActivityArtwork),
        .progress = SGEnabled(SGKeyLiveActivityProgressBar),
    };
}

- (void)reload {
    NSInteger view = SGInt(SGKeyLiveActivityView, SGLiveActivityLyrics);
    if (view < SGLiveActivityLyrics || view > SGLiveActivityPanel) view = SGLiveActivityLyrics;
    if (view != _view) {
        _view = view;
        _step = 0;
    }
    [self show];
}

- (void)showSetting:(NSString *)key {
    NSInteger view = SGInt(SGKeyLiveActivityView, SGLiveActivityLyrics);
    if (view < SGLiveActivityLyrics || view > SGLiveActivityPanel) view = SGLiveActivityLyrics;
    if (view != _view) { _view = view; _step = 0; }
    if (_view == SGLiveActivityLyrics) {
        if ([key isEqualToString:SGKeyLiveActivityWithoutLyrics]) _step = kLineCount;
        else if ([key isEqualToString:SGKeyLiveActivityTranslation] || [key isEqualToString:SGKeyLiveActivityTextSize] ||
                 [key isEqualToString:SGKeyLiveActivityAlignment]) _step = 0;
    }
    [self show];
    if (_timer) _timer.fireDate = [NSDate dateWithTimeIntervalSinceNow:kStep];
}
- (void)changeScene { [self show]; }
- (void)chooseScene:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state != UIGestureRecognizerStateBegan) return;
    [self toggleScene];
}
- (BOOL)toggleScene {
    _scene.selectedSegmentIndex=1-_scene.selectedSegmentIndex;
    [self changeScene];
    return YES;
}
- (UIAccessibilityCustomAction *)sceneAction {
    return [[UIAccessibilityCustomAction alloc] initWithName:SGL(_scene.selectedSegmentIndex==1 ? @"Lock screen" : @"Dynamic Island") target:self selector:@selector(toggleScene)];
}
- (UIView *)partFor:(NSString *)key {
    if (_scene.selectedSegmentIndex == 1) {
        if ([key isEqualToString:SGKeyLiveActivityArtwork]) return [_island viewWithTag:PartCover];
        if ([key isEqualToString:SGKeyLiveActivityColors]) return _island;
        if ([key isEqualToString:SGKeyLiveActivityTranslation]) return [_island viewWithTag:PartTranslation];
        return [_island viewWithTag:PartWords];
    }
    BOOL words = _view == SGLiveActivityLyrics;
    if ([key isEqualToString:SGKeyLiveActivityColors]) return _card;
    if ([key isEqualToString:SGKeyLiveActivityArtwork]) return [_card viewWithTag:PartCover];
    if ([key isEqualToString:SGKeyLiveActivityProgressBar]) return [_card viewWithTag:PartBar];
    if ([key isEqualToString:SGKeyLiveActivityTranslation]) return [_card viewWithTag:PartTranslation];
    if ([key isEqualToString:SGKeyLiveActivityWithoutLyrics]) words = words && _step == kLineCount;
    return words ? [_card viewWithTag:PartWords] : nil;
}

- (void)advance {
    if (_scene.selectedSegmentIndex == 1) return;
    _step = (_step + 1) % stepsIn(_view);
    [self show];
}

- (void)show {
    NSDate *now = [NSDate date];
    NSLocale *locale = NSLocale.currentLocale;
    NSDateFormatter *formatter = [NSDateFormatter new];
    formatter.dateFormat = [NSDateFormatter dateFormatFromTemplate:@"EEEEdMMMM" options:0 locale:locale];
    _date.text = [formatter stringFromDate:now];
    // The lock screen's clock leaves AM and PM out.
    NSString *format = [NSDateFormatter dateFormatFromTemplate:@"jmm" options:0 locale:locale];
    formatter.dateFormat = [[format stringByReplacingOccurrencesOfString:@"a" withString:@""]
                            stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    _clock.text = [formatter stringFromDate:now];

    BOOL island = _scene.selectedSegmentIndex == 1;
    _date.hidden = _clock.hidden = island;
    [_island removeFromSuperview]; _island = nil;
    if (island) {
        [_card removeFromSuperview]; _card = nil;
        Look look = [self look];
        UIColor *accent = accentOf(look);
        UIView *badge = look.artwork ? cover(22) : symbol(@"music.note", 18, UIFontWeightMedium, accent);
        if (look.artwork) badge.tag = PartCover;
        UIImageView *ring = symbol(@"circle.lefthalf.filled", 18, UIFontWeightMedium, accent);
        UIStackView *small = stack(@[badge, ring], UILayoutConstraintAxisHorizontal, 60);
        small.alignment = UIStackViewAlignmentCenter;
        UIView *compact = [UIView new]; pin(compact, 48);
        UIView *pill = filled(small, UIColor.blackColor, 24, 48, 12);
        pill.translatesAutoresizingMaskIntoConstraints = NO; [compact addSubview:pill];
        [NSLayoutConstraint activateConstraints:@[
            [pill.centerXAnchor constraintEqualToAnchor:compact.centerXAnchor],
            [pill.topAnchor constraintEqualToAnchor:compact.topAnchor],
            [pill.widthAnchor constraintLessThanOrEqualToAnchor:compact.widthAnchor],
            [pill.widthAnchor constraintEqualToConstant:162]
        ]];
        UIStackView *top = stack(@[symbol(@"music.note", 20, UIFontWeightMedium, accent),
                                    symbol(@"waveform", 20, UIFontWeightMedium, accent)], UILayoutConstraintAxisHorizontal, 0);
        top.distribution = UIStackViewDistributionEqualSpacing;
        UIView *expanded = look.view == SGLiveActivityLyrics ? lyricsView(look, _step) :
                           look.view == SGLiveActivityQueue ? queueView() :
                           label([NSString stringWithFormat:@"%@ · %@", kTitle, kArtist], font(14, UIFontWeightSemibold), UIColor.whiteColor, 1, NSTextAlignmentNatural);
        expanded.tag = PartWords;
        UIStackView *expandedContent = stack(@[top, expanded], UILayoutConstraintAxisVertical, 8);
        expandedContent.layoutMarginsRelativeArrangement = YES;
        expandedContent.layoutMargins = UIEdgeInsetsMake(12, 16, 12, 16);
        expandedContent.backgroundColor = UIColor.blackColor;
        expandedContent.layer.cornerRadius = 28;
        _island = stack(@[label(SGL(@"Compact"), font(12, UIFontWeightMedium), dim(.8), 1, NSTextAlignmentCenter), compact,
                          label(SGL(@"Expanded"), font(12, UIFontWeightMedium), dim(.8), 1, NSTextAlignmentCenter), expandedContent],
                         UILayoutConstraintAxisVertical, 8);
        [(UIStackView *)_island setAlignment:UIStackViewAlignmentFill];
        [(UIStackView *)_island setDistribution:UIStackViewDistributionFill];
        // An empty spacer absorbs remaining height without distorting the compact or expanded representation.
        [(UIStackView *)_island addArrangedSubview:[UIView new]];
        [_slice addSubview:_island];
        _slice.accessibilityLabel = SGL(@"Dynamic Island"); _slice.accessibilityTraits = UIAccessibilityTraitImage;
        _slice.accessibilityValue = SGL(SGEnabled(SGKeyLiveActivityArtwork) ? @"Artwork" : @"Off");
        _slice.accessibilityHint = nil; _slice.accessibilityCustomActions = @[[self sceneAction]]; self.accessibilityValue = _slice.accessibilityValue;
        [self setNeedsLayout]; return;
    }
    _slice.accessibilityLabel = SGL(@"Preview of the Live Activity on the lock screen");
    UIView *old = _card;
    _card = card([self look], _step);
    [self placeCard:_card];
    NSInteger steps = stepsIn(_view);
    self.accessibilityValue = stepName(_view, _step);
    _slice.accessibilityValue = self.accessibilityValue;
    _slice.accessibilityTraits = steps > 1 ? UIAccessibilityTraitButton : UIAccessibilityTraitNone;
    _slice.accessibilityHint = steps > 1 ? SGL(@"Shows the next step") : nil;
    _slice.accessibilityCustomActions = steps > 1 ? @[[[UIAccessibilityCustomAction alloc] initWithName:SGL(@"Shows the next step") target:self selector:@selector(accessibilityActivate)], [self sceneAction]] : @[[self sceneAction]];
    if (!old || !self.window || UIAccessibilityIsReduceMotionEnabled()) {
        [old removeFromSuperview];
        [_slice addSubview:_card];
        return;
    }
    [UIView transitionWithView:_slice duration:kFade
                       options:UIViewAnimationOptionTransitionCrossDissolve | UIViewAnimationOptionAllowUserInteraction
                    animations:^{
        [old removeFromSuperview];
        [self->_slice addSubview:self->_card];
    } completion:nil];
}

- (BOOL)accessibilityActivate {
    if (_scene.selectedSegmentIndex == 1 || stepsIn(_view) < 2) return NO;
    [self advance];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, nil);
    return YES;
}

- (void)setRunning:(BOOL)running {
    _running = running;
    [_timer invalidate];
    _timer = nil;
    if (!running) return;
    [self show];
    [self startTimer];
}

- (void)startTimer {
    if (!self.window) return;
    __weak SGLiveActivityPreview *weakSelf = self;
    _timer = [NSTimer scheduledTimerWithTimeInterval:kStep repeats:YES block:^(NSTimer *timer) { [weakSelf tick]; }];
    _timer.tolerance = kStep / 10;
}

- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    if (_card && ![previous.preferredContentSizeCategory isEqualToString:self.traitCollection.preferredContentSizeCategory]) [self show];
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    [_timer invalidate];
    _timer = nil;
    if (_running) [self startTimer];
}

- (void)tick {
    if (!self.window || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
    if (_scene.selectedSegmentIndex == 1 || UIAccessibilityIsReduceMotionEnabled() || stepsIn(_view) < 2) return;
    [self advance];
}

- (void)dealloc {
    [_timer invalidate];
}

@end
