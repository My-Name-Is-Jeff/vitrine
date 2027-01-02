#import <UIKit/UIGestureRecognizerSubclass.h>
#import <objc/message.h>
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Settings/SGPageStyle.h"
#import "Shared/AlbumQueue/AlbumQueue.h"
#import "Shared/Haptics/Haptics.h"
#import "Shared/Navigation/Links.h"
#import "Shared/Player/Autoplay.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/Player/PlayerVoice.h"
#import "Shared/Player/SGLastTrack.h"
#import "Shared/Player/SGQueueEdit.h"
#import "Shared/SpotifyMetadata/SGShowCover.h"
#import "Shared/SpotifyMetadata/SGSongCovers.h"
#import "Shared/SpotifyMetadata/SpotifyMetadata.h"
#import "Shared/VitrineDJ/SGDJMessages.h"
#import "Player.h"
#import "PlayerQueue.h"

static inline BOOL SGRListHasInteractiveMovement(UICollectionView *list) {
    return [(id)list respondsToSelector:@selector(hasInteractiveMovement)] && [(id)list hasInteractiveMovement];
}

static const CGFloat kCover = SGSongCoverSide, kRowPadding = 4, kFade = 16;
static const NSUInteger kAskedAtOnce = 50;

@interface SPTPlayerQueueImplementation : NSObject <NSCopying>
@property (nonatomic, readonly) SPTPlayerTrack *track;
@property (nonatomic, copy) NSArray<SPTPlayerTrack *> *prevTracks, *nextTracks;
@end
@interface SPTPlayerTrack (SGRQueue)
+ (instancetype)trackWithURI:(NSURL *)uri andUID:(NSString *)uid;
@end
@interface SPTask : NSObject
- (id)addCallback:(void (^)(id value))callback;
- (id)addErrorCallback:(void (^)(NSError *error))callback;
@end
@protocol SGRQueuePlayer <SPTPlayer>
- (void)getQueueWithCallback:(void (^)(SPTPlayerQueueImplementation *queue))callback;
- (SPTask *)setQueue:(SPTPlayerQueueImplementation *)queue;
- (SPTask *)addToQueue:(SPTPlayerTrack *)track;
- (void)addPlayerQueueObserver:(id)observer;
- (void)removePlayerQueueObserver:(id)observer;
- (id)skipToPreviousTrackWithOptions:(id)options track:(SPTPlayerTrack *)track;
@end

NSString *SGRPlayerQueueTaken(void) {
    SPTPlayerState *state = SGPlayerState();
    NSString *context = SGURIString(state.contextURI), *jam = state.options.modes[@"jam"];
    if (SGPlayerVoice() || [context hasPrefix:@"spotify:internal:"] || [context isEqualToString:SGDJPlaylistURI]) return @"the DJ plays";
    // Spotify's DJ under another address, as DJQueueState.inc's isDJSession tells it.
    if ([context hasPrefix:@"spotify:playlist:"] && state.track.metadata[@"segment"]) return @"the DJ plays";
    return jam && ![jam isEqualToString:@"off"] ? @"in a Jam" : nil;
}

BOOL SGRPlayerQueueFits(void) {
    if (!SGEnabled(SGRKeyPlayerQueue) || !SGPlayerState().track || SGRPlayerQueueTaken()) return NO;
    static BOOL has;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        Class queue = NSClassFromString(@"SPTPlayerQueueImplementation"), task = NSClassFromString(@"SPTask");
        id player = SGPlayer();
        has = [queue instancesRespondToSelector:@selector(copyWithZone:)] && [queue instancesRespondToSelector:@selector(prevTracks)]
           && [queue instancesRespondToSelector:@selector(setNextTracks:)] && [task instancesRespondToSelector:@selector(addCallback:)]
           && [task instancesRespondToSelector:@selector(addErrorCallback:)]
           && [NSClassFromString(@"SPTPlayerTrack") respondsToSelector:@selector(trackWithURI:andUID:)];
        for (NSString *selector in @[@"getQueueWithCallback:", @"setQueue:", @"addToQueue:", @"addPlayerQueueObserver:", @"removePlayerQueueObserver:",
                                     @"skipToNextTrackWithOptions:track:", @"skipToPreviousTrackWithOptions:track:"])
            has = has && [player respondsToSelector:NSSelectorFromString(selector)];
        if (!has) SGLog(@"redesign queue: this Spotify lacks what the list needs, its own page opens");
    });
    return has;
}

#pragma mark - what Spotify's queue leaves out

// Songs far down the queue come as an address alone.
@interface SGRQueueSong : NSObject
@property (nonatomic, copy) NSString *title, *artist;             // the artist of an episode is its show
@property (nonatomic, copy) NSString *albumURI, *artistURI, *showURI;
@property (nonatomic) NSURL *cover;
@end
@implementation SGRQueueSong
@end

// spotify.metadata.Track, .Artist and .Album.
enum { kTrackName = 2, kTrackAlbum = 3, kTrackArtist = 4, kID = 1, kArtistName = 2 };

static SGRQueueSong *songIn(NSArray<SGPBField *> *track) {
    SGRQueueSong *song = [SGRQueueSong new];
    song.title = SGPBText(SGPBFirst(track, kTrackName));
    NSMutableArray<NSString *> *artists = [NSMutableArray array];
    for (SGPBField *field in track) {
        NSString *name = field.number == kTrackArtist ? SGPBText(SGPBFirst(SGPBParse(field.payload), kArtistName)) : nil;
        if (name.length) [artists addObject:name];
    }
    song.artist = [artists componentsJoinedByString:@", "];
    song.artistURI = SGMetadataURI(@"artist", SGPBFirst(SGPBParse(SGPBFirst(track, kTrackArtist).payload), kID).payload);
    song.albumURI = SGMetadataURI(@"album", SGPBFirst(SGPBParse(SGPBFirst(track, kTrackAlbum).payload), kID).payload);
    NSString *cover = SGTrackCoverIn(track);
    if (cover) song.cover = SGSongCoverURL(cover);
    return song;
}

// spotify.metadata.Episode and .Show.
enum { kEpisodeName = 2, kEpisodeShow = 71, kShowName = 2 };

static SGRQueueSong *episodeIn(NSArray<SGPBField *> *episode) {
    SGRQueueSong *song = [SGRQueueSong new];
    NSArray<SGPBField *> *show = SGPBParse(SGPBFirst(episode, kEpisodeShow).payload);
    song.title = SGPBText(SGPBFirst(episode, kEpisodeName));
    song.artist = SGPBText(SGPBFirst(show, kShowName));
    song.showURI = SGMetadataURI(@"show", SGPBFirst(show, kID).payload);
    NSString *cover = SGEpisodeCoverIn(episode);
    if (cover) song.cover = SGSongCoverURL(cover);
    return song;
}

static BOOL isEpisode(NSString *address) {
    return [address hasPrefix:@"spotify:episode:"];
}

// An episode has its show where a song has its album.
static NSString *showOf(SPTPlayerTrack *episode) {
    NSString *show = SGURIString(episode.metadata[@"album_uri"]);
    return [show hasPrefix:@"spotify:show:"] ? show : nil;
}

#pragma mark - the list

// What played has no part of its own: it is not in Spotify's list of what comes.
static const NSInteger kPlayed = -1;

// Matches Spotify SPTSwipeableTableViewCell / Shelf and ListSwipeKit swipe-to-queue constants.
static const CGFloat kSwipeRevealPercentage = 0.0125;    // layoutForPercentage: reveals past 1.25% (~2.4 pt on 390 pt row)
static const CGFloat kSwipeTriggerPercentage = 0.5;      // configureShelf:forGesture: triggerPercentage = 0.5 (0.25 * width, ~97.5 pt on 390 pt row; ListSwipeKit = 100 pt)
static const CGFloat kSwipeRubberBandRate = 0.55;        // moveContainerWithHorizontalTranslation: hyperbolic damping factor
static const CGFloat kSwipeHintGrayAlpha = 0.60;         // translucent gray30 fill while unarmed
static const NSTimeInterval kSwipeHighlightDuration = 0.06; // ListSwipeKit arm/disarm highlight transition
static const NSTimeInterval kSwipeResetDuration = 0.4;   // resetContainerFromPoint: spring duration
static const NSTimeInterval kSwipeCommitDelay = 0.1;     // resetContainerFromPoint: delay when action shelf triggered
static const CGFloat kSwipeResetDamping = 0.6;
static const CGFloat kSwipeResetSpringVelocity = 0.9;

static const UIViewAnimationOptions kSwipeAnimOpts = UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction;

static CGFloat swipeRevealOffsetForWidth(CGFloat width) {
    return MAX(1.0, width) * (kSwipeRevealPercentage * 0.5);
}

static CGFloat swipeTriggerOffsetForWidth(CGFloat width) {
    return MAX(1.0, width) * (kSwipeTriggerPercentage * 0.5);
}

// Spotify SPTEncoreColors.gray30 (#535353) — translucent hint until triggered.
static UIColor *swipeQueueHintGray(void) {
    static UIColor *color;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ color = [UIColor colorWithRed:83.0 / 255.0 green:83.0 / 255.0 blue:83.0 / 255.0 alpha:kSwipeHintGrayAlpha]; });
    return color;
}

// Spotify green (#1ED760) — action color once triggered.
static UIColor *swipeQueueGreen(void) {
    static UIColor *color;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ color = [UIColor colorWithRed:30.0 / 255.0 green:215.0 / 255.0 blue:96.0 / 255.0 alpha:1.0]; });
    return color;
}

static CGFloat swipeRubberBand(CGFloat raw, CGFloat limit, CGFloat width) {
    if (raw <= limit) return raw;
    CGFloat over = raw - limit;
    CGFloat dim = MAX(1.0, width);
    return limit + (over * dim * kSwipeRubberBandRate) / (dim + kSwipeRubberBandRate * over);
}

static const UIImpactFeedbackStyle kSwipeHapticStyle = UIImpactFeedbackStyleLight; // ListSwipeKit initWithStyle:0

static void playSwipeConfirmHaptic(UIImpactFeedbackGenerator *generator) {
    UIImpactFeedbackGenerator *gen = generator ?: [[UIImpactFeedbackGenerator alloc] initWithStyle:kSwipeHapticStyle];
    [gen impactOccurred];
    if (generator) [generator prepare];
}

