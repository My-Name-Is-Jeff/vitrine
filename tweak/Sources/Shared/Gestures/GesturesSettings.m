// The Double tap the player page: the grid over a player-shaped preview, a cell tapped to say what a double tap
// there does, under it the switch, the split, the seek step and a reset.
#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "Gestures.h"

static const CGFloat kPreviewHeight = 310;
static const CGFloat kPreviewRatio = 0.46;   // a phone, standing

static NSString *cellLabel(SGGestureAction action) {
    if (action == SGGestureSeekBack) return [NSString stringWithFormat:@"−%g s", SGGestureStep()];
    if (action == SGGestureSeekForward) return [NSString stringWithFormat:@"+%g s", SGGestureStep()];
    NSArray<NSString *> *names = SGGestureActionNames();
    return action >= 0 && action < (NSInteger)names.count ? SGL(names[(NSUInteger)action]) : @"";
}

#pragma mark - the preview

// The grid the player is read against, drawn at the size of a phone and read the same way, so what
// the page shows and what the double tap does cannot drift apart. Each cell is a button whose menu says what it does.
@interface SGZoneGridView : UIView
- (void)reload;
- (void)setEditingEnabled:(BOOL)enabled;
@end

@implementation SGZoneGridView {
    NSMutableArray<UILabel *> *_labels;
    NSMutableArray<UIButton *> *_buttons;   // one over each label
    UIView *_frame;
    UISegmentedControl *_mode;
    UILabel *_status;
    UITapGestureRecognizer *_try;
    BOOL _enabled;

}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _labels = [NSMutableArray array];
    _buttons = [NSMutableArray array];
    _frame = [[UIView alloc] initWithFrame:CGRectZero];
    _frame.layer.cornerRadius = 18;
    _frame.layer.cornerCurve = kCACornerCurveContinuous;
    _frame.layer.borderWidth = 1;
    _frame.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.22].CGColor;
    _frame.backgroundColor = [UIColor colorWithWhite:1 alpha:0.05];
    _frame.clipsToBounds = YES;
    [self addSubview:_frame];
    _mode = [[UISegmentedControl alloc] initWithItems:@[SGL(@"Customize"), SGL(@"Try it")]];
    _mode.selectedSegmentIndex = 0; _mode.accessibilityIdentifier = @"gesture-preview-mode";
    [_mode addTarget:self action:@selector(modeChanged) forControlEvents:UIControlEventValueChanged]; [self addSubview:_mode];
    _status = [UILabel new]; _status.textAlignment=NSTextAlignmentCenter; _status.font=SGSubtitleFont();
    _status.textColor=UIColor.whiteColor; _status.adjustsFontSizeToFitWidth=YES; _status.accessibilityIdentifier=@"gesture-preview-result"; [self addSubview:_status];
    _try = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(tryGesture:)]; _try.numberOfTapsRequired=2; _try.enabled=NO;
    [_frame addGestureRecognizer:_try];
    [self reload];
    return self;
}

- (void)reload {
    NSArray<NSNumber *> *zones = SGGestureZones();
    while (_labels.count > zones.count) {
        [_labels.lastObject removeFromSuperview];
        [_labels removeLastObject];
        [_buttons.lastObject removeFromSuperview];
        [_buttons removeLastObject];
    }
    while (_labels.count < zones.count) {
        UILabel *label = [UILabel new];
        label.textColor = UIColor.whiteColor;
        label.textAlignment = NSTextAlignmentCenter;
        label.numberOfLines = 0;
        label.layer.borderWidth = 0.5;
        label.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.18].CGColor;
        label.isAccessibilityElement = NO;   // its button says it
        [_frame addSubview:label];
        [_labels addObject:label];
        UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
        button.showsMenuAsPrimaryAction = YES;
        [_frame addSubview:button];
        [_buttons addObject:button];
    }
    NSInteger columns, rows;
    SGGestureGrid(&columns, &rows);
    [zones enumerateObjectsUsingBlock:^(NSNumber *action, NSUInteger index, BOOL *stop) {
        UILabel *label = self->_labels[index];
        SGGestureAction value = (SGGestureAction)action.integerValue;
        label.text = cellLabel(value);
        label.textColor = value == SGGestureNothing ? SGGrey() : UIColor.whiteColor;
        UIButton *button = self->_buttons[index];
        // The place names the cell, as two cells can do the same.
        button.accessibilityLabel = [NSString stringWithFormat:SGL(@"Row %ld, column %ld"), (long)(index / columns + 1), (long)(index % columns + 1)];
        button.accessibilityValue = label.text;
        button.menu = [self menuFor:(NSInteger)index current:value];
        button.userInteractionEnabled = self->_enabled && self->_mode.selectedSegmentIndex == 0;
        label.backgroundColor = UIColor.clearColor;
    }];
    [self modeChanged];
    [self setNeedsLayout];
}

