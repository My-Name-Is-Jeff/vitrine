// The Lyrics page in the redesign leads with its lyrics playing: a live preview of the lines in the look
// the page sets, the presets under it as a row of glass buttons, and the sliders behind the Adjust style row
// in a sheet that rests at half height without dimming the page, so the preview shows every change as
// it is made. The rest of the page is App/Pages.m's sections, under them.
#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "Redesigned/Kit/SGRTokens.h"
#import "LyricsLook.h"
#import "SGRKaraokeView.h"
#import "LyricsText.h"

static const CGFloat kPreviewHeight = 235, kCardRadius = 26;
static const CGFloat kChipHeight = 36, kChipGap = 8, kStripGap = 12, kStripPad = 6;

#pragma mark - the sliders

// A page of the five sliders, each storing as it moves. A preset picked on the page while the sheet is up
// is read back into them; their own changes are not, so a slider is never reloaded under the finger.
@interface SGRLyricsStyleSheet : SGModPage
@property (nonatomic, readonly) CGFloat fittedHeight;   // the table's content once laid out, 0 before
@end

@implementation SGRLyricsStyleSheet {
    CGFloat _fitted;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(lookChanged:) name:SGRLyricsLookDidChangeNotification object:nil];
}

// The sheet rests as tall as its sliders and note, measured once the table has laid them out.
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat height = self.tableView.contentSize.height;
    if (height <= 0 || height == _fitted) return;
    _fitted = height;
    [self.navigationController.sheetPresentationController animateChanges:^{
        [self.navigationController.sheetPresentationController invalidateDetents];
    }];
}

- (CGFloat)fittedHeight {
    return _fitted;
}

- (void)lookChanged:(NSNotification *)note {
    if (note.object != self) [self.tableView reloadData];
}

- (void)close {
    [self dismissViewControllerAnimated:YES completion:nil];
}

@end

typedef void (^SGRLookChange)(SGRLyricsLook *look, double value);

static NSString *share(double value) {
    return value <= 0 ? SGL(@"Off") : [NSString stringWithFormat:@"%.0f%%", value * 100];
}

static NSString *points(double value) {
    return [NSString stringWithFormat:@"%.0f pt", value];
}

static SGModRow *lookSlider(NSString *title, double least, double most, double step, CGFloat (^read)(SGRLyricsLook look),
                            SGRLookChange change, NSString *(^format)(double value), id __weak *changer) {
    return SGSliderRow(title, nil, least, most, step, ^double { return read(SGRLyricsLookNow()); }, ^(double value) {
        SGRLyricsLook look = SGRLyricsLookNow();
        change(&look, value);
        SGRSetLyricsLook(look, *changer);
    }, format);
}

