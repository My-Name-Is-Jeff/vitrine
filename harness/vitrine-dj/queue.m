// Runs the DJ's queue rules (SGDJKeeper.m) against a stand-in for Spotify's player that refuses, is slow, never answers,
// still gives an old queue after a write, and is closed between any two steps. The time is made up, so it takes no waiting.
// What the stand-in does was measured in Spotify 9.1.90 (2026-12-22): docs/tweaks.md, "Playing, and the listener's queue".
#import "Shared/VitrineDJ/SGDJKeeper.h"
#import "queue.h"

static NSString *const kMark = @"dj:";
static int sFailed;
static BOOL sQuiet;

@interface Song : NSObject <SGDJQueued>
@property (nonatomic, copy) NSString *UID, *provider;
@property (nonatomic, strong) id URI;
@property (nonatomic, strong) NSDictionary *metadata;
@end
@implementation Song
+ (Song *)song:(NSString *)uri uid:(NSString *)uid from:(NSString *)provider {
    Song *song = [Song new];
    song.URI = uri;
    song.UID = uid;
    song.provider = provider;
    return song;
}
@end

@interface Read : NSObject   // a queue as Spotify gives it
@property (nonatomic, copy) NSArray<Song *> *next, *before;   // with the one that plays before
@property (nonatomic, copy) NSString *revision, *context;
@end
@implementation Read
@end

@interface Event : NSObject
@property (nonatomic) double at;
@property (nonatomic) NSUInteger number;
@property (nonatomic, weak) id owner;
@property (nonatomic) BOOL owned;
@property (nonatomic, copy) dispatch_block_t work;
@end
@implementation Event
@end

typedef NS_ENUM(NSInteger, Fault) { Works, Refuses, Slow, Silent, Lost };   // Silent does it and says nothing, Lost does nothing

@protocol DJ <NSObject>
- (void)start:(NSArray<NSString *> *)songs;
- (void)set:(NSArray<NSString *> *)songs;
- (void)stateChanged;
- (void)queueChanged;
- (void)edited:(NSArray<NSString *> *)uids;
@end

