// Shared/Lossless on the Mac, with Spotify's player and preferences stood in for: Spotify's streaming quality lowered
// and given back (LosslessQuality.x).
#import <Foundation/Foundation.h>
#import "Core/SGCore.h"
#import "Shared/Lossless/LosslessQuality.h"
#import "Shared/SpotifyPrefs/SpotifyPrefs.h"

static int sg_failures;
#define CHECK(ok, ...) do { bool _ok = (ok); if (!_ok) sg_failures++; printf("%s ", _ok ? "  ok  " : "FAILED"); printf(__VA_ARGS__); printf("\n"); } while (0)

#pragma mark - stand-ins

@interface Preferences : NSObject
@property (nonatomic) NSInteger audioPlayBitrate, audioPlayBitrateNonMetered;
@end
@implementation Preferences
@end

static Preferences *sg_preferences;
SPTPreferences *SGSpotifyPreferences(void) { return (id)sg_preferences; }

#pragma mark - the checks

static void setQuality(NSInteger metered, NSInteger nonMetered) {
    sg_preferences.audioPlayBitrate = metered;
    sg_preferences.audioPlayBitrateNonMetered = nonMetered;
}

static BOOL quality(NSInteger metered, NSInteger nonMetered) {
    return sg_preferences.audioPlayBitrate == metered && sg_preferences.audioPlayBitrateNonMetered == nonMetered;
}

static void checkQuality(void) {
    // Cellular, Wi-Fi: the user's before, what they pick while it is lowered (0 for nothing), and what is right after.
    static const NSInteger cases[][6] = {{3, 4, 0, 0, 3, 4}, {3, 4, 2, 0, 2, 4}, {3, 4, 0, 5, 3, 5}, {3, 4, 2, 5, 2, 5}, {1, 4, 0, 0, 1, 4}};
    for (size_t i = 0; i < sizeof cases / sizeof *cases; i++) {
        const NSInteger *c = cases[i];
        setQuality(c[0], c[1]);
        SGLosslessLowerQuality(YES);
        BOOL lowered = quality(1, 1);
        if (c[2]) sg_preferences.audioPlayBitrate = c[2];
        if (c[3]) sg_preferences.audioPlayBitrateNonMetered = c[3];
        SGLosslessLowerQuality(NO);
        CHECK(lowered && quality(c[4], c[5]), "quality %ld/%ld, then %ld/%ld picked while lowered: back to %ld/%ld", (long)c[0], (long)c[1], (long)c[2], (long)c[3],
              (long)sg_preferences.audioPlayBitrate, (long)sg_preferences.audioPlayBitrateNonMetered);
    }
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        sg_preferences = [Preferences new];
        checkQuality();
        printf("RESULT failures=%d\n", sg_failures);
        return sg_failures ? 1 : 0;
    }
}
