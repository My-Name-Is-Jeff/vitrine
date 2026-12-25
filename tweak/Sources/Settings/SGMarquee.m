#import <CoreText/CoreText.h>
#import "SGMarquee.h"

// Points a second the text moves at, the fade over an edge it runs past, the room between its end and the copy that
// follows it, and the rest at its start before each turn.
static const CGFloat kSpeed = 30, kFade = 16, kGap = 40;
static const CFTimeInterval kRest = 3;
// A line that moves keeps the screen drawing, so it goes round this often and then rests at its start.
static const int kTurns = 2;
// How long the start's fade takes to come as the text leaves and to go as it returns: under half of the shortest turn.
static const CFTimeInterval kStartFade = 0.25;
static NSString *const kScroll = @"sg.marquee";

// Whether the text reads right to left, by its own letters as the label lays it out and not by the phone's language. A mark
// put before it takes the line's direction, where a number would stay left to right.
static BOOL readsRightToLeft(NSString *text) {
    CTLineRef line = CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)
        [[NSAttributedString alloc] initWithString:[@"!" stringByAppendingString:text ?: @""]]);
    BOOL reversed = NO;
    for (id run in (__bridge NSArray *)CTLineGetGlyphRuns(line)) {
        if (CTRunGetStringRange((__bridge CTRunRef)run).location == 0) reversed = CTRunGetStatus((__bridge CTRunRef)run) & kCTRunStatusRightToLeft;
    }
    CFRelease(line);
    return reversed;
}

static NSAttributedString *stripTruncatingParagraphStyle(NSAttributedString *attr) {
    if (!attr || attr.length == 0) return attr;
    NSMutableAttributedString *clean = [attr mutableCopy];
    [clean enumerateAttribute:NSParagraphStyleAttributeName inRange:NSMakeRange(0, clean.length) options:0 usingBlock:^(NSParagraphStyle *style, NSRange range, __unused BOOL *stop) {
        if (style && style.lineBreakMode != NSLineBreakByClipping) {
            NSMutableParagraphStyle *m = [style mutableCopy];
            m.lineBreakMode = NSLineBreakByClipping;
            [clean addAttribute:NSParagraphStyleAttributeName value:m range:range];
        }
    }];
    return clean;
}

@implementation SGMarqueeLabel {
    UIView *_strip;           // what moves: the text (with optional badges), and the copy that follows it
    UILabel *_label, *_copy;
    UIImageView *_leadBadge, *_leadBadgeCopy;
    UIImageView *_trailBadge, *_trailBadgeCopy;
    CAGradientLayer *_fade;
    CGFloat _scrolled;        // how far the running animation travels, 0 while still
    CGFloat _measuredWidth;   // cached label width, -1 when text or font changed
    BOOL _rightToLeft;        // read along with it
    NSAttributedString *_given;
    int _turns;               // given since it last started again
    CFTimeInterval _begins, _ends;   // the turn that was given last, in CACurrentMediaTime
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.clipsToBounds = YES;
    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitStaticText;
    _strip = [UIView new];
    _label = [UILabel new];
    _copy = [UILabel new];
    _leadBadge = [UIImageView new];
    _leadBadge.contentMode = UIViewContentModeScaleAspectFit;
    _leadBadge.hidden = YES;
    _leadBadgeCopy = [UIImageView new];
    _leadBadgeCopy.contentMode = UIViewContentModeScaleAspectFit;
    _leadBadgeCopy.hidden = YES;
    _trailBadge = [UIImageView new];
    _trailBadge.contentMode = UIViewContentModeScaleAspectFit;
    _trailBadge.layer.compositingFilter = @"plusL";
    _trailBadge.hidden = YES;
    _trailBadgeCopy = [UIImageView new];
    _trailBadgeCopy.contentMode = UIViewContentModeScaleAspectFit;
    _trailBadgeCopy.layer.compositingFilter = @"plusL";
    _trailBadgeCopy.hidden = YES;
    [_strip addSubview:_leadBadge];
    [_strip addSubview:_label];
    [_strip addSubview:_trailBadge];
    [_strip addSubview:_leadBadgeCopy];
    [_strip addSubview:_copy];
    [_strip addSubview:_trailBadgeCopy];
    [self addSubview:_strip];
    _fade = [CAGradientLayer layer];
    id opaque = (id)UIColor.blackColor.CGColor, clear = (id)UIColor.clearColor.CGColor;
    _fade.colors = @[clear, opaque, opaque, clear];
    _fade.startPoint = CGPointMake(0, 0.5);
    _fade.endPoint = CGPointMake(1, 0.5);
    _measuredWidth = -1;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(scrollAgain)
                                               name:UIAccessibilityReduceMotionStatusDidChangeNotification object:nil];
    // The app going to the background drops layer animations; a layout pass starts them again.
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(scrollAgain)
                                               name:UIApplicationWillEnterForegroundNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(scrollAgainSoon) name:NSProcessInfoPowerStateDidChangeNotification object:nil];
    return self;
}

