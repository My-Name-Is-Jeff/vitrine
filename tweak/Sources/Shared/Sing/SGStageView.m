// The Stage page's drawing (Sing.h): the stage from above, the listener at its front edge and a mark for each part the
// voice model tells apart, where it is placed (SGStageSpotOf). A mark dragged is heard as it moves; let go near its
// home it falls into it, where the part plays as the song has it, and a double tap puts it there.
//
// With Head tracking on, the listener's head turns as the user's does, by the angle the sound is turned by
// (SGStageHeadAngle), and the stage stays. It listens to the head only while it is in a window, Spotify is in front
// and Motion & Fitness is allowed (the page never asks; the switch does).
//
// VoiceOver reads each part with its place, moves it left and right as an adjustable, and nearer, farther and back
// by its actions.
//
// Threading: main thread, but for the motion handler, which hands its angle to the main queue.
#import <CoreMotion/CoreMotion.h>
#import "Core/SGCore.h"
#import "Settings/SGPageStyle.h"
#import "Shared/HeadGestures/HeadGestures.h"
#import "SGSingEngine.h"
#import "Sing.h"

static NSString *const kListener = @"sing.stage.view";
static const CGFloat kMark = 44, kNearest = 58;   // a mark's size, and how far from the listener the nearest place is
static const CGFloat kWidest = 200;               // the stage's radius on an iPad
static const CGFloat kTop = 28, kUnder = 46;      // around the stage: half a mark over it, half a mark and its name under it
static const CGFloat kHomePull = 11;              // a mark this near its home is in it
static const float kDegreeStep = 10, kMeterStep = 0.5f;

@interface SGStageMark : UIView
@property (nonatomic) SGStagePlace place;
@property (nonatomic, copy) void (^moved)(SGStageSpot spot);   // from VoiceOver
@end

@implementation SGStageMark {
    UIImageView *_symbol;
    UILabel *_name;
}

- (instancetype)initWithPlace:(SGStagePlace)place {
    if (!(self = [super initWithFrame:CGRectMake(0, 0, kMark, kMark)])) return nil;
    _place = place;
    self.layer.cornerRadius = kMark / 2;
    self.layer.borderWidth = 1;
    self.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.25].CGColor;
    BOOL voice = place == SGStageVoice;
    self.backgroundColor = voice ? SGGreen() : [UIColor colorWithWhite:0.24 alpha:1];
    // SF Symbols has no drum; every mark has its name under it.
    NSString *symbol = @[@"mic.fill", @"metronome.fill", @"guitars.fill", @"pianokeys", @"music.quarternote.3"][place];
    _symbol = SGSymbolView(symbol, 18, UIImageSymbolWeightSemibold, kMark);
    _symbol.tintColor = voice ? SGOnAccent() : UIColor.whiteColor;
    _symbol.frame = self.bounds;
    [self addSubview:_symbol];
    _name = [UILabel new];
    _name.font = SGCappedFont(SGSubtitleFont(), 15);
    _name.textColor = UIColor.whiteColor;
    _name.text = SGL(@[@"Voice", @"Drums", @"Bass", @"Other", @"Band"][place]);
    [_name sizeToFit];
    _name.center = CGPointMake(kMark / 2, kMark + 2 + _name.bounds.size.height / 2);
    [self addSubview:_name];
    self.isAccessibilityElement = YES;
    self.accessibilityLabel = _name.text;
    self.accessibilityTraits = UIAccessibilityTraitAdjustable;
    self.accessibilityHint = SGL(@"Swipe up or down to move it right or left.");
    __weak typeof(self) weakSelf = self;
    UIAccessibilityCustomAction *(^action)(NSString *, SGStageSpot (^)(SGStageSpot)) = ^(NSString *name, SGStageSpot (^to)(SGStageSpot)) {
        return [[UIAccessibilityCustomAction alloc] initWithName:SGL(name) actionHandler:^BOOL(UIAccessibilityCustomAction *each) {
            [weakSelf moveTo:to(SGStageSpotOf(place))];
            UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, weakSelf.accessibilityValue);
            return YES;
        }];
    };
    self.accessibilityCustomActions = @[
        action(@"Nearer", ^(SGStageSpot spot) { return (SGStageSpot){spot.degrees, spot.meters - kMeterStep}; }),
        action(@"Farther", ^(SGStageSpot spot) { return (SGStageSpot){spot.degrees, spot.meters + kMeterStep}; }),
        action(@"Put back", ^(SGStageSpot spot) { return SGStageHome(place); }),
    ];
    return self;
}

- (void)moveTo:(SGStageSpot)spot {
    self.moved((SGStageSpot){fminf(90, fmaxf(-90, spot.degrees)), fminf(SGStageFarthest, fmaxf(SGStageNearest, spot.meters))});
}