// The row that opens it stays live under the sheet.
static void presentStyleSheet(UIViewController *owner) {
    if (owner.presentedViewController) return;
    static __weak id sheetPage;
    NSArray<SGModRow *> *rows = @[
        lookSlider(@"Text size", 22, 40, 1, ^CGFloat(SGRLyricsLook l) { return l.size; },
                   ^(SGRLyricsLook *l, double v) { l->size = v; }, ^NSString *(double v) { return points(v); }, &sheetPage),
        lookSlider(@"Line spacing", 12, 40, 1, ^CGFloat(SGRLyricsLook l) { return l.spacing; },
                   ^(SGRLyricsLook *l, double v) { l->spacing = v; }, ^NSString *(double v) { return points(v); }, &sheetPage),
        lookSlider(@"Blur", 0, 2, 0.1, ^CGFloat(SGRLyricsLook l) { return l.blur; },
                   ^(SGRLyricsLook *l, double v) { l->blur = v; }, ^NSString *(double v) { return share(v); }, &sheetPage),
        lookSlider(@"Glow", 0, 2, 0.1, ^CGFloat(SGRLyricsLook l) { return l.glow; },
                   ^(SGRLyricsLook *l, double v) { l->glow = v; }, ^NSString *(double v) { return share(v); }, &sheetPage),
        lookSlider(@"Wave", 0, 2, 0.1, ^CGFloat(SGRLyricsLook l) { return l.wave; },
                   ^(SGRLyricsLook *l, double v) { l->wave = v; }, ^NSString *(double v) { return share(v); }, &sheetPage),
    ];
    // Apple Music's, marked on each track.
    SGRLyricsLook theirs = SGRLyricsLookPreset(0);
    NSArray<NSNumber *> *marks = @[@(theirs.size), @(theirs.spacing), @(theirs.blur), @(theirs.glow), @(theirs.wave)];
    [rows enumerateObjectsUsingBlock:^(SGModRow *row, NSUInteger i, BOOL *stop) { row.neutral = marks[i]; }];
    NSString *footer = @"Blur is how much the lines away from the one sung soften. Glow and Wave are how strongly a held "
                       @"word glows and its letters rise. 100% is Apple Music's.";
    SGRLyricsStyleSheet *page = [[SGRLyricsStyleSheet alloc] initWithTitle:@"Adjust style" intro:nil
                                                                 sections:@[SGNotedSection(nil, rows, footer)] footer:nil];
    sheetPage = page;
    page.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemClose
                                                                                          target:page action:@selector(close)];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:page];
    // Outside Spotify's own stacks the sheet would take the system's appearance, light in light mode.
    SGPresentDark(nav);
    SGGlassSheet(nav);
    UISheetPresentationController *sheet = nav.sheetPresentationController;
    // As tall as the sliders, half the screen until they are measured, so the preview at the top of the page stays
    // in sight and undimmed, and its buttons live.
    NSString *fit = @"fit";
    __weak SGRLyricsStyleSheet *weakPage = page;
    sheet.detents = @[[UISheetPresentationControllerDetent customDetentWithIdentifier:fit resolver:^CGFloat(id<UISheetPresentationControllerDetentResolutionContext> context) {
        CGFloat measured = weakPage.fittedHeight;
        return measured > 0 ? MIN(measured + 56, context.maximumDetentValue * 0.6) : context.maximumDetentValue * 0.5;
    }]];
    sheet.largestUndimmedDetentIdentifier = fit;
    sheet.prefersGrabberVisible = YES;
    sheet.prefersScrollingExpandsWhenScrolledToEdge = NO;   // a slider dragged near the top does not grow it
    [owner presentViewController:nav animated:YES completion:nil];
}

#pragma mark - the page

// Black text on a light accent, white on a dark one.
static UIColor *readableOn(UIColor *color) {
    CGFloat r = 0, g = 0, b = 0, a = 0;
    [color getRed:&r green:&g blue:&b alpha:&a];
    return 0.2126 * r + 0.7152 * g + 0.0722 * b > 0.55 ? UIColor.blackColor : UIColor.whiteColor;
}

static UIFont *chipFont(void) {
    return [UIFontMetrics.defaultMetrics scaledFontForFont:[UIFont systemFontOfSize:15 weight:UIFontWeightSemibold]];
}

static CGFloat chipHeight(void) { return MAX(kChipHeight, ceil(chipFont().lineHeight) + 18); }

static UIButtonConfiguration *chipConfiguration(NSString *title, BOOL chosen) {
    UIButtonConfiguration *config;
    if (@available(iOS 26.0, *)) {
        config = chosen ? [UIButtonConfiguration prominentGlassButtonConfiguration] : [UIButtonConfiguration glassButtonConfiguration];
    } else {
        config = chosen ? [UIButtonConfiguration filledButtonConfiguration] : [UIButtonConfiguration grayButtonConfiguration];
    }
    config.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    if (chosen) config.baseBackgroundColor = SGRAccent();
    config.baseForegroundColor = chosen ? readableOn(SGRAccent()) : UIColor.whiteColor;
    config.contentInsets = NSDirectionalEdgeInsetsMake(0, 14, 0, 14);
    config.attributedTitle = [[NSAttributedString alloc] initWithString:title attributes:@{
        NSFontAttributeName: chipFont()}];
    return config;
}

