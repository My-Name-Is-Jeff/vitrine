#import "Snow.h"
#import "Shared/DeviceProfile/DeviceProfile.h"
#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import <QuartzCore/QuartzCore.h>

static char kSnowOverlayKey, kSnowIntensityKey;
static __weak UIView *sg_snowPlane;
static void refreshSnow(void) { dispatch_async(dispatch_get_main_queue(), ^{ if (sg_snowPlane) SGSnowUpdate(sg_snowPlane); }); }

@interface SGSnowView : UIView
@end
@implementation SGSnowView
+ (Class)layerClass { return CAEmitterLayer.class; }
@end

static UIImage *flakeImage(void) {
    static UIImage *image;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        UIGraphicsBeginImageContextWithOptions(CGSizeMake(18, 18), NO, 0);
        CGContextRef context = UIGraphicsGetCurrentContext();
        CGContextSetStrokeColorWithColor(context, UIColor.whiteColor.CGColor);
        CGContextSetLineWidth(context, 1.15);
        CGContextSetLineCap(context, kCGLineCapRound);
        for (NSUInteger arm = 0; arm < 6; arm++) {
            CGFloat angle = (CGFloat)arm * (CGFloat)M_PI / 3.0;
            CGFloat x = 9 + cos(angle) * 7.0;
            CGFloat y = 9 + sin(angle) * 7.0;
            CGContextMoveToPoint(context, 9, 9);
            CGContextAddLineToPoint(context, x, y);
            CGFloat bx = 9 + cos(angle) * 4.4;
            CGFloat by = 9 + sin(angle) * 4.4;
            for (NSInteger side = -1; side <= 1; side += 2) {
                CGFloat branch = angle + (CGFloat)side * (CGFloat)M_PI / 3.0;
                CGContextMoveToPoint(context, bx, by);
                CGContextAddLineToPoint(context, bx + cos(branch) * 2.6, by + sin(branch) * 2.6);
            }
        }
        CGContextStrokePath(context);
        image = UIGraphicsGetImageFromCurrentImageContext();
        UIGraphicsEndImageContext();
    });
    return image;
}

static CAEmitterCell *snowCell(CGFloat scale, CGFloat speed, CGFloat birthRate, CGFloat lifetime) {
    CAEmitterCell *cell = [CAEmitterCell emitterCell];
    cell.contents = (__bridge id)flakeImage().CGImage;
    cell.birthRate = (float)birthRate;
    cell.lifetime = (float)lifetime;
    cell.lifetimeRange = (float)(lifetime * 0.18);
    cell.velocity = (float)speed;
    cell.velocityRange = (float)(speed * 0.38);
    cell.yAcceleration = 7.0;
    cell.xAcceleration = 2.0;
    cell.emissionLongitude = (CGFloat)M_PI_2;
    cell.emissionRange = 0.22;
    cell.scale = (float)(scale * SGDeviceLayoutScale() * MIN(1.12, MAX(0.9, UIScreen.mainScreen.scale / 3.0)));
    cell.scaleRange = (float)(scale * 0.35);
    cell.alphaSpeed = -0.012;
    cell.spin = 0.22;
    cell.spinRange = 0.55;
    return cell;
}

void SGSnowUpdate(UIView *plane) {
    if (!plane || !NSThread.isMainThread) return;
    static dispatch_once_t observers;
    dispatch_once(&observers, ^{
        SGObservePrefs(^{ refreshSnow(); });
        [NSNotificationCenter.defaultCenter addObserverForName:UIAccessibilityReduceMotionStatusDidChangeNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) { refreshSnow(); }];
        [NSNotificationCenter.defaultCenter addObserverForName:NSProcessInfoPowerStateDidChangeNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) { refreshSnow(); }];
    });
    sg_snowPlane = plane;
    UIView *overlay = objc_getAssociatedObject(plane, &kSnowOverlayKey);
    if (!SGFlag(SGKeySnow, NO) || UIAccessibilityIsReduceMotionEnabled()
        || NSProcessInfo.processInfo.isLowPowerModeEnabled) {
        [overlay removeFromSuperview];
        objc_setAssociatedObject(plane, &kSnowOverlayKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(plane, &kSnowIntensityKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }

    NSInteger intensity = SGInt(SGKeySnowIntensity, 1);
    intensity = MAX(0, MIN(2, intensity));
    if (intensity == 0) {
        [overlay removeFromSuperview];
        objc_setAssociatedObject(plane, &kSnowOverlayKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(plane, &kSnowIntensityKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }

    CAEmitterLayer *emitter = (CAEmitterLayer *)overlay.layer;
    if (!overlay) {
        overlay = [[SGSnowView alloc] initWithFrame:plane.bounds];
        overlay.userInteractionEnabled = NO;
        overlay.accessibilityElementsHidden = YES;
        overlay.backgroundColor = UIColor.clearColor;
        emitter = (CAEmitterLayer *)overlay.layer;
        emitter.masksToBounds = YES;
        emitter.emitterShape = kCAEmitterLayerLine;
        emitter.emitterMode = kCAEmitterLayerSurface;
        emitter.renderMode = kCAEmitterLayerUnordered;
        objc_setAssociatedObject(plane, &kSnowOverlayKey, overlay, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [plane addSubview:overlay];
    }
    CGFloat multiplier = intensity == 2 ? 1.7 : 1.0;
    emitter.frame = plane.bounds;
    emitter.emitterPosition = CGPointMake(CGRectGetMidX(plane.bounds), -2);
    emitter.emitterSize = CGSizeMake(MAX(1, plane.bounds.size.width), 1);
    NSNumber *previousIntensity = objc_getAssociatedObject(plane, &kSnowIntensityKey);
    if (!previousIntensity || previousIntensity.integerValue != intensity) {
        emitter.emitterCells = @[
            snowCell(0.55, 30, 0.75 * multiplier, 15),
            snowCell(0.78, 43, 0.48 * multiplier, 12),
            snowCell(0.95, 54, 0.22 * multiplier, 10)
        ];
        objc_setAssociatedObject(plane, &kSnowIntensityKey, @(intensity), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (overlay.superview != plane) [plane addSubview:overlay];
    else if (plane.subviews.lastObject != overlay) [plane bringSubviewToFront:overlay];
}

NSArray<SGModRow *> *SGSnowSettingsRows(void) {
    SGModRow *enabled = SGOptionRow(SGL(@"Snowfall on player"), SGL(@"Subtle animated snow over the full-screen music player"), SGKeySnow);
    enabled.searchTerms = @[@"Snow", @"Winter", @"Player animation"];
    SGModRow *intensity = SGMenuRow(SGL(@"Snowfall intensity"), @[SGL(@"Off"), SGL(@"Gentle"), SGL(@"Rich")],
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