- (void)setEditingEnabled:(BOOL)enabled {
    _enabled=enabled;
    [self modeChanged];
}
- (void)modeChanged {
    BOOL demo=_mode.selectedSegmentIndex==1;
    _try.enabled=demo;
    _frame.alpha = demo || _enabled ? 1 : SGWaitingAlpha;
    _status.text=demo?SGL(@"Double tap here"):SGL(@"Tap a cell to set it");
    for (UIButton *button in _buttons) button.userInteractionEnabled=!demo && _enabled;
    for (UILabel *label in _labels) label.backgroundColor=UIColor.clearColor;
    _frame.isAccessibilityElement=demo;
    _frame.accessibilityLabel=SGL(@"Try it");
    if (demo) {
        NSMutableArray *actions=[NSMutableArray array];
        NSInteger columns,rows; SGGestureGrid(&columns,&rows);
        __weak typeof(self) weak=self;
        for (NSInteger i=0;i<columns*rows;i++) {
            NSString *name=[NSString stringWithFormat:SGL(@"Row %ld, column %ld"),(long)(i/columns+1),(long)(i%columns+1)];
            [actions addObject:[[UIAccessibilityCustomAction alloc] initWithName:name actionHandler:^BOOL(UIAccessibilityCustomAction *action) {
                SGZoneGridView *v=weak; if(!v)return NO;
                CGSize size=v->_frame.bounds.size;
                [v tryPoint:CGPointMake((i%columns+.5)*size.width/columns,(i/columns+.5)*size.height/rows)];
                return YES;
            }]];
        }
        _frame.accessibilityCustomActions=actions;
    } else _frame.accessibilityCustomActions=nil;
}
- (void)tryGesture:(UITapGestureRecognizer *)tap { [self tryPoint:[tap locationInView:_frame]]; }
- (SGGestureAction)tryPoint:(CGPoint)point {
    if (_mode.selectedSegmentIndex!=1) return SGGestureNothing;
    NSInteger index=SGGestureCellAt(point,_frame.bounds.size);
    NSArray *zones=SGGestureZones();
    if(index<0||index>=(NSInteger)zones.count) return SGGestureNothing;
    for (UILabel *label in _labels) label.backgroundColor=UIColor.clearColor;
    _labels[(NSUInteger)index].backgroundColor=[SGAccentMark() colorWithAlphaComponent:0.28];
    SGGestureAction action=[zones[(NSUInteger)index] integerValue];
    _status.text=[NSString stringWithFormat:@"%@  ·  %@",SGL(@"Preview"),cellLabel(action)];
    // The test surface never calls SGGesturePerform or any player action.
    return action;
}

