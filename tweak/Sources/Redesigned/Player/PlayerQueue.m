#import <UIKit/UIGestureRecognizerSubclass.h>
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

static const CGFloat kCover = SGSongCoverSide, kRowPadding = 4, kFade = 16;
static const NSUInteger kAskedAtOnce = 50;
static NSString *const kSGREdgeFeatherMaskName = @"sgr_edgeFeather";

typedef struct {
    CGFloat topH;
    CGFloat botH;
    CGFloat midH;
} SGREdgeFeatherMetrics;

// Split into fixed 8 pt top + solid mid + 16 pt bottom sublayers so QuartzCore's
// 256-texel 1D gradient LUT never clamps or stretches when the list height grows.
static inline SGREdgeFeatherMetrics edgeFeatherMetricsForHeight(CGFloat height) {
    CGFloat h = MAX(0.0, height);
    CGFloat topH = MIN(kFade * 0.5, h * 0.5);
    CGFloat botH = MIN(kFade, MAX(0.0, h - topH));
    CGFloat midH = MAX(0.0, h - topH - botH);
    return (SGREdgeFeatherMetrics){topH, botH, midH};
}

static NSDictionary<NSString *, id<CAAction>> *edgeFeatherNoActions(void) {
    static NSDictionary<NSString *, id<CAAction>> *actions;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        id nullAction = NSNull.null;
        actions = @{
            @"bounds": nullAction,
            @"position": nullAction,
            @"frame": nullAction,
            @"sublayers": nullAction,
            @"hidden": nullAction,
            @"backgroundColor": nullAction,
            @"colors": nullAction,
            @"locations": nullAction
        };
    });
    return actions;
}

static BOOL isEdgeFeatherMaskLayer(CALayer *layer) {
    return [layer.name isEqualToString:kSGREdgeFeatherMaskName] && layer.sublayers.count == 3;
}

static CALayer *makeEdgeFeatherMaskLayer(void) {
    NSDictionary<NSString *, id<CAAction>> *noActions = edgeFeatherNoActions();
    CALayer *mask = [CALayer layer];
    mask.name = kSGREdgeFeatherMaskName;
    mask.anchorPoint = CGPointMake(0.5, 0.0);
    mask.allowsGroupBlending = NO;
    mask.actions = noActions;

    CAGradientLayer *topGrad = [CAGradientLayer layer];
    topGrad.anchorPoint = CGPointMake(0.5, 0.0);
    topGrad.colors = @[(id)UIColor.clearColor.CGColor, (id)UIColor.blackColor.CGColor];
    topGrad.startPoint = CGPointMake(0.5, 0.0);
    topGrad.endPoint = CGPointMake(0.5, 1.0);
    topGrad.edgeAntialiasingMask = 0;
    topGrad.actions = noActions;

    CALayer *midLayer = [CALayer layer];
    midLayer.anchorPoint = CGPointMake(0.5, 0.0);
    midLayer.backgroundColor = UIColor.blackColor.CGColor;
    midLayer.edgeAntialiasingMask = 0;
    midLayer.actions = noActions;

    CAGradientLayer *botGrad = [CAGradientLayer layer];
    botGrad.anchorPoint = CGPointMake(0.5, 0.0);
    botGrad.colors = @[(id)UIColor.blackColor.CGColor, (id)UIColor.clearColor.CGColor];
    botGrad.startPoint = CGPointMake(0.5, 0.0);
    botGrad.endPoint = CGPointMake(0.5, 1.0);
    botGrad.edgeAntialiasingMask = 0;
    botGrad.actions = noActions;

    mask.sublayers = @[topGrad, midLayer, botGrad];
    return mask;
}

static void layoutEdgeFeatherMask(CALayer *mask, CGRect maskFrame) {
    if (!isEdgeFeatherMaskLayer(mask)) return;
    CGFloat width = MAX(0.0, maskFrame.size.width);
    CGFloat height = MAX(0.0, maskFrame.size.height);
    SGREdgeFeatherMetrics m = edgeFeatherMetricsForHeight(height);
    CALayer *topGrad = mask.sublayers[0];
    CALayer *midLayer = mask.sublayers[1];
    CALayer *botGrad = mask.sublayers[2];

    CGRect targetBounds = CGRectMake(0.0, 0.0, width, height);
    CGPoint targetPos = CGPointMake(CGRectGetMidX(maskFrame), CGRectGetMinY(maskFrame));
    if (!CGRectEqualToRect(mask.bounds, targetBounds)) mask.bounds = targetBounds;
    if (!CGPointEqualToPoint(mask.position, targetPos)) mask.position = targetPos;

    CGRect topBounds = CGRectMake(0.0, 0.0, width, m.topH);
    CGPoint topPos = CGPointMake(width * 0.5, 0.0);
    if (!CGRectEqualToRect(topGrad.bounds, topBounds)) topGrad.bounds = topBounds;
    if (!CGPointEqualToPoint(topGrad.position, topPos)) topGrad.position = topPos;

    BOOL hideMid = m.midH < 0.01;
    if (midLayer.hidden != hideMid) midLayer.hidden = hideMid;
    if (!hideMid) {
        CGRect midBounds = CGRectMake(0.0, 0.0, width, m.midH);
        CGPoint midPos = CGPointMake(width * 0.5, m.topH);
        if (!CGRectEqualToRect(midLayer.bounds, midBounds)) midLayer.bounds = midBounds;
        if (!CGPointEqualToPoint(midLayer.position, midPos)) midLayer.position = midPos;
    }

    CGRect botBounds = CGRectMake(0.0, 0.0, width, m.botH);
    CGPoint botPos = CGPointMake(width * 0.5, height - m.botH);
    if (!CGRectEqualToRect(botGrad.bounds, botBounds)) botGrad.bounds = botBounds;
    if (!CGPointEqualToPoint(botGrad.position, botPos)) botGrad.position = botPos;
}