static CGRect fullWidthRectInView(UIView *view, CGRect bounds) {
    CGRect frame = bounds;
    if (!view.window) return frame;
    CGRect winInView = [view convertRect:view.window.bounds fromView:view.window];
    if (!CGRectIsNull(winInView) && !CGRectIsInfinite(winInView)
        && isfinite(winInView.origin.x) && isfinite(winInView.size.width)
        && winInView.size.width > 1.0
        && winInView.size.width >= bounds.size.width - 1.0
        && winInView.size.width < 4096.0) {
        frame.origin.x = winInView.origin.x;
        frame.size.width = winInView.size.width;
    }
    return frame;
}

// Matches Music.app sub_1002fe238: minus.circle.fill with configurationWithWeight:UIImageSymbolWeightMedium (5).
static UIImage *swipeRemoveImage(void) {
    static UIImage *image;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithWeight:UIImageSymbolWeightMedium];
        image = [UIImage systemImageNamed:@"minus.circle.fill" withConfiguration:cfg];
    });
    return image;
}

static UIImage *swipeQueueImage(void) {
    static UIImage *image;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:16.5 weight:UIImageSymbolWeightSemibold];
        image = [[UIImage systemImageNamed:@"text.line.last.and.arrowtriangle.forward" withConfiguration:cfg]
                 imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    });
    return image;
}

@interface SGRQueueCell : UICollectionViewListCell <UIGestureRecognizerDelegate>
@property (nonatomic, copy) NSString *identifier;
@property (nonatomic) BOOL queueSwipeEnabled;
@property (nonatomic) CGFloat swipeMargin;
// Made when VoiceOver asks: what a row offers changes with its place, and a move fills no row anew.
@property (nonatomic, copy) NSArray<UIAccessibilityCustomAction *> *(^actions)(void);
@property (nonatomic, copy) void (^willBeginSwipe)(SGRQueueCell *cell);
@property (nonatomic, copy) void (^onQueue)(SGRQueueCell *cell);
- (void)closeSwipeAnimated:(BOOL)animated;
@end
@implementation SGRQueueCell {
    UIPanGestureRecognizer *_swipePan;
    UIView *_queueCapsule;
    UIImageView *_queueIcon;
    // Cached sibling accessory views (e.g. reorder handle) so 120Hz pan frames avoid subview/class string scans.
    NSArray<UIView *> *_accessoryCache;
    UIImpactFeedbackGenerator *_impact;
    CGFloat _swipeOffset, _panOriginX;
    NSUInteger _queueAnimToken;
    BOOL _queueArmed, _queueIconBouncing, _committingQueue, _shifted, _leadingAnimating;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _swipePan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handleSwipe:)];
    _swipePan.delegate = self;
    _swipePan.enabled = NO;
    [self addGestureRecognizer:_swipePan];
    return self;
}
- (void)setQueueSwipeEnabled:(BOOL)queueSwipeEnabled {
    _queueSwipeEnabled = queueSwipeEnabled;
    _swipePan.enabled = queueSwipeEnabled;
    if (!queueSwipeEnabled && (_shifted || _leadingAnimating || _swipeOffset > 0 || _committingQueue || (_queueCapsule && !_queueCapsule.hidden))) [self resetSwipeState];
}
- (void)resetQueueCapsule {
    if (!_queueCapsule) return;
    [_queueCapsule.layer removeAllAnimations];
    [_queueIcon.layer removeAllAnimations];
    _queueCapsule.hidden = YES;
    _queueCapsule.alpha = 0;
    _queueCapsule.backgroundColor = swipeQueueHintGray();
    _queueCapsule.transform = CGAffineTransformIdentity;
    _queueIcon.tintColor = UIColor.whiteColor;
    _queueIcon.transform = CGAffineTransformIdentity;
}
- (void)cancelLeadingAnimation {
    if (!_leadingAnimating) return;
    _leadingAnimating = NO;
    [self.contentView.layer removeAllAnimations];
    for (UIView *sub in _accessoryCache) [sub.layer removeAllAnimations];
}
- (void)resetSwipeState {
    _queueAnimToken++;
    _queueIconBouncing = NO;
    _queueArmed = NO;
    _committingQueue = NO;
    _swipeOffset = 0;
    _panOriginX = 0;
    _impact = nil;
    if (_shifted || _leadingAnimating) {
        [self cancelLeadingAnimation];
        [self applyRowOffset:0];
    }
    _accessoryCache = nil;
    [self resetQueueCapsule];
}
- (void)ensureQueueCapsule {
    if (_queueCapsule) return;
    _queueCapsule = [UIView new];
    _queueCapsule.backgroundColor = swipeQueueHintGray();
    _queueCapsule.layer.cornerCurve = kCACornerCurveCircular;
    _queueCapsule.clipsToBounds = YES;
    _queueCapsule.alpha = 0;
    _queueCapsule.hidden = YES;
    _queueCapsule.userInteractionEnabled = NO;
    _queueIcon = [[UIImageView alloc] initWithImage:swipeQueueImage()];
    _queueIcon.tintColor = UIColor.whiteColor;
    _queueIcon.contentMode = UIViewContentModeScaleAspectFit;
    _queueIcon.frame = CGRectMake(0, 0, 22, 22);
    _queueIcon.userInteractionEnabled = NO;
    _queueIcon.accessibilityElementsHidden = YES;
    [_queueCapsule addSubview:_queueIcon];
    [self insertSubview:_queueCapsule atIndex:0];
}
- (BOOL)isRTL { return self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft; }
- (void)rebuildAccessoryCache {
    NSMutableArray<UIView *> *found = nil;
    for (UIView *sub in self.subviews) {
        if (sub == self.contentView || sub == _queueCapsule ||
            sub == self.backgroundView || sub == self.selectedBackgroundView ||
            SGClassEndsWith(sub.class, @"BackgroundView") ||
            SGClassNamed(sub.class, @"SwipeAction")) continue;
        if (!found) found = [NSMutableArray arrayWithCapacity:2];
        [found addObject:sub];
    }
    _accessoryCache = found;
}
- (void)setAccessoryTransform:(CGAffineTransform)shift {
    for (UIView *sub in _accessoryCache) sub.transform = shift;
}
- (CGFloat)effectiveMargin {
    return _swipeMargin > 1 ? _swipeMargin : 16.0;
}
- (void)collapseQueueCapsule {
    if (!_queueCapsule) return;
    BOOL rtl = [self isRTL];
    CGFloat midY = self.bounds.size.height * 0.5;
    _queueCapsule.bounds = CGRectMake(0, 0, 18.0, 18.0);
    _queueCapsule.center = CGPointMake(rtl ? self.bounds.size.width - 18.0 : 18.0, midY);
    _queueCapsule.layer.cornerRadius = 9.0;
    _queueCapsule.alpha = 0;
    _queueIcon.center = CGPointMake(9.0, 9.0);
    _queueIcon.transform = CGAffineTransformMakeScale(0.55, 0.55);
}
- (void)applyRowOffset:(CGFloat)logicalX {
    CGFloat dx = [self isRTL] ? -logicalX : logicalX;
    BOOL moving = fabs(dx) >= 0.01;
    CGAffineTransform shift = moving ? CGAffineTransformMakeTranslation(dx, 0) : CGAffineTransformIdentity;
    self.contentView.transform = shift;
    [self setAccessoryTransform:shift];
    _shifted = moving;
}
- (void)layoutQueueCapsule {
    if (!_queueCapsule) return;
    CGFloat w = self.bounds.size.width, h = self.bounds.size.height, midY = h * 0.5;
    BOOL rtl = [self isRTL];
    CGFloat margin = [self effectiveMargin];
    CGFloat qOff = _swipeOffset;
    CGFloat showOffset = swipeRevealOffsetForWidth(w);
    CGFloat triggerOffset = swipeTriggerOffsetForWidth(w);
    if (qOff < showOffset) {
        _queueCapsule.alpha = 0;
        if (UIView.inheritedAnimationDuration <= 0) _queueCapsule.hidden = YES;
        return;
    }
    _queueCapsule.hidden = NO;
    CGFloat capLeft = 9.0, capRight = MIN(w - 9.0, margin + qOff - 8.0);
    CGFloat capW = MAX(18.0, capRight - capLeft);
    CGFloat t = MIN(1.0, MAX(0.0, (qOff - showOffset) / MAX(1.0, triggerOffset - showOffset)));
    CGFloat eased = 1.0 - (1.0 - t) * (1.0 - t);
    CGFloat capH = MIN(capW, MIN(MAX(28.0, h - 8.0), 18.0 + 30.0 * eased));
    CGFloat x = rtl ? (w - capLeft - capW) : capLeft;
    _queueCapsule.bounds = CGRectMake(0, 0, capW, capH);
    _queueCapsule.center = CGPointMake(x + capW * 0.5, midY);
    _queueCapsule.layer.cornerRadius = capH * 0.5;
    if (!_queueArmed && !_committingQueue) _queueCapsule.alpha = MIN(1.0, t * 1.45);
    _queueIcon.center = CGPointMake(capW * 0.5, capH * 0.5);
    if (!_queueArmed && !_queueIconBouncing) {
        CGFloat s = 0.55 + 0.45 * eased;
        _queueIcon.transform = CGAffineTransformMakeScale(s, s);
    }
}
- (void)setQueueCapsuleArmed:(BOOL)armed animated:(BOOL)animated {
    UIView *capsule = _queueCapsule;
    UIImageView *icon = _queueIcon;
    if (!capsule) return;
    UIColor *targetColor = armed ? swipeQueueGreen() : swipeQueueHintGray();
    UIColor *targetIconColor = armed ? UIColor.blackColor : UIColor.whiteColor;
    void (^applyColor)(void) = ^{
        capsule.backgroundColor = targetColor;
        icon.tintColor = targetIconColor;
        if (armed) capsule.alpha = 1.0;
    };
    if (animated && !SGRReduceMotion()) {
        [UIView animateWithDuration:kSwipeHighlightDuration delay:0
                            options:kSwipeAnimOpts
                         animations:applyColor completion:nil];
    } else {
        applyColor();
    }
}
- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gesture {
    if (gesture != _swipePan) return YES;
    if (!_queueSwipeEnabled || _committingQueue
        || self.configurationState.isSwiped || self.configurationState.cellDragState != UICellConfigurationDragStateNone) return NO;
    CGPoint vel = [_swipePan velocityInView:self];
    if (fabs(vel.x) <= fabs(vel.y) * 1.05) return NO;
    // Leave trailing-to-leading drags to UIKit's native Remove swipe action (sub_1002fe238).
    CGFloat logicalVel = [self isRTL] ? -vel.x : vel.x;
    if (logicalVel <= 0) return NO;
    // Leave the reorder handle zone to the drag handle.
    if (self.accessories.count) {
        CGFloat locX = [_swipePan locationInView:self].x;
        CGFloat handleZone = MAX(52.0, [self effectiveMargin] + 36.0);
        if ([self isRTL] ? locX <= handleZone : locX >= self.bounds.size.width - handleZone) return NO;
    }
    return YES;
}
- (void)handleSwipe:(UIPanGestureRecognizer *)pan {
    if (_committingQueue || self.bounds.size.width < 1.0) return;
    BOOL rtl = [self isRTL];
    __weak SGRQueueCell *weakSelf = self;
    switch (pan.state) {
        case UIGestureRecognizerStateBegan:
            [self ensureQueueCapsule];
            if (!_accessoryCache) [self rebuildAccessoryCache];
            self.highlighted = NO;
            if (_willBeginSwipe) _willBeginSwipe(self);
            _queueAnimToken++;
            _queueIconBouncing = NO;
            [self cancelLeadingAnimation];
            _panOriginX = [pan translationInView:self].x;
            _queueArmed = NO;
            [self setQueueCapsuleArmed:NO animated:NO];
            _impact = [[UIImpactFeedbackGenerator alloc] initWithStyle:kSwipeHapticStyle];
            [_impact prepare];
            _queueCapsule.transform = CGAffineTransformIdentity;
            break;
        case UIGestureRecognizerStateChanged: {
            CGFloat w = self.bounds.size.width;
            CGFloat triggerOffset = swipeTriggerOffsetForWidth(w);
            CGFloat dx = [pan translationInView:self].x - _panOriginX;
            CGFloat raw = MAX(0.0, rtl ? -dx : dx);
            _swipeOffset = swipeRubberBand(raw, triggerOffset, w);
            BOOL armed = raw > triggerOffset;
            if (armed != _queueArmed) {
                _queueArmed = armed;
                [self setQueueCapsuleArmed:armed animated:YES];
                if (armed) {
                    playSwipeConfirmHaptic(_impact);
                    NSUInteger token = ++_queueAnimToken;
                    _queueIconBouncing = YES;
                    _queueIcon.transform = CGAffineTransformMakeScale(1.22, 1.22);
                    void (^settleIcon)(void) = ^{
                        SGRQueueCell *cell = weakSelf;
                        if (cell && cell->_queueAnimToken == token) cell->_queueIcon.transform = CGAffineTransformIdentity;
                    };
                    void (^doneIcon)(BOOL) = ^(BOOL finished) {
                        SGRQueueCell *cell = weakSelf;
                        if (cell && cell->_queueAnimToken == token) cell->_queueIconBouncing = NO;
                    };
                    if (SGRReduceMotion()) { settleIcon(); doneIcon(YES); }
                    else [UIView animateWithDuration:0.24 delay:0 usingSpringWithDamping:0.62 initialSpringVelocity:0.6
                                             options:kSwipeAnimOpts animations:settleIcon completion:doneIcon];
                }
            }
            [CATransaction begin];
            [CATransaction setDisableActions:YES];
            [self applyRowOffset:_swipeOffset];
            [self layoutQueueCapsule];
            [CATransaction commit];
            break;
        }
        case UIGestureRecognizerStateEnded:
        case UIGestureRecognizerStateCancelled:
        case UIGestureRecognizerStateFailed: {
            BOOL ended = pan.state == UIGestureRecognizerStateEnded;
            CGFloat dx = [pan translationInView:self].x - _panOriginX;
            CGFloat raw = MAX(0.0, rtl ? -dx : dx);
            BOOL shouldCommit = ended && raw > swipeTriggerOffsetForWidth(self.bounds.size.width);
            BOOL needsHaptic = !_queueArmed;
            _impact = nil;
            if (shouldCommit) [self commitQueueWithHaptic:needsHaptic];
            else [self closeSwipeAnimated:YES];
            break;
        }
        default: break;
    }
}
- (void)settleSwipeAnimated:(BOOL)animated delay:(NSTimeInterval)delay committing:(BOOL)committing {
    NSUInteger token = ++_queueAnimToken;
    _queueIconBouncing = NO;
    _queueArmed = NO;
    _swipeOffset = 0;
    __weak SGRQueueCell *weakSelf = self;
    void (^apply)(void) = ^{
        SGRQueueCell *cell = weakSelf;
        if (!cell) return;
        [cell applyRowOffset:0];
        [cell collapseQueueCapsule];
    };
    void (^finish)(BOOL) = ^(BOOL finished) {
        SGRQueueCell *cell = weakSelf;
        if (!cell || cell->_queueAnimToken != token || cell->_committingQueue != committing) return;
        cell->_leadingAnimating = NO;
        if (committing || cell->_swipeOffset < swipeRevealOffsetForWidth(cell.bounds.size.width)) [cell resetQueueCapsule];
        if (committing) cell->_committingQueue = NO;
    };
    if (animated && !SGRReduceMotion()) {
        _leadingAnimating = YES;
        [UIView animateWithDuration:kSwipeResetDuration delay:delay
             usingSpringWithDamping:kSwipeResetDamping initialSpringVelocity:kSwipeResetSpringVelocity
                            options:kSwipeAnimOpts animations:apply completion:finish];
    } else {
        _leadingAnimating = NO;
        apply();
        finish(YES);
    }
}
- (void)closeSwipeAnimated:(BOOL)animated {
    if (_committingQueue || (!_shifted && !_leadingAnimating && _swipeOffset < 0.5 && (!_queueCapsule || _queueCapsule.hidden))) return;
    [self settleSwipeAnimated:animated delay:0 committing:NO];
}
- (void)commitQueueWithHaptic:(BOOL)needsHaptic {
    if (_committingQueue) return;
    if (needsHaptic) playSwipeConfirmHaptic(nil);
    _committingQueue = YES;
    _impact = nil;
    if (_queueCapsule) [self setQueueCapsuleArmed:YES animated:needsHaptic];
    if (_onQueue) _onQueue(self);
    [self settleSwipeAnimated:YES delay:kSwipeCommitDelay committing:YES];
}
- (void)layoutSubviews {
    if (_committingQueue) {
        [super layoutSubviews];
        return;
    }
    if (!_shifted) {
        [super layoutSubviews];
        if (_queueCapsule && _swipeOffset >= swipeRevealOffsetForWidth(self.bounds.size.width)) [self layoutQueueCapsule];
        return;
    }
    // Reset our leading-swipe transform around super layoutSubviews so UIKit lays out accessories accurately.
    CGFloat dx = [self isRTL] ? -_swipeOffset : _swipeOffset;
    CGAffineTransform shift = fabs(dx) >= 0.01 ? CGAffineTransformMakeTranslation(dx, 0) : CGAffineTransformIdentity;
    self.contentView.transform = CGAffineTransformIdentity;
    [self setAccessoryTransform:CGAffineTransformIdentity];
    [super layoutSubviews];
    [self rebuildAccessoryCache];
    self.contentView.transform = shift;
    [self setAccessoryTransform:shift];
    _shifted = !CGAffineTransformIsIdentity(shift);
    if (_queueCapsule && (_shifted || _swipeOffset >= swipeRevealOffsetForWidth(self.bounds.size.width))) [self layoutQueueCapsule];
}
- (void)prepareForReuse {
    [super prepareForReuse];
    self.alpha = 1.0;
    self.transform = CGAffineTransformIdentity;
    [self resetSwipeState];
}
- (NSArray<UIAccessibilityCustomAction *> *)accessibilityCustomActions { return self.actions ? self.actions() : @[]; }
@end

