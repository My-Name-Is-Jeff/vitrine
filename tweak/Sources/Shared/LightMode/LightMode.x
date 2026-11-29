// Light Mode: turn Spotify's dark presentation into a light one while keeping text readable.
// Semantic UIKit colours follow a light trait environment; explicit and attributed text colours are
// normalised separately because an attributed run takes precedence over UILabel.textColor.
#import "Core/SGCore.h"
#import "LightMode.h"
#import "Headers/SPTEncoreIconView.h"
#import <CoreText/CoreText.h>

// Light gray for backgrounds: #F5F5F5 (RGB: 245/255 ≈ 0.96)
static const CGFloat kLightBgWhite = 0.96;
// Dark gray for text: #333333 (RGB: 51/255 ≈ 0.20)
static const CGFloat kDarkTextWhite = 0.20;

// Dark background: white < 0.35 AND alpha > 0.9 (avoid transparent views)
static BOOL isDarkBackground(CGColorRef color) {
    if (!color || CFGetTypeID(color) != CGColorGetTypeID()) return NO;
    CGFloat alpha = CGColorGetAlpha(color);
    if (alpha < 0.9) return NO;
    const CGFloat *c = CGColorGetComponents(color);
    size_t n = CGColorGetNumberOfComponents(color);
    if (n == 2) return c[0] < 0.35;
    if (n < 3) return NO;
    CGFloat white = (c[0] + c[1] + c[2]) / 3.0;
    return white < 0.35;
}

// The image/icon path keeps its existing opacity test; text has its own unconditional conversion below.
static BOOL isLightText(CGColorRef color) {
    if (!color || CFGetTypeID(color) != CGColorGetTypeID() || CGColorGetAlpha(color) < 0.05) return NO;
    const CGFloat *components = CGColorGetComponents(color);
    size_t count = CGColorGetNumberOfComponents(color);
    if (count == 2) return components[0] >= 0.68;
    if (count < 3) return NO;
    // Preserve Spotify's coloured glyphs; only neutral white/light-grey artwork needs inversion.
    CGFloat high = MAX(components[0], MAX(components[1], components[2]));
    CGFloat low = MIN(components[0], MIN(components[1], components[2]));
    return low >= 0.68 && high - low <= 0.12;
}

// Layers get set from background threads too, so no autoreleased UIColor here.
static CGColorRef copyLightBackground(CGColorRef color) {
    CGFloat alpha = CGColorGetAlpha(color);
    return CGColorCreateGenericGray(kLightBgWhite, alpha);
}

static CGColorRef copyDarkText(CGColorRef color) {
    CGFloat alpha = CGColorGetAlpha(color);
    return CGColorCreateGenericGray(kDarkTextWhite, alpha);
}

static UIColor *darkTextColor(UIColor *color) {
    if (!color) return nil;
    return [UIColor colorWithWhite:kDarkTextWhite alpha:CGColorGetAlpha(color.CGColor)];
}

static NSString *coreTextForegroundKey(void) {
    return (__bridge NSString *)kCTForegroundColorAttributeName;
}

// UIKit stores NSForegroundColorAttributeName as UIColor. Core Text stores
// kCTForegroundColorAttributeName as CGColorRef. Keep the two representations intact.
static id darkTextAttributeValue(NSString *key, id value) {
    if (!value || value == NSNull.null) return value;

    if ([key isEqualToString:NSForegroundColorAttributeName]) {
        if ([value isKindOfClass:UIColor.class]) return darkTextColor((UIColor *)value);
        return value;
    }

    if ([key isEqualToString:coreTextForegroundKey()]) {
        if ([value isKindOfClass:UIColor.class]) return darkTextColor((UIColor *)value);
        CGColorRef color = (__bridge CGColorRef)value;
        return CFBridgingRelease(copyDarkText(color));
    }

    return value;
}

static NSDictionary *darkTextAttributes(NSDictionary *attributes) {
    if (![attributes isKindOfClass:NSDictionary.class] || attributes.count == 0) return attributes ?: @{};
    NSMutableDictionary *result = [attributes mutableCopy];

    id foreground = result[NSForegroundColorAttributeName];
    if (foreground) {
        result[NSForegroundColorAttributeName] = darkTextAttributeValue(NSForegroundColorAttributeName, foreground);
    }

    NSString *coreTextKey = coreTextForegroundKey();
    id coreTextForeground = result[coreTextKey];
    if (coreTextForeground) {
        result[coreTextKey] = darkTextAttributeValue(coreTextKey, coreTextForeground);
    }

    return result;
}

