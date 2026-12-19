// Adds "End of Chapter" to Spotify's own sleep timer options sheet
// (PlaybackControl_SleepTimerImpl.OptionsViewController), used by both the main
// podcast player timer button and More -> Sleep timer in the ⋯ menu.
//
// Drawn as a text-only overlay row (matching Spotify's own icon-less rows)
// pinned above the bottom safe area, adjusting the scroll view's bottom inset
// so Swift's private diffable data source is never touched.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "Core/SGLanguage.h"
#import "Core/SGLog.h"
#import "Headers/SPTPlayer.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/Player/PodcastChapters.h"
#import "Shared/Player/SleepTimer.h"

static const CGFloat kRowHeight = 52.0;
static const CGFloat kSideInset = 16.0;
static const CGFloat kBottomGap = 8.0;
static char kRowKey, kScrollKey, kAddedInsetKey, kObserverKey;

static NSString *formatLeft(NSTimeInterval left) {
    if (left <= 0) return SGL(@"Ending…");
    if (left < 60) return [NSString stringWithFormat:SGL(@"%lds left"), (long)MAX(1, llround(left))];
    long mins = (long)ceil(left / 60.0);
    if (mins >= 60 && (mins % 60) == 0) {
        long hrs = mins / 60;
        return hrs == 1 ? SGL(@"1 hr left") : [NSString stringWithFormat:SGL(@"%ld hr left"), hrs];
    }
    return [NSString stringWithFormat:SGL(@"%ld min left"), mins];
}

static void clearNativeTimer(void) {
    SPTPlayerState *state = SGPlayerState();
    SPTSleepTimer *native = [state respondsToSelector:@selector(sleepTimer)] ? state.sleepTimer : nil;
    if ([native respondsToSelector:@selector(type)] && native.type != 0) {
        id player = SGPlayer();
        if ([player respondsToSelector:@selector(setSleepTimer:durationSeconds:options:loggingParams:)]) {
            @try {
                [(id<SGPlayerSleepTimerControl>)player setSleepTimer:0 durationSeconds:nil options:nil loggingParams:nil];
            } @catch (__unused NSException *e) {}
        }
    }
}

static UIScrollView *findScrollView(UIView *view, int depth) {
    if (!view || depth > 8) return nil;
    if ([view isKindOfClass:UICollectionView.class] || [view isKindOfClass:UITableView.class]) {
        return (UIScrollView *)view;
    }
    for (UIView *sub in view.subviews) {
        UIScrollView *found = findScrollView(sub, depth + 1);
        if (found) return found;
    }
    return nil;
}

static UIScrollView *scrollViewForVC(UIViewController *vc, UIView *root) {
    NSHashTable<UIScrollView *> *box = objc_getAssociatedObject(vc, &kScrollKey);
    UIScrollView *cached = box.anyObject;
    if (cached && [cached isDescendantOfView:root]) return cached;
    UIScrollView *found = findScrollView(root, 0);
    if (found) {
        if (!box) {
            box = [NSHashTable weakObjectsHashTable];
            objc_setAssociatedObject(vc, &kScrollKey, box, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        [box removeAllObjects];
        [box addObject:found];
    }
    return found;
}

@interface SGChapterTimerRow : UIControl
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *subtitleLabel;
@property (nonatomic, strong) UIImageView *checkView;
@property (nonatomic, weak) UIViewController *hostVC;
- (void)refreshWithChapter:(SGPodcastChapter *)chapter left:(NSTimeInterval)left active:(BOOL)active;
@end

@implementation SGChapterTimerRow
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.accessibilityIdentifier = @"vitrine.sleepTimer.endOfChapter";
        self.accessibilityTraits = UIAccessibilityTraitButton;
        self.layer.cornerRadius = 12.0;
        self.layer.cornerCurve = kCACornerCurveContinuous;
        self.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.08];

        _titleLabel = [[UILabel alloc] init];
        _titleLabel.font = [UIFont systemFontOfSize:16.0 weight:UIFontWeightMedium];
        _titleLabel.textColor = UIColor.whiteColor;
        _titleLabel.text = SGL(@"End of Chapter");
        [self addSubview:_titleLabel];

        _subtitleLabel = [[UILabel alloc] init];
        _subtitleLabel.font = [UIFont systemFontOfSize:13.0 weight:UIFontWeightRegular];
        _subtitleLabel.textColor = [UIColor colorWithWhite:1.0 alpha:0.65];
        [self addSubview:_subtitleLabel];

        UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:16.0 weight:UIImageSymbolWeightSemibold];
        _checkView = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"checkmark" withConfiguration:cfg]];
        _checkView.tintColor = [UIColor colorWithRed:0.118 green:0.843 blue:0.376 alpha:1.0];
        _checkView.contentMode = UIViewContentModeScaleAspectFit;
        [self addSubview:_checkView];

        [self addTarget:self action:@selector(tapped) forControlEvents:UIControlEventTouchUpInside];
    }
    return self;
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    self.backgroundColor = [UIColor colorWithWhite:1.0 alpha:highlighted ? 0.16 : 0.08];
}