static void clearEdgeFeatherMaskOnView(UIView *view) {
    CALayer *mask = view.layer.mask;
    if ([mask.name isEqualToString:kSGREdgeFeatherMaskName]) view.layer.mask = nil;
}

@interface CALayer (SGRQueue)
@property (nonatomic) BOOL allowsGroupBlending;
@end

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

// Suppresses implicit CoreAnimation frame/bounds actions on CABackdropLayer and gradient edges.
@interface SGQueueNoActionsDelegate : NSObject <CALayerDelegate>
@end
@implementation SGQueueNoActionsDelegate
- (id<CAAction>)actionForLayer:(CALayer *)layer forKey:(NSString *)event { return (id<CAAction>)[NSNull null]; }
@end

// Expands a rect's horizontal span to match the window so drag blur and shadow extend edge-to-edge on column layouts.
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

// Exterior-only elevation shadow for a dragged row: sits strictly outside bounds so zero dark backing enters the blur.
@interface SGRQueueDragShadowView : UIView
@end
@implementation SGRQueueDragShadowView {
    CAGradientLayer *_top;
    CAGradientLayer *_bottom;
    SGQueueNoActionsDelegate *_noActions;
    CGRect _lastBounds;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.backgroundColor = UIColor.clearColor;
    self.opaque = NO;
    self.clipsToBounds = NO;
    self.userInteractionEnabled = NO;
    self.accessibilityElementsHidden = YES;
    _noActions = [SGQueueNoActionsDelegate new];
    _top = [CAGradientLayer layer];
    _top.delegate = _noActions;
    _top.colors = @[(id)UIColor.clearColor.CGColor, (id)[UIColor colorWithWhite:0 alpha:0.12].CGColor];
    _bottom = [CAGradientLayer layer];
    _bottom.delegate = _noActions;
    _bottom.colors = @[(id)[UIColor colorWithWhite:0 alpha:0.16].CGColor, (id)UIColor.clearColor.CGColor];
    [self.layer addSublayer:_top];
    [self.layer addSublayer:_bottom];
    _lastBounds = CGRectNull;
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = self.bounds;
    if (CGRectEqualToRect(b, _lastBounds)) return;
    _lastBounds = b;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _top.frame = CGRectMake(0, -8.0, b.size.width, 8.0);
    _bottom.frame = CGRectMake(0, b.size.height, b.size.width, 10.0);
    [CATransaction commit];
}
- (void)dealloc {
    _top.delegate = nil;
    _bottom.delegate = nil;
}
@end

// Live gaussian backdrop blur placed behind a dragged row (pure transparent blur without gray veil).
@interface SGRQueueDragBlurView : UIView
@end
@implementation SGRQueueDragBlurView {
    CALayer *_backdrop;
    UIView *_content;
    SGQueueNoActionsDelegate *_noActions;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.backgroundColor = UIColor.clearColor;
    self.opaque = NO;
    self.userInteractionEnabled = NO;
    self.accessibilityElementsHidden = YES;
    self.clipsToBounds = YES;
    self.layer.allowsGroupOpacity = NO;
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    if (SGRReduceTransparency()) {
        self.backgroundColor = [UIColor colorWithWhite:0.14 alpha:0.94];
        return self;
    }
    Class backdropClass = NSClassFromString(@"CABackdropLayer");
    id gaussian = SGFilterOfType(@"gaussianBlur");
    if (backdropClass && gaussian) {
        @try {
            _noActions = [SGQueueNoActionsDelegate new];
            CALayer *backdrop = [[backdropClass alloc] init];
            backdrop.delegate = _noActions;
            backdrop.frame = self.bounds;
            backdrop.masksToBounds = YES;
            backdrop.rasterizationScale = 1.0;
            [gaussian setValue:@(16.0) forKey:@"inputRadius"];
            @try {
                [gaussian setValue:@YES forKey:@"inputNormalizeEdges"];
            } @catch (__unused NSException *ignored) {}
            backdrop.filters = @[gaussian];
            SEL setScale = NSSelectorFromString(@"setScale:");
            if ([backdrop respondsToSelector:setScale]) ((void (*)(id, SEL, double))objc_msgSend)(backdrop, setScale, 0.5);
            [CATransaction begin];
            [CATransaction setDisableActions:YES];
            [self.layer addSublayer:backdrop];
            [CATransaction commit];
            _backdrop = backdrop;
        } @catch (__unused NSException *e) {
            [_backdrop removeFromSuperlayer];
            _backdrop = nil;
            _noActions = nil;
        }
    }
    if (!_backdrop) {
        UIVisualEffect *effect = nil;
        Class glass = NSClassFromString(@"UIGlassEffect");
        SEL makeGlass = NSSelectorFromString(@"effectWithStyle:");
        BOOL clearGlass = glass && [glass respondsToSelector:makeGlass];
        if (clearGlass) effect = ((UIVisualEffect *(*)(Class, SEL, NSInteger))objc_msgSend)(glass, makeGlass, 1);
        if (!effect) effect = [UIBlurEffect effectWithStyle:UIBlurEffectStyleDark];
        UIVisualEffectView *blur = [[UIVisualEffectView alloc] initWithEffect:effect];
        blur.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
        blur.frame = self.bounds;
        blur.alpha = clearGlass ? 1.0 : 0.65;
        blur.userInteractionEnabled = NO;
        [self addSubview:blur];
        _content = blur;
    }
    return self;
}
- (void)syncSublayerFrames {
    CGRect b = self.bounds;
    if (_backdrop) {
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        _backdrop.frame = b;
        [CATransaction commit];
    }
    _content.frame = b;
}
- (void)setBounds:(CGRect)bounds {
    [super setBounds:bounds];
    [self syncSublayerFrames];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    [self syncSublayerFrames];
}
- (void)dealloc {
    _backdrop.delegate = nil;
}
@end