// Local illustrative lines, never fetched or read from a real track. Keep copies
// of the project's original sample distinct for the line-timing mode.
static NSArray<SGKaraokeLine *> *contextLines(NSInteger mode) {
    NSMutableArray *lines = [NSMutableArray array];
    NSArray *translations = @[@"La luz llega sobre el agua", @"Sostén la noche", @"Cantamos más fuerte", @"Hacia la luz"];
    NSArray *japanese = @[@"静かな朝", @"光が差す", @"風が通る", @"空が青い"];
    NSArray *spoken = @[@"shizuka na asa", @"hikari ga sasu", @"kaze ga tooru", @"sora ga aoi"];
    BOOL script = mode == 2 && (SGFlag(SGKeyLyricsRomanised,NO) || SGFlag(SGKeyLyricsFurigana,NO));
    for (NSUInteger i=0;i<SGRLyricsSampleLines().count;i++) {
        SGKaraokeLine *line = [SGRLyricsSampleLines()[i] copy];
        if (mode == 1) line.timing = SGKaraokeTimingLine;
        if (mode == 0 || mode == 2) {
            line.translation = translations[i];
            if (script) {
                SGKaraokeWord *word = [SGKaraokeWord new]; word.text = japanese[i]; word.start = line.start; word.end = line.end;
                line.words = @[word]; line.timing = SGKaraokeTimingLine;
                SGKaraokeWord *latin=[SGKaraokeWord new]; latin.text=spoken[i];latin.start=word.start;latin.end=word.end;
                SGKaraokeLine *pron=[SGKaraokeLine new];pron.words=@[latin];pron.start=line.start;pron.end=line.end;
                pron.timing=SGKaraokeTimingLine;line.pronunciation=pron;
                line.translation = @[@"A quiet morning", @"Light shines", @"The wind passes", @"The sky is blue"][i];
            }
        }
        if (mode == 0 && i == 1) {
            // A longer original line uses the same five timing intervals, showing
            // wrapped active/inactive words and a wrapped translation in the compact card.
            NSArray *phrase=@[@"Lanterns",@"drift",@"across",@"the",@"night"];
            NSMutableArray *words=[NSMutableArray array];
            for (NSUInteger k=0;k<line.words.count;k++) {
                SGKaraokeWord *before=line.words[k], *word=[SGKaraokeWord new];
                word.text=phrase[k]; word.start=before.start; word.end=before.end; [words addObject:word];
            }
            line.words=words;
            line.translation=@"Las luces flotan sobre el cielo de medianoche";
        }
        // Keep the backing-line example later in the loop rather than displacing
        // the translated main line from the initial preview.
        if (mode == 0 && i == 2) {
            SGKaraokeWord *word=[SGKaraokeWord new];word.text=@"ah";word.start=line.start+600;word.end=line.start+1400;
            SGKaraokeLine *backing=[SGKaraokeLine new];backing.words=@[word];backing.start=word.start;backing.end=word.end;
            line.backing=backing;
        }
        [lines addObject:line];
    }
    return lines;
}
@interface SGRLyricsPage : SGModPage
- (instancetype)initWithTitle:(NSString *)title sections:(NSArray<SGModSection *> *)sections;
@end

@implementation SGRLyricsPage {
    UIView *_card;
    CAGradientLayer *_sampleBackground;
    SGRKaraokeView *_preview;
    UIView *_sampleHost;
    UISegmentedControl *_sampleContext;
    UILabel *_sampleStatus;
    NSInteger _sampleDelay;
    UIScrollView *_strip;          // the presets, scrolled sideways when they do not all fit
    NSArray<UIButton *> *_chips;
    UISelectionFeedbackGenerator *_feedback;
    BOOL _stripPlaced, _showChosen;
}

