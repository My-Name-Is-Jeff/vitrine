// Light Mode: inverts Spotify's dark theme to light mode. Dark backgrounds become light (#F5F5F5)
// and light text becomes dark (#333333), while preserving album art and images by checking alpha values.
// Avoids affecting transparent views (alpha < 0.9). Works under both Native and Redesigned looks.
#import "Core/SGCore.h"
#import "LightMode.h"

// Light gray for backgrounds: #F5F5F5 (RGB: 245/255 ≈ 0.96)
static const CGFloat kLightBgWhite = 0.96;
// Dark gray for text: #333333 (RGB: 51/255 ≈ 0.20)
static const CGFloat kDarkTextWhite = 0.20;

// Dark background: white < 0.35 AND alpha > 0.9 (avoid transparent views)
static BOOL isDarkBackground(CGColorRef color) {
    if (!color || CFGetTypeID(color) != CGColorGetTypeID()) return NO;
    CGFloat alpha = CGColorGetAlpha(color);
    if (alpha < 0.9) return NO;  // Skip transparent views (preserve images)
    const CGFloat *c = CGColorGetComponents(color);
    size_t n = CGColorGetNumberOfComponents(color);
    if (n == 2) return c[0] < 0.35;  // Grayscale
    if (n < 3) return NO;
    CGFloat white = (c[0] + c[1] + c[2]) / 3.0;
    // Check for very dark colors, not just grayscale - Spotify's dark theme uses mostly grays but also some dark saturated colors
    return white < 0.35;
}

// Light text: white > 0.65 AND alpha > 0.9
static BOOL isLightText(CGColorRef color) {
    if (!color || CFGetTypeID(color) != CGColorGetTypeID()) return NO;
    CGFloat alpha = CGColorGetAlpha(color);
    if (alpha < 0.9) return NO;
    const CGFloat *c = CGColorGetComponents(color);
    size_t n = CGColorGetNumberOfComponents(color);
    if (n == 2) return c[0] > 0.65;  // Grayscale
    if (n < 3) return NO;
    CGFloat white = (c[0] + c[1] + c[2]) / 3.0;
    // Check for very light colors (white, near-white, light grays)
    return white > 0.65;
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

// Hook CALayer backgroundColor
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
    if (!SGFlag(SGKeyLightMode, NO) || !color) {
        %orig;
        return;
    }
    CGColorRef cgColor = color;
    if (isDarkBackground(cgColor)) {
        CGColorRef light = copyLightBackground(cgColor);
        %orig(light);
        CGColorRelease(light);
    } else {
        %orig;
    }
}
%end

// Hook UIView backgroundColor (wraps CALayer)
%hook UIView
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
%end

// Hook UILabel textColor
%hook UILabel
- (void)setTextColor:(UIColor *)color {
    if (!SGFlag(SGKeyLightMode, NO) || !color) {
        %orig;
        return;
    }
    CGColorRef cgColor = color.CGColor;
    if (!isLightText(cgColor)) {
        %orig;
        return;
    }
    CGColorRef dark = copyDarkText(cgColor);
    %orig([UIColor colorWithCGColor:dark]);
    CGColorRelease(dark);
}
%end

// Hook UITextView textColor
%hook UITextView
- (void)setTextColor:(UIColor *)color {
    if (!SGFlag(SGKeyLightMode, NO) || !color) {
        %orig;
        return;
    }
    CGColorRef cgColor = color.CGColor;
    if (!isLightText(cgColor)) {
        %orig;
        return;
    }
    CGColorRef dark = copyDarkText(cgColor);
    %orig([UIColor colorWithCGColor:dark]);
    CGColorRelease(dark);
}
%end

// Hook UITextField textColor
%hook UITextField
- (void)setTextColor:(UIColor *)color {
    if (!SGFlag(SGKeyLightMode, NO) || !color) {
        %orig;
        return;
    }
    CGColorRef cgColor = color.CGColor;
    if (!isLightText(cgColor)) {
        %orig;
        return;
    }
    CGColorRef dark = copyDarkText(cgColor);
    %orig([UIColor colorWithCGColor:dark]);
    CGColorRelease(dark);
}
%end

// Hook UIButton setTitleColor:forState:
%hook UIButton
- (void)setTitleColor:(UIColor *)color forState:(UIControlState)state {
    if (!SGFlag(SGKeyLightMode, NO) || !color) {
        %orig;
        return;
    }
    CGColorRef cgColor = color.CGColor;
    if (!isLightText(cgColor)) {
        %orig;
        return;
    }
    CGColorRef dark = copyDarkText(cgColor);
    %orig([UIColor colorWithCGColor:dark], state);
    CGColorRelease(dark);
}
%end

// Hook UITableView backgroundColor
%hook UITableView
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
%end

// Hook UICollectionView backgroundColor
%hook UICollectionView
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
%end

// Hook UISwitch onTintColor (the thumb track color when on)
%hook UISwitch
- (void)setOnTintColor:(UIColor *)color {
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
%end

// Hook UIImageView tintColor (for icons and symbol images)
%hook UIImageView
- (void)setTintColor:(UIColor *)color {
    if (!SGFlag(SGKeyLightMode, NO) || !color) {
        %orig;
        return;
    }
    CGColorRef cgColor = color.CGColor;
    if (!isLightText(cgColor)) {
        %orig;
        return;
    }
    CGColorRef dark = copyDarkText(cgColor);
    %orig([UIColor colorWithCGColor:dark]);
    CGColorRelease(dark);
}
%end

// Hook CAGradientLayer colors (for gradients that should invert in light mode)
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
        SGLog(@"Light Mode enabled");
    }
}