// The power state is reported off the main thread.
- (void)scrollAgainSoon {
    dispatch_async(dispatch_get_main_queue(), ^{ [self scrollAgain]; });
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

- (NSString *)text { return _label.text; }
- (NSAttributedString *)attributedText { return _label.attributedText; }
- (UIFont *)font { return _label.font; }
- (UIColor *)textColor { return _label.textColor; }

// Back to its start, with a whole rest before it moves.
- (void)rewind {
    _scrolled = -1;
    _begins = _ends = 0;
    _turns = 0;
    [self setNeedsLayout];
}

- (void)scrollAgain {
    [self rewind];
    [self.partner rewind];
}

// Measures again, and starts over from its start.
- (void)startOver {
    _measuredWidth = -1;
    [self rewind];
    [self.partner rewind];
}

- (void)setHeld:(BOOL)held {
    if (held == _held) return;
    _held = held;
    if (held && _begins > CACurrentMediaTime()) {   // a turn that has not begun is a new one
        [_strip.layer removeAnimationForKey:kScroll];
        [_fade removeAnimationForKey:kScroll];
        _begins = _ends = 0;
        _turns--;
    }
    [self setNeedsLayout];
}

- (void)setText:(NSString *)text {
    if (text == _label.text || [text isEqualToString:_label.text]) return;
    _given = nil;
    _label.text = _copy.text = text;
    self.accessibilityLabel = text;
    [self startOver];
}

- (void)setAttributedText:(NSAttributedString *)text {
    if (text == _given || [text isEqualToAttributedString:_given]) return;
    _given = [text copy];
    NSAttributedString *clean = stripTruncatingParagraphStyle(text);
    // A new color alone, or the same text written again, leaves a scroll where it is.
    BOOL same = clean.length > 0 && [clean.string isEqualToString:_label.text]
        && [[clean attribute:NSFontAttributeName atIndex:0 effectiveRange:NULL] isEqual:_label.font];
    _label.attributedText = _copy.attributedText = clean;
    self.accessibilityLabel = clean.string;
    if (same) [self setNeedsLayout];
    else [self startOver];
}

- (void)setFont:(UIFont *)font {
    _label.font = _copy.font = font;
    [self startOver];
}

- (void)setTextColor:(UIColor *)textColor {
    _label.textColor = _copy.textColor = textColor;
}

- (void)setLeadingBadgeImage:(UIImage *)leadingBadgeImage {
    if (_leadingBadgeImage == leadingBadgeImage) return;
    _leadingBadgeImage = leadingBadgeImage;
    _leadBadge.image = _leadBadgeCopy.image = leadingBadgeImage;
    [self startOver];
}

- (void)setLeadingBadgeGap:(CGFloat)leadingBadgeGap {
    if (fabs(_leadingBadgeGap - leadingBadgeGap) < 0.01) return;
    _leadingBadgeGap = leadingBadgeGap;
    [self startOver];
}

- (void)setTrailingBadgeImage:(UIImage *)trailingBadgeImage {
    if (_trailingBadgeImage == trailingBadgeImage) return;
    _trailingBadgeImage = trailingBadgeImage;
    _trailBadge.image = _trailBadgeCopy.image = trailingBadgeImage;
    [self startOver];
}

- (void)setTrailingBadgeGap:(CGFloat)trailingBadgeGap {
    if (fabs(_trailingBadgeGap - trailingBadgeGap) < 0.01) return;
    _trailingBadgeGap = trailingBadgeGap;
    [self startOver];
}

- (CGSize)sizeThatFits:(CGSize)size {
    CGSize s = [_label sizeThatFits:size];
    if (_leadingBadgeImage && _leadingBadgeImage.size.width > 0.0) {
        s.width += (_leadingBadgeGap > 0.0 ? _leadingBadgeGap : 5.0) + _leadingBadgeImage.size.width;
    }
    if (_trailingBadgeImage && _trailingBadgeImage.size.width > 0.0) {
        s.width += (_trailingBadgeGap > 0.0 ? _trailingBadgeGap : 6.33) + _trailingBadgeImage.size.width;
    }
    return s;
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    // A view out of its window loses its animations; back in one, it scrolls again.
    [self rewind];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGSize size = self.bounds.size;
    if (_measuredWidth < 0) {
        _measuredWidth = ceil([_label sizeThatFits:CGSizeMake(CGFLOAT_MAX, CGFLOAT_MAX)].width);
        _rightToLeft = readsRightToLeft(_label.text);
    }
    CGSize leadSize = _leadingBadgeImage ? _leadingBadgeImage.size : CGSizeZero;
    BOOL hasLead = _leadingBadgeImage != nil && leadSize.width > 0.0;
    CGFloat leadGap = hasLead ? (_leadingBadgeGap > 0.0 ? _leadingBadgeGap : 5.0) : 0.0;
    CGFloat leadSpan = hasLead ? leadSize.width + leadGap : 0.0;

    CGSize trailSize = _trailingBadgeImage ? _trailingBadgeImage.size : CGSizeZero;
    BOOL hasTrail = _trailingBadgeImage != nil && trailSize.width > 0.0;
    CGFloat trailGap = hasTrail ? (_trailingBadgeGap > 0.0 ? _trailingBadgeGap : 6.33) : 0.0;
    CGFloat trailSpan = hasTrail ? trailSize.width + trailGap : 0.0;

    CGFloat textWidth = _measuredWidth;
    CGFloat totalWidth = leadSpan + textWidth + trailSpan;
    CGFloat overflow = totalWidth - size.width;
    BOOL scrolls = overflow > 0.5 && !UIAccessibilityIsReduceMotionEnabled() && !NSProcessInfo.processInfo.lowPowerModeEnabled && self.window;
    NSLineBreakMode breaks = scrolls ? NSLineBreakByClipping : NSLineBreakByTruncatingTail;
    if (_label.lineBreakMode != breaks) _label.lineBreakMode = _copy.lineBreakMode = breaks;

    CGFloat labelWidth = scrolls ? textWidth : MAX(0, size.width - leadSpan - trailSpan);
    CGFloat groupWidth = scrolls ? totalWidth : MIN(totalWidth, size.width);
    CGFloat groupX = scrolls && _rightToLeft ? size.width - groupWidth : 0;

    CGFloat leadY = round((size.height - leadSize.height) * 0.5);
    CGFloat trailY = round((size.height - trailSize.height) * 0.5);
    CGRect leadFrame = CGRectMake(groupX, leadY, leadSize.width, leadSize.height);
    CGRect frame = CGRectMake(groupX + leadSpan, 0, labelWidth, size.height);
    CGFloat trailX = scrolls
        ? (groupX + leadSpan + textWidth + trailGap)
        : (groupX + leadSpan + MIN(textWidth, labelWidth) + trailGap);
    CGRect trailFrame = CGRectMake(trailX, trailY, trailSize.width, trailSize.height);

    if (!CGRectEqualToRect(_label.frame, frame)) _label.frame = frame;
    _leadBadge.hidden = !hasLead;
    if (hasLead && !CGRectEqualToRect(_leadBadge.frame, leadFrame)) _leadBadge.frame = leadFrame;
    _trailBadge.hidden = !hasTrail;
    if (hasTrail && !CGRectEqualToRect(_trailBadge.frame, trailFrame)) _trailBadge.frame = trailFrame;

    CGFloat turn = totalWidth + kGap;
    CGFloat offset = _rightToLeft ? -turn : turn;
    CGRect after = CGRectOffset(frame, offset, 0);
    if (!CGRectEqualToRect(_copy.frame, after)) _copy.frame = after;
    _copy.hidden = !scrolls;
    _leadBadgeCopy.hidden = !(scrolls && hasLead);
    if (scrolls && hasLead) {
        CGRect afterLead = CGRectOffset(leadFrame, offset, 0);
        if (!CGRectEqualToRect(_leadBadgeCopy.frame, afterLead)) _leadBadgeCopy.frame = afterLead;
    }
    _trailBadgeCopy.hidden = !(scrolls && hasTrail);
    if (scrolls && hasTrail) {
        CGRect afterTrail = CGRectOffset(trailFrame, offset, 0);
        if (!CGRectEqualToRect(_trailBadgeCopy.frame, afterTrail)) _trailBadgeCopy.frame = afterTrail;
    }

    // Its own bounds are never used: the labels are placed in this view's coordinates.
    if (!CGRectEqualToRect(_strip.frame, self.bounds)) _strip.frame = self.bounds;
    CALayer *wantMask = scrolls ? _fade : nil;
    if (self.layer.mask != wantMask) self.layer.mask = wantMask;
    if (scrolls && !CGRectEqualToRect(_fade.frame, self.bounds)) _fade.frame = self.bounds;
    CGFloat travel = scrolls ? offset : 0;
    if (travel == _scrolled && (!scrolls || _held || _turns >= kTurns || [_strip.layer animationForKey:kScroll])) return;
    _scrolled = travel;
    if (_begins > CACurrentMediaTime()) _turns--;   // never seen
    [_strip.layer removeAnimationForKey:kScroll];
    [_fade removeAnimationForKey:kScroll];
    _begins = _ends = 0;
    if (!scrolls) return;
    CGFloat edge = MIN(kFade / size.width, 0.2);
    // At rest only the edge the text runs past fades, and its start stays crisp; moving, both do.
    NSArray<NSNumber *> *away = @[@0, @(edge), @(1 - edge), @1];
    NSArray<NSNumber *> *atStart = _rightToLeft ? @[@0, @(edge), @1, @1] : @[@0, @0, @(1 - edge), @1];
    _fade.locations = atStart;
    if (_held || _turns >= kTurns) return;
    _turns++;
    CFTimeInterval glide = turn / kSpeed;
    // One way round: the copy arrives where the text began, so the jump back shows nothing.
    CABasicAnimation *scroll = [CABasicAnimation animationWithKeyPath:@"transform.translation.x"];
    scroll.fromValue = @0;
    scroll.toValue = @(-travel);
    CAKeyframeAnimation *start = [CAKeyframeAnimation animationWithKeyPath:@"locations"];
    start.values = @[atStart, away, away, atStart];
    start.keyTimes = @[@0, @(kStartFade / glide), @(1 - kStartFade / glide), @1];
    // Nothing is drawn during the rest: each turn is an animation of its own that begins after it, and its end asks for
    // the next one.
    __weak UIView *weakSelf = self;
    [CATransaction begin];
    [CATransaction setCompletionBlock:^{
        if (UIApplication.sharedApplication.applicationState != UIApplicationStateBackground) [weakSelf setNeedsLayout];
    }];
    // The rest begins once the partner is back at its start too, so nothing is drawn until both leave again. One faded out counts for nothing.
    CFTimeInterval now = CACurrentMediaTime();
    SGMarqueeLabel *partner = self.partner;
    CFTimeInterval partnerRests = partner.alpha > 0 ? (partner->_begins > now ? partner->_begins - kRest : partner->_ends) : 0;
    _begins = MAX(now, partnerRests) + kRest;
    _ends = _begins + glide;
    CFTimeInterval begin = [self.layer convertTime:_begins fromLayer:nil];
    for (CAAnimation *animation in @[scroll, start]) {
        animation.beginTime = begin;
        animation.duration = glide;
        // A text's scroll needs no more than the display's base rate.
        if (@available(iOS 15.0, *)) animation.preferredFrameRateRange = CAFrameRateRangeMake(30, 60, 60);
    }
    [_strip.layer addAnimation:scroll forKey:kScroll];
    [_fade addAnimation:start forKey:kScroll];
    [CATransaction commit];
}

@end
