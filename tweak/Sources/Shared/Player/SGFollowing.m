#import "SGFollowing.h"

const double SGSongEnds = 15;
static const double kSettled = 30;
const NSUInteger SGAlbumPlacesKept = 100;
const double SGAlbumPlaceLasts = 42 * 86400;   // six weeks

@implementation SGMoment
@end

@implementation SGFollowing {
    double _heard, _since;
    BOOL _playing;
}

- (double)settledAt:(double)now {
    return _heard + (_playing ? now - _since : 0);
}

- (void)went:(SGMoment *)before to:(SGMoment *)after at:(double)now {
    _heard = [self settledAt:now];
    _since = now;
    _playing = after.playing;
    if (![before.context isEqualToString:after.context]) {
        _heard = 0;
        _inOrder = NO;
    } else if (![before.track isEqualToString:after.track]) {
        if (before.duration > 0 && before.duration - before.position <= SGSongEnds) _inOrder |= before.fromContext && after.fromContext;
        else _heard = 0;
    }
}

@end

BOOL SGTapIsStray(NSString *context, BOOL oneSong) {
    return oneSong && context && ![context hasPrefix:@"spotify:internal:"] && ![context hasPrefix:@"spotify:search"];
}

BOOL SGTapEnds(SGMoment *now, double settled, NSString *context, BOOL oneSong) {
    return SGTapIsStray(context, oneSong) && now.context && ![context isEqualToString:now.context] && now.playing && settled >= kSettled && now.duration - now.position > SGSongEnds;
}

static NSString *keyOf(NSString *account, NSString *album) { return [NSString stringWithFormat:@"%@ %@", account, album]; }

NSDictionary *SGAlbumPlacesLeft(NSDictionary *places, NSString *account, SGMoment *at, double unixNow) {
    if (!account || ![at.context hasPrefix:@"spotify:album:"] || at.shuffled || !at.fromContext || !at.track) return places;
    NSMutableDictionary *kept = [places ?: @{} mutableCopy];
    NSString *key = keyOf(account, at.context);
    if (!at.nextTrack) {
        [kept removeObjectForKey:key];
        return kept;
    }
    BOOL over = at.duration > 0 && at.duration - at.position <= SGSongEnds;
    NSMutableDictionary *place = [NSMutableDictionary dictionary];
    place[@"track"] = over ? at.nextTrack : at.track;
    place[@"title"] = over ? at.nextTitle : at.title;
    place[@"seconds"] = @(over ? 0 : floor(MAX(0, at.position)));
    place[@"when"] = @(floor(unixNow));
    kept[key] = place;
    if (kept.count > SGAlbumPlacesKept) {
        NSArray *oldest = [kept keysSortedByValueUsingComparator:^NSComparisonResult(id a, id b) { return [a[@"when"] compare:b[@"when"]]; }];
        [kept removeObjectsForKeys:[oldest subarrayWithRange:NSMakeRange(0, kept.count - SGAlbumPlacesKept)]];
    }
    return kept;
}

NSDictionary *SGAlbumPlaceIn(NSDictionary *places, NSString *account, NSString *album, double unixNow) {
    if (!account || !album) return nil;
    NSDictionary *place = places[keyOf(account, album)];
    return place[@"title"] && unixNow - [place[@"when"] doubleValue] <= SGAlbumPlaceLasts ? place : nil;
}

NSString *SGPlaceTime(double seconds) {
    long all = (long)seconds;
    return all >= 3600 ? [NSString stringWithFormat:@"%ld:%02ld:%02ld", all / 3600, all / 60 % 60, all % 60]
                       : [NSString stringWithFormat:@"%ld:%02ld", all / 60, all % 60];
}