- (void)accessibilityIncrement {
    SGStageSpot spot = SGStageSpotOf(_place);
    [self moveTo:(SGStageSpot){spot.degrees + kDegreeStep, spot.meters}];
}

- (void)accessibilityDecrement {
    SGStageSpot spot = SGStageSpotOf(_place);
    [self moveTo:(SGStageSpot){spot.degrees - kDegreeStep, spot.meters}];
}

- (NSString *)accessibilityValue {
    SGStageSpot spot = SGStageSpotOf(_place), home = SGStageHome(_place);
    if (spot.degrees == home.degrees && spot.meters == home.meters) return SGL(@"In its own place, as recorded");
    long degrees = lroundf(spot.degrees);
    NSString *where = !degrees ? SGL(@"Straight ahead")
                               : [NSString stringWithFormat:SGL(degrees > 0 ? @"%ld° right" : @"%ld° left"), labs(degrees)];
    return [NSString stringWithFormat:@"%@, %.1f m", where, spot.meters];
}

@end

@implementation SGStageView {
    UIView *_stage;
    CAShapeLayer *_floor, *_rings;
    UIView *_head;
    NSArray<SGStageMark *> *_marks;
    UILabel *_caption;
    UISelectionFeedbackGenerator *_feedback;
    CGFloat _radius;
    // The mark in hand: from the finger to its middle, and whether it was moved at all.
    CGPoint _grab, _grabbedAt;
    BOOL _dragged;
    BOOL _listening;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _stage = [UIView new];
    [self addSubview:_stage];
    _floor = [CAShapeLayer layer];
    _floor.fillColor = SGCardBackground().CGColor;
    [_stage.layer addSublayer:_floor];
    _rings = [CAShapeLayer layer];
    _rings.fillColor = nil;
    _rings.strokeColor = [UIColor colorWithWhite:1 alpha:0.16].CGColor;
    _rings.lineWidth = 1;
    [_stage.layer addSublayer:_rings];
    _head = [self drawnHead];
    [_stage addSubview:_head];
    NSMutableArray<SGStageMark *> *marks = [NSMutableArray array];
    __weak typeof(self) weakSelf = self;
    for (int place = 0; place < SGStagePlaces; place++) {
        SGStageMark *mark = [[SGStageMark alloc] initWithPlace:place];
        mark.moved = ^(SGStageSpot spot) {
            SGSetStageSpot(place, spot);
            [weakSelf placeMarksAnimated:YES];
        };
        // A press with no wait takes the finger from the table and the page's swipe back, which a pan would share it with.
        UILongPressGestureRecognizer *drag = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(dragged:)];
        drag.minimumPressDuration = 0;
        [mark addGestureRecognizer:drag];
        UITapGestureRecognizer *twice = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(tappedTwice:)];
        twice.numberOfTapsRequired = 2;
        twice.delegate = self;
        [mark addGestureRecognizer:twice];
        [_stage addSubview:mark];
        [marks addObject:mark];
    }
    _marks = marks;
    _caption = [UILabel new];
    _caption.font = SGSubtitleFont();
    _caption.adjustsFontForContentSizeCategory = YES;
    _caption.textColor = SGGrey();
    _caption.numberOfLines = 0;
    [self addSubview:_caption];
    _feedback = [UISelectionFeedbackGenerator new];
    for (NSNotificationName name in @[UIApplicationDidBecomeActiveNotification, UIApplicationDidEnterBackgroundNotification, SGSingChangedNotification]) {
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh) name:name object:nil];
    }
    [self refresh];
    return self;
}

- (void)dealloc {
    if (_listening) SGHeadMotionListen(kListener, nil);
}

// The listener from above, facing up the stage.
- (UIView *)drawnHead {
    UIView *head = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 40, 40)];
    UIBezierPath *path = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(8, 8, 24, 24)];
    [path appendPath:[UIBezierPath bezierPathWithRoundedRect:CGRectMake(4, 14, 6, 12) cornerRadius:3]];
    [path appendPath:[UIBezierPath bezierPathWithRoundedRect:CGRectMake(30, 14, 6, 12) cornerRadius:3]];
    [path moveToPoint:CGPointMake(15, 10)];
    [path addLineToPoint:CGPointMake(20, 2)];
    [path addLineToPoint:CGPointMake(25, 10)];
    [path closePath];
    CAShapeLayer *shape = [CAShapeLayer layer];
    shape.path = path.CGPath;
    shape.fillColor = [UIColor colorWithWhite:0.86 alpha:1].CGColor;
    [head.layer addSublayer:shape];
    return head;
}

#pragma mark - where things are

- (CGPoint)front {
    return CGPointMake(_stage.bounds.size.width / 2, kTop + _radius);
}

