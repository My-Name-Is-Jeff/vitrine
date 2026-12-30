#import "PlayerMenuEditor.h"
#import "Player.h"
#import "Core/SGCore.h"
#import "Settings/SGPage.h"
#import "Settings/SGPageStyle.h"
#import "Redesigned/ContextMenu/ContextMenu.h"
#import "Redesigned/ContextMenu/SGRContextMenuRows.h"

@interface SGRMenuChoice : NSObject
@property (nonatomic, copy) NSString *key, *title;
@property (nonatomic, strong) UIImage *image;
@end
@implementation SGRMenuChoice
@end

static SGRMenuChoice *choice(NSString *key, NSString *title, UIImage *image) {
    SGRMenuChoice *item = [SGRMenuChoice new];
    item.key = key;
    item.title = title;
    item.image = image ?: [UIImage systemImageNamed:@"arrow.up.forward"];
    return item;
}

static NSArray<SGRMenuChoice *> *controls(void) {
    return @[
        choice(SGRKeyHidePlayerMenuSpeed, SGL(@"Speed"), [UIImage systemImageNamed:@"speedometer"]),
        choice(SGRKeyHidePlayerMenuPitch, SGL(@"Pitch"), [UIImage systemImageNamed:@"tuningfork"]),
        choice(SGRKeyHidePlayerMenuSleepTimer, SGL(@"Sleep Timer"), [UIImage systemImageNamed:@"moon.zzz"]),
        choice(SGRKeyHidePlayerMenuBackground, SGL(@"Customize Player"), [UIImage systemImageNamed:@"paintbrush"]),
        choice(SGRKeyHidePlayerMenuLyricsLine, SGL(@"Lyrics Line"), [UIImage systemImageNamed:@"captions.bubble"]),
        choice(SGRKeyHidePlayerMenuLyricsSource, SGL(@"Lyrics Source"), [UIImage systemImageNamed:@"quote.bubble"]),
        choice(SGRKeyHidePlayerMenuLyricsOffset, SGL(@"Lyrics Timing"), [UIImage systemImageNamed:@"clock"]),
    ];
}

// Offered only for certain tracks, player styles or playback modes.
static NSArray<SGRMenuChoice *> *conditionalControls(void) {
    return @[
        choice(SGRKeyHidePlayerMenuKaraoke, SGL(@"Karaoke"), [UIImage systemImageNamed:@"mic"]),
        choice(SGRKeyHidePlayerMenuShuffle, SGL(@"Shuffle"), [UIImage systemImageNamed:@"shuffle"]),
        choice(SGRKeyHidePlayerMenuRepeat, SGL(@"Repeat"), [UIImage systemImageNamed:@"repeat"]),
        choice(SGRKeyHidePlayerMenuLyricsPiP, SGL(@"Lyrics in Picture in Picture"), [UIImage systemImageNamed:@"pip.enter"]),
        choice(SGRKeyHidePlayerMenuDownload, SGL(@"Download"), [UIImage systemImageNamed:@"arrow.down.circle"]),
        choice(SGRKeyHidePlayerMenuDevices, SGL(@"Devices"), [UIImage systemImageNamed:@"hifispeaker"]),
        choice(SGRKeyHidePlayerMenuSponsorBlock, SGL(@"SponsorBlock"), [UIImage systemImageNamed:@"shield.lefthalf.filled"]),
        choice(SGRKeyHidePlayerMenuExitFullScreen, SGL(@"Exit Full Screen"), [UIImage systemImageNamed:@"arrow.down.right.and.arrow.up.left"]),
    ];
}

static NSArray<SGRMenuChoice *> *shortcuts(void) {
    NSMutableArray *items = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];
    for (NSArray<NSString *> *quick in SGRMenuQuickItems()) {
        NSString *key = SGRPinKey(quick[2]);
        [items addObject:choice(key, quick[0], [UIImage systemImageNamed:quick[1]])];
        [seen addObject:key];
    }
    for (NSString *number in @[@"36", @"38"]) {
        NSString *title = SGRGoTitle(number), *key = SGRPinKey(title);
        [items addObject:choice(key, SGL(title), [UIImage systemImageNamed:[number isEqualToString:@"36"] ? @"square.stack" : @"music.mic"])];
        [seen addObject:key];
    }
    [items addObject:choice(SGRPlaylistKey, SGL(@"Go to playlist"), [UIImage systemImageNamed:@"music.note.list"])];
    [seen addObject:SGRPinKey(@"Go to playlist")];
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    for (NSString *kind in @[@"track", @"episode", @"dj"]) {
        NSString *cache = [@"spotifyglass.redesign.player.menuRows." stringByAppendingString:kind];
        for (NSArray *group in [defaults arrayForKey:cache]) {
            if (![group isKindOfClass:NSArray.class]) continue;
            for (NSDictionary *row in group) {
                if (![row isKindOfClass:NSDictionary.class] || SGRGoTitle(row[@"identifier"]) || SGRQuickName(row[@"identifier"])) continue;
                NSString *title = row[@"title"];
                if (![title isKindOfClass:NSString.class] || !title.length) continue;
                NSString *key = SGRPinKey(title);
                if ([seen containsObject:key]) continue;
                [seen addObject:key];
                [items addObject:choice(key, title, SGRContextMenuStoredGlyph(title, row))];
            }
        }
    }
    // A pin from a different playback context must remain removable.
    for (NSString *key in defaults.dictionaryRepresentation) {
        if ([key hasPrefix:SGRPinPrefix] && ![seen containsObject:key] && [defaults boolForKey:key])
            [items addObject:choice(key, [key substringFromIndex:SGRPinPrefix.length], nil)];
    }
    return items;
}