@interface SGRQueueCell : UICollectionViewListCell
@property (nonatomic, copy) NSString *identifier;
// Made when VoiceOver asks: what a row offers changes with its place, and a move fills no row anew.
@property (nonatomic, copy) NSArray<UIAccessibilityCustomAction *> *(^actions)(void);
- (void)setDragInteractive:(BOOL)interactive animated:(BOOL)animated;
- (void)endDragBackdropAnimated:(BOOL)animated;
- (void)endDragBackdropAnimated:(BOOL)animated completion:(dispatch_block_t)completion;
- (void)setDragStateActive:(BOOL)active animated:(BOOL)animated;
@end
@implementation SGRQueueCell {
    SGRQueueDragShadowView *_dragShadow;
    SGRQueueDragBlurView *_dragBlur;
    dispatch_block_t _dragBackdropDone;
    NSUInteger _dragBackdropToken;
    BOOL _dragInteractive, _dragStateActive, _dragDropSettling, _dragBackdropVisible, _dragSavedClips, _dragPrevClips;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    // Match Music.NowPlayingQueueCell: avoid group opacity/blending so UIKitCore drag glass stays clear.
    self.layer.allowsGroupOpacity = NO;
    self.contentView.layer.allowsGroupBlending = NO;
    return self;
}
- (BOOL)_disableRasterizeInAnimations {
    return YES;
}
- (void)setDragInteractive:(BOOL)interactive animated:(BOOL)animated {
    if (interactive) {
        _dragDropSettling = NO;
        _dragBackdropDone = nil;
    }
    _dragInteractive = interactive;
    [self updateDragBackdropAnimated:animated];
}
- (void)endDragBackdropAnimated:(BOOL)animated {
    [self endDragBackdropAnimated:animated completion:nil];
}
- (void)endDragBackdropAnimated:(BOOL)animated completion:(dispatch_block_t)completion {
    _dragInteractive = NO;
    _dragStateActive = NO;
    _dragDropSettling = YES;
    _dragBackdropDone = [completion copy];
    [self updateDragBackdropAnimated:animated];
}
- (void)setDragStateActive:(BOOL)active animated:(BOOL)animated {
    if (!active) {
        _dragDropSettling = NO;
    } else if (_dragDropSettling) {
        return;
    }
    _dragStateActive = active;
    [self updateDragBackdropAnimated:animated];
}
- (CGRect)dragBackdropFrame {
    return fullWidthRectInView(self, self.bounds);
}
- (void)layoutDragBackdrop {
    CGRect frame = [self dragBackdropFrame];
    _dragShadow.frame = frame;
    _dragBlur.frame = frame;
}
- (void)finishDragBackdropCompletion {
    dispatch_block_t finish = _dragBackdropDone;
    _dragBackdropDone = nil;
    if (finish) finish();
}
- (void)restoreDragClips {
    if (!_dragSavedClips) return;
    self.clipsToBounds = _dragPrevClips;
    _dragSavedClips = NO;
}
- (void)removeDragBackdropAnimations {
    [_dragShadow.layer removeAllAnimations];
    [_dragBlur.layer removeAllAnimations];
}
- (void)updateDragBackdropAnimated:(BOOL)animated {
    static const UIViewAnimationOptions kAnimOpts = UIViewAnimationOptionBeginFromCurrentState
        | UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionCurveEaseOut;
    BOOL want = (_dragInteractive || _dragStateActive);
    BOOL settled = want ? (_dragBlur != nil) : (animated || (!_dragSavedClips && !_dragBackdropDone && (!_dragBlur || _dragBlur.hidden) && (!_dragShadow || _dragShadow.hidden)));
    if (want == _dragBackdropVisible && settled) return;
    _dragBackdropVisible = want;
    NSUInteger token = ++_dragBackdropToken;
    if (want) {
        _dragBackdropDone = nil;
        if (!_dragSavedClips) {
            _dragSavedClips = YES;
            _dragPrevClips = self.clipsToBounds;
            self.clipsToBounds = NO;
        }
        CGRect backdropFrame = [self dragBackdropFrame];
        if (!_dragShadow) {
            _dragShadow = [[SGRQueueDragShadowView alloc] initWithFrame:backdropFrame];
            _dragShadow.alpha = 0;
            [self insertSubview:_dragShadow atIndex:0];
        }
        if (!_dragBlur) {
            _dragBlur = [[SGRQueueDragBlurView alloc] initWithFrame:backdropFrame];
            _dragBlur.alpha = 0;
            [self insertSubview:_dragBlur atIndex:1];
        }
        _dragShadow.hidden = NO;
        _dragBlur.hidden = NO;
        [self sendSubviewToBack:_dragBlur];
        [self sendSubviewToBack:_dragShadow];
        _dragShadow.frame = backdropFrame;
        _dragBlur.frame = backdropFrame;
        void (^show)(void) = ^{
            self->_dragShadow.alpha = 1.0;
            self->_dragBlur.alpha = 1.0;
        };
        if (animated && !SGRReduceMotion()) {
            [UIView animateWithDuration:0.14 delay:0 options:kAnimOpts animations:show completion:nil];
        } else {
            [self removeDragBackdropAnimations];
            show();
        }
        return;
    }
    if (!_dragBlur && !_dragShadow) {
        [self restoreDragClips];
        [self finishDragBackdropCompletion];
        return;
    }
    __weak SGRQueueCell *weakSelf = self;
    void (^hide)(void) = ^{
        SGRQueueCell *cell = weakSelf;
        if (!cell) return;
        cell->_dragShadow.alpha = 0;
        cell->_dragBlur.alpha = 0;
    };
    void (^done)(BOOL) = ^(BOOL finished) {
        SGRQueueCell *cell = weakSelf;
        if (!cell || cell->_dragBackdropToken != token || cell->_dragBackdropVisible) return;
        cell->_dragShadow.hidden = YES;
        cell->_dragBlur.hidden = YES;
        [cell restoreDragClips];
        [cell finishDragBackdropCompletion];
    };
    if (animated && !SGRReduceMotion()) {
        [UIView animateWithDuration:0.13 delay:0 options:kAnimOpts animations:hide completion:done];
    } else {
        [self removeDragBackdropAnimations];
        hide();
        done(YES);
    }
}
- (void)layoutSubviews {
    [super layoutSubviews];
    if ((_dragBlur && !_dragBlur.hidden) || (_dragShadow && !_dragShadow.hidden)) [self layoutDragBackdrop];
}
- (void)prepareForReuse {
    [super prepareForReuse];
    _dragInteractive = NO;
    _dragStateActive = NO;
    _dragDropSettling = NO;
    clearEdgeFeatherMaskOnView(self);
    if (_dragBackdropVisible || _dragBlur || _dragShadow || _dragSavedClips || _dragBackdropDone) [self updateDragBackdropAnimated:NO];
}
- (void)dealloc {
    dispatch_block_t finish = _dragBackdropDone;
    _dragBackdropDone = nil;
    if (finish) finish();
}
- (NSArray<UIAccessibilityCustomAction *> *)accessibilityCustomActions { return self.actions(); }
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
@property (nonatomic, readonly) BOOL hasInteractiveMovement;
@property (nonatomic, readonly, weak) SGRQueueCell *backdropCell;
@property (nonatomic, copy) dispatch_block_t interactiveMovementDidBegin;
@property (nonatomic, copy) dispatch_block_t interactiveMovementDidEnd;
@property (nonatomic, copy) dispatch_block_t dragBackdropDidBegin;
@property (nonatomic, copy) dispatch_block_t dragBackdropDidUpdate;
@property (nonatomic, copy) dispatch_block_t dragBackdropDidEnd;
@end
@implementation SGRQueueList {
    NSUInteger _movementGeneration;
    NSUInteger _backdropGeneration;
    __weak SGRQueueCell *_draggedCell;
    __weak SGRQueueCell *_backdropCell;
    NSInteger _draggedSection;
    BOOL _hasDraggedSection;
    BOOL _hasDragBounds;
    BOOL _dragHasHeader;
    BOOL _dragHasNextHeader;
    CGFloat _dragMinY;
    CGFloat _dragMaxY;
    CGFloat _dragTopGap;
    CGFloat _dragBottomGap;
    CGFloat _dragLastContentHeight;
    BOOL _backdropActive;
    BOOL _savedListClips;
    BOOL _prevListClips;
}
- (void)resetDragBounds {
    _hasDraggedSection = NO;
    _draggedSection = NSNotFound;
    _hasDragBounds = NO;
    _dragHasHeader = NO;
    _dragHasNextHeader = NO;
    _dragMinY = 0.0;
    _dragMaxY = 0.0;
    _dragTopGap = 0.0;
    _dragBottomGap = 0.0;
    _dragLastContentHeight = 0.0;
}
- (UICollectionViewLayoutAttributes *)headerAttributesForSection:(NSInteger)section {
    if (section < 0 || section >= [self numberOfSections]) return nil;
    return [self layoutAttributesForSupplementaryElementOfKind:UICollectionElementKindSectionHeader
                                                   atIndexPath:[NSIndexPath indexPathForItem:0 inSection:section]];
}
- (void)captureDragBoundsForSection:(NSInteger)section {
    _hasDragBounds = NO;
    _dragHasHeader = NO;
    _dragHasNextHeader = NO;
    _dragTopGap = 0.0;
    _dragBottomGap = 0.0;
    _dragLastContentHeight = self.contentSize.height;
    NSInteger sectionCount = [self numberOfSections];
    if (section < 0 || section >= sectionCount) return;
    NSInteger count = [self numberOfItemsInSection:section];
    if (count <= 0) return;
    UICollectionViewLayoutAttributes *firstAttrs = [self layoutAttributesForItemAtIndexPath:[NSIndexPath indexPathForItem:0 inSection:section]];
    UICollectionViewLayoutAttributes *lastAttrs = count > 1
        ? [self layoutAttributesForItemAtIndexPath:[NSIndexPath indexPathForItem:count - 1 inSection:section]]
        : firstAttrs;
    if (!firstAttrs && !lastAttrs) return;
    CGFloat minY = firstAttrs ? CGRectGetMidY(firstAttrs.frame) : CGRectGetMidY(lastAttrs.frame);
    CGFloat maxY = lastAttrs ? CGRectGetMidY(lastAttrs.frame) : CGRectGetMidY(firstAttrs.frame);
    if (!isfinite(minY) || !isfinite(maxY)) return;
    if (minY > maxY) { CGFloat swap = minY; minY = maxY; maxY = swap; }
    _dragMinY = minY;
    _dragMaxY = maxY;
    _hasDragBounds = YES;
    UICollectionViewLayoutAttributes *headerAttrs = [self headerAttributesForSection:section];
    if (headerAttrs && isfinite(CGRectGetMaxY(headerAttrs.frame))) {
        _dragHasHeader = YES;
        _dragTopGap = minY - CGRectGetMaxY(headerAttrs.frame);
    }
    if (section + 1 < sectionCount) {
        UICollectionViewLayoutAttributes *nextHeader = [self headerAttributesForSection:section + 1];
        if (nextHeader && isfinite(CGRectGetMinY(nextHeader.frame))) {
            _dragHasNextHeader = YES;
            _dragBottomGap = CGRectGetMinY(nextHeader.frame) - maxY;
        }
    } else if (isfinite(_dragLastContentHeight)) {
        _dragBottomGap = _dragLastContentHeight - maxY;
    }
}
- (void)setDragBackdropUnclipped:(BOOL)unclipped {
    if (unclipped) {
        if (!_savedListClips) {
            _savedListClips = YES;
            _prevListClips = self.clipsToBounds;
            self.clipsToBounds = NO;
        }
        return;
    }
    if (_savedListClips) {
        self.clipsToBounds = _prevListClips;
        _savedListClips = NO;
    }
}
- (BOOL)beginInteractiveMovementForItemAtIndexPath:(NSIndexPath *)indexPath {
    if (!indexPath || indexPath.section < 0 || indexPath.section >= [self numberOfSections]) return NO;
    // Capture stationary section bounds BEFORE super begins interactive movement and alters item attributes.
    [self captureDragBoundsForSection:indexPath.section];
    BOOL began = [super beginInteractiveMovementForItemAtIndexPath:indexPath];
    if (began) {
        _movementGeneration++;
        _hasInteractiveMovement = YES;
        _draggedSection = indexPath.section;
        _hasDraggedSection = YES;
        _backdropGeneration++;
        _backdropActive = YES;
        [self setDragBackdropUnclipped:YES];
        UICollectionViewCell *cell = [self cellForItemAtIndexPath:indexPath];
        _draggedCell = [cell isKindOfClass:SGRQueueCell.class] ? (SGRQueueCell *)cell : nil;
        _backdropCell = _draggedCell;
        if (_dragBackdropDidBegin) _dragBackdropDidBegin();
        if (_draggedCell) [_draggedCell setDragInteractive:YES animated:!SGRReduceMotion()];
        if (_interactiveMovementDidBegin) _interactiveMovementDidBegin();
    } else {
        [self resetDragBounds];
    }
    return began;
}
- (void)updateInteractiveMovementTargetPosition:(CGPoint)targetPosition {
    if (!isfinite(targetPosition.x) || !isfinite(targetPosition.y)) return;
    if (_hasDraggedSection && _draggedSection >= 0 && _draggedSection < [self numberOfSections]) {
        // Refresh bounds only from stationary headers/contentSize when layout height changes
        // (e.g. offscreen self-sized rows measured during auto-scroll), never from moving item attributes.
        CGFloat contentHeight = self.contentSize.height;
        if (_hasDragBounds && isfinite(contentHeight) && fabs(contentHeight - _dragLastContentHeight) > 1.0) {
            _dragLastContentHeight = contentHeight;
            if (_dragHasHeader) {
                UICollectionViewLayoutAttributes *headerAttrs = [self headerAttributesForSection:_draggedSection];
                if (headerAttrs && isfinite(CGRectGetMaxY(headerAttrs.frame))) {
                    _dragMinY = CGRectGetMaxY(headerAttrs.frame) + _dragTopGap;
                }
            }
            if (_dragHasNextHeader) {
                UICollectionViewLayoutAttributes *nextHeader = [self headerAttributesForSection:_draggedSection + 1];
                if (nextHeader && isfinite(CGRectGetMinY(nextHeader.frame))) {
                    _dragMaxY = CGRectGetMinY(nextHeader.frame) - _dragBottomGap;
                }
            } else {
                _dragMaxY = contentHeight - _dragBottomGap;
            }
            if (_dragMinY > _dragMaxY) {
                CGFloat mid = (_dragMinY + _dragMaxY) * 0.5;
                _dragMinY = _dragMaxY = mid;
            }
        }
        if (_hasDragBounds && isfinite(_dragMinY) && isfinite(_dragMaxY)) {
            targetPosition.y = MIN(MAX(targetPosition.y, _dragMinY), _dragMaxY);
        }
        // Keep lifted rows locked horizontally so full-width drag blur never drifts sideways.
        targetPosition.x = CGRectGetMidX(self.bounds);
    }
    [super updateInteractiveMovementTargetPosition:targetPosition];
    if (_backdropActive && _dragBackdropDidUpdate) _dragBackdropDidUpdate();
}

