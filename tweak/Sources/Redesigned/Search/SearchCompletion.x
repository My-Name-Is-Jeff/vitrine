// Search redesign: the page typed into. Spotify lists up to five suggestions there, a row each, over the results. Here the
// first that goes on from the text typed completes it in the field, in gray after the caret, with an arrow that takes it;
// the others are one row of pills, so the results start a finger's width under the field. Off with the switch (read at
// launch).
//
// Tree (9.1.78, recorded 2026-12-21): a suggestion's row is an Element_List.CollectionViewCell {402, 42} holding a
// SwipeView id=Components.UI.AutocompleteRowSearch whose accessibility label is the suggestion. The field's text view
// (id=SearchBarSearch.TextField) and its clear button (id=SearchBarSearch.ClearButton) are in one plain UIView.
//
// The rows stay in the list, the first as tall as the pills and holding them, the others with no height, their content
// hidden: a pill's tap is its row's (SGRActivate), so Spotify's search, history and logging of it are its own. The arrow
// types the rest of the suggestion with -insertText:, which reaches Spotify as typing does.
//
// Work happens when a suggestion's cell is measured or placed, and when the field's text changes.
// Threading: main thread only.
#import "Core/SGCore.h"
#import "Core/SGLanguage.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Settings/SGModPage.h"
#import "Search.h"

static const CGFloat kPillHeight = 34, kPillsHeight = 50;
static const CGFloat kArrowSide = 24, kArrowGap = 8;
static const CGFloat kLeastRoom = 24;   // a completion with less room than this is not shown

static char kNaturalKey, kPillsKey, kGhostKey;
static __weak UICollectionView *sg_list;
static __weak UITextView *sg_field;
static NSArray<NSString *> *sg_suggestions;
static BOOL sg_queued;

static void refreshSoon(void);

#pragma mark - the completion in the field

@interface SGRSearchGhost : NSObject
@property (nonatomic, strong) UILabel *label;
@property (nonatomic, strong) UIButton *arrow;
@property (nonatomic, copy) NSString *typed, *rest;
@end
@implementation SGRSearchGhost
@end

// The first suggestion that goes on from `typed`, whatever its case; nil when none does.
static NSString *completionOf(NSString *typed) {
    if (!typed.length) return nil;
    for (NSString *suggestion in sg_suggestions) {
        if (suggestion.length > typed.length &&
            [suggestion rangeOfString:typed options:NSCaseInsensitiveSearch | NSAnchoredSearch].length == typed.length) return suggestion;
    }
    return nil;
}

static BOOL accept(UITextView *field) {
    NSString *rest = ((SGRSearchGhost *)objc_getAssociatedObject(field, &kGhostKey)).rest;
    if (rest.length) [field insertText:rest];
    return rest.length > 0;
}