// Work on a copy: Spotify can reuse its source attributed string elsewhere, and mutating it here
// would unexpectedly change text outside the label or control that is being displayed.
static NSAttributedString *darkAttributedText(NSAttributedString *text) {
    if (![text isKindOfClass:NSAttributedString.class] || text.length == 0) return text;

    NSMutableAttributedString *result = [text mutableCopy];
    NSArray<NSString *> *keys = @[NSForegroundColorAttributeName, coreTextForegroundKey()];
    NSRange fullRange = NSMakeRange(0, text.length);

    for (NSString *key in keys) {
        [text enumerateAttribute:key inRange:fullRange options:0 usingBlock:^(id value, NSRange range, BOOL *stop) {
            if (!value) return;
            id dark = darkTextAttributeValue(key, value);
            if (dark && dark != value) [result addAttribute:key value:dark range:range];
        }];
    }

    return result;
}

static void applyLightAppearanceToWindows(void) {
    if (!SGFlag(SGKeyLightMode, NO)) return;

    UIApplication *application = UIApplication.sharedApplication;
    for (UIScene *scene in application.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class]) continue;

        UIWindowScene *windowScene = (UIWindowScene *)scene;
        for (UIWindow *window in windowScene.windows) {
            window.overrideUserInterfaceStyle = UIUserInterfaceStyleLight;
            window.rootViewController.overrideUserInterfaceStyle = UIUserInterfaceStyleLight;
        }
    }
}

static void installLightAppearanceObservers(void) {
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    NSArray<NSNotificationName> *names = @[
        UIApplicationDidFinishLaunchingNotification,
        UIApplicationDidBecomeActiveNotification,
        UISceneDidActivateNotification
    ];

    // Use queue:nil and hop to main. Spotify can post notifications from a worker thread, and
    // waiting synchronously for main from that thread can deadlock launch.
    for (NSNotificationName name in names) {
        [center addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *note) {
            dispatch_async(dispatch_get_main_queue(), ^{
                applyLightAppearanceToWindows();
            });
        }];
    }

    dispatch_async(dispatch_get_main_queue(), ^{
        applyLightAppearanceToWindows();
    });
}

// CALayer backgroundColor
%hook CALayer
- (void)setBackgroundColor:(CGColorRef)color {
    if (!SGFlag(SGKeyLightMode, NO) || !isDarkBackground(color)) {
        %orig;
        return;
    }
    CGColorRef light = copyLightBackground(color);
    %orig(light);
    CGColorRelease(light);
}

- (void)setShadowColor:(CGColorRef)color {
    if (!SGFlag(SGKeyLightMode, NO) || !color || !isDarkBackground(color)) {
        %orig;
        return;
    }
    CGColorRef light = copyLightBackground(color);
    %orig(light);
    CGColorRelease(light);
}
%end

// UIKit's semantic colours (label, secondaryLabel, systemBackground, etc.) must resolve in
// light mode too. Force dark overrides back to light on both views and controllers, not just
// the app's first window. The window pass also handles windows made before the first layout.
%hook UIView
- (void)setOverrideUserInterfaceStyle:(UIUserInterfaceStyle)style {
    if (SGFlag(SGKeyLightMode, NO)) style = UIUserInterfaceStyleLight;
    %orig(style);
}

- (void)setBackgroundColor:(UIColor *)color {
    if (!SGFlag(SGKeyLightMode, NO) || !color) {
        %orig;
        return;
    }
    CGColorRef cgColor = color.CGColor;
    if (!isDarkBackground(cgColor)) {
        %orig;
        return;
    }
    CGColorRef light = copyLightBackground(cgColor);
    %orig([UIColor colorWithCGColor:light]);
    CGColorRelease(light);
}

- (void)setTintColor:(UIColor *)color {
    if (SGFlag(SGKeyLightMode, NO) && color && isLightText(color.CGColor)) {
        color = darkTextColor(color);
    }
    %orig(color);
}
%end

%hook UIViewController
- (void)setOverrideUserInterfaceStyle:(UIUserInterfaceStyle)style {
    if (SGFlag(SGKeyLightMode, NO)) style = UIUserInterfaceStyleLight;
    %orig(style);
}

- (void)viewDidLoad {
    %orig;
    if (SGFlag(SGKeyLightMode, NO)) self.overrideUserInterfaceStyle = UIUserInterfaceStyleLight;
}
%end

%hook UIWindow
- (void)makeKeyAndVisible {
    %orig;
    if (SGFlag(SGKeyLightMode, NO)) {
        self.overrideUserInterfaceStyle = UIUserInterfaceStyleLight;
        self.rootViewController.overrideUserInterfaceStyle = UIUserInterfaceStyleLight;
    }
}
%end

