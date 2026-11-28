// Light Mode: inverts Spotify's dark theme to light mode (LightMode.x). When enabled,
// dark backgrounds become light and light text becomes dark, while preserving album art
// and images by checking alpha values. Works under both Native and Redesigned looks.
#import <UIKit/UIKit.h>

#define SGKeyLightMode @"spotifyglass.lightmode"

@class SGModRow;
SGModRow *SGLightModeRow(void);   // the Light Mode switch, for the Appearance page

// Whether Light Mode is enabled via the setting OR the system is in light mode
static inline BOOL SGLightModeEnabled(void) {
    return SGFlag(SGKeyLightMode, NO) || UITraitCollection.currentTraitCollection.userInterfaceStyle == UIUserInterfaceStyleLight;
}
