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

static BOOL timed(NSArray<SGKaraokeLine *> *lines) {
    return lines.count && SGKaraokeLinesTiming(lines) != SGKaraokeTimingNone;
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

NSIndexSet *SGSingMine(NSArray<SGKaraokeLine *> *lines, SGSingPart part, BOOL keepBacking) {
    if (!timed(lines)) return nil;
    NSMutableIndexSet *mine = [NSMutableIndexSet indexSet];
    BOOL duet = isDuet(lines);
    for (SGKaraokeLine *line in lines) {
        if (line.timing == SGKaraokeTimingNone || !isMine(line, part, duet)) continue;
        add(mine, line.start - kEarly, leadEnd(line) + kLate);
        if (line.backing && !keepBacking) add(mine, line.backing.start - kEarly, line.backing.end + kLate);
    }
    return mine;
}

NSIndexSet *SGSingOthers(NSArray<SGKaraokeLine *> *lines, SGSingPart part, BOOL keepBacking, NSIndexSet *mine) {
    if (!timed(lines)) return nil;
    NSMutableIndexSet *others = [NSMutableIndexSet indexSet];
    BOOL duet = isDuet(lines);
    for (SGKaraokeLine *line in lines) {
        if (line.timing == SGKaraokeTimingNone) continue;
        BOOL theirs = !isMine(line, part, duet);
        if (theirs) add(others, line.start - kEarly, leadEnd(line) + kLate);
        if (line.backing && (theirs || keepBacking)) add(others, line.backing.start - kEarly, line.backing.end + kLate);
    }
    NSMutableIndexSet *joined = [others mutableCopy];
    __block NSUInteger last = NSNotFound;
    [others enumerateRangesUsingBlock:^(NSRange range, BOOL *stop) {
        if (last != NSNotFound && range.location - last <= (NSUInteger)kJoin) [joined addIndexesInRange:NSMakeRange(last, range.location - last)];
        last = NSMaxRange(range);
    }];
    [joined removeIndexes:mine];
    NSMutableIndexSet *kept = [NSMutableIndexSet indexSet];
    [joined enumerateRangesUsingBlock:^(NSRange range, BOOL *stop) {
        if (range.length >= (NSUInteger)kShortest) [kept addIndexesInRange:range];
    }];
    return kept;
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

NSRange SGSingBreak(NSIndexSet *mine, NSInteger ms, NSInteger duration) {
    __block NSRange found = NSMakeRange(0, 0);
    if (!mine.count) return found;
    __block NSInteger last = 0;
    BOOL (^take)(NSInteger, NSInteger, NSInteger, NSInteger) = ^BOOL(NSInteger sungOut, NSInteger next, NSInteger from, NSInteger to) {
        if (next - sungOut < kBreak || to <= from || to <= ms) return NO;
        found = NSMakeRange((NSUInteger)from, (NSUInteger)(to - from));
        return YES;
    };
    [mine enumerateRangesUsingBlock:^(NSRange range, BOOL *stop) {
        NSInteger start = (NSInteger)range.location;
        *stop = take(last, start, MAX(kCrossfade, last + kBreakAfter), MIN(start - kBreakBefore, duration - kCrossfade));
        last = (NSInteger)NSMaxRange(range);
    }];
    if (!found.length) take(last, duration, MAX(kCrossfade, last + kBreakAfter), duration - kCrossfade);
    return found;
}
