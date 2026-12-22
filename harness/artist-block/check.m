// The skip limit of Shared/ArtistBlock, driven the way ArtistSkip.x drives it: one call per track that comes up.
#import "Shared/ArtistBlock/ArtistBlock.h"

static int failures;
static void expect(BOOL ok, NSString *what) {
    if (!ok) failures++;
    printf("%s %s\n", ok ? "ok  " : "FAIL", what.UTF8String);
}

static void skipLimit(void) {
    // A repeating list of blocked tracks only, each skip bringing the next track half a second later.
    SGSkipRun run = {0};
    NSInteger skips = 0;
    double now = 1000;
    while (skips < 1000 && SGSkipRunTakes(&run, YES, now)) { skips++; now += 0.5; }
    expect(skips == SGSkipsInARow, [NSString stringWithFormat:@"a list of blocked tracks only stops after %ld skips", (long)skips]);
    // The track it rests on plays to its end, and the next is judged afresh.
    expect(SGSkipRunTakes(&run, YES, now + 200), @"the next blocked track is skipped again");

    run = (SGSkipRun){0};
    for (NSInteger i = 0; i < SGSkipsInARow - 1; i++) SGSkipRunTakes(&run, YES, now);
    expect(!SGSkipRunTakes(&run, NO, now), @"a track that is not blocked is not skipped");
    expect(SGSkipRunTakes(&run, YES, now) && SGSkipRunTakes(&run, YES, now), @"and it starts the count again");
}

int main(void) {
    @autoreleasepool {
        skipLimit();
        printf(failures ? "%d failed\n" : "all hold\n", failures);
        return failures != 0;
    }
}
