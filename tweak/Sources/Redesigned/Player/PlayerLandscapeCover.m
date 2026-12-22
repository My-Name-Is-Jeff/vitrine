// The landscape player's picture (PlayerLandscape.h), melting into the field behind it the way the Music app's does.
//
// The melt is drawn once for each picture, off the main thread: the picture goes on past its trailing edge as its own
// mirror image, under a blur that starts at nothing and grows, and thins out to clear. So what is on screen is one
// still layer, with no blur and no mask to composite as the lyrics move beside it.
//
// The animated artwork's clip plays over the melt of its first frame, sharp to where the blur has begun, and fades
// into it there: a clip's one cost beside its decoding is that fade's mask. The clip is the one the portrait player
// has (SGRPlayerMotionClip), whose own copy is held still under this screen, so there is none under Reduce Motion or
// in Low Power Mode. It plays while the song does, in a window, with the app in front.
#import <AVFoundation/AVFoundation.h>
#import <CoreImage/CoreImage.h>
#import <CoreImage/CIFilterBuiltins.h>
#import "Redesigned/Kit/SGRKit.h"
#import "Shared/Player/PlayerState.h"
#import "Player.h"
#import "PlayerLandscape.h"

const CGFloat SGRLandscapeCoverReach = 1.16;
// Shares of the picture's width: where the blur starts and where it is whole, and where the picture starts to thin
// out and is gone.
static const CGFloat kBlurFrom = 0.66, kBlurWhole = 1.08, kThinFrom = 0.84, kThinGone = 1.14;
static const CGFloat kBlurRadius = 36;
// The clip over it: whole up to here, gone here, by which the still under it is well blurred.
static const CGFloat kClipFrom = 0.74, kClipGone = 0.97;
// The melt is soft, and Spotify's covers are 640 pixels: more than this is not seen.
static const CGFloat kMaxScale = 2;

static CIImage *ramp(CGFloat from, CGFloat to, CIColor *start, CIColor *end) {
    CIFilter<CISmoothLinearGradient> *gradient = [CIFilter smoothLinearGradientFilter];
    gradient.point0 = CGPointMake(from, 0);
    gradient.point1 = CGPointMake(to, 0);
    gradient.color0 = start;
    gradient.color1 = end;
    return gradient.outputImage;
}

// `image` filling `size` points, melting past it. Any thread.
static UIImage *melted(UIImage *image, CGSize size, CGFloat scale) {
    CGImageRef source = image.CGImage;
    if (!source || size.width < 1 || size.height < 1) return nil;
    static CIContext *context;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ context = [CIContext contextWithOptions:@{kCIContextCacheIntermediates: @NO}]; });
    CGFloat w = round(size.width * scale), h = round(size.height * scale);
    CIImage *picture = [CIImage imageWithCGImage:source];
    CGSize raw = picture.extent.size;
    CGFloat fill = MAX(w / raw.width, h / raw.height);
    CGAffineTransform place = CGAffineTransformMakeTranslation((w - raw.width * fill) / 2, (h - raw.height * fill) / 2);
    CGRect whole = CGRectMake(0, 0, w, h), canvas = CGRectMake(0, 0, round(w * SGRLandscapeCoverReach), h);
    // Its edge pixels go on past it, so scaling mixes no clear ones into its border.
    picture = [[[picture imageByClampingToExtent] imageByApplyingTransform:CGAffineTransformScale(place, fill, fill) highQualityDownsample:YES] imageByCroppingToRect:whole];
    CIImage *mirror = [picture imageByApplyingTransform:CGAffineTransformMake(-1, 0, 0, 1, 2 * w, 0)];
    CIFilter<CIMaskedVariableBlur> *blur = [CIFilter maskedVariableBlurFilter];
    blur.inputImage = [[picture imageByCompositingOverImage:mirror] imageByClampingToExtent];
    blur.mask = ramp(w * kBlurFrom, w * kBlurWhole, CIColor.blackColor, CIColor.whiteColor);
    blur.radius = kBlurRadius * scale;
    CIFilter<CIBlendWithMask> *thin = [CIFilter blendWithAlphaMaskFilter];
    thin.inputImage = blur.outputImage;
    thin.backgroundImage = CIImage.clearImage;
    thin.maskImage = ramp(w * kThinFrom, w * kThinGone, CIColor.whiteColor, CIColor.clearColor);
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGImageRef drawn = [context createCGImage:thin.outputImage fromRect:canvas format:kCIFormatRGBA8 colorSpace:space];
    CGColorSpaceRelease(space);
    if (!drawn) return nil;
    UIImage *result = [UIImage imageWithCGImage:drawn scale:scale orientation:UIImageOrientationUp];
    CGImageRelease(drawn);
    return result;
}

@interface SGRLandscapeCover () <SGPlayerStateObserver>
@end

@implementation SGRLandscapeCover {
    UIImageView *_still;
    UIImage *_source;       // the picture _still is, or is being drawn from
    CGSize _drawnFor;
    NSUInteger _turn;       // counts the drawings asked for, so one that lands late is dropped
    UIView *_clip;
    NSURL *_file;
    AVQueuePlayer *_player;
    AVPlayerLooper *_looper;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.userInteractionEnabled = NO;
    self.accessibilityElementsHidden = YES;
    _still = [UIImageView new];
    _still.contentMode = UIViewContentModeScaleToFill;
    [self addSubview:_still];
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(pictureChanged) name:SGRNowPlayingArtworkDidChangeNotification object:nil];
    [center addObserver:self selector:@selector(pictureChanged) name:SGRPlayerMotionDidChangeNotification object:nil];
    [center addObserver:self selector:@selector(playOrHold) name:UIApplicationDidBecomeActiveNotification object:nil];
    [center addObserver:self selector:@selector(resigning) name:UIApplicationWillResignActiveNotification object:nil];
    SGAddPlayerStateObserver(self);
    return self;
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [self dropClip];
}