// Plain UIKit text colours. Every explicit text colour becomes dark, including Spotify's
// bright accent-coloured text. Attributed runs are handled separately below.
%hook UILabel
- (void)setTextColor:(UIColor *)color {
    BOOL dynamicHomeTitle = [self.accessibilityIdentifier isEqualToString:@"SGRHomeDynamicTitle"];
    %orig(SGFlag(SGKeyLightMode, NO) && color && !dynamicHomeTitle ? darkTextColor(color) : color);
}

- (void)setAttributedText:(NSAttributedString *)text {
    BOOL dynamicHomeTitle = [self.accessibilityIdentifier isEqualToString:@"SGRHomeDynamicTitle"];
    %orig(SGFlag(SGKeyLightMode, NO) && !dynamicHomeTitle ? darkAttributedText(text) : text);
}
%end

%hook UITextView
- (void)setTextColor:(UIColor *)color {
    %orig(SGFlag(SGKeyLightMode, NO) && color ? darkTextColor(color) : color);
}

- (void)setAttributedText:(NSAttributedString *)text {
    %orig(SGFlag(SGKeyLightMode, NO) ? darkAttributedText(text) : text);
}

- (void)setLinkTextAttributes:(NSDictionary *)attributes {
    %orig(SGFlag(SGKeyLightMode, NO) ? darkTextAttributes(attributes) : attributes);
}

- (void)setTypingAttributes:(NSDictionary *)attributes {
    %orig(SGFlag(SGKeyLightMode, NO) ? darkTextAttributes(attributes) : attributes);
}
%end

%hook UITextField
- (void)setTextColor:(UIColor *)color {
    %orig(SGFlag(SGKeyLightMode, NO) && color ? darkTextColor(color) : color);
}

- (void)setAttributedText:(NSAttributedString *)text {
    %orig(SGFlag(SGKeyLightMode, NO) ? darkAttributedText(text) : text);
}

- (void)setAttributedPlaceholder:(NSAttributedString *)text {
    %orig(SGFlag(SGKeyLightMode, NO) ? darkAttributedText(text) : text);
}

- (void)setDefaultTextAttributes:(NSDictionary *)attributes {
    %orig(SGFlag(SGKeyLightMode, NO) ? darkTextAttributes(attributes) : attributes);
}
%end

%hook UIButton
- (void)setTitleColor:(UIColor *)color forState:(UIControlState)state {
    %orig(SGFlag(SGKeyLightMode, NO) && color ? darkTextColor(color) : color, state);
}

- (void)setAttributedTitle:(NSAttributedString *)title forState:(UIControlState)state {
    %orig(SGFlag(SGKeyLightMode, NO) ? darkAttributedText(title) : title, state);
}
%end

// Text attributes are stored on bar/segmented-control appearance objects rather than labels.
// Normalise them at assignment so UIKit cannot reintroduce white text when it builds a title view.
%hook UIBarItem
- (void)setTintColor:(UIColor *)color {
    %orig(SGFlag(SGKeyLightMode, NO) && color && isLightText(color.CGColor) ? darkTextColor(color) : color);
}

- (void)setTitleTextAttributes:(NSDictionary *)attributes forState:(UIControlState)state {
    %orig(SGFlag(SGKeyLightMode, NO) ? darkTextAttributes(attributes) : attributes, state);
}
%end

%hook UIBarButtonItemStateAppearance
- (void)setTitleTextAttributes:(NSDictionary *)attributes {
    %orig(SGFlag(SGKeyLightMode, NO) ? darkTextAttributes(attributes) : attributes);
}
%end

%hook UITabBarItemStateAppearance
- (void)setTitleTextAttributes:(NSDictionary *)attributes {
    %orig(SGFlag(SGKeyLightMode, NO) ? darkTextAttributes(attributes) : attributes);
}
%end

%hook UINavigationBarAppearance
- (void)setTitleTextAttributes:(NSDictionary *)attributes {
    %orig(SGFlag(SGKeyLightMode, NO) ? darkTextAttributes(attributes) : attributes);
}

- (void)setLargeTitleTextAttributes:(NSDictionary *)attributes {
    %orig(SGFlag(SGKeyLightMode, NO) ? darkTextAttributes(attributes) : attributes);
}

- (void)setSubtitleTextAttributes:(NSDictionary *)attributes {
    %orig(SGFlag(SGKeyLightMode, NO) ? darkTextAttributes(attributes) : attributes);
}