@interface Core : NSObject
@property (nonatomic, strong) NSMutableArray<Event *> *events;
@property (nonatomic, strong) NSMutableArray<id<DJ>> *devices;
@property (nonatomic, strong) NSMutableArray<Song *> *next, *before;
@property (nonatomic, strong) Song *current;
@property (nonatomic, copy) NSString *context;
@property (nonatomic, strong) Read *old;   // what a read gives until staleUntil
@property (nonatomic) double now, staleUntil, noneUntil, fills;
@property (nonatomic) NSUInteger revision, numbers, uids;
@property (nonatomic) BOOL playing, dropsHand;   // whether closing drops hand-queued songs of a session too
@property (nonatomic, strong) NSMutableArray<NSNumber *> *writes, *adds;   // the faults of the next ones
@property (nonatomic, strong) NSMutableArray<NSString *> *heard;
@end
@implementation Core
- (instancetype)init {
    if (!(self = [super init])) return nil;
    _events = [NSMutableArray array];
    _devices = [NSMutableArray array];
    _next = [NSMutableArray array];
    _before = [NSMutableArray array];
    _writes = [NSMutableArray array];
    _adds = [NSMutableArray array];
    _heard = [NSMutableArray array];
    _fills = 1;
    return self;
}
- (void)after:(double)seconds for:(id)owner do:(dispatch_block_t)work {
    Event *event = [Event new];
    event.at = self.now + seconds;
    event.number = self.numbers++;
    event.owner = owner;
    event.owned = owner != nil;
    event.work = work;
    [self.events addObject:event];
}
- (BOOL)step {
    Event *first = nil;
    for (Event *event in self.events) if (!first || event.at < first.at || (event.at == first.at && event.number < first.number)) first = event;
    if (!first) return NO;
    [self.events removeObject:first];
    self.now = MAX(self.now, first.at);
    if (!first.owned || (first.owner && [self.devices containsObject:first.owner])) first.work();
    return YES;
}
- (void)run:(double)seconds {
    __block BOOL over = NO;
    [self after:seconds for:nil do:^{ over = YES; }];
    while (!over && [self step]) {}
}
- (Read *)reading {
    Read *read = [Read new];
    read.next = self.next;
    read.revision = @(self.revision).stringValue;
    read.context = self.context;
    read.before = self.current ? [self.before arrayByAddingObject:self.current] : self.before;
    return read;
}
- (void)change:(void (^)(void))what stale:(double)seconds {
    Read *old = self.now < self.staleUntil ? self.old : [self reading];
    what();
    self.revision++;
    self.old = old;
    self.staleUntil = MAX(self.staleUntil, self.now + seconds);
    [self after:0 for:nil do:^{ for (id<DJ> device in self.devices.copy) [device queueChanged]; }];
}
- (void)tell { [self after:0 for:nil do:^{ for (id<DJ> device in self.devices.copy) [device stateChanged]; }]; }
- (NSUInteger)hand {   // how many hand-queued songs are at the front
    NSUInteger count = 0;
    while (count < self.next.count && [self.next[count].provider isEqualToString:@"queue"]) count++;
    return count;
}
- (void)be:(Song *)song {
    self.current = song;
    if (![song.UID hasPrefix:kMark] && ![song.UID hasPrefix:@"album"]) [self.heard addObject:song.URI];
}
// The session's songs and what waits behind them go. The DJ's own songs that were written into the queue stay, like hand-queued ones.
- (void)play:(NSString *)context songs:(NSArray<Song *> *)songs {
    [self change:^{
        [self.next filterUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(Song *song, id _) { return [song.provider isEqualToString:@"queue"] || [song.provider isEqualToString:@"written"]; }]];
        if (self.current) [self.before addObject:self.current];
        self.context = context;
        self.playing = YES;
        [self be:songs[0]];
    } stale:0];
    NSArray *rest = [songs subarrayWithRange:NSMakeRange(1, songs.count - 1)];
    [self after:self.fills for:nil do:^{
        if (![self.context isEqualToString:context]) return;
        [self change:^{ [self.next insertObjects:rest atIndexes:[NSIndexSet indexSetWithIndexesInRange:NSMakeRange([self hand], rest.count)]]; } stale:0];
    }];
    [self tell];
}
- (void)album {
    NSMutableArray *songs = [NSMutableArray array];
    for (int i = 0; i < 6; i++) [songs addObject:[Song song:@"album" uid:[NSString stringWithFormat:@"album%lu", (unsigned long)self.uids++] from:@"context"]];
    [self play:[NSString stringWithFormat:@"album:%lu", (unsigned long)self.uids++] songs:songs];
}
- (void)skip {
    if (!self.next.count) return;
    [self change:^{
        [self.before addObject:self.current];
        [self be:self.next[0]];
        [self.next removeObjectAtIndex:0];
    } stale:0];
    [self tell];
}
- (void)queue:(NSString *)uri {   // by the listener
    Song *song = [Song song:uri uid:[NSString stringWithFormat:@"q%lu", (unsigned long)self.uids++] from:@"queue"];
    [self change:^{ [self.next insertObject:song atIndex:[self hand]]; } stale:0];
}
- (void)arrange:(NSArray<Song *> *)next {   // by the listener
    NSArray *uids = [next valueForKey:@"UID"];
    [self change:^{ self.next = next.mutableCopy; } stale:0.5];
    for (id<DJ> device in self.devices) [device edited:uids];
}
static Fault pop(NSMutableArray<NSNumber *> *faults) {
    if (!faults.count) return Works;
    Fault fault = faults[0].integerValue;
    [faults removeObjectAtIndex:0];
    return fault;
}
- (void)command:(Fault)fault for:(id)owner work:(BOOL (^)(void))work done:(void (^)(NSError *))done {
    void (^answer)(BOOL) = ^(BOOL worked) {
        if (fault == Silent || fault == Lost) return;
        [self after:0.1 for:owner do:^{ done(worked ? nil : [NSError errorWithDomain:@"queue" code:1 userInfo:@{NSLocalizedDescriptionKey: @"Conflict"}]); }];
    };
    [self after:fault == Slow ? 20 : 0.1 for:owner do:^{ answer(fault != Refuses && fault != Lost && work()); }];
}
- (void)read:(void (^)(Read *))done for:(id)owner {
    [self after:0.05 for:owner do:^{ done(self.now < self.noneUntil ? nil : self.now < self.staleUntil ? self.old : [self reading]); }];
}
- (void)write:(NSArray<Song *> *)next revision:(NSString *)revision for:(id)owner done:(void (^)(NSError *))done {
    [self command:pop(self.writes) for:owner work:^{
        if (![revision isEqualToString:@(self.revision).stringValue]) return NO;
        [self change:^{
            self.next = [NSMutableArray array];
            BOOL behind = NO;
            for (Song *song in next) {
                BOOL ours = [song.UID hasPrefix:kMark];
                behind |= ours;
                NSString *from = ours ? @"written" : behind || [song.provider isEqualToString:@"context"] ? @"context" : song.provider;
                [self.next addObject:SGDJIsAutoplay(song) ? song : [Song song:song.URI uid:song.UID from:from]];
            }
        } stale:0.5];
        return YES;
    } done:done];
}
- (void)add:(NSString *)uri for:(id)owner done:(void (^)(NSError *))done {
    [self command:pop(self.adds) for:owner work:^{
        [self change:^{ [self.next insertObject:[Song song:uri uid:[NSString stringWithFormat:@"q%lu", (unsigned long)self.uids++] from:@"queue"] atIndex:[self hand]]; } stale:0.5];
        return YES;
    } done:done];
}
// Spotify is closed, and opened again: a session comes back paused and without the listener's songs.
- (void)close {
    [self.devices removeAllObjects];
    [self.events removeAllObjects];
    self.staleUntil = self.noneUntil = 0;
    self.playing = NO;
    if ([self.context hasPrefix:kMark]) [self.next filterUsingPredicate:[NSPredicate predicateWithFormat:@"UID BEGINSWITH %@ OR (provider == 'queue' AND %d == 0)", kMark, self.dropsHand]];
    self.noneUntil = self.now + 0.5;
}
@end