@interface SGRMenuEditorPage : SGPage
@end

@implementation SGRMenuEditorPage {
    BOOL _shortcuts;
    NSArray<SGRMenuChoice *> *_choices, *_conditional;
    NSArray<NSArray<SGRMenuChoice *> *> *_sections;
    UIView *_header, *_glass;
    UIScrollView *_preview;
    UIStackView *_lines;
    CGFloat _previewHeight;
}

- (instancetype)initWithShortcuts:(BOOL)showShortcuts {
    if (!(self = [super initWithStyle:UITableViewStyleInsetGrouped])) return nil;
    _shortcuts = showShortcuts;
    self.title = showShortcuts ? SGL(@"Shortcuts") : SGL(@"Controls");
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    _choices = _shortcuts ? shortcuts() : controls();
    _conditional = _shortcuts ? @[] : conditionalControls();
    _header = [UIView new];
    _header.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    _header.accessibilityElementsHidden = YES;
    static char glassKey;
    _glass = SGGlassFor(_header, &glassKey);
    _preview = [UIScrollView new];
    _lines = [UIStackView new];
    _lines.axis = UILayoutConstraintAxisVertical;
    _lines.distribution = UIStackViewDistributionFillEqually;
    [_preview addSubview:_lines];
    _preview.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    [_header addSubview:_preview];
    [self rebuild];
}

// The edited section of the dropdown, with the same combined sound row as the player.
- (void)rebuild {
    NSMutableArray *active = [NSMutableArray array], *available = [NSMutableArray array];
    for (SGRMenuChoice *item in _choices) {
        BOOL on = _shortcuts ? SGRShortcutOn(item.key) : !SGHidden(item.key);
        [(on ? active : available) addObject:item];
    }
    NSMutableArray *conditional = [NSMutableArray array];
    for (SGRMenuChoice *item in _conditional) {
        [(SGHidden(item.key) ? available : conditional) addObject:item];
    }
    _sections = @[active, available, conditional];
    NSMutableArray *rows = [active mutableCopy];
    if (!_shortcuts) {
        BOOL speed = !SGHidden(SGRKeyHidePlayerMenuSpeed), pitch = !SGHidden(SGRKeyHidePlayerMenuPitch);
        if (speed || pitch) {
            NSString *title = speed ? (pitch ? @"Speed, Pitch & Reverb" : @"Speed & Reverb") : @"Pitch & Reverb";
            [rows replaceObjectsInRange:NSMakeRange(0, speed + pitch) withObjectsFromArray:@[
                choice(nil, SGL(title), [UIImage systemImageNamed:@"slider.horizontal.3"])
            ]];
        }
    }
    // Keep playback-dependent choices separate from the always-visible part of the preview.
    SGRMenuChoice *headingRow = nil;
    if (conditional.count) {
        headingRow = choice(nil, SGL(@"When available"), nil);
        [rows addObject:headingRow];
        [rows addObjectsFromArray:conditional];
    }
    [rows addObject:choice(nil, SGL(@"More"), [UIImage systemImageNamed:@"ellipsis.circle"])];
    for (UIView *view in _lines.arrangedSubviews) [view removeFromSuperview];
    if (_shortcuts) {
        UIStackView *tiles = [UIStackView new];
        tiles.distribution = UIStackViewDistributionFillEqually;
        for (NSArray<NSString *> *quick in SGRMenuQuickItems()) {
            if (!SGRShortcutOn(SGRPinKey(quick[2]))) continue;
            UIImageView *icon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:quick[1]]];
            icon.tintColor = UIColor.whiteColor;
            icon.contentMode = UIViewContentModeCenter;
            [tiles addArrangedSubview:icon];
            [rows removeObjectAtIndex:0];
        }
        if (tiles.arrangedSubviews.count) [_lines addArrangedSubview:tiles];
    }
    for (SGRMenuChoice *item in rows) {
        if (item == headingRow) {
            UILabel *heading = [UILabel new];
            heading.font = SGSubtitleFont();
            heading.textColor = SGGrey();
            heading.text = item.title;
            [_lines addArrangedSubview:heading];
            continue;
        }
        UIImageView *icon = [[UIImageView alloc] initWithImage:[item.image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate]];
        icon.tintColor = UIColor.whiteColor;
        icon.contentMode = UIViewContentModeScaleAspectFit;
        [icon.widthAnchor constraintEqualToConstant:18].active = YES;
        [icon.heightAnchor constraintEqualToConstant:18].active = YES;
        UILabel *label = [UILabel new];
        label.font = SGCappedFont(SGTitleFont(), 16);
        label.textColor = UIColor.whiteColor;
        label.text = item.title;
        UIStackView *line = [[UIStackView alloc] initWithArrangedSubviews:@[icon, label]];
        line.alignment = UIStackViewAlignmentCenter;
        line.spacing = 12;
        if (item == rows.lastObject) {
            UIImageView *arrow = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.forward"]];
            arrow.tintColor = SGGrey();
            arrow.contentMode = UIViewContentModeScaleAspectFit;
            [arrow.widthAnchor constraintEqualToConstant:10].active = YES;
            [line addArrangedSubview:arrow];
        }
        [_lines addArrangedSubview:line];
    }
    _previewHeight = 36 * _lines.arrangedSubviews.count;
    [self fitPreview];
    [self.tableView reloadData];
}

