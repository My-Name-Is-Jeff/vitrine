// Which action each place has, and the wait that tells one tap from two.
#import "Core/SGPrefs.h"
#import "Gestures.h"
#import "TapActions.h"

NSString *const SGTapNowPlayingBar = @"nowPlayingBar";
static const NSTimeInterval kSecondTap = 0.3;

// One list for every place, so with nothing set a tap and a pass of the bar read one empty setting.
static NSString *const kKey = @"spotifyglass.taps", *const kPlace = @"place";
static NSString *const kKinds[] = {@"double", @"hold"};

BOOL SGTapAnySet(void) {
    return SGArray(kKey).count > 0;
}

BOOL SGTapTakesHold(NSString *place) {
    return ![place isEqualToString:@"tab:home"];
}

NSInteger SGTapActionOf(NSString *place, SGTapKind kind) {
    if (!place || (kind == SGTapHold && !SGTapTakesHold(place))) return SGGestureNothing;
    for (NSDictionary *entry in SGArray(kKey)) {
        if ([entry[kPlace] isEqual:place]) return [entry[kKinds[kind]] integerValue];
    }
    return SGGestureNothing;
}

void SGSetTapAction(NSString *place, SGTapKind kind, NSInteger action) {
    NSMutableArray<NSDictionary *> *entries = [NSMutableArray array];
    NSMutableDictionary *mine = [NSMutableDictionary dictionaryWithObject:place forKey:kPlace];
    for (NSDictionary *entry in SGArray(kKey)) {
        if ([entry[kPlace] isEqual:place]) [mine addEntriesFromDictionary:entry];
        else [entries addObject:entry];
    }
    mine[kKinds[kind]] = action == SGGestureNothing ? nil : @(action);
    if (mine.count > 1) [entries addObject:mine];
    [NSUserDefaults.standardUserDefaults setObject:entries forKey:kKey];
    SGPrefsChanged();
}

NSArray<NSNumber *> *SGTapActionChoices(BOOL dj, BOOL lyrics) {
    NSMutableArray<NSNumber *> *choices = [@[@(SGGestureNothing), @(SGTapSearch), @(SGTapQueue)] mutableCopy];
    if (dj) [choices addObject:@(SGTapDJ)];
    if (lyrics) [choices addObject:@(SGTapLyrics)];
    [choices addObjectsFromArray:@[@(SGGesturePlayPause), @(SGGestureNextTrack), @(SGGesturePreviousTrack), @(SGGestureLike),
                                   @(SGGestureShuffle), @(SGGestureRepeat), @(SGGestureSeekBack), @(SGGestureSeekForward)]];
    return choices;
}

NSString *SGTapActionName(NSInteger action) {
    switch (action) {
        case SGTapSearch: return @"Search with keyboard";
        case SGTapQueue: return @"Queue";
        case SGTapDJ: return @"Start Vitrine DJ";
        case SGTapLyrics: return @"Lyrics";
    }
    return SGGestureActionNames()[(NSUInteger)action];
}

#pragma mark - one tap or two

static NSString *sg_waiting;
static NSUInteger sg_turn;

BOOL SGTapWaits(NSString *place, void (^single)(void), void (^twice)(void)) {
    NSString *before = sg_waiting;
    sg_waiting = nil;
    NSUInteger turn = ++sg_turn;
    if (!SGTapActionOf(place, SGTapDouble)) return NO;
    if ([before isEqualToString:place]) {
        SGTapPerform(place, SGTapDouble);
        if (twice) twice();
        return YES;
    }
    sg_waiting = place;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kSecondTap * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (turn != sg_turn) return;
        sg_waiting = nil;
        single();
    });
    return YES;
}
