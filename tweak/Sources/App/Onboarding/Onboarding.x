// Fresh installs go straight into Spotify with NovaSpotify's recommended defaults. The welcome tour
// remains available from Mod Settings, but it no longer interrupts the first launch.
#import "Core/SGCore.h"
#import "Onboarding.h"
#import "Shared/AdBlock/AdBlock.h"

%ctor {
    if (!SGFlag(SGKeyOnboardingSeen, NO)) {
        NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;

        // Only seed unset preferences, so an install with existing choices keeps them.
        // Store the redesign preference even below iOS 26: SGUIMode keeps it inactive until
        // the Liquid Glass APIs are available, then enables it without accepting an unsafe warning.
        for (NSString *key in @[SGKeyRedesign, SGKeyHideAds, SGKeyHideUpsells, SGKeyFakePremium]) {
            if (![defaults objectForKey:key]) SGSetEnabled(key, YES);
        }

        // SponsorBlock is intentionally not enabled; its unset preference defaults to off.
        SGSetEnabled(SGKeyOnboardingSeen, YES);
    }

    SGCheckEnvironmentOnce();
}