// The player's own pan, which pulls it down, takes a sideways drag as well, before a row's swipe can. A swipe also waits for
// it, so making it wait stops both: it is off while a finger is on the list, as it is for the volume (PlayerVolume.m).
@interface SGRQueueHold : UIGestureRecognizer
@end
@implementation SGRQueueHold {
    NSMutableArray<UIGestureRecognizer *> *_off;
    NSUInteger _fingers;
}
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    _fingers += touches.count;
    if (_off) return;
    _off = [NSMutableArray array];
    for (UIView *view = self.view.superview; view; view = view.superview)
        for (UIGestureRecognizer *recognizer in view.gestureRecognizers) {
            if (!recognizer.enabled || ![recognizer isKindOfClass:UIPanGestureRecognizer.class]) continue;
            recognizer.enabled = NO;
            [_off addObject:recognizer];
        }
}
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    _fingers -= MIN(_fingers, touches.count);
    if (!_fingers) self.state = UIGestureRecognizerStateFailed;
}
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { self.state = UIGestureRecognizerStateFailed; }
// Another recognizer, a scroll or a swipe, does not stop this one.
- (BOOL)canBePreventedByGestureRecognizer:(UIGestureRecognizer *)other { return NO; }
- (void)reset {
    [super reset];
    _fingers = 0;
    for (UIGestureRecognizer *recognizer in _off) recognizer.enabled = YES;
    _off = nil;
}
- (void)dealloc {
    for (UIGestureRecognizer *recognizer in _off) recognizer.enabled = YES;
}
@end

@interface UICollectionView (SGRQueue)
- (id)_contextMenuInteraction:(UIContextMenuInteraction *)interaction styleForMenuWithConfiguration:(UIContextMenuConfiguration *)configuration;
@end
@interface SGRQueueList : UICollectionView
@end
@implementation SGRQueueList
- (id)_contextMenuInteraction:(UIContextMenuInteraction *)interaction styleForMenuWithConfiguration:(UIContextMenuConfiguration *)configuration {
    id style = [UICollectionView instancesRespondToSelector:_cmd] ? [super _contextMenuInteraction:interaction styleForMenuWithConfiguration:configuration] : nil;
    return SGRMenuStyle(style, self);
}
@end