- (void)setLargeSubtitleTextAttributes:(NSDictionary *)attributes {
    %orig(SGFlag(SGKeyLightMode, NO) ? darkTextAttributes(attributes) : attributes);
}
%end

%hook UISegmentedControl
- (void)setTitleTextAttributes:(NSDictionary *)attributes forState:(UIControlState)state {
    %orig(SGFlag(SGKeyLightMode, NO) ? darkTextAttributes(attributes) : attributes, state);
}
%end

// Text rendered directly by Core Animation does not pass through UILabel at all.
%hook CATextLayer
- (void)setForegroundColor:(CGColorRef)color {
    if (!SGFlag(SGKeyLightMode, NO) || !color) {
        %orig;
        return;
    }
    CGColorRef dark = copyDarkText(color);
    %orig(dark);
    CGColorRelease(dark);
}

- (void)setString:(id)string {
    if (SGFlag(SGKeyLightMode, NO) && [string isKindOfClass:NSAttributedString.class]) {
        string = darkAttributedText((NSAttributedString *)string);
    }
    %orig(string);
}
%end

// Catch attributed strings at creation and mutation, including the TextKit storage path.
%hook NSAttributedString
- (instancetype)initWithString:(NSString *)string attributes:(NSDictionary *)attributes {
    return %orig(string, SGFlag(SGKeyLightMode, NO) ? darkTextAttributes(attributes) : attributes);
}
%end

%hook NSMutableAttributedString
- (instancetype)initWithString:(NSString *)string attributes:(NSDictionary *)attributes {
    return %orig(string, SGFlag(SGKeyLightMode, NO) ? darkTextAttributes(attributes) : attributes);
}

- (void)addAttribute:(NSString *)name value:(id)value range:(NSRange)range {
    if (SGFlag(SGKeyLightMode, NO)) value = darkTextAttributeValue(name, value);
    %orig(name, value, range);
}

- (void)addAttributes:(NSDictionary *)attributes range:(NSRange)range {
    %orig(SGFlag(SGKeyLightMode, NO) ? darkTextAttributes(attributes) : attributes, range);
}

- (void)setAttributes:(NSDictionary *)attributes range:(NSRange)range {
    %orig(SGFlag(SGKeyLightMode, NO) ? darkTextAttributes(attributes) : attributes, range);
}

- (void)appendAttributedString:(NSAttributedString *)text {
    %orig(SGFlag(SGKeyLightMode, NO) ? darkAttributedText(text) : text);
}

- (void)setAttributedString:(NSAttributedString *)text {
    %orig(SGFlag(SGKeyLightMode, NO) ? darkAttributedText(text) : text);
}
%end

%hook NSTextStorage
- (void)addAttribute:(NSString *)name value:(id)value range:(NSRange)range {
    if (SGFlag(SGKeyLightMode, NO)) value = darkTextAttributeValue(name, value);
    %orig(name, value, range);
}

- (void)addAttributes:(NSDictionary *)attributes range:(NSRange)range {
    %orig(SGFlag(SGKeyLightMode, NO) ? darkTextAttributes(attributes) : attributes, range);
}

- (void)setAttributes:(NSDictionary *)attributes range:(NSRange)range {
    %orig(SGFlag(SGKeyLightMode, NO) ? darkTextAttributes(attributes) : attributes, range);
}

- (void)setAttributedString:(NSAttributedString *)text {
    %orig(SGFlag(SGKeyLightMode, NO) ? darkAttributedText(text) : text);
}
%end

// Existing background conversions remain selective: dark opaque surfaces turn light, while transparent
// views and image content keep their original appearance.
%hook UITableView
- (void)setBackgroundColor:(UIColor *)color {
    if (!SGFlag(SGKeyLightMode, NO) || !color || !isDarkBackground(color.CGColor)) {
        %orig;
        return;
    }
    CGColorRef light = copyLightBackground(color.CGColor);
    %orig([UIColor colorWithCGColor:light]);
    CGColorRelease(light);
}
%end

%hook UICollectionView
- (void)setBackgroundColor:(UIColor *)color {
    if (!SGFlag(SGKeyLightMode, NO) || !color || !isDarkBackground(color.CGColor)) {
        %orig;
        return;
    }
    CGColorRef light = copyLightBackground(color.CGColor);
    %orig([UIColor colorWithCGColor:light]);
    CGColorRelease(light);
}
%end

%hook UISwitch
- (void)setOnTintColor:(UIColor *)color {
    if (!SGFlag(SGKeyLightMode, NO) || !color || !isDarkBackground(color.CGColor)) {
        %orig;
        return;
    }
    CGColorRef light = copyLightBackground(color.CGColor);
    %orig([UIColor colorWithCGColor:light]);
    CGColorRelease(light);
}
%end