- (void)setPictureWidth:(CGFloat)width {
    if (width == _pictureWidth) return;
    _pictureWidth = width;
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    _still.frame = self.bounds;
    [self placeClip];
    CGSize size = CGSizeMake(_pictureWidth, self.bounds.size.height);
    if (CGSizeEqualToSize(size, _drawnFor)) return;
    _still.image = nil;  // it would be stretched to the new size
    [self draw:NO];
}

// On the next turn of the run loop: a skip lets the last clip go and brings the next in one after the other.
- (void)pictureChanged {
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(takePicture) object:nil];
    [self performSelector:@selector(takePicture) withObject:nil afterDelay:0 inModes:@[NSRunLoopCommonModes]];
}

- (void)takePicture {
    [self refresh:YES];
}

- (void)refresh:(BOOL)animated {
    UIImage *poster = nil;
    NSURL *file = SGRPlayerMotionClip(&poster);
    [self showClip:file animated:animated];
    // Until the playing track's own picture is in, the last one stays.
    UIImage *picture = file ? poster : SGRNowPlayingArtwork(NULL, NULL);
    if (!picture || picture == _source) return;
    _source = picture;
    [self draw:animated];
}

- (void)draw:(BOOL)animated {
    CGSize size = CGSizeMake(_pictureWidth, self.bounds.size.height);
    UIImage *source = _source;
    if (!source || size.width < 1 || size.height < 1) return;
    _drawnFor = size;
    NSUInteger turn = ++_turn;
    CGFloat scale = MIN(kMaxScale, self.traitCollection.displayScale ?: kMaxScale);
    __weak SGRLandscapeCover *weakSelf = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        UIImage *image = melted(source, size, scale);
        dispatch_async(dispatch_get_main_queue(), ^{
            SGRLandscapeCover *cover = weakSelf;
            if (!image || !cover || turn != cover->_turn) return;
            UIImageView *still = cover->_still;
            if (!animated && !still.image) still.image = image;
            // On the field's clock, so the picture and the colors behind it change as one.
            else [UIView transitionWithView:still duration:SGRCrossfade options:UIViewAnimationOptionTransitionCrossDissolve
                                 animations:^{ still.image = image; } completion:nil];
        });
    });
}

#pragma mark - the clip

- (void)dropClip {
    [_looper disableLooping];
    [_player pause];
    _looper = nil;
    _player = nil;
    _file = nil;
}

- (void)showClip:(NSURL *)file animated:(BOOL)animated {
    if (file == _file || [file isEqual:_file]) return;
    UIView *last = _clip;
    AVQueuePlayer *lastPlayer = _player;
    [self dropClip];
    _clip = nil;
    if (last) {
        SGRAnimate(SGRMotionFade, ^{ last.alpha = 0; }, ^(BOOL finished) {
            [lastPlayer pause];
            [last removeFromSuperview];
        });
    }
    if (!file) return;
    _file = file;
    _player = [AVQueuePlayer new];
    _player.muted = YES;
    _player.preventsDisplaySleepDuringVideoPlayback = NO;
    _looper = [AVPlayerLooper playerLooperWithPlayer:_player templateItem:[AVPlayerItem playerItemWithURL:file]];
    _clip = [UIView new];
    AVPlayerLayer *layer = [AVPlayerLayer playerLayerWithPlayer:_player];
    layer.videoGravity = AVLayerVideoGravityResizeAspectFill;
    layer.masksToBounds = YES;
    [_clip.layer addSublayer:layer];
    CAGradientLayer *mask = [CAGradientLayer layer];
    mask.startPoint = CGPointMake(0, 0.5);
    mask.endPoint = CGPointMake(1, 0.5);
    mask.colors = @[(id)UIColor.blackColor.CGColor, (id)[UIColor colorWithWhite:0 alpha:0.5].CGColor, (id)UIColor.clearColor.CGColor];
    mask.locations = @[@(kClipFrom), @((kClipFrom + kClipGone) / 2), @(kClipGone)];
    _clip.layer.mask = mask;
    [self addSubview:_clip];
    [self placeClip];
    if (animated) {
        _clip.alpha = 0;
        UIView *clip = _clip;
        SGRAnimate(SGRMotionFade, ^{ clip.alpha = 1; }, nil);
    }
    [self playOrHold];
}

- (void)placeClip {
    CGRect frame = CGRectMake(0, 0, _pictureWidth, self.bounds.size.height);
    if (!_clip || CGRectEqualToRect(_clip.frame, frame)) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _clip.frame = frame;
    _clip.layer.sublayers.firstObject.frame = _clip.bounds;
    _clip.layer.mask.frame = _clip.bounds;
    [CATransaction commit];
}

- (void)playOrHold {
    if (self.window && UIApplication.sharedApplication.applicationState == UIApplicationStateActive && !SGPlayerState().isPaused) [_player play];
    else [_player pause];
}

// Told before the state says so.
- (void)resigning {
    [_player pause];
}

- (void)playerStateDidChange:(SPTPlayerState *)state {
    [self playOrHold];
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    [self playOrHold];
}

@end