- (void)refreshWithChapter:(SGPodcastChapter *)chapter left:(NSTimeInterval)left active:(BOOL)active {
    _titleLabel.text = SGL(@"End of Chapter");
    NSString *title = chapter.title.length ? chapter.title : nil;
    NSString *rem = left >= 0 ? formatLeft(left) : nil;
    if (title && rem) _subtitleLabel.text = [NSString stringWithFormat:@"%@ · %@", title, rem];
    else if (title) _subtitleLabel.text = title;
    else if (rem) _subtitleLabel.text = rem;
    else _subtitleLabel.text = nil;
    _subtitleLabel.hidden = (_subtitleLabel.text.length == 0);
    _checkView.hidden = !active;
    self.accessibilityLabel = _subtitleLabel.text.length
        ? [NSString stringWithFormat:@"%@, %@", _titleLabel.text, _subtitleLabel.text]
        : _titleLabel.text;
    self.accessibilityTraits = UIAccessibilityTraitButton | (active ? UIAccessibilityTraitSelected : 0);
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width;
    CGFloat h = self.bounds.size.height;
    CGFloat textX = 16.0;
    CGFloat trailing = _checkView.hidden ? 16.0 : 44.0;
    CGFloat textW = MAX(0.0, w - textX - trailing);
    if (_subtitleLabel.hidden) {
        _titleLabel.frame = CGRectMake(textX, (h - 22.0) * 0.5, textW, 22.0);
    } else {
        _titleLabel.frame = CGRectMake(textX, 7.0, textW, 20.0);
        _subtitleLabel.frame = CGRectMake(textX, 28.0, textW, 17.0);
    }
    _checkView.frame = CGRectMake(w - 36.0, (h - 20.0) * 0.5, 20.0, 20.0);
}

- (void)tapped {
    clearNativeTimer();
    SGSetSleepTimer(SGSleepTimerEndOfChapter, 0);
    SGPodcastChapterTrace(@"sheet: End of Chapter tapped");
    [self.hostVC dismissViewControllerAnimated:YES completion:nil];
}
@end

