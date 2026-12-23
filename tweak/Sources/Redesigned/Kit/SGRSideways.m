#import "Core/SGCore.h"
#import "SGRSideways.h"
#import "SGRHeaderInfo.h"
#import "SGRTokens.h"
#import <objc/runtime.h>

// No phone is this wide upright (440pt at most), and none is narrower on its side (667pt at least).
static const CGFloat kSidewaysWidth = 500;
// The cover, level with the back button, and what is left under it before the first song: with 20pt, a playlist's bar
// began to show its title before the page was scrolled (from a header of 247pt down, 9.2.10, 2026-12-22).
static const CGFloat kCover = 200, kCoverBelow = 24, kCoverGap = 28;
// Spotify's column of songs is at most this wide, centered, with its text this far in (9.2.10, 2026-12-22).
static const CGFloat kColumn = 672, kColumnInset = 16;
const CGFloat SGRSidewaysCornerTop = 24;

BOOL SGRAppTurns(void) {
    static BOOL on;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ on = SGHidden(SGRKeyAppLandscape) && UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPhone; });
    return on;
}

BOOL SGRSideways(UIView *view) {
    return SGRAppTurns() && view.bounds.size.width > kSidewaysWidth;
}

UIEdgeInsets SGRSideInsets(UIView *view) {
    // The window's: a page that turned under the player has its own only after its last pass.
    UIEdgeInsets safe = SGRSideways(view) ? view.window.safeAreaInsets : UIEdgeInsetsZero;
    return UIEdgeInsetsMake(0, safe.left, 0, safe.right);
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

SGRSidewaysHeader SGRSidewaysHeaderIn(UIView *header) {
    CGFloat width = header.bounds.size.width, side = coverSide();
    UIEdgeInsets safe = (header.window ?: header).safeAreaInsets;
    CGFloat edge = (width - MIN(kColumn, width - safe.left - safe.right)) / 2 + kColumnInset;
    // In line with the songs, or past the back button where the column starts under it.
    CGFloat corner = SGRSidewaysCornerSide(header) + SGRGlassCircleSize + kColumnInset;
    CGRect cover = CGRectMake(round(MAX(edge, corner)), SGRSidewaysCornerTop, side, side);
    CGFloat x = CGRectGetMaxX(cover) + kCoverGap;
    CGRect text = CGRectMake(x, CGRectGetMinY(cover), MAX(0, width - MAX(edge, corner) - x), side + SGRHeaderInfoBottom);
    if (header.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft) {
        cover.origin.x = width - CGRectGetMaxX(cover);
        text.origin.x = width - CGRectGetMaxX(text);
    }
    return (SGRSidewaysHeader){cover, text};
}

void SGRForgetSideways(UIView *header, void (^forget)(void)) {
    static char kWasKey;
    if (!SGRAppTurns()) return;
    BOOL sideways = SGRSideways(header), was = objc_getAssociatedObject(header, &kWasKey) != nil;
    if (sideways == was) return;
    objc_setAssociatedObject(header, &kWasKey, sideways ? @YES : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (sideways) return;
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

void SGRHoldConstant(NSLayoutConstraint *constraint, CGFloat constant) {
    static char kOwnKey, kOursKey;
    if (!constraint) return;
    NSNumber *ours = objc_getAssociatedObject(constraint, &kOursKey);
    if (!ours && isnan(constant)) return;
    // Spotify's own, and its new one when it has written it since.
    if (!ours || fabs(ours.doubleValue - constraint.constant) > 0.5) {
        objc_setAssociatedObject(constraint, &kOwnKey, @(constraint.constant), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (isnan(constant)) constant = [objc_getAssociatedObject(constraint, &kOwnKey) doubleValue], ours = nil;
    else ours = @(constant);
    objc_setAssociatedObject(constraint, &kOursKey, ours, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (fabs(constraint.constant - constant) > 0.5) constraint.constant = constant;
}
