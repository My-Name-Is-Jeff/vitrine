#import "Snow.h"
#import "Shared/DeviceProfile/DeviceProfile.h"
#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import <QuartzCore/QuartzCore.h>

static char kSnowOverlayKey, kSnowIntensityKey;
static __weak UIView *sg_snowPlane;

static void refreshSnow(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        UIView *plane = sg_snowPlane;
        if (plane) SGSnowUpdate(plane);
    });
}

@interface SGSnowView : UIView
@end

@implementation SGSnowView
+ (Class)layerClass { return CAEmitterLayer.class; }
@end

// A small, clean six-arm crystal. Keeping the source artwork compact makes the particles read as
// snow at phone scale instead of oversized white stars.
static UIImage *crystalImage(void) {
    static UIImage *image;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        UIGraphicsBeginImageContextWithOptions(CGSizeMake(20, 20), NO, 0);
        CGContextRef context = UIGraphicsGetCurrentContext();
        if (context) {
            CGContextSetStrokeColorWithColor(context, UIColor.whiteColor.CGColor);
            CGContextSetLineWidth(context, 1.0);
            CGContextSetLineCap(context, kCGLineCapRound);
            for (NSUInteger arm = 0; arm < 6; arm++) {
                CGFloat angle = (CGFloat)arm * (CGFloat)M_PI / 3.0;
                CGFloat dx = cos(angle), dy = sin(angle);
                CGContextMoveToPoint(context, 10, 10);
                CGContextAddLineToPoint(context, 10 + dx * 8, 10 + dy * 8);
                CGFloat bx = 10 + dx * 5.2, by = 10 + dy * 5.2;
                for (NSInteger side = -1; side <= 1; side += 2) {
                    CGFloat branch = angle + (CGFloat)side * (CGFloat)M_PI / 3.0;
                    CGContextMoveToPoint(context, bx, by);
                    CGContextAddLineToPoint(context, bx + cos(branch) * 2.6, by + sin(branch) * 2.6);
                }
            }
            CGContextStrokePath(context);
        }
        image = UIGraphicsGetImageFromCurrentImageContext();
        UIGraphicsEndImageContext();
    });
    return image;
}

// The soft particles provide depth between the sharper crystals.
static UIImage *softFlakeImage(void) {
    static UIImage *image;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        UIGraphicsBeginImageContextWithOptions(CGSizeMake(14, 14), NO, 0);
        CGContextRef context = UIGraphicsGetCurrentContext();
        if (context) {
            CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
            CGFloat components[] = {
                1, 1, 1, 0.78,
                1, 1, 1, 0.28,
                1, 1, 1, 0
            };
            CGFloat locations[] = {0, 0.48, 1};
            CGGradientRef gradient = CGGradientCreateWithColorComponents(space, components, locations, 3);
            CGContextDrawRadialGradient(context, gradient, CGPointMake(7, 7), 0, CGPointMake(7, 7), 6.5, 0);
            CGGradientRelease(gradient);
            CGColorSpaceRelease(space);
        }
        image = UIGraphicsGetImageFromCurrentImageContext();
        UIGraphicsEndImageContext();
    });
    return image;
}

static CAEmitterCell *snowCell(UIImage *image, CGFloat scale, CGFloat speed,
                              CGFloat birthRate, CGFloat lifetime, CGFloat wind) {
    CAEmitterCell *cell = [CAEmitterCell emitterCell];
    cell.contents = (__bridge id)image.CGImage;
    cell.birthRate = (float)birthRate;
    cell.lifetime = (float)lifetime;
    cell.lifetimeRange = (float)(lifetime * 0.16);
    cell.velocity = (float)speed;
    cell.velocityRange = (float)(speed * 0.32);
    cell.yAcceleration = 3.0;
    cell.xAcceleration = (float)wind;
    cell.emissionLongitude = (CGFloat)M_PI_2;
    cell.emissionRange = 0.16;
    CGFloat screenScale = MIN(1.12, MAX(0.9, UIScreen.mainScreen.scale / 3.0));
    cell.scale = (float)(scale * SGDeviceLayoutScale() * screenScale);
    cell.scaleRange = (float)(scale * 0.24);
    cell.alpha = 0.82;
    cell.alphaRange = 0.18;
    cell.alphaSpeed = -0.012;
    cell.spin = 0.12;
    cell.spinRange = 0.42;
    return cell;
}

