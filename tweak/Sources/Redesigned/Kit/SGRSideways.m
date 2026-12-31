#import "Core/SGCore.h"
#import "SGRSideways.h"
#import "SGRWide.h"
#import "SGRHeaderInfo.h"
#import "SGRTokens.h"
#import "SGRRestyle.h"
#import <objc/runtime.h>

// No phone is this wide upright (440pt at most), and none is narrower on its side (667pt at least).
static const CGFloat kSidewaysWidth = 500;
// The cover, level with the back button, and what is left under it before the first song: with 20pt, a playlist's bar
// began to show its title before the page was scrolled (from a header of 247pt down, 9.2.10, 2026-12-22).
static const CGFloat kCover = 200, kCoverBelow = 24, kCoverGap = 28;
// How far in the text of Spotify's column of songs is (9.2.10, 2026-12-22).
static const CGFloat kColumnInset = 16;
const CGFloat SGRSidewaysCornerTop = 24;
// More than any bar or island takes off a side: Spotify's player, open over a page of an iPhone Duo.
static const CGFloat kPlayerLeast = 200;
static const CGFloat kUnderPlayer = 48;

BOOL SGRAppTurns(void) {
    static BOOL on;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ on = SGHidden(SGRKeyAppLandscape) && UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPhone; });
    return on;
}

BOOL SGRSidewaysWidth(CGFloat width) {
    return SGRAppTurns() && width > kSidewaysWidth;
}

BOOL SGRWideBothWays(CGSize size) {
    return MIN(size.width, size.height) > kSidewaysWidth;
}

BOOL SGRSideways(UIView *view) {
    // An open iPhone Duo is laid out as an iPad is.
    if (SGRWideBothWays(view.window.bounds.size)) return NO;
    return SGRSidewaysWidth(view.bounds.size.width);
}

UIEdgeInsets SGRSideInsets(UIView *view) {
    // The window's: a page that turned under the player has its own only after its last pass.
    UIEdgeInsets safe = view.window.safeAreaInsets;
    // Except beside a player that lies over the page, which only the page is told of.
    if (UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPhone && SGRWideBothWays(view.window.bounds.size)) {
        UIEdgeInsets own = view.safeAreaInsets;
        if (own.left > safe.left + kPlayerLeast) safe.left = own.left;
        if (own.right > safe.right + kPlayerLeast) safe.right = own.right;
    }
    if (!SGRSideways(view) && fabs(safe.left - safe.right) < 1) return UIEdgeInsetsZero;
    return UIEdgeInsetsMake(0, safe.left, 0, safe.right);
}

CGFloat SGRContentStart(UIView *header) {
    UIEdgeInsets sides = SGRSideInsets(header), own = header.safeAreaInsets;
    return SGRSideMargin + (SGRRightToLeft(header) ? MAX(sides.right, own.right) : MAX(sides.left, own.left));
}

CGRect SGRCoverAcross(UIView *host) {
    CGFloat width = host.bounds.size.width;
    UIEdgeInsets side = SGRSideInsets(host);
    if (MAX(side.left, side.right) < kPlayerLeast) return CGRectMake(0, 0, width, 0);
    CGFloat middle = (side.left + width - side.right) / 2;
    // The player's corners are round, so the cover goes on under them where its far side has no bar to go under.
    CGFloat half = MAX(MIN(middle, width - middle), (width - side.left - side.right) / 2 + kUnderPlayer);
    return CGRectMake(middle - half, 0, 2 * half, 0);
}

