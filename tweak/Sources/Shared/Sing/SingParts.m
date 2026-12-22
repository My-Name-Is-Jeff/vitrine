#import "Shared/Lyrics/Lyrics.h"
#import "SingParts.h"

// Lyrics start a line on its first word; the breath before and the reverb after are the singer's too.
static const NSInteger kEarly = 150, kLate = 250;
// The other side's lines this near each other are one stretch, and a stretch this short is left out, so the vocals do
// not blink between two lines.
static const NSInteger kJoin = 4000, kShortest = 400;
// A break: this long at least, begun this long after the last line and over this long before the next, as singing the
// lyrics leave out is mostly near the lines; and this far from the song's ends, Spotify's longest crossfade.
static const NSInteger kBreak = 8000, kBreakAfter = 2000, kBreakBefore = 1000, kCrossfade = 12000;

// Apple's name for everyone at once, in lyrics that name their singers.
static NSString *const kEveryone = @"v1000";

static void add(NSMutableIndexSet *set, NSInteger start, NSInteger end) {
    start = MAX(0, start);
    if (end > start) [set addIndexesInRange:NSMakeRange((NSUInteger)start, (NSUInteger)(end - start))];
}

static BOOL isMine(SGKaraokeLine *line, SGSingPart part, BOOL duet) {
    return part == SGSingPartAll || !duet || [line.voice isEqualToString:kEveryone]
           || (line.align == SGKaraokeAlignTrailing) == (part == SGSingPartSecond);
}

static BOOL isDuet(NSArray<SGKaraokeLine *> *lines) {
    SGKaraokeAlign first = lines.firstObject.align;
    for (SGKaraokeLine *line in lines) {
        if (line.align != first) return YES;
    }
    return NO;
}

// When the lead is sung out: a source's line lasts until its backing vocals end, so with those it is the last word's end.
static NSInteger leadEnd(SGKaraokeLine *line) {
    return line.backing && line.timing == SGKaraokeTimingWords && line.words.count ? line.words.lastObject.end : line.end;
}

static void addLead(NSMutableIndexSet *set, SGKaraokeLine *line) {
    add(set, line.start - kEarly, leadEnd(line) + kLate);
}

BOOL SGSingWhoSings(NSArray<SGKaraokeLine *> *lines, SGSingPart part, BOOL keepBacking, NSIndexSet **mine, NSIndexSet **others) {
    *mine = *others = nil;
    if (!lines.count || SGKaraokeLinesTiming(lines) == SGKaraokeTimingNone) return NO;
    NSMutableIndexSet *goes = [NSMutableIndexSet indexSet], *stays = [NSMutableIndexSet indexSet];
    BOOL duet = isDuet(lines);
    for (SGKaraokeLine *line in lines) {
        if (line.timing == SGKaraokeTimingNone) continue;
        BOOL my = isMine(line, part, duet);
        addLead(my ? goes : stays, line);
        if (line.backing) addLead(my && !keepBacking ? goes : stays, line.backing);
    }
    NSMutableIndexSet *joined = [stays mutableCopy];
    __block NSUInteger last = NSNotFound;
    [stays enumerateRangesUsingBlock:^(NSRange range, BOOL *stop) {
        if (last != NSNotFound && range.location - last <= (NSUInteger)kJoin) [joined addIndexesInRange:NSMakeRange(last, range.location - last)];
        last = NSMaxRange(range);
    }];
    [joined removeIndexes:goes];
    NSMutableIndexSet *kept = [NSMutableIndexSet indexSet];
    [joined enumerateRangesUsingBlock:^(NSRange range, BOOL *stop) {
        if (range.length >= (NSUInteger)kShortest) [kept addIndexesInRange:range];
    }];
    *mine = goes;
    *others = kept;
    return YES;
}

NSInteger SGSingNextTurn(NSIndexSet *set, NSInteger ms) {
    __block NSInteger next = -1;
    [set enumerateRangesUsingBlock:^(NSRange range, BOOL *stop) {
        NSInteger start = (NSInteger)range.location, end = (NSInteger)NSMaxRange(range);
        if (end <= ms) return;
        next = (start > ms ? start : end) - ms;
        *stop = YES;
    }];
    return next;
}

NSIndexSet *SGSingOutside(NSIndexSet *mine) {
    NSMutableIndexSet *outside = [NSMutableIndexSet indexSetWithIndexesInRange:NSMakeRange(0, INT32_MAX)];
    [outside removeIndexes:mine];
    return outside;
}

NSRange SGSingBreak(NSIndexSet *idle, NSInteger ms, NSInteger duration) {
    __block NSRange found = NSMakeRange(0, 0);
    [idle enumerateRangesUsingBlock:^(NSRange range, BOOL *stop) {
        NSInteger start = (NSInteger)range.location, end = MIN((NSInteger)NSMaxRange(range), duration);
        NSInteger from = MAX(kCrossfade, start + kBreakAfter), to = MIN(end - kBreakBefore, duration - kCrossfade);
        if (end - start < kBreak || to <= from || to <= ms) return;
        found = NSMakeRange((NSUInteger)from, (NSUInteger)(to - from));
        *stop = YES;
    }];
    return found;
}
