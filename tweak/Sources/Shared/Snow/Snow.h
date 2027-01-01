// Optional, low-cost snowfall over the full-screen player. The effect is local and never sends device data.
#import <UIKit/UIKit.h>

#define SGKeySnow @"spotifyglass.snow"
#define SGKeySnowIntensity @"spotifyglass.snow.intensity"

// Keeps one non-interactive emitter on the player background plane; removes it when snowfall is off.
void SGSnowUpdate(UIView *plane);
NSArray *SGSnowSettingsRows(void);