// The switch at the end of the Autoplay heading. The whole of this is the switch to a finger.
@interface SGRQueueSwitch : UIView
@property (nonatomic, readonly) UISwitch *control;
@end
@implementation SGRQueueSwitch
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _control = [UISwitch new];
    _control.onTintColor = SGRPlayerLitColor();
    _control.accessibilityLabel = SGL(@"Autoplay");
    [self addSubview:_control];
    return self;
}
- (CGSize)sizeThatFits:(CGSize)size { return CGSizeMake(_control.bounds.size.width, 44); }
// On the title's line, whose margins are 12 and 6.
- (void)layoutSubviews {
    [super layoutSubviews];
    _control.center = CGPointMake(CGRectGetMidX(self.bounds), CGRectGetMidY(self.bounds) + 3);
}
// A touch beside the switch is given to the part of it that takes touches, which is not the UISwitch itself.
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    return [self pointInside:point withEvent:event] ? [_control hitTest:CGPointMake(CGRectGetMidX(_control.bounds), CGRectGetMidY(_control.bounds)) withEvent:event] : nil;
}
@end

@interface SGRQueueView () <SGQueueEditPlayer, SGPlayerStateObserver, SGAutoplayObserver, UICollectionViewDelegate>
@end

@implementation SGRQueueView {
    UICollectionView *_list;
    CAGradientLayer *_fade;
    UILabel *_empty;
    UICollectionViewDiffableDataSource<NSNumber *, NSString *> *_source;
    SGQueueEditor *_editor;
    NSArray<SPTPlayerTrack *> *_played;                       // the last one last
    NSDictionary<NSString *, SPTPlayerTrack *> *_tracks;      // by the list's identifier: the editor's key, or "<" and a place
    NSMutableDictionary<NSString *, SGRQueueSong *> *_songs;  // by address, those Spotify's queue left out
    NSMutableSet<NSString *> *_asked;
    __weak id<SGRQueuePlayer> _observed;
    SGRQueueView *_held;                                      // itself, off screen, until the edits on their way are written
    BOOL _asking, _scrolled;
    BOOL _placing;                                            // the list moves by this view's hand
    SGAutoplay _autoplay;                                     // Spotify's setting as it is shown, unavailable for an episode
    BOOL _autoplayWasOff;                                     // since the list opened: its heading stays under the finger
    __weak UISwitch *_switch;
    CGFloat _height;                                          // of all rows, as it was measured last
    CGFloat _next;                                            // where what comes begins, down the list
    CGFloat _leadInset, _trailInset;                          // extra horizontal width absorbed when expanding to the window edge
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _songs = [NSMutableDictionary dictionary];
    _asked = [NSMutableSet set];
    _played = @[];
    __weak SGRQueueView *weakSelf = self;
    _editor = [[SGQueueEditor alloc] initWithPlayer:self changed:^{ [weakSelf changed]; }];

    UICollectionViewCompositionalLayout *layout = [[UICollectionViewCompositionalLayout alloc]
        initWithSectionProvider:^(NSInteger index, id<NSCollectionLayoutEnvironment> environment) { return [weakSelf section:index in:environment]; }];
    _list = [[SGRQueueList alloc] initWithFrame:self.bounds collectionViewLayout:layout];
    _list.backgroundColor = UIColor.clearColor;
    _list.showsVerticalScrollIndicator = NO;
    _list.alwaysBounceVertical = YES;
    _list.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    _list.prefetchingEnabled = NO;   // a row made ahead is not among the visible ones that a late cover or name is put in
    _list.delegate = self;
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;   // its menu's too, on a phone in light mode
    SGRHideTopEdge(_list);
    [_list addGestureRecognizer:[SGRQueueHold new]];
    [self addSubview:_list];
    // Songs go out of sight under the title and over the progress bar without a line. On this view, not on the list, whose
    // layer moves as it scrolls.
    _fade = [CAGradientLayer layer];
    _fade.colors = @[(id)UIColor.clearColor.CGColor, (id)UIColor.blackColor.CGColor, (id)UIColor.blackColor.CGColor, (id)UIColor.clearColor.CGColor];
    self.layer.mask = _fade;

    _empty = [UILabel new];
    _empty.text = SGL(@"Nothing plays after this");
    _empty.textColor = SGRSecondary();
    _empty.textAlignment = NSTextAlignmentCenter;
    _empty.numberOfLines = 0;
    _empty.hidden = YES;
    [self addSubview:_empty];
    [self makeSource];
    return self;
}

- (void)makeSource {
    __weak SGRQueueView *weakSelf = self;
    UICollectionViewCellRegistration *rows = [UICollectionViewCellRegistration registrationWithCellClass:SGRQueueCell.class
        configurationHandler:^(SGRQueueCell *cell, NSIndexPath *path, NSString *identifier) { [weakSelf fill:cell with:identifier]; }];
    UICollectionViewSupplementaryRegistration *headers = [UICollectionViewSupplementaryRegistration
        registrationWithSupplementaryClass:UICollectionViewListCell.class elementKind:UICollectionElementKindSectionHeader
        configurationHandler:^(UICollectionViewListCell *header, NSString *kind, NSIndexPath *path) { [weakSelf fillHeader:header at:path.section]; }];
    _source = [[UICollectionViewDiffableDataSource alloc] initWithCollectionView:_list cellProvider:^(UICollectionView *list, NSIndexPath *path, id identifier) {
        return [list dequeueConfiguredReusableCellWithRegistration:rows forIndexPath:path item:identifier];
    }];
    _source.supplementaryViewProvider = ^(UICollectionView *list, NSString *kind, NSIndexPath *path) {
        return [list dequeueConfiguredReusableSupplementaryViewWithRegistration:headers forIndexPath:path];
    };
    _source.reorderingHandlers.canReorderItemHandler = ^BOOL(NSString *identifier) { return ![identifier hasPrefix:@"<"]; };
    _source.reorderingHandlers.didReorderHandler = ^(NSDiffableDataSourceTransaction *transaction) { [weakSelf dropped:transaction]; };
}

- (NSInteger)partAt:(NSInteger)section {
    return [_source sectionIdentifierForIndex:section].integerValue;
}

- (NSCollectionLayoutSection *)section:(NSInteger)index in:(id<NSCollectionLayoutEnvironment>)environment {
    UICollectionLayoutListConfiguration *list = [[UICollectionLayoutListConfiguration alloc] initWithAppearance:UICollectionLayoutListAppearancePlain];
    list.backgroundColor = UIColor.clearColor;
    list.showsSeparators = NO;
    list.headerMode = UICollectionLayoutListHeaderModeSupplementary;
    list.headerTopPadding = 0;
    if ([self partAt:index] != kPlayed) {
        __weak SGRQueueView *weakSelf = self;
        list.trailingSwipeActionsConfigurationProvider = ^UISwipeActionsConfiguration *(NSIndexPath *path) { return [weakSelf swipeAt:path]; };
    }
    NSCollectionLayoutSection *section = [NSCollectionLayoutSection sectionWithListConfiguration:list layoutEnvironment:environment];
    // They have no ground of their own, so rows would show through one that stayed.
    for (NSCollectionLayoutBoundarySupplementaryItem *header in section.boundarySupplementaryItems) header.pinToVisibleBounds = NO;
    section.contentInsets = NSDirectionalEdgeInsetsMake(0, 0, 12, 0);
    return section;
}

#pragma mark rows

- (CGFloat)leadMargin { return _margin + _leadInset; }
- (CGFloat)trailMargin { return _margin + _trailInset; }

- (void)targetListFrame:(CGRect *)outList leadInset:(CGFloat *)outLead trailInset:(CGFloat *)outTrail forBounds:(CGRect)bounds {
    CGRect frame = bounds;
    CGRect wrap = fullWidthRectInView(self, bounds);
    CGFloat extra = wrap.size.width - bounds.size.width;
    BOOL expand = (extra > 0.5 && extra <= 48.0);
    if (expand) frame = wrap;
    if (outList) *outList = frame;
    if (!expand) {
        if (outLead) *outLead = 0;
        if (outTrail) *outTrail = 0;
        return;
    }
    CGFloat left = MAX(0.0, bounds.origin.x - frame.origin.x);
    CGFloat right = MAX(0.0, CGRectGetMaxX(frame) - CGRectGetMaxX(bounds));
    BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    if (outLead) *outLead = rtl ? right : left;
    if (outTrail) *outTrail = rtl ? left : right;
}

- (void)applyContainerMarginsToCell:(UICollectionViewListCell *)cell lead:(CGFloat *)outLead trail:(CGFloat *)outTrail {
    CGFloat lead = [self leadMargin];
    CGFloat trail = [self trailMargin];
    // Match Music.app: apply container margins directly to the cell so the reorder accessory aligns under header controls.
    cell.insetsLayoutMarginsFromSafeArea = NO;
    cell.preservesSuperviewLayoutMargins = NO;
    cell.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(0, lead, 0, trail);
    if (outLead) *outLead = lead;
    if (outTrail) *outTrail = trail;
}

- (NSURL *)coverOf:(SPTPlayerTrack *)track {
    return SGTrackPicture(track.metadata, YES) ?: _songs[SGURIString(track.URI) ?: @""].cover;
}