- (CGFloat)pointsAt:(float)meters {
    return kNearest + (_radius - kNearest) * (meters - SGStageNearest) / (SGStageFarthest - SGStageNearest);
}

- (CGPoint)pointOf:(SGStageSpot)spot {
    CGFloat out = [self pointsAt:spot.meters], angle = spot.degrees * M_PI / 180;
    CGPoint front = [self front];
    return CGPointMake(front.x + out * sin(angle), front.y - out * cos(angle));
}

// The place on the stage nearest to `point`, in whole degrees and tenths of a meter, or its home close to it.
- (SGStageSpot)spotOf:(CGPoint)point place:(SGStagePlace)place {
    SGStageSpot home = SGStageHome(place);
    CGPoint at = [self pointOf:home], front = [self front];
    if (hypot(point.x - at.x, point.y - at.y) <= kHomePull) return home;
    CGFloat x = point.x - front.x, y = fmax(0, front.y - point.y);
    double degrees = x || y ? atan2(x, y) * 180 / M_PI : 0;
    double meters = SGStageNearest + (hypot(x, y) - kNearest) / (_radius - kNearest) * (SGStageFarthest - SGStageNearest);
    return (SGStageSpot){(float)round(degrees), (float)(round(fmin(SGStageFarthest, fmax(SGStageNearest, meters)) * 10) / 10)};
}

- (CGSize)sizeThatFits:(CGSize)size {
    CGFloat width = size.width - self.layoutMargins.left - self.layoutMargins.right;
    CGFloat caption = ceil([_caption sizeThatFits:CGSizeMake(width, CGFLOAT_MAX)].height);
    return CGSizeMake(size.width, kTop + [self radiusFor:width] + kUnder + 6 + caption + 10);
}

// Half a mark is left at each side.
- (CGFloat)radiusFor:(CGFloat)width {
    return fmax(kNearest + 40, fmin(kWidest, width / 2 - kMark / 2 - 6));
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat inset = self.layoutMargins.left, width = self.bounds.size.width - inset - self.layoutMargins.right;
    if (width <= 0) return;
    CGFloat radius = [self radiusFor:width], height = kTop + radius + kUnder;
    if (radius != _radius || _stage.frame.size.width != width || _stage.frame.origin.x != inset) {
        _radius = radius;
        _stage.frame = CGRectMake(inset, 0, width, height);
        _floor.path = [UIBezierPath bezierPathWithRoundedRect:_stage.bounds cornerRadius:20].CGPath;
        UIBezierPath *rings = [UIBezierPath bezierPath];
        CGPoint front = [self front];
        for (int ring = 0; ring < 4; ring++) {
            CGFloat out = kNearest + (radius - kNearest) * ring / 3;
            [rings moveToPoint:CGPointMake(front.x - out, front.y)];
            [rings addArcWithCenter:front radius:out startAngle:M_PI endAngle:2 * M_PI clockwise:YES];
        }
        _rings.path = rings.CGPath;
        _head.center = front;
        [self placeMarksAnimated:NO];
    }
    CGFloat caption = ceil([_caption sizeThatFits:CGSizeMake(width, CGFLOAT_MAX)].height);
    _caption.frame = CGRectMake(inset, height + 6, width, caption);
}

- (void)placeMarksAnimated:(BOOL)animated {
    if (!_radius) return;
    void (^place)(void) = ^{
        for (SGStageMark *mark in self->_marks) mark.center = [self pointOf:SGStageSpotOf(mark.place)];
    };
    if (!animated || UIAccessibilityIsReduceMotionEnabled()) return place();
    [UIView animateWithDuration:0.35 delay:0 usingSpringWithDamping:1 initialSpringVelocity:0
                        options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState animations:place completion:nil];
}

#pragma mark - moving a part

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other {
    return gesture.view == other.view;
}