static SGRSearchGhost *ghostOf(UITextView *field) {
    SGRSearchGhost *ghost = objc_getAssociatedObject(field, &kGhostKey);
    if (ghost) return ghost;
    ghost = [SGRSearchGhost new];
    ghost.label = [UILabel new];
    ghost.label.textColor = SGRTertiary();
    ghost.label.isAccessibilityElement = NO;
    UIButtonConfiguration *look = UIButtonConfiguration.filledButtonConfiguration;
    look.image = [UIImage systemImageNamed:@"arrow.right"];
    look.preferredSymbolConfigurationForImage = [UIImageSymbolConfiguration configurationWithPointSize:9 weight:UIImageSymbolWeightSemibold];
    look.baseBackgroundColor = SGRSolidGlassFill();
    look.baseForegroundColor = SGRPrimary();
    look.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    look.contentInsets = NSDirectionalEdgeInsetsZero;
    __weak UITextView *weakField = field;
    ghost.arrow = [UIButton buttonWithConfiguration:look primaryAction:[UIAction actionWithHandler:^(UIAction *action) { accept(weakField); }]];
    objc_setAssociatedObject(field, &kGhostKey, ghost, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return ghost;
}

static void placeGhost(UITextView *field) {
    if (!field) return;
    NSString *typed = field.text ?: @"";
    // shortcut: left to right only, upgrade when a right-to-left user asks for it.
    BOOL shown = field.isFirstResponder && !field.markedTextRange &&
        field.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionLeftToRight;
    NSString *whole = shown ? completionOf(typed) : nil;
    SGRSearchGhost *ghost = objc_getAssociatedObject(field, &kGhostKey);
    if (!whole) {
        if (!ghost.rest) return;
        ghost.label.hidden = ghost.arrow.hidden = YES;
        ghost.rest = nil;
        field.accessibilityCustomActions = nil;
        return;
    }
    ghost = ghostOf(field);
    NSString *rest = [whole substringFromIndex:typed.length];
    UIView *host = field.superview;
    if (ghost.label.superview != host) {
        [host addSubview:ghost.label];
        [host addSubview:ghost.arrow];
    }
    if (![rest isEqualToString:ghost.rest]) {
        ghost.rest = rest;
        ghost.label.text = rest;
        // Spotify's field hides what is in it from VoiceOver, the arrow too: there the field itself has the action.
        __weak UITextView *weakField = field;
        field.accessibilityCustomActions = @[[[UIAccessibilityCustomAction alloc] initWithName:[NSString stringWithFormat:SGL(@"Complete to %@"), whole]
                                                                                 actionHandler:^BOOL(UIAccessibilityCustomAction *action) { return accept(weakField); }]];
    }
    if (![ghost.label.font isEqual:field.font]) ghost.label.font = field.font;
    CGRect caret = [field convertRect:[field caretRectForPosition:field.endOfDocument] toView:host];
    CGFloat end = CGRectGetMaxX(field.frame);
    CGFloat room = end - CGRectGetMaxX(caret) - kArrowGap - kArrowSide;
    BOOL fits = room >= kLeastRoom && !CGRectIsInfinite(caret) && !CGRectIsNull(caret);
    ghost.label.hidden = ghost.arrow.hidden = !fits;
    if (!fits) return;
    CGFloat wide = MIN(room, ceil([ghost.label sizeThatFits:CGSizeMake(CGFLOAT_MAX, field.bounds.size.height)].width));
    ghost.label.frame = CGRectMake(CGRectGetMaxX(caret), CGRectGetMinY(field.frame), wide, field.frame.size.height);
    ghost.arrow.frame = CGRectMake(CGRectGetMaxX(ghost.label.frame) + kArrowGap, CGRectGetMidY(field.frame) - kArrowSide / 2, kArrowSide, kArrowSide);
}

#pragma mark - the pills

@interface SGRSearchPills : UIScrollView
@property (nonatomic, copy) NSArray<NSString *> *titles;
@property (nonatomic, copy) NSString *typed;
@end

@implementation SGRSearchPills {
    NSArray<UIButton *> *_pills;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.showsHorizontalScrollIndicator = NO;
    self.alwaysBounceHorizontal = YES;
    self.contentInset = UIEdgeInsetsMake(0, SGRSideMargin, 0, SGRSideMargin);
    self.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    return self;
}

// The part typed is dimmer, as in Spotify's row.
static NSAttributedString *pillTitle(NSString *text, NSString *typed) {
    UIFont *font = SGRFont(UIFontTextStyleSubheadline, UIFontWeightMedium, UIContentSizeCategoryExtraExtraLarge);
    NSMutableAttributedString *title = [[NSMutableAttributedString alloc] initWithString:text attributes:@{NSFontAttributeName: font, NSForegroundColorAttributeName: SGRPrimary()}];
    if (typed.length) {
        NSRange start = [text rangeOfString:typed options:NSCaseInsensitiveSearch | NSAnchoredSearch];
        if (start.location != NSNotFound) [title addAttribute:NSForegroundColorAttributeName value:SGRSecondary() range:start];
    }
    return title;
}

- (void)showTitles:(NSArray<NSString *> *)titles typed:(NSString *)typed {
    if ([titles isEqualToArray:_titles] && [typed isEqualToString:_typed]) return;
    BOOL same = [titles isEqualToArray:_titles];
    self.titles = titles;
    self.typed = typed;
    [_pills makeObjectsPerformSelector:@selector(removeFromSuperview)];
    NSMutableArray<UIButton *> *pills = [NSMutableArray array];
    for (NSString *text in titles) {
        UIButtonConfiguration *look = UIButtonConfiguration.filledButtonConfiguration;
        look.attributedTitle = pillTitle(text, typed);
        look.baseBackgroundColor = SGRSolidGlassFill();
        look.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
        look.contentInsets = NSDirectionalEdgeInsetsMake(0, 16, 0, 16);
        look.titleLineBreakMode = NSLineBreakByTruncatingTail;
        UIButton *pill = [UIButton buttonWithConfiguration:look primaryAction:[UIAction actionWithHandler:^(UIAction *action) {
            for (UICollectionViewCell *cell in sg_list.visibleCells) {
                if (!SGRSearchIsSuggestionRow(cell)) continue;
                UIView *row = SGFirstView(cell.contentView, ^BOOL(UIView *v) { return [v.accessibilityLabel isEqualToString:text]; });
                if (!row) continue;
                SGRActivate(row);
                return;
            }
        }]];
        [self addSubview:pill];
        [pills addObject:pill];
    }
    _pills = pills;
    if (!same) self.contentOffset = CGPointMake(-self.contentInset.left, 0);
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat x = 0, y = round((self.bounds.size.height - kPillHeight) / 2);
    BOOL rightToLeft = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    for (UIButton *pill in rightToLeft ? _pills.reverseObjectEnumerator.allObjects : _pills) {
        CGFloat wide = MIN(ceil([pill sizeThatFits:CGSizeMake(CGFLOAT_MAX, kPillHeight)].width), self.bounds.size.width - 2 * SGRSideMargin);
        CGRect frame = CGRectMake(x, y, wide, kPillHeight);
        if (!CGRectEqualToRect(pill.frame, frame)) pill.frame = frame;
        x += wide + SGRGrid;
    }
    CGSize size = CGSizeMake(MAX(0, x - SGRGrid), self.bounds.size.height);
    if (!CGSizeEqualToSize(self.contentSize, size)) self.contentSize = size;
}

@end

#pragma mark - the suggestions' rows

static void fold(UICollectionViewCell *cell) {
    UIView *content = cell.contentView;
    CGFloat natural = [objc_getAssociatedObject(cell, &kNaturalKey) doubleValue];
    if (content.autoresizingMask & UIViewAutoresizingFlexibleHeight) content.autoresizingMask &= ~UIViewAutoresizingFlexibleHeight;
    CGRect frame = CGRectMake(0, 0, cell.bounds.size.width, natural);
    if (!CGRectEqualToRect(content.frame, frame)) content.frame = frame;
    if (!content.hidden) content.hidden = YES;
    if (!cell.clipsToBounds) cell.clipsToBounds = YES;
    UIView *pills = objc_getAssociatedObject(cell, &kPillsKey);
    if (pills && !CGRectEqualToRect(pills.frame, cell.bounds)) pills.frame = cell.bounds;
}

static void unfold(UICollectionViewCell *cell) {
    if (!objc_getAssociatedObject(cell, &kNaturalKey)) return;
    objc_setAssociatedObject(cell, &kNaturalKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [objc_getAssociatedObject(cell, &kPillsKey) removeFromSuperview];
    objc_setAssociatedObject(cell, &kPillsKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    UIView *content = cell.contentView;
    content.autoresizingMask |= UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    content.frame = cell.bounds;
    content.hidden = NO;
    cell.clipsToBounds = NO;
}

static NSString *suggestionIn(UICollectionViewCell *cell) {
    return SGFirstView(cell.contentView, ^BOOL(UIView *v) {
        return [v.accessibilityIdentifier isEqualToString:@"Components.UI.AutocompleteRowSearch"];
    }).accessibilityLabel;
}

// The suggestions on the page, in order; the field's completion and the pills after them.
static void refresh(void) {
    UICollectionView *list = sg_list;
    NSMutableDictionary<NSNumber *, NSString *> *found = [NSMutableDictionary dictionary];
    UICollectionViewCell *first = nil;
    for (UICollectionViewCell *cell in list.window ? list.visibleCells : @[]) {
        if (!SGRSearchIsSuggestionRow(cell)) continue;
        NSIndexPath *path = [list indexPathForCell:cell];
        NSString *text = suggestionIn(cell);
        if (!path || !text.length) continue;
        found[@(path.item)] = text;
        if (path.item == 0) first = cell;
    }
    // Scrolled off, the rows say nothing: the last ones hold.
    if (found.count || !list.window || [list numberOfSections] == 0) {
        NSMutableArray<NSString *> *texts = [NSMutableArray array];
        for (NSNumber *item in [found.allKeys sortedArrayUsingSelector:@selector(compare:)]) [texts addObject:found[item]];
        sg_suggestions = texts;
    }
    UITextView *field = sg_field;
    placeGhost(field);
    if (!first) return;
    NSString *typed = field.text ?: @"";
    SGRSearchGhost *ghost = objc_getAssociatedObject(field, &kGhostKey);
    NSMutableArray<NSString *> *rest = [sg_suggestions mutableCopy];
    if (ghost.rest && !ghost.label.hidden) [rest removeObject:completionOf(typed)];
    SGRSearchPills *pills = objc_getAssociatedObject(first, &kPillsKey);
    if (!pills) {
        pills = [[SGRSearchPills alloc] initWithFrame:first.bounds];
        objc_setAssociatedObject(first, &kPillsKey, pills, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [first addSubview:pills];
    }
    [pills showTitles:rest typed:typed];
}

static void refreshSoon(void) {
    if (sg_queued) return;
    sg_queued = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        sg_queued = NO;
        refresh();
    });
}

// Spotify clearing the field or putting a search back in it, which no notification tells of.
%hook UITextView
- (void)setText:(NSString *)text {
    %orig;
    if (self == sg_field) placeGhost(self);
}
%end

%hook SGRSearchSuggestionCell
- (UICollectionViewLayoutAttributes *)preferredLayoutAttributesFittingAttributes:(UICollectionViewLayoutAttributes *)attributes {
    UICollectionViewCell *cell = (UICollectionViewCell *)self;
    if (!SGRSearchIsSuggestionRow(cell) || !SGRSearchIsTypedList(cell.superview)) return %orig;
    UICollectionViewLayoutAttributes *result = %orig;
    sg_list = (UICollectionView *)cell.superview;
    objc_setAssociatedObject(cell, &kNaturalKey, @(MAX(1, result.size.height)), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    result.size = CGSizeMake(result.size.width, attributes.indexPath.item == 0 ? kPillsHeight : 0);
    refreshSoon();
    return result;
}

// A suggestion a new query kept can move to or from the first row, which is the one with a height.
- (void)applyLayoutAttributes:(UICollectionViewLayoutAttributes *)attributes {
    %orig;
    UICollectionViewCell *cell = (UICollectionViewCell *)self;
    if (!SGRSearchIsSuggestionRow(cell) || !objc_getAssociatedObject(cell, &kNaturalKey)) return;
    BOOL first = attributes.indexPath.item == 0;
    if (first != (attributes.frame.size.height > 1)) [cell invalidateIntrinsicContentSize];
    if (!first) {
        [objc_getAssociatedObject(cell, &kPillsKey) removeFromSuperview];
        objc_setAssociatedObject(cell, &kPillsKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    refreshSoon();
}

- (void)layoutSubviews {
    %orig;
    if (objc_getAssociatedObject(self, &kNaturalKey)) fold((UICollectionViewCell *)self);
}

- (void)prepareForReuse {
    %orig;
    unfold((UICollectionViewCell *)self);
}
%end

SGModRow *SGRSearchCompletionRow(void) {
    return SGSwitchRow(@"Search completion", @"The likeliest search completes what you type, the others are a row of pills", SGRKeySearchCompletion);
}

%ctor {
    if (!SGRedesignedUI()) return;
    if (!SGEnabled(SGRKeySearchCompletion)) return;
    Class cell = SGRSwiftClass(@"Element_List", @"CollectionViewCell");
    if (!cell) {
        SGLog(@"class Element_List CollectionViewCell not found, search suggestions stay rows");
        return;
    }
    %init(SGRSearchSuggestionCell = cell);
    // The field is one of Spotify's own text views: known by its identifier when it starts to be typed into.
    for (NSNotificationName name in @[UITextViewTextDidBeginEditingNotification, UITextViewTextDidChangeNotification, UITextViewTextDidEndEditingNotification]) {
        [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *note) {
            UITextView *field = note.object;
            if (![field.accessibilityIdentifier isEqualToString:@"SearchBarSearch.TextField"]) return;
            sg_field = field;
            placeGhost(field);
            refreshSoon();
        }];
    }
}