void SGRFadeUnderPlayer(UIView *cover, UIView *host) {
    static char kFadeKey;
    CAGradientLayer *fade = objc_getAssociatedObject(cover, &kFadeKey);
    UIEdgeInsets side = SGRSideInsets(host);
    if (MAX(side.left, side.right) < kPlayerLeast) {
        if (fade && cover.layer.mask == fade) cover.layer.mask = nil;
        return;
    }
    if (!fade) {
        fade = [CAGradientLayer layer];
        fade.colors = @[(id)UIColor.clearColor.CGColor, (id)UIColor.blackColor.CGColor];
        objc_setAssociatedObject(cover, &kFadeKey, fade, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    CGFloat width = cover.bounds.size.width;
    // Taller than any pull makes the cover, so a scroll has nothing to place.
    CGRect frame = CGRectMake(0, 0, width, 4000);
    if (cover.layer.mask == fade && CGRectEqualToRect(fade.frame, frame)) return;
    BOOL left = side.left > side.right;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    fade.frame = frame;
    fade.startPoint = CGPointMake(left ? 0 : 1, 0);
    fade.endPoint = CGPointMake(left ? kUnderPlayer / width : 1 - kUnderPlayer / width, 0);
    cover.layer.mask = fade;
    [CATransaction commit];
}

void SGRLayOutAgain(UIView *page) {
    __weak UIView *weakPage = page;
    dispatch_async(dispatch_get_main_queue(), ^{ [weakPage setNeedsLayout]; });
}

CGRect SGRHeaderRoom(UIView *header) {
    return SGRSideways(header) ? SGRSidewaysHeaderIn(header).text : UIEdgeInsetsInsetRect(header.bounds, SGRSideInsets(header));
}

CGFloat SGRSidewaysCornerSide(UIView *page) {
    return MAX(16, (page.window ?: page).safeAreaInsets.left - 24);
}

static CGFloat coverSide(void) {
    CGSize screen = UIScreen.mainScreen.bounds.size;
    return round(MIN(kCover, MIN(screen.width, screen.height) / 2));
}

CGFloat SGRSidewaysHeaderHeight(void) {
    return SGRSidewaysCornerTop + coverSide() + kCoverBelow;
}

SGRSidewaysHeader SGRSidewaysHeaderFor(CGFloat width, CGFloat side, UIEdgeInsets safe, BOOL rtl) {
    // Center in the actual usable region, not around the physical screen's midpoint.
    // The safe area can be very asymmetric while the phone rotates (notch/island,
    // a sheet, or a temporarily inset page). Work in logical coordinates, then mirror.
    CGFloat leading = MAX(0, rtl ? safe.right : safe.left);
    CGFloat trailing = MAX(0, rtl ? safe.left : safe.right);
    CGFloat usable = MAX(0, width - leading - trailing);
    CGFloat columnPad = MAX(0, (usable - SGRHeaderColumn) / 2);
    CGFloat corner = MAX(16, leading - 24) + SGRGlassCircleSize + kColumnInset;
    CGFloat start = MIN(width, MAX(leading + columnPad + kColumnInset, corner));
    CGFloat end = MAX(start, width - trailing - columnPad - kColumnInset);
    // Keep at least a modest title region while a narrow intermediate layout
    // passes through during a turn. Ordinary phone landscape keeps full cover size.
    CGFloat gap = MIN(kCoverGap, MAX(0, end - start));
    CGFloat available = MAX(0, end - start - gap);
    side = MIN(side, MAX(0, available - MIN(96, available / 2)));
    CGRect cover = CGRectMake(round(start), SGRSidewaysCornerTop, side, side);
    CGFloat x = CGRectGetMaxX(cover) + gap;
    CGRect text = CGRectMake(x, CGRectGetMinY(cover), MAX(0, end - x), side + SGRHeaderInfoBottom);
    if (rtl) {
        cover.origin.x = width - CGRectGetMaxX(cover);
        text.origin.x = width - CGRectGetMaxX(text);
    }
    return (SGRSidewaysHeader){cover, text};
}
SGRSidewaysHeader SGRSidewaysHeaderIn(UIView *header) {
    UIEdgeInsets safe=(header.window ?: header).safeAreaInsets, own=header.safeAreaInsets;
    safe.left=MAX(safe.left,own.left);safe.right=MAX(safe.right,own.right);
    return SGRSidewaysHeaderFor(header.bounds.size.width, coverSide(), safe,
        header.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft);
}

CGRect SGRSidewaysCoverIn(UIView *header) {
    return SGRSideways(header) ? SGRSidewaysHeaderIn(header).cover : CGRectZero;
}

void SGRForgetSideways(UIView *header, void (^forget)(void)) {
    static char kWasKey;
    if (header.bounds.size.width < 1) return;
    // The text's width and not the header's: before the header has a window, a Duo's side is not known.
    CGFloat width = SGRHeaderRoom(header).size.width;
    // And whether the page has two columns: a window made taller ends those at the same width.
    for (UIView *up = header; up; up = up.superview) if ([SGRWidePane on:up]) width += 10000;
    NSNumber *was = objc_getAssociatedObject(header, &kWasKey), *now = @(width);
    if ([now isEqual:was]) return;
    objc_setAssociatedObject(header, &kWasKey, now, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (!was || SGRSideways(header)) return;
    forget();
    __weak UIView *weakHeader = header;
    void (^again)(void) = ^{
        if (!weakHeader || SGRSideways(weakHeader)) return;
        forget();
        // Up to the page: Spotify observes an album's header, which then no longer tells of its own passes.
        for (UIView *up = weakHeader; up; up = up.superview) [up setNeedsLayout];
    };
    dispatch_async(dispatch_get_main_queue(), again);
    // An album's header has its height back only late in the turn.
    [header.window.rootViewController.transitionCoordinator animateAlongsideTransition:nil completion:^(id<UIViewControllerTransitionCoordinatorContext> context) { again(); }];
}


SGRSidewaysQueueFrames SGRSidewaysQueueFramesFor(CGSize size, UIEdgeInsets safe, CGFloat artworkEnd, CGFloat detailsStart, BOOL rtl) {
    // Leave the original artwork untouched. The queue's controls align with
    // the player's detail column, with a little room for their margins.
    CGFloat edge = MIN(size.width, MAX(artworkEnd, detailsStart - 16));
    CGFloat l = MAX(edge + 12, safe.left + 16) - edge, r = size.width - safe.right - 16 - edge;
    CGFloat t = safe.top + 6, b = size.height - safe.bottom - 8;
    CGFloat width = MAX(0, r-l), height = MAX(0, b-t);
    CGFloat doneX = rtl ? l : l+MAX(0,width-54);
    CGFloat headingX = rtl ? l+54 : l+10;
    return (SGRSidewaysQueueFrames){
        .pane = CGRectMake(edge, 0, MAX(0,size.width-edge), size.height),
        .heading = CGRectMake(headingX,t,MAX(0,width-64),44),
        .done = CGRectMake(doneX,t,54,44),
        .list = CGRectMake(l,t+44,width,MAX(0,height-44))
    };
}