// Image tint is separate from text: preserve coloured artwork and accents, but invert neutral white glyphs.
%hook UIImageView
- (void)setTintColor:(UIColor *)color {
    if (!SGFlag(SGKeyLightMode, NO) || !color || !isLightText(color.CGColor)) {
        %orig;
        return;
    }
    CGColorRef dark = copyDarkText(color.CGColor);
    %orig([UIColor colorWithCGColor:dark]);
    CGColorRelease(dark);
}
%end

// Spotify uses UIButton tint for several sidebar and player controls rather than UIImageView tint.
%hook UIButton
- (void)setTintColor:(UIColor *)color {
    if (!SGFlag(SGKeyLightMode, NO) || !color || !isLightText(color.CGColor)) {
        %orig;
        return;
    }
    CGColorRef dark = copyDarkText(color.CGColor);
    %orig([UIColor colorWithCGColor:dark]);
    CGColorRelease(dark);
}
%end

// Encore's vector icons bypass UIImageView/UIButton tint and carry their own foreground colours.
%hook SPTEncoreIconView
- (void)setForegroundColor:(UIColor *)color {
    if (SGFlag(SGKeyLightMode, NO) && color && isLightText(color.CGColor)) color = darkTextColor(color);
    %orig(color);
}
- (void)setActiveForegroundColor:(UIColor *)color {
    if (SGFlag(SGKeyLightMode, NO) && color && isLightText(color.CGColor)) color = darkTextColor(color);
    %orig(color);
}
%end


// The Now Playing view also draws its seek bar and small glyphs directly with Core Animation.
%hook CAShapeLayer
- (void)setStrokeColor:(CGColorRef)color {
    if (!SGFlag(SGKeyLightMode, NO) || !isLightText(color)) {
        %orig;
        return;
    }
    CGColorRef dark = copyDarkText(color);
    %orig(dark);
    CGColorRelease(dark);
}
- (void)setFillColor:(CGColorRef)color {
    if (!SGFlag(SGKeyLightMode, NO) || !isLightText(color)) {
        %orig;
        return;
    }
    CGColorRef dark = copyDarkText(color);
    %orig(dark);
    CGColorRelease(dark);
}
%end

%hook UIProgressView
- (void)setProgressTintColor:(UIColor *)color {
    %orig(SGFlag(SGKeyLightMode, NO) && color && isLightText(color.CGColor) ? darkTextColor(color) : color);
}
- (void)setTrackTintColor:(UIColor *)color {
    %orig(SGFlag(SGKeyLightMode, NO) && color && isLightText(color.CGColor)
        ? [UIColor colorWithWhite:0.72 alpha:CGColorGetAlpha(color.CGColor)] : color);
}
%end

%hook UISlider
- (void)setMinimumTrackTintColor:(UIColor *)color {
    %orig(SGFlag(SGKeyLightMode, NO) && color && isLightText(color.CGColor) ? darkTextColor(color) : color);
}
- (void)setMaximumTrackTintColor:(UIColor *)color {
    %orig(SGFlag(SGKeyLightMode, NO) && color && isLightText(color.CGColor)
        ? [UIColor colorWithWhite:0.72 alpha:CGColorGetAlpha(color.CGColor)] : color);
}
- (void)setThumbTintColor:(UIColor *)color {
    %orig(SGFlag(SGKeyLightMode, NO) && color && isLightText(color.CGColor) ? darkTextColor(color) : color);
}
%end

%hook CAGradientLayer
- (void)setColors:(NSArray *)colors {
    if (!SGFlag(SGKeyLightMode, NO) || !colors) {
        %orig;
        return;
    }

    NSMutableArray *inverted = [NSMutableArray arrayWithCapacity:colors.count];
    for (id color in colors) {
        if ([color isKindOfClass:UIColor.class]) {
            CGColorRef cgColor = ((UIColor *)color).CGColor;
            if (isDarkBackground(cgColor)) {
                CGColorRef light = copyLightBackground(cgColor);
                [inverted addObject:(__bridge_transfer id)light];
            } else if (isLightText(cgColor)) {
                CGColorRef dark = copyDarkText(cgColor);
                [inverted addObject:(__bridge_transfer id)dark];
            } else {
                [inverted addObject:color];
            }
        } else {
            [inverted addObject:color];
        }
    }
    %orig(inverted);
}
%end

%ctor {
    if (SGFlag(SGKeyLightMode, NO)) {
        %init;
        installLightAppearanceObservers();
        SGLog(@"Light Mode enabled");
    }
}