- (instancetype)initWithTitle:(NSString *)title sections:(NSArray<SGModSection *> *)sections {
    return [super initWithTitle:title intro:nil sections:sections footer:nil];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    _card = [UIView new];
    _card.backgroundColor = SGColorRGB(0x301C30);
    _sampleBackground = [CAGradientLayer layer];
    _sampleBackground.colors = @[(id)SGColorRGB(0x422337).CGColor, (id)SGColorRGB(0x261525).CGColor];
    _sampleBackground.startPoint = CGPointMake(0.1, 0);
    _sampleBackground.endPoint = CGPointMake(0.9, 1);
    [_card.layer addSublayer:_sampleBackground];
    _card.layer.cornerRadius = kCardRadius;
    _card.layer.cornerCurve = kCACornerCurveContinuous;
    _card.clipsToBounds = YES;
    _card.isAccessibilityElement = YES;
    _card.accessibilityLabel = SGL(@"Preview of the lyrics");
    _card.accessibilityTraits = UIAccessibilityTraitButton;
    _card.accessibilityHint = SGL(@"Shows the next step");
    [_card addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(nextSampleContext)]];
    _sampleContext = [[UISegmentedControl alloc] initWithItems:@[SGL(@"Word timing"), SGL(@"Line timing"), SGL(@"Translation"), SGL(@"Timing")]];
    _sampleContext.selectedSegmentIndex = 0;
    _sampleContext.accessibilityLabel = SGL(@"Preview of the lyrics");
    _sampleContext.accessibilityIdentifier = @"lyrics-preview-context";
    [_sampleContext addTarget:self action:@selector(sampleContextChanged) forControlEvents:UIControlEventValueChanged];
    _sampleContext.hidden = YES; [_card addSubview:_sampleContext];
    _sampleHost = [UIView new]; _sampleHost.clipsToBounds = YES; [_card addSubview:_sampleHost];
    _sampleStatus = [UILabel new]; _sampleStatus.font=[UIFont systemFontOfSize:11 weight:UIFontWeightMedium];
    _sampleStatus.textColor=[UIColor colorWithWhite:1 alpha:0.65]; _sampleStatus.adjustsFontSizeToFitWidth=YES;
    _sampleStatus.accessibilityIdentifier=@"lyrics-preview-status"; _sampleStatus.hidden=YES; [_card addSubview:_sampleStatus];
    __weak SGRLyricsPage *samplePage=self;
    NSMutableArray *actions=[NSMutableArray array];
    for (NSUInteger i=0;i<_sampleContext.numberOfSegments;i++) {
        NSString *name=[_sampleContext titleForSegmentAtIndex:i];
        [actions addObject:[[UIAccessibilityCustomAction alloc] initWithName:name actionHandler:^BOOL(UIAccessibilityCustomAction *action){
            SGRLyricsPage *page=samplePage;
            if (!page) return NO;
            [page selectSample:i delay:page->_sampleDelay];
            return YES;
        }]];
    }
    _card.accessibilityCustomActions=actions;
    _sampleDelay = SGInt(SGKeyLyricsDelay,0);
    [self sampleContextChanged];

    _strip = [UIScrollView new];
    _strip.showsHorizontalScrollIndicator = NO;
    _strip.alwaysBounceHorizontal = YES;
    NSMutableArray<UIButton *> *chips = [NSMutableArray array];
    for (NSUInteger i = 0; i < SGRLyricsLookPresetNames().count; i++) {
        UIButton *chip = [UIButton buttonWithType:UIButtonTypeSystem];
        chip.tag = (NSInteger)i;
        [chip addTarget:self action:@selector(chipTapped:) forControlEvents:UIControlEventPrimaryActionTriggered];
        [_strip addSubview:chip];
        [chips addObject:chip];
    }
    _chips = chips;
    _feedback = [UISelectionFeedbackGenerator new];
    [self showLook];
    // The card alone stays over the rows: with the strip kept too, half an iPhone's room would be gone.
    [self leadWithPreview:_card below:@[_strip]];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(showLook) name:SGRLyricsLookDidChangeNotification object:nil];
    // Observe only the local UI's explicit row changes; preserve every original callback.
    __weak typeof(self) weak = self;
    for (SGModSection *section in self.settingsSections) for (SGModRow *row in section.rows) {
        NSInteger mode = -1;
        if ([row.key isEqualToString:SGKeyLyricsSimulateWords]) mode = 1;
        else if ([row.key isEqualToString:SGKeyLyricsRomanised] || [row.key isEqualToString:SGKeyLyricsRomanisedReplace] || [row.key isEqualToString:SGKeyLyricsFurigana]) mode = 2;
        else if ([row.key isEqualToString:SGKeyLyricsRhymes] || [row.key isEqualToString:SGRKeyLyricsBackingOnCue]) mode = 0;
        if (mode >= 0) {
            void (^original)(BOOL) = row.changed;
            row.changed = ^(BOOL on) { if (original) original(on); [weak selectSample:mode delay:0]; };
        }
        if ([section.title isEqualToString:@"Timing"] && row.setNumber) {
            void (^original)(double) = row.setNumber;
            row.setNumber = ^(double value) { original(value); [weak selectSample:3 delay:lround(value)]; };
        }
        if ([section.title isEqualToString:@"Translation"] && (row.menuKey || row.chosen)) {
            void (^original)(NSInteger) = row.chosen;
            row.chosen = ^(NSInteger choice) { if (original) original(choice); [weak selectSample:2 delay:0]; };
        }
    }

}