// ---- the DJ
@interface Device : NSObject <DJ, SGDJPlayer>
@property (nonatomic, strong) Core *core;
@property (nonatomic, strong) SGDJKeeper *keeper;
@end
@implementation Device
static SGDJQueueNow *nowOf(Read *read) {
    SGDJQueueNow *now = read ? [SGDJQueueNow new] : nil;
    now.revision = read.revision;
    now.context = read.context;
    now.next = read.next;
    now.before = read.before;
    return now;
}
- (void)readQueue:(void (^)(SGDJQueueNow *))done { [self.core read:^(Read *read) { done(nowOf(read)); } for:self]; }
- (void)write:(NSArray *)next in:(SGDJQueueNow *)now done:(void (^)(NSError *))done { [self.core write:next revision:now.revision for:self done:done]; }
- (void)queueSong:(NSString *)uri done:(void (^)(NSError *))done { [self.core add:uri for:self done:done]; }
- (id<SGDJQueued>)song:(NSString *)uri uid:(NSString *)uid { return [Song song:uri uid:uid from:@"context"]; }
- (void)after:(double)seconds do:(dispatch_block_t)block { [self.core after:seconds for:self do:block]; }
- (NSArray<Song *> *)songs:(NSArray<NSString *> *)uris of:(NSString *)context {
    NSMutableArray *songs = [NSMutableArray array];
    for (NSString *uri in uris) [songs addObject:[Song song:uri uid:[NSString stringWithFormat:@"%@:%lu", context, (unsigned long)self.core.uids++] from:@"context"]];
    return songs;
}
- (void)start:(NSArray<NSString *> *)uris {
    [self.keeper start:^(NSString *address) { if (address) [self.core play:address songs:[self songs:uris of:address]]; }];
}
- (void)set:(NSArray<NSString *> *)uris {
    [self.keeper left:^(NSUInteger left) {
        if (left < SGDJSetMinimum) [self.keeper add:[self songs:uris of:self.core.context] to:self.core.context done:^(BOOL added) {}];
    }];
}
- (void)stateChanged { [self.keeper plays:self.core.context playing:self.core.playing]; }
- (void)queueChanged { [self.keeper queueIs:nowOf([self.core reading])]; }
- (void)edited:(NSArray<NSString *> *)uids { [self.keeper listenerSet:uids]; }
@end
id<DJ> DJOpen(Core *core, NSMutableDictionary *store, BOOL off) {
    Device *device = [Device new];
    device.core = core;
    device.keeper = [[SGDJKeeper alloc] initWithPlayer:device mark:kMark kept:store save:^(NSDictionary *kept) { [store setDictionary:kept]; }];
    device.keeper.off = off;
    if (off && !device.keeper.count) return nil;
    [core.devices addObject:device];
    [core tell];
    return device;
}
// ---- end of the DJ

