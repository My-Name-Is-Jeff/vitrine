// A look on Home and Library (AppLook.h): its backdrop at the back of the page, the black the list, the rows and the sort
// bar paint over it kept clear, a finish over the covers, and dark text where the look is light.
#import "Core/SGCore.h"
#import "Core/SGUIMode.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRPass.h"
#import "AppLook.h"
#import "LookKit.h"
#import "SkinView.h"

#pragma mark - the backdrop

static void inkLabel(UILabel *label);
static void dressCard(UIView *button);

@interface SGRLookBackdrop : UIView
@property (nonatomic, readonly) UIImageView *picture;
@property (nonatomic) CGFloat travel;
@end

@implementation SGRLookBackdrop
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.userInteractionEnabled = NO;
    self.accessibilityElementsHidden = YES;
    self.clipsToBounds = YES;
    self.backgroundColor = SGRLookNow().ground;
    _picture = [UIImageView new];
    [self addSubview:_picture];
    return self;
}

// The page goes down with its first scrolling, slower and slower, until the picture's foot is reached.
- (void)follow:(CGFloat)scrolled {
    CGFloat t = MAX(0, scrolled) / MAX(1, _travel);
    CGFloat moved = t < 0.7 ? t : MIN(1, 0.7 + 0.3 * (1 - exp(-(t - 0.7) / 0.3)));
    if (UIAccessibilityIsReduceMotionEnabled()) moved = 0;
    CGPoint origin = CGPointMake(0, -round(moved * _travel * 2) / 2);
    if (!CGPointEqualToPoint(_picture.frame.origin, origin)) _picture.frame = (CGRect){origin, _picture.bounds.size};
}
@end

// The pages that have a backdrop, weakly: what is painted inside them is looked at.
static NSHashTable<UIView *> *sg_pages;
static char kBackdropKey, kPictureKey, kFollowKey;