static void removeSnow(UIView *plane, UIView *overlay) {
    [overlay removeFromSuperview];
    objc_setAssociatedObject(plane, &kSnowOverlayKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(plane, &kSnowIntensityKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

void SGSnowUpdate(UIView *plane) {
    if (!plane || !NSThread.isMainThread) return;

    static dispatch_once_t observers;
    dispatch_once(&observers, ^{
        SGObservePrefs(^{ refreshSnow(); });
        NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
        [center addObserverForName:UIAccessibilityReduceMotionStatusDidChangeNotification
                            object:nil queue:NSOperationQueue.mainQueue
                        usingBlock:^(__unused NSNotification *note) { refreshSnow(); }];
        [center addObserverForName:NSProcessInfoPowerStateDidChangeNotification
                            object:nil queue:NSOperationQueue.mainQueue
                        usingBlock:^(__unused NSNotification *note) { refreshSnow(); }];
        [center addObserverForName:UIApplicationDidBecomeActiveNotification
                            object:nil queue:NSOperationQueue.mainQueue
                        usingBlock:^(__unused NSNotification *note) { refreshSnow(); }];
        [center addObserverForName:UIApplicationDidEnterBackgroundNotification
                            object:nil queue:NSOperationQueue.mainQueue
                        usingBlock:^(__unused NSNotification *note) { refreshSnow(); }];
    });

    sg_snowPlane = plane;
    UIView *overlay = objc_getAssociatedObject(plane, &kSnowOverlayKey);
    NSInteger intensity = SGInt(SGKeySnowIntensity, 1);
    intensity = MAX(0, MIN(2, intensity));

    // Respect accessibility and power preferences. No emitter is left running in the background.
    if (!SGFlag(SGKeySnow, NO) || intensity == 0 || UIAccessibilityIsReduceMotionEnabled()
        || NSProcessInfo.processInfo.isLowPowerModeEnabled) {
        removeSnow(plane, overlay);
        return;
    }

    if (!overlay) {
        overlay = [[SGSnowView alloc] initWithFrame:plane.bounds];
        overlay.userInteractionEnabled = NO;
        overlay.accessibilityElementsHidden = YES;
        overlay.isAccessibilityElement = NO;
        overlay.backgroundColor = UIColor.clearColor;
        overlay.opaque = NO;
        CAEmitterLayer *newEmitter = (CAEmitterLayer *)overlay.layer;
        newEmitter.masksToBounds = YES;
        newEmitter.emitterShape = kCAEmitterLayerLine;
        newEmitter.emitterMode = kCAEmitterLayerSurface;
        newEmitter.renderMode = kCAEmitterLayerUnordered;
        newEmitter.beginTime = CACurrentMediaTime();
        objc_setAssociatedObject(plane, &kSnowOverlayKey, overlay, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }

    CAEmitterLayer *emitter = (CAEmitterLayer *)overlay.layer;
    CGFloat multiplier = intensity == 2 ? 1.65 : 1.0;
    NSNumber *previousIntensity = objc_getAssociatedObject(plane, &kSnowIntensityKey);
    if (!previousIntensity || previousIntensity.integerValue != intensity) {
        // Three depths: tiny soft flakes in the distance, then two crystal sizes. Gentle stays
        // deliberately sparse; Rich increases count rather than making every flake huge.
        emitter.emitterCells = @[
            snowCell(softFlakeImage(), 0.24, 23, 1.10 * multiplier, 18, -0.8),
            snowCell(crystalImage(),   0.19, 31, 0.72 * multiplier, 16,  1.0),
            snowCell(crystalImage(),   0.29, 39, 0.34 * multiplier, 14, -0.4)
        ];
        objc_setAssociatedObject(plane, &kSnowIntensityKey, @(intensity), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }

    overlay.frame = plane.bounds;
    emitter.frame = overlay.bounds;
    emitter.emitterPosition = CGPointMake(CGRectGetMidX(overlay.bounds), -1);
    emitter.emitterSize = CGSizeMake(MAX(1, overlay.bounds.size.width), 1);
    emitter.birthRate = UIApplication.sharedApplication.applicationState == UIApplicationStateActive ? 1.0 : 0.0;

    if (overlay.superview != plane) [plane addSubview:overlay];
    else if (plane.subviews.lastObject != overlay) [plane bringSubviewToFront:overlay];
}

NSArray<SGModRow *> *SGSnowSettingsRows(void) {
    SGModRow *enabled = SGOptionRow(SGL(@"Snowfall on player"),
                                    SGL(@"Subtle animated snow over the full-screen music player"), SGKeySnow);
    enabled.searchTerms = @[@"Snow", @"Winter", @"Player animation"];
    SGModRow *intensity = SGMenuRow(SGL(@"Snowfall intensity"),
        @[SGL(@"Off"), SGL(@"Gentle"), SGL(@"Rich")],
        ^NSString *{
            NSInteger value = SGInt(SGKeySnowIntensity, 1);
            NSArray *names = @[SGL(@"Off"), SGL(@"Gentle"), SGL(@"Rich")];
            return names[(NSUInteger)MAX(0, MIN(2, value))];
        }, ^(NSInteger index) {
            SGSetInt(SGKeySnowIntensity, MAX(0, MIN(2, index)));
        });
    intensity.waitsOn = SGKeySnow;
    intensity.searchTerms = @[@"Snow density", @"Snow speed"];
    return @[SGWithSymbol(enabled, @"snowflake"), SGWithSymbol(intensity, @"wind")];
}