static void setScrollExtraInset(UIScrollView *scroll, CGFloat extra) {
    if (!scroll) return;
    CGFloat prev = [objc_getAssociatedObject(scroll, &kAddedInsetKey) doubleValue];
    if (fabs(prev - extra) < 0.5) return;
    UIEdgeInsets inset = scroll.contentInset;
    inset.bottom += (extra - prev);
    scroll.contentInset = inset;
    UIEdgeInsets ind = scroll.verticalScrollIndicatorInsets;
    ind.bottom += (extra - prev);
    scroll.verticalScrollIndicatorInsets = ind;
    objc_setAssociatedObject(scroll, &kAddedInsetKey, @(extra), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void updateChapterRow(UIViewController *vc) {
    UIView *root = vc.viewIfLoaded;
    if (!root || root.bounds.size.height < 120.0) return;
    SPTPlayerState *state = SGPlayerState();
    NSString *uri = SGURIString(state.track.URI);
    BOOL isEpisode = [uri hasPrefix:@"spotify:episode:"];
    BOOL active = (SGSleepTimerCurrentMode() == SGSleepTimerEndOfChapter);
    NSInteger posMs = SGKaraokePositionMs();
    SGPodcastChapter *chapter = isEpisode ? SGPodcastChapterAt(state, posMs) : nil;
    if (isEpisode && !SGPodcastChaptersForURI(uri)) {
        SGPodcastChaptersPrefetch(uri);
    }

    SGChapterTimerRow *row = objc_getAssociatedObject(vc, &kRowKey);
    UIScrollView *scroll = scrollViewForVC(vc, root);
    BOOL shouldShow = isEpisode && (chapter != nil || active);
    static NSString *lastTrace;
    NSString *trace = [NSString stringWithFormat:@"sheet: uri=%@ ep=%d pos=%ld ch=%d active=%d show=%d h=%.0f safe=%.0f scroll=%d",
                       uri ?: @"(nil)", isEpisode, (long)posMs, chapter != nil, active, shouldShow,
                       root.bounds.size.height, root.safeAreaInsets.bottom, scroll != nil];
    if (![trace isEqualToString:lastTrace]) {
        lastTrace = trace;
        SGPodcastChapterTrace(@"%@", trace);
    }
    if (!shouldShow) {
        if (row) row.hidden = YES;
        setScrollExtraInset(scroll, 0.0);
        return;
    }

    if (!row) {
        row = [[SGChapterTimerRow alloc] initWithFrame:CGRectZero];
        row.hostVC = vc;
        [root addSubview:row];
        objc_setAssociatedObject(vc, &kRowKey, row, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }

    NSTimeInterval left = -1;
    if (active) {
        NSString *lockedTitle = nil;
        left = SGSleepTimerChapterLeft(state, &lockedTitle);
        if (lockedTitle.length && !chapter) {
            SGPodcastChapter *fallback = [SGPodcastChapter new];
            fallback.title = lockedTitle;
            chapter = fallback;
        }
    } else if (chapter.endMs > 0 && posMs >= 0) {
        left = MAX(0, (chapter.endMs - posMs) / 1000.0);
    }

    [row refreshWithChapter:chapter left:left active:active];
    row.hidden = NO;

    CGFloat bottomInset = root.safeAreaInsets.bottom;
    CGFloat w = MAX(0.0, root.bounds.size.width - kSideInset * 2.0);
    CGFloat y = root.bounds.size.height - bottomInset - kBottomGap - kRowHeight;
    row.frame = CGRectMake(kSideInset, y, w, kRowHeight);
    [root bringSubviewToFront:row];
    setScrollExtraInset(scroll, kRowHeight + kBottomGap * 2.0);
}

static void watchChaptersForVC(UIViewController *vc) {
    if (objc_getAssociatedObject(vc, &kObserverKey)) return;
    __weak UIViewController *weakVC = vc;
    id token = [NSNotificationCenter.defaultCenter addObserverForName:SGPodcastChaptersDidLoadNotification
                                                               object:nil
                                                                queue:nil
                                                           usingBlock:^(NSNotification *note) {
        dispatch_block_t apply = ^{
            UIViewController *strongVC = weakVC;
            if (!strongVC) return;
            if ([note.object isEqual:SGURIString(SGPlayerState().track.URI)]) {
                updateChapterRow(strongVC);
            }
        };
        if (NSThread.isMainThread) apply();
        else dispatch_async(dispatch_get_main_queue(), apply);
    }];
    objc_setAssociatedObject(vc, &kObserverKey, token, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

%hook _TtC30PlaybackControl_SleepTimerImpl21OptionsViewController

- (void)viewWillAppear:(BOOL)animated {
    %orig;
    UIViewController *vc = (UIViewController *)self;
    watchChaptersForVC(vc);
    updateChapterRow(vc);
}

- (void)viewDidAppear:(BOOL)animated {
    %orig;
    updateChapterRow((UIViewController *)self);
}

- (void)viewDidLayoutSubviews {
    %orig;
    updateChapterRow((UIViewController *)self);
}

- (void)dealloc {
    id token = objc_getAssociatedObject(self, &kObserverKey);
    if (token) [NSNotificationCenter.defaultCenter removeObserver:token];
    %orig;
}

%end

%ctor {
    %init;
    SGRequireClasses(@[@"_TtC30PlaybackControl_SleepTimerImpl21OptionsViewController"]);
}