static NSArray<NSString *> *set(void) { return @[@"a", @"b", @"c", @"d", @"e"]; }
// The queue: the DJ's songs as "-", another's by address, Spotify's own as "~".
static NSString *shown(Core *core) {
    NSMutableArray *songs = [NSMutableArray array];
    for (Song *song in core.next) if (![song.UID hasPrefix:@"album"]) [songs addObject:[song.UID hasPrefix:kMark] ? @"-" : SGDJIsAutoplay(song) ? @"~" : song.URI];
    return [songs componentsJoinedByString:@" "];
}
static BOOL is(NSString *got, NSString *want, NSString *what) {
    BOOL ok = [got isEqualToString:want];
    if (!ok) sFailed++;
    if (!ok || !sQuiet) printf("%s  %s%s\n", ok ? "ok  " : "FAIL", what.UTF8String, ok ? "" : [NSString stringWithFormat:@": \"%@\", not \"%@\"", got, want].UTF8String);
    return ok;
}
static Core *withSongs(NSArray<NSString *> *songs) {
    Core *core = [Core new];
    [core album];
    [core run:3];
    for (NSString *song in songs) [core queue:song];
    [core run:1];
    return core;
}
static Core *withDJ(NSMutableDictionary *store, id<DJ> *dj) {   // w x y z wait behind a session
    Core *core = withSongs(@[@"w", @"x", @"y", @"z"]);
    *dj = DJOpen(core, store, NO);
    [core run:3];
    [*dj start:set()];
    [core run:12];
    return core;
}