- (dispatch_block_t)makeBackdropFinishForGeneration:(NSUInteger)backdropGeneration {
    __weak SGRQueueList *weakSelf = self;
    return ^{
        SGRQueueList *list = weakSelf;
        if (!list || list->_backdropGeneration != backdropGeneration || list->_hasInteractiveMovement) return;
        list->_backdropActive = NO;
        list->_backdropCell = nil;
        [list setDragBackdropUnclipped:NO];
        if (list->_dragBackdropDidEnd) list->_dragBackdropDidEnd();
    };
}
- (void)finishDragWithAnimatedBackdrop:(BOOL)animated {
    SGRQueueCell *cell = _draggedCell;
    _draggedCell = nil;
    _hasInteractiveMovement = NO;
    [self resetDragBounds];
    dispatch_block_t finishBackdrop = _backdropActive ? [self makeBackdropFinishForGeneration:_backdropGeneration] : nil;
    if (cell) [cell endDragBackdropAnimated:animated completion:finishBackdrop];
    else if (finishBackdrop) finishBackdrop();
}
- (void)endInteractiveMovement {
    [super endInteractiveMovement];
    if (!_hasInteractiveMovement) return;
    NSUInteger generation = _movementGeneration;
    __weak SGRQueueList *weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        SGRQueueList *list = weakSelf;
        if (!list || list->_movementGeneration != generation) return;
        [list finishDragWithAnimatedBackdrop:!SGRReduceMotion()];
        if (list->_interactiveMovementDidEnd) list->_interactiveMovementDidEnd();
    });
}
- (void)cancelInteractiveMovement {
    if (_hasInteractiveMovement) {
        _movementGeneration++;
        [self finishDragWithAnimatedBackdrop:(self.window != nil && !SGRReduceMotion())];
        [super cancelInteractiveMovement];
        if (_interactiveMovementDidEnd) _interactiveMovementDidEnd();
        return;
    }
    [super cancelInteractiveMovement];
}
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
    UIView *_listWrap;
    SGRQueueList *_list;
    CALayer *_fade;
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
    BOOL _needsShowAfterDrag;                                 // defers snapshot updates until interactive movement ends
    BOOL _needsSettleAfterDrag;                               // defers inset/offset settle until interactive movement ends
    BOOL _dragHidMask;                                        // dropped _listWrap mask while dragBlur lifted a row
    NSHashTable<UIView *> *_maskedEdgeViews;                  // non-dragged rows/headers feathered while _listWrap.layer.mask is nil
    SGAutoplay _autoplay;                                     // Spotify's setting as it is shown, unavailable for an episode
    BOOL _autoplayWasOff;                                     // since the list opened: its heading stays under the finger
    __weak UISwitch *_switch;
    CGFloat _height;                                          // of all rows, as it was measured last
    CGFloat _next;                                            // where what comes begins, down the list
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _songs = [NSMutableDictionary dictionary];
    _asked = [NSMutableSet set];
    _played = @[];
    __weak SGRQueueView *weakSelf = self;
    _editor = [[SGQueueEditor alloc] initWithPlayer:self changed:^{ [weakSelf changed]; }];
    self.clipsToBounds = NO;
    self.layer.allowsGroupBlending = NO;
    self.layer.allowsGroupOpacity = NO;

    _listWrap = [[UIView alloc] initWithFrame:self.bounds];
    _listWrap.clipsToBounds = YES;
    _listWrap.layer.allowsGroupBlending = NO;
    _listWrap.layer.allowsGroupOpacity = NO;
    [self addSubview:_listWrap];

    UICollectionViewCompositionalLayout *layout = [[UICollectionViewCompositionalLayout alloc]
        initWithSectionProvider:^(NSInteger index, id<NSCollectionLayoutEnvironment> environment) { return [weakSelf section:index in:environment]; }];
    _list = [[SGRQueueList alloc] initWithFrame:_listWrap.bounds collectionViewLayout:layout];
    _list.backgroundColor = UIColor.clearColor;
    _list.showsVerticalScrollIndicator = NO;
    _list.alwaysBounceVertical = YES;
    _list.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    _list.prefetchingEnabled = NO;   // a row made ahead is not among the visible ones that a late cover or name is put in
    _list.delegate = self;
    _list.layer.allowsGroupBlending = NO;
    _list.layer.allowsGroupOpacity = NO;
    _list.dragBackdropDidBegin = ^{
        SGRQueueView *view = weakSelf;
        if (!view) return;
        SGPlayFeedback(SGFeedbackGrab);
        // Drop _listWrap's offscreen mask so CABackdropLayer inside the lifted row can sample behind the queue,
        // and apply the same top/bottom feather gradient directly to the non-dragged rows/headers at the edges.
        view->_dragHidMask = YES;
        view->_listWrap.layer.mask = nil;
        [view updateEdgeFeatherMasks];
    };
    _list.dragBackdropDidUpdate = ^{
        SGRQueueView *view = weakSelf;
        if (view && view->_dragHidMask) [view updateEdgeFeatherMasks];
    };
    _list.dragBackdropDidEnd = ^{
        SGRQueueView *view = weakSelf;
        if (!view || view->_list.hasInteractiveMovement) return;
        [view restoreListMask];
    };
    _list.interactiveMovementDidEnd = ^{
        SGRQueueView *view = weakSelf;
        if (!view || view->_list.hasInteractiveMovement) return;
        if (view->_needsShowAfterDrag) {
            view->_needsShowAfterDrag = NO;
            if (view.window) [view show];
        }
        if (view->_needsSettleAfterDrag) {
            view->_needsSettleAfterDrag = NO;
            [view setNeedsLayout];
        }
    };
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;   // its menu's too, on a phone in light mode
    SGRHideTopEdge(_list);
    [_list addGestureRecognizer:[SGRQueueHold new]];
    [_listWrap addSubview:_list];
    // Songs go out of sight under the title and over the progress bar without a line. On the list wrapper, not on the list, whose
    // layer moves as it scrolls.
    _fade = makeEdgeFeatherMaskLayer();
    _listWrap.layer.mask = _fade;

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
    content.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(kRowPadding, _margin, kRowPadding, 8);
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
    if (cell.backgroundView) {
        cell.backgroundView.backgroundColor = UIColor.clearColor;
    }
    cell.contentConfiguration = content;
    cell.configurationUpdateHandler = ^(UICollectionViewCell *shown, UICellConfigurationState *state) {
        UIBackgroundConfiguration *ground = UIBackgroundConfiguration.clearConfiguration;
        BOOL clearDrag = YES;
        BOOL dragging = state.cellDragState != UICellConfigurationDragStateNone;
        if (clearDrag && shown.backgroundView) shown.backgroundView.backgroundColor = UIColor.clearColor;
        BOOL tint = state.isHighlighted || state.isSwiped || (!clearDrag && dragging);
        if (clearDrag && dragging) tint = NO;
        if (tint) ground.backgroundColor = [UIColor colorWithWhite:1 alpha:0.1];
        shown.backgroundConfiguration = ground;
        if ([shown isKindOfClass:SGRQueueCell.class]) {
            [(SGRQueueCell *)shown setDragStateActive:dragging animated:!SGRReduceMotion()];
        }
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
    content.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(12, _margin, 6, _margin);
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
    if (_list.hasInteractiveMovement) {
        _needsShowAfterDrag = YES;
        return;
    }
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

- (void)targetWrapFrame:(CGRect *)outWrap listFrame:(CGRect *)outList forBounds:(CGRect)bounds {
    CGRect wrap = fullWidthRectInView(self, bounds);
    if (outWrap) *outWrap = wrap;
    if (outList) *outList = CGRectMake(bounds.origin.x - wrap.origin.x, 0.0, bounds.size.width, bounds.size.height);
}

- (void)clearEdgeFeatherMasks {
    if (!_maskedEdgeViews.count) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    for (UIView *view in _maskedEdgeViews) clearEdgeFeatherMaskOnView(view);
    [_maskedEdgeViews removeAllObjects];
    [CATransaction commit];
}

- (void)restoreListMask {
    if (!_dragHidMask) return;
    _dragHidMask = NO;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _listWrap.layer.mask = _fade;
    [self clearEdgeFeatherMasks];
    [CATransaction commit];
}

- (BOOL)applyEdgeFeatherMaskToView:(UIView *)view wrapBounds:(CGRect)wrapBounds metrics:(SGREdgeFeatherMetrics)m skipCell:(UIView *)skipCell {
    if (!view) return NO;
    if (view == skipCell) {
        clearEdgeFeatherMaskOnView(view);
        return NO;
    }
    CALayer *existing = view.layer.mask;
    BOOL isOurs = isEdgeFeatherMaskLayer(existing);
    if (existing && !isOurs) return NO;
    CGRect inWrap = [_listWrap convertRect:view.bounds fromView:view];
    if (CGRectIsNull(inWrap) || CGRectIsInfinite(inWrap) || !isfinite(inWrap.origin.y) || !isfinite(inWrap.size.height)) return NO;
    CGFloat height = wrapBounds.size.height;
    BOOL hitsTop = CGRectGetMinY(inWrap) < m.topH && CGRectGetMaxY(inWrap) > 0.0;
    BOOL hitsBot = CGRectGetMaxY(inWrap) > (height - m.botH) && CGRectGetMinY(inWrap) < height;
    if (!hitsTop && !hitsBot) return NO;
    CGRect maskFrame = [view convertRect:wrapBounds fromView:_listWrap];
    if (CGRectIsNull(maskFrame) || CGRectIsInfinite(maskFrame) || !isfinite(maskFrame.origin.y) || !isfinite(maskFrame.size.height) || maskFrame.size.height < 1.0) return NO;
    CALayer *mask = isOurs ? existing : nil;
    if (!mask) {
        mask = makeEdgeFeatherMaskLayer();
        view.layer.mask = mask;
    }
    layoutEdgeFeatherMask(mask, maskFrame);
    return YES;
}

- (void)updateEdgeFeatherMaskForView:(UIView *)view {
    if (!_dragHidMask || !view) return;
    CGRect wrapBounds = _listWrap.bounds;
    CGFloat height = wrapBounds.size.height;
    if (!isfinite(height) || height < 1.0) return;
    SGREdgeFeatherMetrics m = edgeFeatherMetricsForHeight(height);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if ([self applyEdgeFeatherMaskToView:view wrapBounds:wrapBounds metrics:m skipCell:_list.backdropCell]) {
        if (!_maskedEdgeViews) _maskedEdgeViews = [NSHashTable weakObjectsHashTable];
        [_maskedEdgeViews addObject:view];
    } else {
        clearEdgeFeatherMaskOnView(view);
        [_maskedEdgeViews removeObject:view];
    }
    [CATransaction commit];
}

- (void)updateEdgeFeatherMasks {
    if (!_dragHidMask) return;
    CGRect wrapBounds = _listWrap.bounds;
    CGFloat height = wrapBounds.size.height;
    if (!isfinite(height) || height < 1.0) {
        [self clearEdgeFeatherMasks];
        return;
    }
    SGREdgeFeatherMetrics m = edgeFeatherMetricsForHeight(height);
    UIView *skipCell = _list.backdropCell;
    NSHashTable<UIView *> *active = nil;

    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    for (UIView *cell in _list.visibleCells) {
        if ([self applyEdgeFeatherMaskToView:cell wrapBounds:wrapBounds metrics:m skipCell:skipCell]) {
            if (!active) active = [NSHashTable weakObjectsHashTable];
            [active addObject:cell];
        }
    }
    for (UIView *header in [_list visibleSupplementaryViewsOfKind:UICollectionElementKindSectionHeader]) {
        if ([self applyEdgeFeatherMaskToView:header wrapBounds:wrapBounds metrics:m skipCell:skipCell]) {
            if (!active) active = [NSHashTable weakObjectsHashTable];
            [active addObject:header];
        }
    }
    for (UIView *prev in _maskedEdgeViews) {
        if (!active || ![active containsObject:prev]) clearEdgeFeatherMaskOnView(prev);
    }
    _maskedEdgeViews = active;
    [CATransaction commit];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect bounds = self.bounds;
    CGFloat height = bounds.size.height;
    if (height < 1) return;
    CGRect wrapFrame = bounds, listFrame = bounds;
    [self targetWrapFrame:&wrapFrame listFrame:&listFrame forBounds:bounds];
    _placing = YES;
    if (!CGRectEqualToRect(_listWrap.frame, wrapFrame)) _listWrap.frame = wrapFrame;
    if (!CGRectEqualToRect(_list.frame, listFrame)) _list.frame = listFrame;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    layoutEdgeFeatherMask(_fade, _listWrap.bounds);
    [CATransaction commit];
    if (_dragHidMask) [self updateEdgeFeatherMasks];
    _empty.font = SGRFont(UIFontTextStyleBody, UIFontWeightRegular, UIContentSizeCategoryAccessibilityExtraLarge);
    _empty.frame = CGRectInset(bounds, _margin, 0);
    if (_list.hasInteractiveMovement) {
        _needsSettleAfterDrag = YES;
        _placing = NO;
        return;
    }
    [self settle];
}

- (void)setMargin:(CGFloat)margin {
    if (_margin == margin) return;
    _margin = margin;
    [_list reloadData];
}

// Listens to Spotify only while on screen, or until the edits made there are in its queue.
- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (!self.window) {
        if (_list.hasInteractiveMovement) [_list cancelInteractiveMovement];
        [self restoreListMask];
        if (_editor.busy) _held = self;
        else [self unobserve];
        return;
    }
    _held = nil;
    [self setNeedsLayout];
    if (!_observed) {
        id<SGRQueuePlayer> player = SGPlayer();
        _observed = player;
        [player addPlayerQueueObserver:self];
        SGAddPlayerStateObserver(self);
        SGAddAutoplayObserver(self);
    }
    [_editor reload];
}