- (void)fill:(SGRQueueCell *)cell with:(NSString *)identifier {
    cell.identifier = identifier;
    SPTPlayerTrack *track = _tracks[identifier];
    SGRQueueSong *song = _songs[SGURIString(track.URI) ?: @""];
    NSString *by = track.artistName.length ? track.artistName : isEpisode(SGURIString(track.URI)) ? track.metadata[@"album_title"] : nil;
    BOOL played = [identifier hasPrefix:@"<"];
    BOOL large = UIContentSizeCategoryIsAccessibilityCategory(self.traitCollection.preferredContentSizeCategory);
    UIListContentConfiguration *content = UIListContentConfiguration.subtitleCellConfiguration;
    content.text = track.trackTitle.length ? track.trackTitle : song.title ?: @" ";   // a row keeps its height until the name is there
    content.secondaryText = by.length ? by : song.artist ?: @" ";
    content.textProperties.font = SGRFont(UIFontTextStyleBody, UIFontWeightRegular, UIContentSizeCategoryAccessibilityExtraLarge);
    content.textProperties.color = played ? SGRSecondary() : SGRPrimary();
    content.textProperties.numberOfLines = large ? 3 : 1;
    content.secondaryTextProperties.font = SGRFont(UIFontTextStyleSubheadline, UIFontWeightRegular, UIContentSizeCategoryAccessibilityExtraLarge);
    content.secondaryTextProperties.color = SGRSecondary();
    content.secondaryTextProperties.numberOfLines = large ? 2 : 1;
    content.textToSecondaryTextVerticalPadding = 1;
    content.imageToTextPadding = 12;
    content.imageProperties.maximumSize = content.imageProperties.reservedLayoutSize = CGSizeMake(kCover, kCover);
    content.imageProperties.cornerRadius = SGRRadiusThumb;
    CGFloat leadMargin = 0, trailMargin = 0;
    [self applyContainerMarginsToCell:cell lead:&leadMargin trail:&trailMargin];
    content.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(kRowPadding, leadMargin, kRowPadding, played ? trailMargin : 8);
    // Text that large has the row to itself.
    content.image = large ? nil : SGNoSongCover();
    NSURL *address = large ? nil : [self coverOf:track];
    __block BOOL now = YES;
    __weak SGRQueueView *weakSelf = self;
    if (address) SGSongCover(address, ^(UIImage *cover) {
        if (now) content.image = cover;
        else [weakSelf again:address];
    });
    now = NO;
    cell.contentConfiguration = content;
    cell.swipeMargin = leadMargin;
    NSString *trackAddress = SGURIString(track.URI);
    BOOL swipeEnabled = ([trackAddress hasPrefix:@"spotify:track:"] || isEpisode(trackAddress));
    cell.queueSwipeEnabled = swipeEnabled;
    if (swipeEnabled) {
        cell.willBeginSwipe = ^(SGRQueueCell *active) { [weakSelf closeSwipesExcept:active]; };
        cell.onQueue = ^(SGRQueueCell *active) {
            SGRQueueView *view = weakSelf;
            if (!view || !active.identifier) return;
            NSString *addr = SGURIString(view->_tracks[active.identifier].URI);
            if (addr.length) [view add:addr notifySuccess:NO];
        };
    } else {
        cell.willBeginSwipe = nil;
        cell.onQueue = nil;
    }
    cell.configurationUpdateHandler = ^(UICollectionViewCell *shown, UICellConfigurationState *state) {
        UIBackgroundConfiguration *ground = UIBackgroundConfiguration.clearConfiguration;
        if (state.isHighlighted || state.cellDragState != UICellConfigurationDragStateNone) ground.backgroundColor = [UIColor colorWithWhite:1 alpha:0.1];
        shown.backgroundConfiguration = ground;
    };
    cell.accessibilityTraits |= UIAccessibilityTraitButton;
    cell.actions = ^{ return [weakSelf spokenFor:identifier] ?: @[]; };
    if (played) {
        if (cell.accessories.count) cell.accessories = @[];
        return;
    }
    if (!cell.accessories.count) {
        UICellAccessoryReorder *handle = [UICellAccessoryReorder new];
        handle.displayedState = UICellAccessoryDisplayedAlways;
        handle.showsVerticalSeparator = NO;
        handle.tintColor = SGRTertiary();
        cell.accessories = @[handle];
    }
}

// The menu's actions, and the handle's two.
- (NSArray<UIAccessibilityCustomAction *> *)spokenFor:(NSString *)identifier {
    __weak SGRQueueView *weakSelf = self;
    NSMutableArray<UIAccessibilityCustomAction *> *spoken = [NSMutableArray array];
    NSString *(^now)(void) = [self keyLater:identifier];
    NSString *address = SGURIString(_tracks[identifier ?: @""].URI);
    BOOL upcomingQueueable = ![identifier hasPrefix:@"<"]
                          && ([address hasPrefix:@"spotify:track:"] || isEpisode(address));
    if (upcomingQueueable) {
        [spoken addObject:[[UIAccessibilityCustomAction alloc] initWithName:SGL(@"Add to Queue") image:[UIImage systemImageNamed:@"text.line.last.and.arrowtriangle.forward"]
                                                             actionHandler:^BOOL(UIAccessibilityCustomAction *action) {
            [weakSelf add:address];
            return YES;
        }]];
    }
    if (![identifier hasPrefix:@"<"]) [spoken addObjectsFromArray:@[
        [[UIAccessibilityCustomAction alloc] initWithName:SGL(@"Move up") actionHandler:^BOOL(UIAccessibilityCustomAction *action) { return [weakSelf step:now() by:-1]; }],
        [[UIAccessibilityCustomAction alloc] initWithName:SGL(@"Move down") actionHandler:^BOOL(UIAccessibilityCustomAction *action) { return [weakSelf step:now() by:1]; }],
    ]];
    for (NSArray<UIAction *> *group in [self menuFor:identifier]) for (UIAction *item in group)
        [spoken addObject:[[UIAccessibilityCustomAction alloc] initWithName:item.title image:item.image actionHandler:^BOOL(UIAccessibilityCustomAction *action) {
            [item performWithSender:nil target:nil];
            return YES;
        }]];
    return spoken;
}

// Fills the rows on screen that show the picture at `cover`, or all of them once songs are named. Not through the source,
// where a new snapshot would drop a row that is under the finger.
- (void)again:(NSURL *)cover {
    for (SGRQueueCell *cell in _list.visibleCells) {
        SPTPlayerTrack *track = _tracks[cell.identifier ?: @""];
        if (track && (!cover || [[self coverOf:track] isEqual:cover])) [self fill:cell with:cell.identifier];
    }
}

- (NSString *)titleOf:(NSInteger)part {
    if (part == kPlayed) return SGL(@"Recently played");
    if (part == SGQueuePartQueued) return SGL(@"Queued");
    return part == SGQueuePartAutoplay ? SGL(@"Autoplay") : SGL(@"Continue playing");
}

- (void)fillHeader:(UICollectionViewListCell *)header at:(NSInteger)section {
    NSInteger part = [self partAt:section];
    BOOL large = UIContentSizeCategoryIsAccessibilityCategory(self.traitCollection.preferredContentSizeCategory);
    UIListContentConfiguration *content = UIListContentConfiguration.plainHeaderConfiguration;
    content.text = [self titleOf:part];
    content.textProperties.font = SGRFont(UIFontTextStyleTitle3, UIFontWeightSemibold, UIContentSizeCategoryAccessibilityLarge);
    content.textProperties.color = SGRPrimary();
    content.textProperties.numberOfLines = large ? 2 : 1;
    id name = part == SGQueuePartComing ? SGPlayerState().contextMetadata[@"context_description"] : nil;
    if ([name isKindOfClass:NSString.class] && [name length]) content.secondaryText = [NSString stringWithFormat:SGL(@"From %@"), name];
    content.secondaryTextProperties.font = SGRFont(UIFontTextStyleSubheadline, UIFontWeightRegular, UIContentSizeCategoryAccessibilityLarge);
    content.secondaryTextProperties.color = SGRSecondary();
    content.secondaryTextProperties.numberOfLines = large ? 2 : 1;
    content.textToSecondaryTextVerticalPadding = 1;
    CGFloat leadMargin = 0, trailMargin = 0;
    [self applyContainerMarginsToCell:header lead:&leadMargin trail:&trailMargin];
    content.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(12, leadMargin, 6, trailMargin);
    header.contentConfiguration = content;
    header.backgroundConfiguration = UIBackgroundConfiguration.clearConfiguration;
    header.accessibilityTraits = UIAccessibilityTraitHeader;
    __weak SGRQueueView *weakSelf = self;
    if (part == SGQueuePartAutoplay && _autoplay != SGAutoplayUnavailable) {
        SGRQueueSwitch *end = [SGRQueueSwitch new];
        end.control.on = _autoplay == SGAutoplayOn;
        [end.control addAction:[UIAction actionWithHandler:^(UIAction *action) { [weakSelf setAutoplay:((UISwitch *)action.sender).on]; }]
              forControlEvents:UIControlEventValueChanged];
        [end sizeToFit];
        _switch = end.control;
        UICellAccessoryCustomView *trailing = [[UICellAccessoryCustomView alloc] initWithCustomView:end placement:UICellAccessoryPlacementTrailing];
        trailing.maintainsFixedSize = YES;
        trailing.reservedLayoutWidth = end.bounds.size.width;   // without it UIKit centers the switch where a glyph would stand
        header.accessories = @[trailing];
        return;
    }
    if (part != SGQueuePartQueued) { header.accessories = @[]; return; }
    UIButtonConfiguration *look = UIButtonConfiguration.plainButtonConfiguration;
    look.attributedTitle = [[NSAttributedString alloc] initWithString:SGL(@"Clear queue") attributes:@{
        NSFontAttributeName: SGRFont(UIFontTextStyleSubheadline, UIFontWeightRegular, UIContentSizeCategoryAccessibilityLarge)}];
    look.baseForegroundColor = SGRSecondary();
    look.contentInsets = NSDirectionalEdgeInsetsMake(15, 12, 9, 0);   // on the title's line, whose margins are 12 and 6
    UIButton *clear = [UIButton buttonWithConfiguration:look primaryAction:[UIAction actionWithHandler:^(UIAction *action) { [weakSelf clear]; }]];
    UICellAccessoryCustomView *trailing = [[UICellAccessoryCustomView alloc] initWithCustomView:clear placement:UICellAccessoryPlacementTrailing];
    header.accessories = @[trailing];
}

// The header that names the album or playlist, which can change while its section stays.
- (void)nameContext { [self fillHeaderOf:SGQueuePartComing]; }

- (void)fillHeaderOf:(NSInteger)part {
    for (NSIndexPath *path in [_list indexPathsForVisibleSupplementaryElementsOfKind:UICollectionElementKindSectionHeader]) {
        if ([self partAt:path.section] != part) continue;
        [self fillHeader:(UICollectionViewListCell *)[_list supplementaryViewForElementKind:UICollectionElementKindSectionHeader atIndexPath:path] at:path.section];
    }
}

- (void)playerStateDidChange:(SPTPlayerState *)state {
    if (!self.window) return;
    [self nameContext];
    [self followAutoplay];
}

#pragma mark Autoplay

// Spotify's own page, another device or the switch changed it, or the account's other values did.
- (void)productState:(id)state stateDidChange:(id)change {
    [self followAutoplay];
}

// It is a setting for music.
- (SGAutoplay)autoplayHere {
    return isEpisode(SGURIString(SGPlayerState().track.URI)) ? SGAutoplayUnavailable : SGAutoplayNow();
}

- (void)followAutoplay {
    // Before Spotify's queue has been read there is nothing to show.
    if (self.window && _tracks && [self autoplayHere] != _autoplay) [self show];
}