- (void)nextSampleContext {
    [self selectSample:(_sampleContext.selectedSegmentIndex+1)%_sampleContext.numberOfSegments delay:_sampleDelay];
}

- (void)sampleContextChanged {
    NSInteger mode = _sampleContext.selectedSegmentIndex;
    [_preview removeFromSuperview];
    _preview = [[SGRKaraokeView alloc] initWithSampleLines:contextLines(mode) length:SGRLyricsSampleLength()];
    _preview.frame = _sampleHost.bounds; _preview.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [_preview configureSampleDelay:mode == 3 ? _sampleDelay : 0 showTranslation:mode == 0 || mode == 2 showPronunciation:mode == 2];
    [_sampleHost addSubview:_preview];
    NSString *status = mode == 1 ? SGL(SGFlag(SGKeyLyricsSimulateWords,NO) ? @"Simulate word timing" : @"Line timing") : mode == 2 ? SGL(@"Preview of the lyrics") : mode == 3 ? [NSString stringWithFormat:@"%@  ·  %ld ms", SGL(@"Timing"),(long)_sampleDelay] : SGL(@"Word timing");
    _sampleStatus.text = status; _card.accessibilityValue=status;
}
- (void)selectSample:(NSInteger)mode delay:(NSInteger)delay {
    BOOL same = _sampleContext.selectedSegmentIndex == mode;
    if (mode == 3) _sampleDelay = delay;
    _sampleContext.selectedSegmentIndex = mode;
    // Do not rebuild the moving sample on every step of the timing slider.
    if (same && mode == 3) {
        [_preview configureSampleDelay:delay showTranslation:NO showPronunciation:NO];
        _sampleStatus.text = [NSString stringWithFormat:@"%@  ·  %ld ms", SGL(@"Timing"),(long)delay];
    } else [self sampleContextChanged];
}