static void cases(void) {
    NSMutableDictionary *store = [NSMutableDictionary dictionary];
    id<DJ> dj = nil;
    Core *core = withDJ(store, &dj);
    is(shown(core), @"- - - - w x y z", @"a session plays before the listener's queue");
    [core album];
    [core run:12];
    is(shown(core), @"w x y z", @"and the queue comes back after it");

    // 1
    core = withDJ(store = [NSMutableDictionary dictionary], &dj);
    [core.adds addObjectsFromArray:@[@(Works), @(Refuses)]];
    [core album];
    [core run:12];
    [core skip];
    [core run:12];
    is([[core.heard componentsJoinedByString:@" "] stringByAppendingFormat:@" | %@", shown(core)], @"w | x y z", @"1: a refused song is put back at the next change");
    int worst = 0;
    for (int stop = 0; stop < 60; stop++) {
        core = withDJ(store = [NSMutableDictionary dictionary], &dj);
        [core album];
        for (int i = 0; i < stop; i++) [core step];
        [core close];
        DJOpen(core, store, NO);
        [core run:12];
        [core skip];
        [core run:12];
        NSArray *all = [core.heard arrayByAddingObjectsFromArray:[shown(core) componentsSeparatedByString:@" "]];
        if (![[[all sortedArrayUsingSelector:@selector(compare:)] componentsJoinedByString:@" "] isEqualToString:@"w x y z"]) { worst++; if (worst == 1) printf("      closed after step %d: %s\n", stop, [all componentsJoinedByString:@" "].UTF8String); }
    }
    is(@(worst).stringValue, @"0", @"1: Spotify closed at any step of putting them back loses and repeats none (cases that did)");

    // 2
    core = withDJ(store = [NSMutableDictionary dictionary], &dj);
    [core close];
    [core.writes addObject:@(Refuses)];
    DJOpen(core, store, NO);
    [core run:12];
    is(shown(core), @"- - - - w x y z", @"2: after a relaunch the songs come back behind the session, also when the first write is refused");
    [core album];
    [core run:12];
    is(shown(core), @"w x y z", @"2: and after it");

    // 3
    core = withDJ(store = [NSMutableDictionary dictionary], &dj);
    [dj start:set()];
    [core run:0.4];
    [dj start:set()];
    [core run:12];
    is(shown(core), @"- - - - w x y z", @"3: two starts in a row keep the queue");
    [dj start:set()];
    [core run:0.4];
    [core album];
    [core run:12];
    is(shown(core), @"w x y z", @"3: so does an album before the session is filled");
    core = withSongs(@[@"w", @"x", @"y", @"z"]);
    dj = DJOpen(core, store = [NSMutableDictionary dictionary], NO);
    core.noneUntil = core.now + 2;
    [dj start:set()];
    [core run:12];
    is(shown(core), @"- - - - w x y z", @"3: a start before the queue can be read still plays before it");
    core = withSongs(@[@"w", @"x", @"y", @"z"]);
    core.dropsHand = YES;
    dj = DJOpen(core, store = [NSMutableDictionary dictionary], NO);
    core.noneUntil = core.now + 6;
    NSString *album = core.context;
    [dj start:set()];
    [core run:5];
    is(core.context, album, @"a session does not start before the queue was read");
    while ([core.context isEqualToString:album] && [core step]) {}
    [core close];
    dj = DJOpen(core, store, NO);
    [core run:12];
    is(shown(core), @"w x y z", @"and Spotify closed the moment it starts loses no song");
    core = withSongs(@[@"w", @"x", @"y", @"z"]);
    core.noneUntil = core.now + 100;
    dj = DJOpen(core, [NSMutableDictionary dictionary], NO);
    [dj start:set()];
    [core run:60];
    is([core.context hasPrefix:kMark] ? @"it plays" : @"it says so", @"it says so", @"a session does not start when the queue cannot be read at all");
    core = [Core new];
    dj = DJOpen(core, [NSMutableDictionary dictionary], NO);
    [core run:3];
    [dj start:set()];
    [core run:12];
    is(shown(core), @"- - - -", @"a session starts when nothing plays yet");

    // 4
    core = withDJ(store = [NSMutableDictionary dictionary], &dj);
    [core close];
    DJOpen(core, store, YES);
    [core run:12];
    [core album];
    [core run:12];
    is(shown(core), @"w x y z", @"4: switched off and restarted, the songs are put back");
    [core close];
    id<DJ> none = DJOpen(core, store, YES);
    is(none ? @"runs" : @"nothing", @"nothing", @"4: and after that nothing runs while it is off");
    DJOpen(core, store, NO);
    [core run:12];
    [core album];
    [core run:12];
    is(shown(core), @"w x y z", @"4: nor do they come again when it is switched on");

    // 5
    core = withDJ(store = [NSMutableDictionary dictionary], &dj);
    NSMutableDictionary *other = [NSMutableDictionary dictionary];
    id<DJ> second = DJOpen(core, other, NO);
    [core run:12];
    [core skip];
    [core skip];
    [core run:12];
    [dj set:set()];
    [second set:set()];
    [core run:20];
    is(shown(core), @"- - - - - - - w x y z", @"5: of two devices with the DJ, the one that started it adds the sets");
    [core album];
    [core run:20];
    is(shown(core), @"w x y z", @"5: and puts the songs back, once");
    core = withDJ(store = [NSMutableDictionary dictionary], &dj);
    [core.devices removeObject:dj];   // Spotify is closed on the first, and the second goes on
    second = DJOpen(core, other = [NSMutableDictionary dictionary], NO);
    [core run:12];
    [second start:set()];
    [core run:12];
    [core arrange:[core.next filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"URI != 'x'"]]];
    [core run:12];
    DJOpen(core, store, NO);
    [core run:12];
    is(shown(core), @"- - - - w y z", @"5: opened again, the first leaves the second's queue alone");
    [core album];
    [core run:20];
    is(shown(core), @"w y z", @"5: and the songs come back once, without the one taken out");

    // A set is asked for at a change of what plays, which is also when the queue is looked at.
    core = withDJ([NSMutableDictionary dictionary], &dj);
    [core skip];
    [core skip];
    [core after:0 for:nil do:^{ [dj set:set()]; }];
    [core run:12];
    is(shown(core), @"- - - - - - - w x y z", @"a set asked for while the queue is looked at is put in");

    // 6
    for (NSNumber *fault in @[@(Silent), @(Lost), @(Slow)]) {
        NSString *how = @[@"", @"", @"slow", @"done without an answer", @"never done"][fault.unsignedIntegerValue];
        core = withDJ(store = [NSMutableDictionary dictionary], &dj);
        [core skip];
        [core skip];
        [core run:12];
        [core.writes addObject:fault];
        [dj set:set()];
        [core run:40];
        [core skip];
        [core run:40];
        is([shown(core) hasPrefix:@"- - - - - - w x y z"] ? @"goes on" : shown(core), @"goes on", [NSString stringWithFormat:@"6: a set whose write is %@ is in the queue once", how]);
        [core.adds addObjectsFromArray:@[@(Works), fault]];
        [core album];
        [core run:40];
        [core skip];
        [core run:60];
        NSArray *all = [core.heard arrayByAddingObjectsFromArray:[shown(core) componentsSeparatedByString:@" "]];
        // One that Spotify does after the limit cannot be told from a lost one, so it may come twice, but never go.
        NSArray *each = fault.integerValue == Slow ? [NSOrderedSet orderedSetWithArray:all].array : all;
        is([[each sortedArrayUsingSelector:@selector(compare:)] componentsJoinedByString:@" "], @"w x y z", [NSString stringWithFormat:@"6: a song whose return is %@ is there", how]);
    }

    // 7
    core = withDJ(store = [NSMutableDictionary dictionary], &dj);
    [core arrange:[core.next filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"URI != 'x'"]]];
    [core run:12];
    NSMutableArray *moved = core.next.mutableCopy;
    [moved removeLastObject];
    [moved insertObject:core.next.lastObject atIndex:0];
    [core arrange:moved];
    [core run:12];
    [core queue:@"n"];
    [core run:3];
    core.fills = 1;
    NSString *before = shown(core);
    [dj set:set()];
    [core run:12];
    is(before, @"n z - - - - w y", @"7: a song the listener moves up stays there");
    [core skip];
    [core skip];
    [core skip];
    [core skip];
    [core run:12];
    [dj set:set()];
    [core run:12];
    is(shown(core), @"- - - - - - - w y", @"7: and the next set still goes before the others");
    [core album];
    [core run:12];
    is(shown(core), @"w y", @"7: a song the listener took out does not come back");
    core = withDJ(store = [NSMutableDictionary dictionary], &dj);
    [core skip];
    [core skip];
    [core run:12];
    moved = core.next.mutableCopy;
    [moved removeLastObject];
    [moved insertObject:core.next.lastObject atIndex:0];
    [core arrange:moved];
    [core run:12];
    [dj set:set()];
    [core run:12];
    is(shown(core), @"z - - - - - - - w x y", @"7: a set leaves a song that was moved up where it is");

    // 9
    core = withDJ(store = [NSMutableDictionary dictionary], &dj);
    [core change:^{ [core.next addObject:[Song song:@"auto" uid:@"auto1" from:@"autoplay"]]; } stale:0];
    [core skip];
    [core skip];
    [core run:12];
    [dj set:set()];
    [core run:12];
    is(shown(core), @"- - - - - - - w x y z ~", @"9: what Spotify adds by itself stays last");
    [core album];
    [core run:12];
    is([shown(core) stringByReplacingOccurrencesOfString:@" ~" withString:@""], @"w x y z", @"9: and is not put back as the listener's");

    // The same song twice.
    core = withSongs(@[@"w", @"w", @"x"]);
    dj = DJOpen(core, store = [NSMutableDictionary dictionary], NO);
    [core run:3];
    [dj start:set()];
    [core run:12];
    [core.adds addObjectsFromArray:@[@(Works), @(Refuses)]];
    [core album];
    [core run:12];
    [core tell];
    [core run:12];
    is(shown(core), @"w w x", @"a song that is queued twice comes back twice");
}

