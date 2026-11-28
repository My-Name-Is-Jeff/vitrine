#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "LightMode.h"

// The Light Mode switch for the Appearance page. Requires restart to take effect because the hooks
// are installed in %ctor when the switch is read at launch.
SGModRow *SGLightModeRow(void) {
    SGModRow *row = SGWithSymbol(SGOptionRow(@"Light Mode", @"Inverts Spotify's dark theme to light mode", SGKeyLightMode), @"sun.max");
    row.changed = ^(BOOL on) {
        SGOfferRestart(on ? @"Light Mode takes over when Spotify starts again. Spotify closes now; open it again to see it."
                        : @"Spotify's dark theme comes back when Spotify starts again. Spotify closes now; open it again to see it.");
    };
    return row;
}