// Which preset the look is, lit and scrolled into sight; a look of the sliders' own lights none, and Adjust style names it.
- (void)showLook {
    NSInteger chosen = SGRLyricsLookPresetIndex(SGRLyricsLookNow());
    NSArray<NSString *> *names = SGRLyricsLookPresetNames();
    for (UIButton *chip in _chips) {
        BOOL lit = chip.tag == chosen;
        chip.configuration = chipConfiguration(SGL(names[(NSUInteger)chip.tag]), lit);
        chip.accessibilityTraits = UIAccessibilityTraitButton | (lit ? UIAccessibilityTraitSelected : 0);
    }
    _showChosen = YES;
    [self.view setNeedsLayout];
}

- (void)chipTapped:(UIButton *)chip {
    NSUInteger i = (NSUInteger)chip.tag;
    if (SGRLyricsLookPresetIndex(SGRLyricsLookNow()) == (NSInteger)i) return;
    [_feedback selectionChanged];
    SGRSetLyricsLook(SGRLyricsLookPreset(i), self);
}

// The card at the table's inset, and the presets in a strip that scrolls from edge to edge of the screen.
- (CGFloat)layOutHeaderForWidth:(CGFloat)width {
    CGFloat inset = self.tableView.layoutMargins.left, inner = width - inset - self.tableView.layoutMargins.right;
    _card.frame = CGRectMake(inset, SGRGrid, inner, kPreviewHeight);
    _sampleContext.frame = CGRectMake(8, 8, MAX(1, inner - 16), 32);
    _sampleBackground.frame = _card.bounds;
    _sampleHost.frame = _card.bounds;
    _sampleStatus.frame = CGRectMake(14, kPreviewHeight - 25, MAX(1, inner - 28), 21);
    CGFloat x = 0, top = CGRectGetMaxY(_card.frame) + kStripGap;
    for (UIButton *chip in _chips) {
        CGFloat wide = ceil([chip sizeThatFits:CGSizeMake(CGFLOAT_MAX, chipHeight())].width);
        chip.frame = CGRectMake(x, kStripPad, wide, chipHeight());
        x += wide + kChipGap;
    }
    // Padded above and below so the glass's shadow is not cut off where the strip clips its sides.
    _strip.frame = CGRectMake(0, top, width, chipHeight() + 2 * kStripPad);
    UIEdgeInsets sides = SGPageColumnSides(self.tableView);   // the strip adds them itself
    _strip.contentInset = UIEdgeInsetsMake(0, inset - sides.left, 0, self.tableView.layoutMargins.right - sides.right);
    _strip.contentSize = CGSizeMake(MAX(0, x - kChipGap), _strip.bounds.size.height);
    if (!_stripPlaced) {   // the first button at the inset, where the card starts
        _strip.contentOffset = CGPointMake(-inset, 0);
        _stripPlaced = YES;
    }
    NSInteger chosen = SGRLyricsLookPresetIndex(SGRLyricsLookNow());
    if (_showChosen && chosen >= 0) {
        [_strip scrollRectToVisible:CGRectInset(_chips[(NSUInteger)chosen].frame, -kChipGap, 0) animated:self.view.window != nil];
    }
    _showChosen = NO;
    return CGRectGetMaxY(_strip.frame) - kStripPad;
}

@end

UIViewController *SGRLyricsSettingsPage(NSString *title, NSArray<SGModSection *> *sections) {
    __block __weak SGRLyricsPage *weakPage;
    SGModRow *adjust = SGStatActionRow(@"Adjust style", nil, ^NSString *{ return SGRLyricsLookSummary(); }, ^{ if (weakPage) presentStyleSheet(weakPage); });
    adjust.searchTerms = @[@"Lyrics Style", @"Text size", @"Line spacing", @"Blur", @"Glow", @"Wave"];
    SGRLyricsPage *page = [[SGRLyricsPage alloc] initWithTitle:title
        sections:[@[SGSection(nil, @[SGWithStyle(adjust, SGActionStyleEdit)])] arrayByAddingObjectsFromArray:sections]];
    weakPage = page;
    return page;
}