- (void)dragged:(UILongPressGestureRecognizer *)drag {
    SGStageMark *mark = (SGStageMark *)drag.view;
    CGPoint finger = [drag locationInView:_stage];
    if (drag.state == UIGestureRecognizerStateBegan) {
        // From where the mark is on screen, which a spring may still be moving.
        CGPoint at = mark.layer.presentationLayer ? mark.layer.presentationLayer.position : mark.center;
        [mark.layer removeAllAnimations];
        mark.center = at;
        _grab = CGPointMake(at.x - finger.x, at.y - finger.y);
        _grabbedAt = finger;
        _dragged = NO;
        [_stage bringSubviewToFront:mark];
        [self hold:mark];
        [_feedback prepare];
        return;
    }
    if (drag.state == UIGestureRecognizerStateChanged) {
        // A tap's own small slip moves nothing.
        if (!_dragged && hypot(finger.x - _grabbedAt.x, finger.y - _grabbedAt.y) < 4) return;
        _dragged = YES;
        SGStageSpot was = SGStageSpotOf(mark.place), home = SGStageHome(mark.place);
        CGPoint to = CGPointMake(finger.x + _grab.x, finger.y + _grab.y);
        SGStageSpot spot = [self spotOf:to place:mark.place];
        BOOL atHome = spot.degrees == home.degrees && spot.meters == home.meters;
        // Under the finger on the stage, and at its edge past it.
        CGPoint front = [self front], shown = [self pointOf:spot];
        CGFloat out = hypot(to.x - front.x, to.y - front.y);
        if (!atHome && to.y <= front.y && out >= kNearest && out <= _radius) shown = to;
        mark.center = shown;
        if (spot.degrees == was.degrees && spot.meters == was.meters) return;
        if (atHome) [_feedback selectionChanged];
        SGSetStageSpot(mark.place, spot);
        return;
    }
    [self hold:nil];
    if (_dragged) [self placeMarksAnimated:YES];
}

- (void)hold:(SGStageMark *)held {
    [UIView animateWithDuration:0.2 delay:0 options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState animations:^{
        for (SGStageMark *mark in self->_marks) mark.transform = mark == held ? CGAffineTransformMakeScale(1.12, 1.12) : CGAffineTransformIdentity;
    } completion:nil];
}

- (void)tappedTwice:(UITapGestureRecognizer *)tap {
    SGStageMark *mark = (SGStageMark *)tap.view;
    [_feedback selectionChanged];
    SGSetStageSpot(mark.place, SGStageHome(mark.place));
    [self placeMarksAnimated:YES];
}

#pragma mark - the head

- (void)didMoveToWindow {
    [super didMoveToWindow];
    [self refresh];
}

- (void)listen:(BOOL)listen {
    if (listen == _listening) return;
    _listening = listen;
    if (!listen) {
        SGHeadMotionListen(kListener, nil);
        [self turnHead:0];
        return;
    }
    __weak typeof(self) weakSelf = self;
    // A front of the drawing's own, from the first motion it hears: the sound's has followed the head for as long
    // as the song has played, and the two agree once the head has been still a while.
    __block SGStageFront front = {0};
    SGHeadMotionListen(kListener, ^(CMDeviceMotion *motion) {
        if (!motion) front.hasFront = false;
        double angle = motion ? SGStageHeadAngle(&front, motion.attitude.yaw, motion.timestamp, SGStageNumber(SGKeyStageFront)) : 0;
        dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf turnHead:angle]; });
    });
}

// `angle` is the stage's, to the listener's right: the head is turned as far to the left.
- (void)turnHead:(double)angle {
    if (!_listening) angle = 0;
    // About the time between two of the headphones' motions, so one turn runs into the next.
    [UIView animateWithDuration:0.05 delay:0 options:UIViewAnimationOptionCurveLinear | UIViewAnimationOptionBeginFromCurrentState animations:^{
        self->_head.transform = CGAffineTransformMakeRotation(-angle);
    } completion:nil];
}

- (void)refresh {
    CMAuthorizationStatus allowed = CMHeadphoneMotionManager.authorizationStatus;
    BOOL on = SGStageOn(), follows = on && SGStageHead(), apart = SGStagePartsApart();
    BOOL front = UIApplication.sharedApplication.applicationState != UIApplicationStateBackground;
    [self listen:self.window && front && follows && allowed == CMAuthorizationStatusAuthorized];
    for (SGStageMark *mark in _marks) {
        mark.hidden = mark.place != SGStageVoice && (mark.place == SGStageBand) == apart;
        mark.accessibilityTraits = UIAccessibilityTraitAdjustable | (on ? 0 : UIAccessibilityTraitNotEnabled);
    }
    _stage.userInteractionEnabled = on;
    _stage.alpha = on ? 1 : 0.45;
    NSString *text = !on ? @"Turn Stage on to place the parts of the song around you."
        : follows && (allowed == CMAuthorizationStatusDenied || allowed == CMAuthorizationStatusRestricted)
            ? @"Motion & Fitness is off for Spotify, so the stage does not follow your head. Settings > Privacy & Security > Motion & Fitness turns it on."
        : apart ? @"Drag a part to where you want to hear it. Double-tap it to put it back."
                : @"Drag a part to where you want to hear it. Double-tap it to put it back. For the drums and the bass on their own, choose the "
                  @"Instruments model below.";
    text = SGL(text);
    if ([text isEqualToString:_caption.text]) return;
    _caption.text = text;
    // A caption of another length makes the header another height, which the page reads as it lays out.
    [self setNeedsLayout];
    UIView *table = self.superview;
    while (table && ![table isKindOfClass:UITableView.class]) table = table.superview;
    [table setNeedsLayout];
}

@end