- (void)showAutoplayAfter:(SGAutoplay)shown {
    if (_autoplay == shown) return;
    SGLog(@"redesign queue: autoplay is %@", _autoplay == SGAutoplayOn ? @"on" : _autoplay == SGAutoplayOff ? @"off" : @"not the listener's to change here");
    // The one switch moves; a header made anew would cut that short, and lose VoiceOver's place.
    if (_autoplay == SGAutoplayUnavailable || shown == SGAutoplayUnavailable) [self fillHeaderOf:SGQueuePartAutoplay];
    else [_switch setOn:_autoplay == SGAutoplayOn animated:YES];
}

- (void)setAutoplay:(BOOL)on {
    __weak SGRQueueView *weakSelf = self;
    SGSetAutoplay(on, ^(SGAutoplayChange change) {
        if (change == SGAutoplaySaved) return;
        SGRQueueView *view = weakSelf;
        if (view) [view->_switch setOn:SGAutoplayNow() == SGAutoplayOn animated:YES];
        BOOL refused = change == SGAutoplayRefused;
        [SGAlbumQueueNotice showIn:nil title:refused ? SGL(@"Could not change Autoplay") : SGL(@"Autoplay was not saved")
                            detail:refused ? nil : SGL(@"It can change back later.") symbol:@"exclamationmark.circle"];
    });
}

#pragma mark what is shown

- (void)changed {
    if (self.window) [self show];
    else if (!_editor.busy) [self unobserve];
}

- (void)show {
    NSMutableDictionary<NSString *, SPTPlayerTrack *> *tracks = [NSMutableDictionary dictionary];
    NSDiffableDataSourceSnapshot<NSNumber *, NSString *> *snapshot = [NSDiffableDataSourceSnapshot new];
    NSMutableArray<NSString *> *played = [NSMutableArray array];
    for (SPTPlayerTrack *track in _played) {
        if ([SGURIString(track.URI) hasPrefix:@"spotify:ad:"]) continue;
        // Counted from the first, so a song that ends adds a row and renames none.
        NSString *identifier = [NSString stringWithFormat:@"<%lu %@", (unsigned long)played.count, track.UID.length ? track.UID : SGURIString(track.URI)];
        tracks[identifier] = track;
        [played addObject:identifier];
    }
    if (played.count) {
        [snapshot appendSectionsWithIdentifiers:@[@(kPlayed)]];
        [snapshot appendItemsWithIdentifiers:played];
    }
    SGAutoplay shown = _autoplay;
    _autoplay = [self autoplayHere];
    if (_autoplay == SGAutoplayOff) _autoplayWasOff = YES;
    BOOL comes = NO;
    for (NSInteger part = SGQueuePartQueued; part < SGQueuePartHidden; part++) {
        NSMutableArray<NSString *> *keys = [NSMutableArray array];
        for (SGQueueEntry *entry in _editor.entries) {
            if (entry.part != part) continue;
            tracks[entry.key] = entry.track;
            [keys addObject:entry.key];
        }
        if (keys.count) comes = YES;
        // Without its switch there would be no way back from off.
        else if (part != SGQueuePartAutoplay || !_autoplayWasOff || _autoplay == SGAutoplayUnavailable) continue;
        [snapshot appendSectionsWithIdentifiers:@[@(part)]];
        [snapshot appendItemsWithIdentifiers:keys];
    }
    NSDictionary<NSString *, SPTPlayerTrack *> *old = _tracks;
    _tracks = tracks;
    _empty.hidden = comes;
    NSDiffableDataSourceSnapshot<NSNumber *, NSString *> *before = _source.snapshot;
    BOOL same = [before.sectionIdentifiers isEqualToArray:snapshot.sectionIdentifiers];
    for (NSNumber *section in same ? snapshot.sectionIdentifiers : @[])
        same = same && [[before itemIdentifiersInSectionWithIdentifier:section] isEqualToArray:[snapshot itemIdentifiersInSectionWithIdentifier:section]];
    if (same) {
        [self nameContext];
        [self showAutoplayAfter:shown];
        return;
    }
    _placing = YES;
    // A row under the finger would be dropped into a list that is no longer there.
    [_list cancelInteractiveMovement];
    // Another song plays: the rows on screen stay where they are, so only an edit is animated.
    BOOL edit = before.numberOfItems && [before indexOfSectionIdentifier:@(kPlayed)] == [snapshot indexOfSectionIdentifier:@(kPlayed)]
             && (!played.count || [[before itemIdentifiersInSectionWithIdentifier:@(kPlayed)] isEqualToArray:played]);
    CGFloat from = _next, y = 0;
    NSString *kept = _scrolled && !edit ? [self rowKeptIn:snapshot of:old at:&y] : nil;
    [_source applySnapshot:snapshot animatingDifferences:edit && self.window && !SGRReduceMotion()];
    [self settle];
    _placing = YES;
    if (kept) _list.contentOffset = CGPointMake(0, MAX(0, CGRectGetMinY([_list layoutAttributesForItemAtIndexPath:[_source indexPathForItemIdentifier:kept]].frame) - y));
    else if (_scrolled && !edit && before.numberOfItems) _list.contentOffset = CGPointMake(0, MAX(0, _list.contentOffset.y + _next - from));
    _placing = NO;
    [self nameContext];
    [self showAutoplayAfter:shown];
}

// The first row on screen that `snapshot` has too, and how far under the list's top it is. A played song is known by its UID:
// where Spotify drops the oldest one, the others are counted anew.
- (NSString *)rowKeptIn:(NSDiffableDataSourceSnapshot<NSNumber *, NSString *> *)snapshot of:(NSDictionary<NSString *, SPTPlayerTrack *> *)old at:(CGFloat *)y {
    for (NSIndexPath *path in [_list.indexPathsForVisibleItems sortedArrayUsingSelector:@selector(compare:)]) {
        NSString *row = [_source itemIdentifierForIndexPath:path], *kept = nil;
        if (![row hasPrefix:@"<"]) kept = [snapshot indexOfItemIdentifier:row ?: @""] == NSNotFound ? nil : row;
        else if (old[row].UID.length && [snapshot indexOfSectionIdentifier:@(kPlayed)] != NSNotFound)
            for (NSString *played in [snapshot itemIdentifiersInSectionWithIdentifier:@(kPlayed)])
                if ([_tracks[played].UID isEqualToString:old[row].UID]) kept = played;
        if (!kept) continue;
        *y = CGRectGetMinY([_list layoutAttributesForItemAtIndexPath:path].frame) - _list.contentOffset.y;
        return kept;
    }
    return nil;
}

// What comes is at the top until the listener scrolls, with what played above it, out of sight.
- (void)settle {
    _placing = YES;
    [_list layoutIfNeeded];
    // Rows that come on screen are measured only then, which moves what is under them.
    for (int pass = 0; pass < 3; pass++) {
        NSArray<NSNumber *> *sections = _source.snapshot.sectionIdentifiers;
        NSInteger first = [sections.firstObject integerValue] == kPlayed ? 1 : 0;
        CGFloat all = _list.contentSize.height;
        _next = first == 0 ? 0 : all;
        if (first && first < (NSInteger)sections.count)
            _next = CGRectGetMinY([_list layoutAttributesForSupplementaryElementOfKind:UICollectionElementKindSectionHeader atIndexPath:[NSIndexPath indexPathForItem:0 inSection:first]].frame);
        CGFloat foot = MAX(kFade, _list.bounds.size.height - (all - _next));
        if (fabs(_list.contentInset.bottom - foot) > 0.5) _list.contentInset = UIEdgeInsetsMake(0, 0, foot, 0);
        if (!_scrolled && fabs(_list.contentOffset.y - _next) > 0.5) _list.contentOffset = CGPointMake(0, _next);
        [_list layoutIfNeeded];
        _height = _list.contentSize.height;
        if (fabs(_height - all) < 0.5) break;
    }
    _placing = NO;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect bounds = self.bounds;
    CGFloat height = bounds.size.height;
    if (height < 1) return;
    CGRect listFrame;
    CGFloat leadInset = 0, trailInset = 0;
    [self targetListFrame:&listFrame leadInset:&leadInset trailInset:&trailInset forBounds:bounds];
    if (_list.insetsLayoutMarginsFromSafeArea) _list.insetsLayoutMarginsFromSafeArea = NO;
    BOOL insetsChanged = fabs(leadInset - _leadInset) > 0.5 || fabs(trailInset - _trailInset) > 0.5;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _fade.frame = listFrame;
    _fade.locations = @[@0, @(kFade / 2 / height), @(1 - kFade / height), @1];
    [CATransaction commit];
    _placing = YES;
    if (!CGRectEqualToRect(_list.frame, listFrame)) _list.frame = listFrame;
    if (insetsChanged) {
        _leadInset = leadInset;
        _trailInset = trailInset;
        __weak SGRQueueView *weakSelf = self;
        dispatch_async(dispatch_get_main_queue(), ^{
            SGRQueueView *view = weakSelf;
            if (!view || view->_list.isDragging || view->_list.isDecelerating || view->_list.hasActiveDrag || SGRListHasInteractiveMovement(view->_list)) return;
            [view->_list reloadData];
        });
    }
    _empty.font = SGRFont(UIFontTextStyleBody, UIFontWeightRegular, UIContentSizeCategoryAccessibilityExtraLarge);
    _empty.frame = CGRectInset(bounds, _margin, 0);
    [self settle];
}

- (void)setMargin:(CGFloat)margin {
    if (_margin == margin) return;
    _margin = margin;
    [_list reloadData];
}

- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    if (!previous) return;
    BOOL sizeChanged = ![previous.preferredContentSizeCategory isEqualToString:self.traitCollection.preferredContentSizeCategory];
    BOOL weightChanged = previous.legibilityWeight != self.traitCollection.legibilityWeight;
    BOOL dirChanged = previous.layoutDirection != self.traitCollection.layoutDirection;
    if (!sizeChanged && !weightChanged && !dirChanged) return;
    BOOL prevLarge = UIContentSizeCategoryIsAccessibilityCategory(previous.preferredContentSizeCategory);
    BOOL currLarge = UIContentSizeCategoryIsAccessibilityCategory(self.traitCollection.preferredContentSizeCategory);
    [_list.collectionViewLayout invalidateLayout];
    if (prevLarge != currLarge || dirChanged) [_list reloadData];
    [self setNeedsLayout];
}