- (void)fitPreview {
    CGFloat width = self.tableView.bounds.size.width;
    CGFloat card = MIN(264, MAX(0, width - 48)), height = MIN(_previewHeight, _shortcuts ? 180 : 216);
    CGRect frame = CGRectMake(0, 0, width, height + 32);
    // UITableView resizes its header before the first layout. Its children still need their own frames.
    CGRect pane = CGRectMake(floor((width - card) / 2), 16, card, height + 12);
    if (!CGRectEqualToRect(_glass.frame, pane)) {
        _glass.frame = pane;
        SGShapeGlass(_glass, 22, NO);
        _preview.frame = CGRectInset(_glass.frame, 0, 6);
    }
    if (!CGSizeEqualToSize(_header.bounds.size, frame.size) || !self.tableView.tableHeaderView) {
        _header.frame = frame;
        self.tableView.tableHeaderView = _header;
    }
    CGSize size = CGSizeMake(card, _previewHeight);
    if (!CGSizeEqualToSize(_preview.contentSize, size)) {
        _preview.contentSize = size;
        _lines.frame = CGRectInset((CGRect){CGPointZero, size}, 16, 0);
    }
}

- (void)viewWillLayoutSubviews {
    [super viewWillLayoutSubviews];
    [self fitPreview];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    SGInsetForBars(self.tableView);
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)table { return _sections.count; }
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return _sections[section].count; }
- (UIView *)tableView:(UITableView *)table viewForHeaderInSection:(NSInteger)section {
    NSString *title = section == 2 ? @"When available" : section == 1 ? @"Add" : @"Selected";
    return _sections[section].count ? SGSectionHeader(table, title) : nil;
}
- (CGFloat)tableView:(UITableView *)table heightForHeaderInSection:(NSInteger)section {
    return _sections[section].count ? SGSectionHeaderHeight() : CGFLOAT_MIN;
}
- (CGFloat)tableView:(UITableView *)table heightForFooterInSection:(NSInteger)section { return CGFLOAT_MIN; }

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = SGDequeueCell(table, @"menuChoice");
    SGRMenuChoice *item = _sections[path.section][path.row];
    SGFillCell(cell, item.title, nil, nil, nil);
    UIListContentConfiguration *content = (UIListContentConfiguration *)cell.contentConfiguration;
    content.image = [item.image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    content.imageProperties.tintColor = UIColor.whiteColor;
    content.imageProperties.maximumSize = CGSizeMake(20, 20);
    content.imageProperties.reservedLayoutSize = CGSizeMake(24, 24);
    cell.contentConfiguration = content;
    BOOL add = path.section == 1;
    UIImageView *mark = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:add ? @"plus.circle.fill" : @"minus.circle.fill"
                                                withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:21]]];
    mark.tintColor = add ? SGAccentMark() : SGRed();
    cell.accessoryView = mark;
    cell.accessibilityTraits = UIAccessibilityTraitButton;
    cell.accessibilityLabel = item.title;
    cell.accessibilityHint = add ? SGL(@"Add") : SGL(@"Remove");
    return cell;
}

- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    SGRMenuChoice *item = _sections[path.section][path.row];
    SGSetEnabled(item.key, _shortcuts ? path.section == 1 : path.section != 1);
    [self rebuild];
}
@end

UIViewController *SGRPlayerMenuEditor(BOOL shortcuts) {
    return [[SGRMenuEditorPage alloc] initWithShortcuts:shortcuts];
}