- (void)unobserve {
    [_observed removePlayerQueueObserver:self];
    _observed = nil;
    SGRemoveAutoplayObserver(self);
    // Not in the middle of the editor's own work.
    if (_held) dispatch_async(dispatch_get_main_queue(), ^{ if (!self.window) self->_held = nil; });
}

- (void)dealloc {
    [self clearEdgeFeatherMasks];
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

- (void)write:(NSArray<SPTPlayerTrack *> *)next in:(SPTPlayerQueueImplementation *)queue done:(void (^)(BOOL))done {
    SPTPlayerQueueImplementation *edited = [queue copy];
    edited.nextTracks = next;
    SGLog(@"redesign queue: from %lu to %lu songs", (unsigned long)queue.nextTracks.count, (unsigned long)next.count);
    SPTask *task = [(id<SGRQueuePlayer>)SGPlayer() setQueue:edited];
    [task addCallback:^(id value) { dispatch_async(dispatch_get_main_queue(), ^{ done(YES); }); }];
    [task addErrorCallback:^(NSError *error) {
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
    if (_dragHidMask) [self updateEdgeFeatherMaskForView:cell];
    NSString *identifier = [_source itemIdentifierForIndexPath:path], *address = SGURIString(_tracks[identifier ?: @""].URI);
    if (_asking || !lacks(_tracks[identifier ?: @""]) || [_asked containsObject:address]) return;
    _asking = YES;   // the rows that come up with this one are asked for with it
    dispatch_async(dispatch_get_main_queue(), ^{ [self nameFrom:path]; });
}

- (void)collectionView:(UICollectionView *)list willDisplaySupplementaryView:(UICollectionReusableView *)view
      forElementOfKind:(NSString *)elementKind atIndexPath:(NSIndexPath *)indexPath {
    if (_dragHidMask) [self updateEdgeFeatherMaskForView:view];
}

// By a finger, VoiceOver, or a row held at the edge. UIKit moves the list as well, when a row or a heading turns out
// taller than it had guessed.
- (void)collectionView:(UICollectionView *)list didEndDisplayingCell:(UICollectionViewCell *)cell forItemAtIndexPath:(NSIndexPath *)path {
    if (!_dragHidMask && !_maskedEdgeViews.count) return;
    clearEdgeFeatherMaskOnView(cell);
    [_maskedEdgeViews removeObject:cell];
}

- (void)collectionView:(UICollectionView *)list didEndDisplayingSupplementaryView:(UICollectionReusableView *)view
      forElementOfKind:(NSString *)elementKind atIndexPath:(NSIndexPath *)indexPath {
    if (!_dragHidMask && !_maskedEdgeViews.count) return;
    clearEdgeFeatherMaskOnView(view);
    [_maskedEdgeViews removeObject:view];
}

- (void)scrollViewDidScroll:(UIScrollView *)scroll {
    if (_dragHidMask) [self updateEdgeFeatherMasks];
    if (_placing) return;
    if (_list.hasInteractiveMovement) {
        _needsSettleAfterDrag = YES;
        return;
    }
    if (scroll.isTracking || scroll.isDecelerating || fabs(scroll.contentSize.height - _height) < 0.5) { _scrolled = YES; return; }
    _height = scroll.contentSize.height;
    [self setNeedsLayout];
}

- (void)collectionView:(UICollectionView *)list didSelectItemAtIndexPath:(NSIndexPath *)path {
    [list deselectItemAtIndexPath:path animated:YES];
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
    return [NSIndexPath indexPathForItem:proposed.section < from.section ? 0 : MAX(0, [list numberOfItemsInSection:from.section] - 1) inSection:from.section];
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

- (UISwipeActionsConfiguration *)swipeAt:(NSIndexPath *)path {
    NSString *key = [_source itemIdentifierForIndexPath:path];
    if (!key) return nil;
    __weak SGRQueueView *weakSelf = self;
    UIContextualAction *remove = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleDestructive title:SGL(@"Remove")
                                                                       handler:^(UIContextualAction *action, UIView *view, void (^done)(BOOL)) {
        [weakSelf remove:key];
        done(YES);
    }];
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
    if (_list.hasInteractiveMovement) return nil;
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
    CGFloat lead = _margin - 8, trail = 12;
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
    SPTPlayerTrack *track = [NSClassFromString(@"SPTPlayerTrack") trackWithURI:[NSURL URLWithString:address] andUID:nil];
    [_editor add:track done:^(BOOL added) {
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