// Listens to Spotify only while on screen, or until the edits made there are in its queue.
- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (!self.window) {
        if (_editor.busy) _held = self;
        else [self unobserve];
        return;
    }
    _held = nil;
    if (!_observed) {
        id<SGRQueuePlayer> player = SGPlayer();
        _observed = player;
        [player addPlayerQueueObserver:self];
        SGAddPlayerStateObserver(self);
        SGAddAutoplayObserver(self);
    }
    [_editor reload];
    [self setNeedsLayout];
}

- (void)unobserve {
    [_observed removePlayerQueueObserver:self];
    _observed = nil;
    SGRemoveAutoplayObserver(self);
    // Not in the middle of the editor's own work.
    if (_held) dispatch_async(dispatch_get_main_queue(), ^{ if (!self.window) self->_held = nil; });
}

- (void)dealloc {
    [_observed removePlayerQueueObserver:self];
}

#pragma mark Spotify

- (void)player:(id)player queueDidChange:(SPTPlayerQueueImplementation *)queue {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!self->_observed || ![queue respondsToSelector:@selector(nextTracks)]) return;
        self->_played = queue.prevTracks ?: @[];
        [self->_editor queueIs:queue.nextTracks ?: @[]];
    });
}

- (void)readQueue:(void (^)(id, NSArray<SPTPlayerTrack *> *))done {
    [(id<SGRQueuePlayer>)SGPlayer() getQueueWithCallback:^(SPTPlayerQueueImplementation *queue) {
        dispatch_async(dispatch_get_main_queue(), ^{
            self->_played = queue.prevTracks ?: @[];
            // One of an earlier song is shown and not written to: Spotify's next report is on its way. Nor is a Jam's or
            // the DJ's that began since.
            NSString *playing = SGPlayerState().track.UID;
            done(playing && [queue.track.UID isEqualToString:playing] && SGRPlayerQueueFits() ? queue : nil, queue.nextTracks ?: @[]);
        });
    }];
}

// Match Spotify Queue_ViewImpl so core and Connect accept queue mutations on restricted contexts.
static id SGRSendQueueUpdate(id<SGRQueuePlayer> player, SPTPlayerQueueImplementation *edited) {
    Class optionsClass = NSClassFromString(@"SPTCommandOptions");
    id options = optionsClass ? [optionsClass new] : nil;
    SEL setOverride = NSSelectorFromString(@"setOverrideRestrictions:");
    if (options && [options respondsToSelector:setOverride])
        ((void (*)(id, SEL, BOOL))objc_msgSend)(options, setOverride, YES);
    SEL setQueueOptLog = NSSelectorFromString(@"setQueue:options:loggingParams:");
    if ([player respondsToSelector:setQueueOptLog])
        return ((id (*)(id, SEL, id, id, id))objc_msgSend)(player, setQueueOptLog, edited, options, nil);
    SEL setQueueOpt = NSSelectorFromString(@"setQueue:options:");
    if ([player respondsToSelector:setQueueOpt])
        return ((id (*)(id, SEL, id, id))objc_msgSend)(player, setQueueOpt, edited, options);
    return [player setQueue:edited];
}

- (void)write:(NSArray<SPTPlayerTrack *> *)next in:(SPTPlayerQueueImplementation *)queue done:(void (^)(BOOL))done {
    SPTPlayerQueueImplementation *edited = [queue copy];
    edited.nextTracks = next;
    SGLog(@"redesign queue: from %lu to %lu songs", (unsigned long)queue.nextTracks.count, (unsigned long)next.count);
    id task = SGRSendQueueUpdate(SGPlayer(), edited);
    if (!task) {
        SGLog(@"redesign queue: Spotify returned no task for setQueue");
        done(NO);
        return;
    }
    if (![task respondsToSelector:@selector(addCallback:)] || ![task respondsToSelector:@selector(addErrorCallback:)]) {
        done(YES);
        return;
    }
    [(SPTask *)task addCallback:^(id value) { dispatch_async(dispatch_get_main_queue(), ^{ done(YES); }); }];
    [(SPTask *)task addErrorCallback:^(NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            SGLog(@"redesign queue: Spotify refused the change: %@", SGErrorCode(error));
            done(NO);
        });
    }];
}

- (void)add:(SPTPlayerTrack *)track done:(void (^)(BOOL))done {
    SPTask *task = [(id<SGRQueuePlayer>)SGPlayer() addToQueue:track];
    [task addCallback:^(id value) { dispatch_async(dispatch_get_main_queue(), ^{ done(YES); }); }];
    [task addErrorCallback:^(NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            SGLog(@"redesign queue: Spotify did not add a song: %@", SGErrorCode(error));
            done(NO);
        });
    }];
}

- (void)after:(double)seconds do:(dispatch_block_t)block {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(seconds * NSEC_PER_SEC)), dispatch_get_main_queue(), block);
}

// Whether the server knows more of a song or an episode than the queue has: Spotify gives those far down it as an address alone.
static BOOL lacks(SPTPlayerTrack *track) {
    NSString *address = SGURIString(track.URI);
    return !track.trackTitle.length && ([address hasPrefix:@"spotify:track:"] || isEpisode(address));
}

// The songs and episodes without a name from `path` on, together, each asked for once while the list is open.
- (void)nameFrom:(NSIndexPath *)path {
    _asking = NO;
    NSMutableArray<NSString *> *addresses = [NSMutableArray array];
    NSArray<NSString *> *all = _source.snapshot.itemIdentifiers;
    NSUInteger from = [all indexOfObject:[_source itemIdentifierForIndexPath:path] ?: @""];
    for (NSUInteger i = from; i < all.count && addresses.count < kAskedAtOnce; i++) {
        NSString *address = SGURIString(_tracks[all[i]].URI);
        if (!lacks(_tracks[all[i]]) || [_asked containsObject:address]) continue;
        [_asked addObject:address];
        [addresses addObject:address];
    }
    NSIndexSet *episodes = [addresses indexesOfObjectsPassingTest:^BOOL(NSString *address, NSUInteger i, BOOL *stop) { return isEpisode(address); }];
    [self name:[addresses objectsAtIndexes:episodes] as:SGMetadataEpisode];
    [addresses removeObjectsAtIndexes:episodes];
    [self name:addresses as:SGMetadataTrack];
}

- (void)name:(NSArray<NSString *> *)addresses as:(uint64_t)wanted {
    if (!addresses.count) return;
    __weak SGRQueueView *weakSelf = self;
    SGSpotifyMetadata(SGMetadataRequest(addresses, @[@(wanted)]), ^(NSData *data, NSInteger status, NSError *error) {
        NSMutableDictionary<NSString *, SGRQueueSong *> *songs = [NSMutableDictionary dictionary];
        SGMetadataEach(data, ^(NSString *uri, uint64_t kind, NSArray<SGPBField *> *message) {
            if (kind == wanted) songs[uri] = kind == SGMetadataEpisode ? episodeIn(message) : songIn(message);
        });
        dispatch_async(dispatch_get_main_queue(), ^{
            SGRQueueView *view = weakSelf;
            if (!view) return;
            if (!songs.count) SGLog(@"redesign queue: %lu songs not named, status %ld", (unsigned long)addresses.count, (long)status);
            [view->_songs addEntriesFromDictionary:songs];
            [view again:nil];
        });
    });
}

#pragma mark the listener

- (void)collectionView:(UICollectionView *)list willDisplayCell:(UICollectionViewCell *)cell forItemAtIndexPath:(NSIndexPath *)path {
    NSString *identifier = [_source itemIdentifierForIndexPath:path], *address = SGURIString(_tracks[identifier ?: @""].URI);
    if (_asking || !lacks(_tracks[identifier ?: @""]) || [_asked containsObject:address]) return;
    _asking = YES;   // the rows that come up with this one are asked for with it
    dispatch_async(dispatch_get_main_queue(), ^{ [self nameFrom:path]; });
}

// By a finger, VoiceOver, or a row held at the edge. UIKit moves the list as well, when a row or a heading turns out
// taller than it had guessed.
- (void)scrollViewDidScroll:(UIScrollView *)scroll {
    if (_placing) return;
    if (scroll.isTracking || scroll.isDecelerating || fabs(scroll.contentSize.height - _height) < 0.5) { _scrolled = YES; return; }
    _height = scroll.contentSize.height;
    [self setNeedsLayout];
}

- (void)collectionView:(UICollectionView *)list didSelectItemAtIndexPath:(NSIndexPath *)path {
    [list deselectItemAtIndexPath:path animated:YES];
    [self closeSwipesExcept:nil];
    NSString *identifier = [_source itemIdentifierForIndexPath:path];
    SPTPlayerTrack *track = _tracks[identifier ?: @""];
    if (!track) return;
    SGPlayFeedback(SGFeedbackSkip);
    _scrolled = NO;
    id<SGRQueuePlayer> player = SGPlayer();
    if ([identifier hasPrefix:@"<"]) [player skipToPreviousTrackWithOptions:nil track:track];
    else [player skipToNextTrackWithOptions:nil track:track];
}

// A song stays in its own part (SGQueueEdit.h).
- (NSIndexPath *)collectionView:(UICollectionView *)list targetIndexPathForMoveOfItemFromOriginalIndexPath:(NSIndexPath *)from
             atCurrentIndexPath:(NSIndexPath *)current toProposedIndexPath:(NSIndexPath *)proposed {
    if (proposed.section == from.section) return proposed;
    return [NSIndexPath indexPathForItem:proposed.section < from.section ? 0 : [list numberOfItemsInSection:from.section] - 1 inSection:from.section];
}

- (void)dropped:(NSDiffableDataSourceTransaction *)transaction {
    // Of two neighbors that changed places it can name either, which comes to the same order.
    NSOrderedCollectionChange<NSString *> *moved = transaction.difference.insertions.firstObject;
    NSString *key = moved.object;
    NSDiffableDataSourceSnapshot<NSNumber *, NSString *> *after = transaction.finalSnapshot;
    if (!key) return;
    NSArray<NSString *> *part = [after itemIdentifiersInSectionWithIdentifier:[after sectionIdentifierForSectionContainingItemIdentifier:key]];
    NSUInteger place = [part indexOfObject:key];
    SGPlayFeedback(SGFeedbackRelease);
    // Not in the middle of UIKit's own change of the list.
    dispatch_async(dispatch_get_main_queue(), ^{
        if (![self->_editor move:key after:place ? part[place - 1] : nil]) [self show];
    });
}