// Everything at random: no song is lost, and none comes twice unless a command was slower than the limit.
static void random_(int rounds, BOOL dropsHand) {
    int lost = 0, twice = 0;
    for (int seed = 0; seed < rounds; seed++) {
        srandom((unsigned)seed + 1);
        NSMutableDictionary *store = [NSMutableDictionary dictionary];
        NSMutableArray *owed = @[@"w", @"x", @"y", @"z"].mutableCopy, *story = [NSMutableArray array];
        Core *core = withSongs(owed);
        core.dropsHand = dropsHand;
        id<DJ> dj = DJOpen(core, store, NO);
        BOOL off = NO;
        for (int i = 0; i < 25; i++) {
            long what = random() % 11;
            [story addObject:@(what)];
            Fault fault = (Fault)(random() % 5);
            if (fault == Slow) fault = Refuses;
            if (off && what <= 1) what = 2;   // nothing starts a session then
            if (what <= 1) [dj start:set()];
            else if (what == 2) [core album];
            else if (what == 3) [core skip];
            else if (what == 4) { if (!off) [dj set:set()]; }
            else if (what == 5) { NSString *song = [NSString stringWithFormat:@"n%d", i]; [owed addObject:song]; [core queue:song]; [core run:2]; }
            else if (what == 6) [core.writes addObject:@(fault)];
            else if (what == 7) [core.adds addObject:@(fault)];
            else if (what == 8) {
                [core close];
                off = random() % 4 == 0 && !dropsHand;   // switched off, the songs are in Spotify's own hands
                dj = DJOpen(core, store, off);
            }
            else if (what == 9) core.noneUntil = core.now + random() % 3;
            for (long steps = random() % 40; steps > 0; steps--) if (![core step]) break;
        }
        [core.writes removeAllObjects];
        [core.adds removeAllObjects];
        [core album];
        [core run:60];
        [core tell];
        [core run:60];
        NSArray *there = [core.heard arrayByAddingObjectsFromArray:[shown(core) componentsSeparatedByString:@" "]];
        NSCountedSet *count = [NSCountedSet setWithArray:there];
        NSMutableArray *bad = [NSMutableArray array];
        for (NSString *song in owed) {
            if (![count countForObject:song]) { [bad addObject:[@"-" stringByAppendingString:song]]; }
            else if ([count countForObject:song] > 1) [bad addObject:[@"+" stringByAppendingString:song]];
        }
        BOOL gone = [[bad componentsJoinedByString:@""] containsString:@"-"];
        if (gone) lost++; else if (bad.count) twice++;
        if (bad.count && lost + twice <= 3) printf("      seed %d: %s after %s\n", seed, [bad componentsJoinedByString:@" "].UTF8String, [story componentsJoinedByString:@" "].UTF8String);
    }
    is(@(lost).stringValue, @"0", [NSString stringWithFormat:@"%d sessions at random lose no song, %s (sessions that did)", rounds, dropsHand ? "when closing drops all that waits" : "when closing keeps what was queued by hand"]);
    is(@(twice).stringValue, @"0", @"and repeat none");
}

int DJQueueChecks(void) {
    cases();
    random_(4000, NO);
    random_(4000, YES);
    return sFailed;
}