static SGRLookBackdrop *backdropIn(UIView *page, NSUInteger index, BOOL home) {
    CGSize size = page.bounds.size;
    if (size.width < 100 || size.height < 100) return nil;
    SGRLookBackdrop *backdrop = objc_getAssociatedObject(page, &kBackdropKey);
    if (!backdrop) {
        backdrop = [SGRLookBackdrop new];
        objc_setAssociatedObject(page, &kBackdropKey, backdrop, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [sg_pages addObject:page];
    }
    if (backdrop.superview != page || [page.subviews indexOfObjectIdenticalTo:backdrop] != index) [page insertSubview:backdrop atIndex:index];
    if (CGSizeEqualToSize(backdrop.bounds.size, size)) return backdrop;
    // What the page held before it was one of ours.
    SGForEachView(page, ^(UIView *view) {
        if ([view isKindOfClass:UILabel.class]) inkLabel((UILabel *)view);
        else if ([view.accessibilityIdentifier isEqualToString:@"Components.UI.HomeCard"]) dressCard(view);
    });
    backdrop.frame = page.bounds;
    SGRLook *look = SGRLookNow();
    backdrop.travel = home && look.travel ? look.travel(size) : 0;
    backdrop.picture.frame = CGRectMake(0, 0, size.width, size.height + backdrop.travel);
    SGRSkinDraw(backdrop, &kPictureKey, [NSString stringWithFormat:@"look %ld %d %.0f %.0f", (long)look.kind, home, size.width, size.height],
                ^UIImage *{ return look.backdrop(size, home); },
                ^(UIImage *image) {
        backdrop.picture.image = image;
        backdrop.picture.alpha = 0;
        SGRAnimate(SGRMotionFade, ^{ backdrop.picture.alpha = 1; }, nil);
    });
    return backdrop;
}

#pragma mark - the black over it

static UIView *pageAround(UIView *view) {
    for (UIView *up = view; up; up = up.superview) if ([sg_pages containsObject:up]) return up;
    return nil;
}

// The base surface under `view`, as wide as the page's rows, taken off; a cover's or a tile's own black is narrower.
static void clearPaint(UIView *view, CGFloat width, NSUInteger depth) {
    if (depth > 8 || view.bounds.size.width < width) return;
    if (SGIsBaseSurface(view.layer.backgroundColor)) view.backgroundColor = nil;
    for (UIView *sub in view.subviews) clearPaint(sub, width, depth + 1);
}

#pragma mark - text

typedef NS_ENUM(NSInteger, SGRTextPlace) { SGRTextElsewhere, SGRTextInk, SGRTextShelf };

static SGRTextPlace placeOf(UILabel *label) {
    UIView *host = label.superview;
    if (!host) return SGRTextElsewhere;
    // The redesign's own title and tile labels stand right in these (HomeHeader.x, HomeTiles.m).
    if (SGClassEndsWith(host.class, @"HomeHeaderView") || [host.accessibilityIdentifier isEqualToString:@"Shortcut.Card.Home"]) return SGRTextInk;
    UIView *page = pageAround(host);
    if (!page) return SGRTextElsewhere;
    return SGClassEndsWith(page.class, @"YourLibraryView") ? SGRTextInk : SGRTextShelf;
}

// White and Spotify's grays in the look's own; nil for any other color.
static UIColor *inked(UIColor *color, SGRTextPlace place) {
    CGFloat r = 0, g = 0, b = 0, a = 0;
    if (!color || ![color getRed:&r green:&g blue:&b alpha:&a] || MAX(r, MAX(g, b)) - MIN(r, MIN(g, b)) > 0.03 || r < 0.4) return nil;
    SGRLook *look = SGRLookNow();
    if (r * a > 0.88) return place == SGRTextInk ? look.ink : nil;
    return place == SGRTextInk ? look.dimInk : look.shelfDim;
}

static NSAttributedString *inkedText(NSAttributedString *text, SGRTextPlace place) {
    __block NSMutableAttributedString *changed = nil;
    [text enumerateAttribute:NSForegroundColorAttributeName inRange:NSMakeRange(0, text.length) options:0 usingBlock:^(UIColor *color, NSRange range, BOOL *stop) {
        UIColor *ink = inked(color, place);
        if (!ink) return;
        if (!changed) changed = [text mutableCopy];
        [changed addAttribute:NSForegroundColorAttributeName value:ink range:range];
    }];
    return changed;
}

static void inkLabel(UILabel *label) {
    SGRTextPlace place = placeOf(label);
    if (place == SGRTextElsewhere) return;
    UIColor *ink = inked(label.textColor, place);
    NSAttributedString *text = inkedText(label.attributedText, place);
    if (ink) label.textColor = ink;
    if (text) label.attributedText = text;
}

#pragma mark - glyphs

static char kPlateKey;
static const CGFloat kPlateAlpha = 0.82;

// In the chip's own glass, which Spotify hides while the chip is picked.
static void lightenChip(UIView *glass) {
    UIImageView *plate = objc_getAssociatedObject(glass, &kPlateKey);
    if (!plate) {
        plate = [UIImageView new];
        objc_setAssociatedObject(glass, &kPlateKey, plate, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    UIView *content = [glass isKindOfClass:UIVisualEffectView.class] ? ((UIVisualEffectView *)glass).contentView : glass;
    if (plate.superview != content) [content addSubview:plate];
    plate.frame = content.bounds;
    plate.image = SGRLookPlate(glass.bounds.size, glass.bounds.size.height / 2);
    // The cross that takes the filter off again.
    for (UIView *view in glass.superview.subviews) if (SGClassIs(view.class, @"SPTEncoreIconView")) SGRLookInkGlyph(view, SGRLookNow().ink);
}

// The pill in a page's header: a light plate under its glyphs, and those dark. The avatar keeps its colors.
static void lightenHeader(UIView *header) {
    SGRLook *look = SGRLookNow();
    if (!look.light || !header) return;
    SGForEachView(header, ^(UIView *view) {
        if ([view isKindOfClass:UIVisualEffectView.class] && fabs(view.bounds.size.height - 44) < 1 && view.bounds.size.width > 44) {
            UIView *content = ((UIVisualEffectView *)view).contentView;
            UIImageView *plate = objc_getAssociatedObject(view, &kPlateKey);
            if (!plate) {
                plate = [UIImageView new];
                plate.alpha = ((UIVisualEffectView *)view).effect ? kPlateAlpha : 0;
                objc_setAssociatedObject(view, &kPlateKey, plate, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            if (content.subviews.firstObject != plate) [content insertSubview:plate atIndex:0];
            plate.frame = content.bounds;
            plate.image = SGRLookPlate(view.bounds.size, 22);
        } else if ([view.accessibilityIdentifier hasPrefix:@"YourLibraryHeader."] && ![view.accessibilityIdentifier containsString:@"title"]) {
            SGRLookInkGlyph(view, look.ink);
        } else if (SGClassEndsWith(view.class, @"ChipGlassView")) {
            lightenChip(view);
        } else if (SGClassIs(view.class, @"SGRHomeFilterButton")) {
            SGRLookInkGlyph(view, look.ink);
        }
    });
}

#pragma mark - covers

// Lies over a cover and follows its size, which Spotify gives it after the pass that finds it.
@interface SGRLookOver : UIImageView
@property (nonatomic) CGFloat radius;   // below 0: its holder's
@end

@implementation SGRLookOver
- (void)layoutSubviews {
    [super layoutSubviews];
    CGSize size = self.bounds.size;
    CGFloat radius = _radius < 0 ? self.superview.layer.cornerRadius : _radius;
    UIImage *image = size.width < 30 ? nil : SGRLookOverCover(size, MIN(radius, size.width / 2));
    if (self.image != image) self.image = image;
}
@end

static char kOverKey;

static void finishCover(UIView *holder, CGFloat radius) {
    if (!SGRLookNow().overCover) return;
    SGRLookOver *over = objc_getAssociatedObject(holder, &kOverKey);
    if (!over) {
        over = [[SGRLookOver alloc] initWithFrame:holder.bounds];
        over.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        over.radius = radius;
        objc_setAssociatedObject(holder, &kOverKey, over, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (holder.subviews.lastObject != over) [holder addSubview:over];
    // Its own gray stands in black corners under the picture's round ones.
    if (radius > 0 && holder.layer.cornerRadius != radius) holder.layer.cornerRadius = radius;
    if (!CGRectEqualToRect(over.frame, holder.bounds)) over.frame = holder.bounds;
    [over setNeedsLayout];
}

#pragma mark - Home

static char kFeedKey, kCardCoverKey;

static void dressHome(UIView *page) {
    if (![page.accessibilityIdentifier hasPrefix:@"HomePageView"]) return;
    // Over the redesign's own color (HomeHeader.x), under the feed.
    NSUInteger index = SGClassIs(page.subviews.firstObject.class, @"SGRHomeTintView") ? 1 : 0;
    SGRLookBackdrop *backdrop = backdropIn(page, index, YES);
    UICollectionView *feed = SGRPageListIn(page, &kFeedKey);
    if (!backdrop || !feed) return;
    if (feed.backgroundColor) feed.backgroundColor = nil;
    __weak SGRLookBackdrop *weakBackdrop = backdrop;
    void (^follow)(UIScrollView *) = ^(UIScrollView *scroll) { [weakBackdrop follow:scroll.contentOffset.y + scroll.adjustedContentInset.top]; };
    SGRFollowOffset(feed, &kFollowKey, follow);
    follow(feed);
}

static void dressCard(UIView *button) {
    if (!pageAround(button)) return;
    if (SGIsBaseSurface(button.layer.backgroundColor)) button.backgroundColor = nil;
    if (![button.accessibilityIdentifier isEqualToString:@"Components.UI.HomeCard"]) return;
    UIView *holder = SGRFindByIdentifier(button, @"Encore.ImageView", &kCardCoverKey);
    if (!holder) return;
    // Top picks (HomeTopPicks.x) rounds the card itself and draws a cover of its own over this one.
    if (button.layer.cornerRadius > 0) {
        [(UIView *)objc_getAssociatedObject(holder, &kOverKey) removeFromSuperview];
        return;
    }
    finishCover(holder, SGRRadiusCover);
}

#pragma mark - Library

static char kThumbKey, kGridKey;

static void dressLibraryCell(UIView *cell) {
    // The row takes its size in a pass after its cell's, and what is not a row's width yet is not told apart.
    for (UIView *sub in cell.subviews) [sub layoutIfNeeded];
    clearPaint(cell, cell.bounds.size.width * 0.9, 0);
    UIView *thumb = SGRFindByIdentifier(cell, @"Artwork.Row.Library", &kThumbKey) ?: SGRFindByIdentifier(cell, @"Components.UI.CardLibrary.Artwork", &kGridKey);
    if (!thumb) return;
    finishCover(thumb, -1);
}

%group Look

%hook _TtC16Home_EvoPageImpl33EvoLoadableResourceViewController
- (void)viewDidLayoutSubviews {
    %orig;
    dressHome(((UIViewController *)self).view);
}
%end

%hook _TtC19LegacyUI_ECMCoreKit31InteractableLayoutBackingButton
- (void)layoutSubviews {
    %orig;
    dressCard((UIView *)self);
}
%end

%hook _TtC28YourLibrary_YourLibraryXImpl15YourLibraryView
- (void)layoutSubviews {
    %orig;
    UIView *page = (UIView *)self;
    if (!backdropIn(page, 0, NO)) return;
    for (UIView *sub in page.subviews) {
        clearPaint(sub, page.bounds.size.width * 0.9, 5);
        if (SGClassEndsWith(sub.class, @"HeaderView")) lightenHeader(sub);
    }
}
%end

%hook _TtC21YourLibrary_CommonKit47YourLibrarySwipeableCollectionViewCellContainer
- (void)layoutSubviews {
    %orig;
    dressLibraryCell((UIView *)self);
}
%end

// Home's header takes its glass away as it scrolls off (SGRShowGlass): the plate goes with it.
%hook UIVisualEffectView
- (void)setEffect:(UIVisualEffect *)effect {
    %orig;
    UIView *plate = objc_getAssociatedObject(self, &kPlateKey);
    if (plate) plate.alpha = effect ? kPlateAlpha : 0;
}
%end

%hook _TtCO22Reprise_LiquidGlassKit11LiquidGlass13ChipGlassView
- (void)layoutSubviews {
    %orig;
    if (SGRLookNow().light && pageAround((UIView *)self)) lightenChip((UIView *)self);
}
%end

// Library's sort bar.
%hook _TtC21YourLibrary_CommonKit62YourLibraryCollectionReusableViewSupplementaryElementContainer
- (void)layoutSubviews {
    %orig;
    if (!SGRLookNow().light) return;
    static char kArrowsKey, kGridKey;
    SGRLookInkGlyph(SGRFindByIdentifier((UIView *)self, @"Components.UI.SortArrowsIcon", &kArrowsKey), SGRLookNow().ink);
    SGRLookInkGlyph(SGRFindByIdentifier((UIView *)self, @"YourLibraryContent.gridToggle", &kGridKey), SGRLookNow().ink);
}
%end

%hook _TtC19Home_FunkisPageImpl20FunkisViewController
- (void)viewDidLayoutSubviews {
    %orig;
    static char kHeaderKey;
    lightenHeader(SGFindRemembered(((UIViewController *)self).view, &kHeaderKey, ^BOOL(UIView *v) { return SGClassEndsWith(v.class, @"HomeHeaderView"); }));
}
%end

%hook UILabel
- (void)setTextColor:(UIColor *)color {
    SGRTextPlace place = placeOf(self);
    %orig(place ? inked(color, place) ?: color : color);
}
- (void)setAttributedText:(NSAttributedString *)text {
    SGRTextPlace place = text ? placeOf(self) : SGRTextElsewhere;
    %orig(place ? inkedText(text, place) ?: text : text);
}
- (void)didMoveToWindow {
    %orig;
    if (self.window) inkLabel(self);
}
%end

// Rows, the sort bar and the list paint their black again as they are pressed, let go and reused.
%hook CALayer
- (void)setBackgroundColor:(CGColorRef)color {
    if (color && NSThread.isMainThread && SGIsBaseSurface(color)) {
        UIView *view = (UIView *)self.delegate;
        if ([view isKindOfClass:UIView.class] && view.layer == self) {
            // Library's grid gives each card a black of its own.
            BOOL card = [view isKindOfClass:%c(_TtC19LegacyUI_ECMCoreKit31InteractableLayoutBackingButton)];
            UIView *page = card || view.bounds.size.width > 280 ? pageAround(view) : nil;
            if (page && view != page && (card || view.bounds.size.width > page.bounds.size.width * 0.9)) color = NULL;
        }
    }
    %orig(color);
}
%end

%end

%ctor {
    if (!SGRedesignedUI() || !SGRLookNow()) return;
    sg_pages = [NSHashTable weakObjectsHashTable];
    %init(Look);
}