- (UIMenu *)menuFor:(NSInteger)cell current:(SGGestureAction)current {
    NSMutableArray<UIAction *> *actions = [NSMutableArray array];
    __weak SGZoneGridView *weakSelf = self;
    [SGGestureActionNames() enumerateObjectsUsingBlock:^(NSString *name, NSUInteger index, BOOL *stop) {
        UIAction *action = [UIAction actionWithTitle:SGL(name) image:nil identifier:nil handler:^(UIAction *picked) {
            SGSetGestureZone(cell, (SGGestureAction)index);
            [weakSelf reload];
        }];
        action.state = (SGGestureAction)index == current ? UIMenuElementStateOn : UIMenuElementStateOff;
        [actions addObject:action];
    }];
    return [UIMenu menuWithTitle:SGL(@"Double tap here") children:actions];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat height = self.bounds.size.height - 68;
    CGFloat width = height * kPreviewRatio;
    CGFloat margin=MAX(12,self.layoutMargins.left);
    _mode.frame=CGRectMake(margin,0,self.bounds.size.width-2*margin,32);
    _status.frame=CGRectMake(margin,height+40,self.bounds.size.width-2*margin,24);
    UIEdgeInsets sides = SGPageColumnSides(self);
    _frame.frame = CGRectMake((self.bounds.size.width + sides.left - sides.right - width) / 2, 36, width, height);

    NSInteger columns, rows;
    SGGestureGrid(&columns, &rows);
    CGFloat cellWidth = width / columns, cellHeight = height / rows;
    // The drawing of the screen has a fixed size, so its words are as large as the longest one fits its cell.
    UIFont *font = SGCappedFont(SGSubtitleFont(), 15);
    __block CGFloat longest = 1;
    for (UILabel *label in _labels) {
        [label.text enumerateSubstringsInRange:NSMakeRange(0, label.text.length) options:NSStringEnumerationByWords
                                    usingBlock:^(NSString *word, __unused NSRange range, __unused NSRange enclosing, __unused BOOL *stop) {
            longest = MAX(longest, [word sizeWithAttributes:@{NSFontAttributeName: font}].width);
        }];
    }
    font = SGCappedFont(font, MAX(9, font.pointSize * (cellWidth - 2) / longest));
    [_labels enumerateObjectsUsingBlock:^(UILabel *label, NSUInteger index, BOOL *stop) {
        NSInteger column = (NSInteger)index % columns, row = (NSInteger)index / columns;
        label.font = font;
        label.frame = CGRectMake(column * cellWidth, row * cellHeight, cellWidth, cellHeight);
        self->_buttons[index].frame = label.frame;
    }];
}

@end

#pragma mark - the page

@interface SGGesturesPage : SGModPage
@property (nonatomic, strong) SGZoneGridView *grid;
@end

@implementation SGGesturesPage

- (void)viewDidLoad {
    [super viewDidLoad];
    self.grid = [[SGZoneGridView alloc] initWithFrame:CGRectZero];
    [self leadWithPreview:self.grid below:nil];
    [self showOn:SGFlag(SGKeyGestures, NO)];
}

- (CGFloat)layOutHeaderForWidth:(CGFloat)width {
    self.grid.frame = CGRectMake(0, 12, width, kPreviewHeight);
    return CGRectGetMaxY(self.grid.frame);
}

// The grid scrolls away with the rows.
- (BOOL)previewStays { return NO; }

// The grid waits on the switch as the rows under it do.
- (void)showOn:(BOOL)on {
    [self.grid setEditingEnabled:on];
}

@end

UIViewController *SGGesturesSettingsPage(void) {
    __block __weak SGGesturesPage *weakPage;
    SGModRow *on = SGOptionRow(@"Double tap the player", @"Tap a cell to set it", SGKeyGestures);
    on.changed = ^(BOOL value) { [weakPage showOn:value]; };

    SGModRow *split = SGMenuRow(@"Split", SGGestureSplitNames(), ^NSString *{ return SGGestureSplitNames()[(NSUInteger)SGGestureSplit()]; }, ^(NSInteger index) {
        SGSetInt(SGKeyGestureSplit, index);
        [weakPage.grid reload];
    });
    NSMutableArray<NSString *> *steps = [NSMutableArray array];
    for (NSNumber *seconds in SGGestureStepChoices()) [steps addObject:[NSString stringWithFormat:SGL(@"%@ seconds"), seconds]];
    SGModRow *step = SGMenuRow(@"Seek step", steps, ^NSString *{ return steps[(NSUInteger)SGGestureStepChoice()]; }, ^(NSInteger index) {
        SGSetInt(SGKeyGestureStep, index);
        [weakPage.grid reload];
    });
    SGModRow *reset = SGEraseRow(@"Reset gestures", nil, ^{
        SGAskToErase(SGL(@"Reset Gestures?"), SGL(@"Every zone goes back to its first gesture."), SGL(@"Reset"), ^{
            SGResetGestureZones();
            [weakPage.grid reload];
        });
    });
    for (SGModRow *row in @[split, step, reset]) row.waitsOn = SGKeyGestures;

    SGGesturesPage *page = [[SGGesturesPage alloc] initWithTitle:@"Double tap the player" intro:nil sections:@[
        SGNotedSection(nil, @[on, split, step], @"Spotify's own buttons keep their taps."),
        SGSection(nil, @[reset]),
    ] footer:nil];
    weakPage = page;
    return page;
}