// The rows of the part `key` is in, nil once it is gone.
- (NSArray<NSString *> *)partOf:(NSString *)key {
    if (!key) return nil;
    NSDiffableDataSourceSnapshot<NSNumber *, NSString *> *now = _source.snapshot;
    if ([now indexOfItemIdentifier:key] == NSNotFound) return nil;
    return [now itemIdentifiersInSectionWithIdentifier:[now sectionIdentifierForSectionContainingItemIdentifier:key]];
}

- (BOOL)step:(NSString *)key by:(NSInteger)by {
    NSArray<NSString *> *part = [self partOf:key];
    if (!part) return NO;
    NSInteger place = [part indexOfObject:key], to = place + by;
    if (to < 0 || to >= (NSInteger)part.count) return NO;
    NSInteger before = by > 0 ? to : to - 1;
    return [_editor move:key after:before < 0 ? nil : part[before]];
}

- (void)closeSwipesExcept:(SGRQueueCell *)keep {
    for (UICollectionViewCell *cell in _list.visibleCells) {
        if (cell != keep && [cell isKindOfClass:SGRQueueCell.class]) [(SGRQueueCell *)cell closeSwipeAnimated:YES];
    }
}

- (void)scrollViewWillBeginDragging:(UIScrollView *)scroll {
    [self closeSwipesExcept:nil];
}

- (UISwipeActionsConfiguration *)swipeAt:(NSIndexPath *)path {
    if (SGRListHasInteractiveMovement(_list)) return [UISwipeActionsConfiguration configurationWithActions:@[]];
    NSString *key = [_source itemIdentifierForIndexPath:path];
    if (!key || [key hasPrefix:@"<"]) return [UISwipeActionsConfiguration configurationWithActions:@[]];
    __weak SGRQueueView *weakSelf = self;
    UIContextualAction *remove = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleDestructive
                                                                         title:nil
                                                                       handler:^(UIContextualAction *action, UIView *view, void (^done)(BOOL)) {
        SGRQueueView *queueView = weakSelf;
        if (!queueView) { done(NO); return; }
        [queueView remove:key];
        done(YES);
    }];
    remove.image = swipeRemoveImage();
    remove.accessibilityLabel = SGL(@"Remove");
    return [UISwipeActionsConfiguration configurationWithActions:@[remove]];
}

#pragma mark a row's menu

static UIAction *item(NSString *title, NSString *symbol, dispatch_block_t then) {
    return [UIAction actionWithTitle:title image:[UIImage systemImageNamed:symbol] identifier:nil handler:^(UIAction *action) { then(); }];
}

// The key by the time a choice is made of the song that has `key` now.
- (NSString *(^)(void))keyLater:(NSString *)key {
    NSArray<SGQueueEntry *> *then = _editor.entries;
    __weak SGRQueueView *weakSelf = self;
    return ^NSString *{
        SGRQueueView *view = weakSelf;
        return view ? SGQueueKeyNow(then, key, view->_editor.entries) : nil;
    };
}

// What a row offers, in the menu's groups. Each acts on the song itself, wherever it is by then: the queue can change while the
// menu is up.
// A file on the phone has no page and no link.
- (NSArray<NSArray<UIAction *> *> *)menuFor:(NSString *)identifier {
    SPTPlayerTrack *track = _tracks[identifier];
    if (!track) return @[];
    NSString *address = SGURIString(track.URI);
    SGRQueueSong *found = _songs[address ?: @""];
    BOOL played = [identifier hasPrefix:@"<"], song = [address hasPrefix:@"spotify:track:"], episode = isEpisode(address);
    __weak SGRQueueView *weakSelf = self;
    NSString *(^now)(void) = [self keyLater:identifier];
    NSMutableArray<UIAction *> *order = [NSMutableArray array], *places = [NSMutableArray array];
    if (played && (song || episode)) [order addObject:item(SGL(@"Add to Queue"), @"text.line.last.and.arrowtriangle.forward", ^{ [weakSelf add:address]; })];
    if (!played && ![[self partOf:identifier].firstObject isEqualToString:identifier])
        [order addObject:item(SGL(@"Move to Top"), @"arrow.up.to.line", ^{ [weakSelf moveToTop:now()]; })];
    NSString *album = SGURIString(track.metadata[@"album_uri"]) ?: found.albumURI, *artist = SGURIString(track.metadata[@"artist_uri"]) ?: found.artistURI;
    if (song && [album hasPrefix:@"spotify:album:"])
        [places addObject:item(SGL(@"Go to Album"), @"square.stack", ^{ SGOpenSpotifyURI([NSURL URLWithString:album]); })];
    if (song && [artist hasPrefix:@"spotify:artist:"])
        [places addObject:item(SGL(@"Go to Artist"), @"music.mic", ^{ SGOpenSpotifyURI([NSURL URLWithString:artist]); })];
    NSString *show = episode ? showOf(track) ?: found.showURI : nil;
    if (show) [places addObject:item(SGL(@"Go to Show"), @"square.stack", ^{ SGOpenSpotifyURI([NSURL URLWithString:show]); })];
    if (song || episode) [places addObject:item(SGL(@"Share"), @"square.and.arrow.up", ^{
        SGShareFile([NSURL URLWithString:[NSString stringWithFormat:@"https://open.spotify.com/%@/%@", song ? @"track" : @"episode", [address componentsSeparatedByString:@":"].lastObject]], nil);
    })];
    NSMutableArray<NSArray<UIAction *> *> *groups = [NSMutableArray array];
    if (order.count) [groups addObject:order];
    if (places.count) [groups addObject:places];
    if (!played) {
        UIAction *remove = item(SGL(@"Remove"), @"trash", ^{
            NSString *key = now();
            if (key) [weakSelf remove:key];
        });
        remove.attributes = UIMenuElementAttributesDestructive;
        [groups addObject:@[remove]];
    }
    return groups;
}

- (UIContextMenuConfiguration *)collectionView:(UICollectionView *)list contextMenuConfigurationForItemsAtIndexPaths:(NSArray<NSIndexPath *> *)paths point:(CGPoint)point {
    NSString *identifier = paths.count == 1 ? [_source itemIdentifierForIndexPath:paths[0]] : nil;
    NSMutableArray<UIMenu *> *groups = [NSMutableArray array];
    for (NSArray<UIAction *> *group in identifier ? [self menuFor:identifier] : @[])
        [groups addObject:[UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:group]];
    if (!groups.count) return nil;
    return [UIContextMenuConfiguration configurationWithIdentifier:identifier previewProvider:nil
                                                    actionProvider:^UIMenu *(NSArray<UIMenuElement *> *suggested) { return [UIMenu menuWithChildren:groups]; }];
}

// The row alone lifts: without this UIKit shrinks the whole width of the screen, and the cover leaves the others' edge.
- (UITargetedPreview *)lifted:(UIContextMenuConfiguration *)configuration {
    NSIndexPath *path = [_source indexPathForItemIdentifier:(NSString *)configuration.identifier];
    UICollectionViewCell *cell = path ? [_list cellForItemAtIndexPath:path] : nil;
    if (!cell.window) return nil;
    BOOL rightToLeft = cell.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    CGFloat lead = MAX(0, [self leadMargin] - 8), trail = 12 + _trailInset;
    UIPreviewParameters *look = [UIPreviewParameters new];
    look.visiblePath = [UIBezierPath bezierPathWithRoundedRect:UIEdgeInsetsInsetRect(cell.bounds, UIEdgeInsetsMake(0, rightToLeft ? trail : lead, 0, rightToLeft ? lead : trail)) cornerRadius:12];
    look.backgroundColor = UIColor.clearColor;
    return [[UITargetedPreview alloc] initWithView:cell parameters:look];
}

- (UITargetedPreview *)collectionView:(UICollectionView *)list contextMenuConfiguration:(UIContextMenuConfiguration *)configuration highlightPreviewForItemAtIndexPath:(NSIndexPath *)path {
    return [self lifted:configuration];
}

- (UITargetedPreview *)collectionView:(UICollectionView *)list contextMenuConfiguration:(UIContextMenuConfiguration *)configuration dismissalPreviewForItemAtIndexPath:(NSIndexPath *)path {
    return [self lifted:configuration];
}

// The menu takes the finger from the row, which UIKit can leave highlighted.
- (void)collectionView:(UICollectionView *)list willEndContextMenuInteractionWithConfiguration:(UIContextMenuConfiguration *)configuration animator:(id<UIContextMenuInteractionAnimating>)animator {
    for (UICollectionViewCell *cell in list.visibleCells) cell.highlighted = NO;
}

- (void)moveToTop:(NSString *)key {
    if (key && [_editor move:key after:nil]) SGPlayFeedback(SGFeedbackRelease);
}

- (void)add:(NSString *)address {
    [self add:address notifySuccess:YES];
}

- (void)add:(NSString *)address notifySuccess:(BOOL)notifySuccess {
    SPTPlayerTrack *track = [NSClassFromString(@"SPTPlayerTrack") trackWithURI:[NSURL URLWithString:address] andUID:nil];
    [_editor add:track done:^(BOOL added) {
        if (added && !notifySuccess) return;
        if (added) SGPlayFeedback(SGFeedbackAdd);
        // The queue it went to can be out of sight, under the songs that played.
        [SGAlbumQueueNotice showIn:nil title:added ? SGL(@"Added to Queue") : SGL(@"Could not add to the queue") detail:nil
                            symbol:added ? @"text.line.last.and.arrowtriangle.forward" : @"exclamationmark.circle"];
    }];
}

- (void)remove:(NSString *)key {
    [_editor remove:[NSSet setWithObject:key]];
}

- (void)clear {
    NSMutableSet<NSString *> *keys = [NSMutableSet set];
    for (SGQueueEntry *entry in _editor.entries) if (entry.part == SGQueuePartQueued) [keys addObject:entry.key];
    __weak SGRQueueView *weakSelf = self;
    // Those counted now: a song queued while the question is up stays.
    SGAskToErase(SGL(@"Clear Queue?"), SGL(@"The songs you queued are removed. The album or playlist plays on."), SGL(@"Clear Queue"), ^{
        SGRQueueView *view = weakSelf;
        if (view) [view->_editor remove:keys];
    });
}

@end
