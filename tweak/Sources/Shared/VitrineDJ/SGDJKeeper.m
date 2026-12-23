#import "SGDJKeeper.h"

@implementation SGDJQueueNow
- (NSSet<NSString *> *)played { return [NSSet setWithArray:[self.before valueForKey:@"UID"] ?: @[]]; }
@end

static NSString *const kSongs = @"queue";         // [address, uid], and once it was sent to Spotify the copies that were queued before
static NSString *const kSessions = @"sessions";   // the one that plays and the newest, which may not play yet
enum { kTries = 5, kLimit = 15, kStale = 5, kNothing = 2 };

static NSString *address(id<SGDJQueued> song) {
    return [song.URI isKindOfClass:NSURL.class] ? [(NSURL *)song.URI absoluteString] : song.URI;
}

@implementation SGDJKeeper {
    id<SGDJPlayer> _player;
    NSString *_mark;
    void (^_save)(NSDictionary *);
    NSArray<NSArray *> *_songs;
    NSArray<NSString *> *_sessions;
    NSMutableSet<NSString *> *_started;   // since the launch
    NSString *_context;
    BOOL _launched;            // nothing else has played since the launch
    BOOL _restored;            // the launch found this session paused, so Spotify has it from its own store
    BOOL _filled;              // Spotify has the session's songs in the queue
    BOOL _settled;             // nothing is left to do in this context
    NSSet<NSString *> *_waiting;   // the listener's songs behind the DJ's
    NSArray<id<SGDJQueued>> *_added;
    void (^_addedDone)(BOOL);
    NSUInteger _tries;
    BOOL _asking, _again, _due;
    NSString *_old;            // the revision a write replaced: a read soon after it can still give that queue
    SGDJQueueNow *_last;       // the queue as Spotify last reported it
    NSUInteger _edits;
    NSSet<NSString *> *_edit;
}

- (instancetype)initWithPlayer:(id<SGDJPlayer>)player mark:(NSString *)mark kept:(NSDictionary *)kept save:(void (^)(NSDictionary *))save {
    if (!(self = [super init])) return nil;
    _player = player;
    _mark = mark;
    _save = save;
    _songs = kept[kSongs] ?: @[];
    _sessions = kept[kSessions] ?: @[];
    _started = [NSMutableSet set];
    return self;
}

- (NSUInteger)count { return _songs.count; }
- (BOOL)owns:(NSString *)context { return context && !_off && ([_sessions containsObject:context] || [_started containsObject:context]); }

- (void)keep:(NSArray<NSArray *> *)songs {
    if ([songs isEqualToArray:_songs]) return;
    _songs = songs;
    _save(@{kSongs: _songs, kSessions: _sessions});
}

- (void)forget:(NSString *)uid {
    [self keep:[_songs filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSArray *song, id _) { return ![song[1] isEqualToString:uid]; }]]];
}

- (BOOL)isListeners:(id<SGDJQueued>)song {
    return song.UID && address(song) && ![song.UID hasPrefix:_mark] && !SGDJIsAutoplay(song);
}

// The hand-queued songs that are not stored, by address: one that was put back has a new uid.
- (NSCountedSet<NSString *> *)othersIn:(NSArray<id<SGDJQueued>> *)list {
    NSMutableSet *stored = [NSMutableSet set];
    for (NSArray *song in _songs) [stored addObject:song[1]];
    NSCountedSet<NSString *> *others = [NSCountedSet set];
    for (id<SGDJQueued> song in list) if ([self isListeners:song] && [song.provider isEqualToString:@"queue"] && ![stored containsObject:song.UID]) [others addObject:address(song)];
    return others;
}

// Whether a stored song that was sent has been in the queue since: Spotify was closed or silent before it said so. `others` are
// those to come and those played.
static BOOL arrived(NSArray *song, NSCountedSet<NSString *> *others) {
    return song.count > 2 && [others countForObject:song[0]] > [song[2] unsignedIntegerValue];
}

// The listener's songs in the queue, in its order, and behind them the stored ones that are not in it. Before a session is
// `filled`, only a song queued by hand is known to be the listener's.
- (NSArray<NSArray *> *)songsWith:(SGDJQueueNow *)now filled:(BOOL)filled {
    NSCountedSet *others = [self othersIn:[now.next arrayByAddingObjectsFromArray:now.before]];
    NSMutableArray *songs = [NSMutableArray array];
    NSMutableSet *there = [NSMutableSet set];
    for (id<SGDJQueued> song in now.next) {
        if (![self isListeners:song] || !(filled || [song.provider isEqualToString:@"queue"])) continue;
        [songs addObject:@[address(song), song.UID]];
        [there addObject:song.UID];
    }
    for (NSArray *song in _songs) if (![there containsObject:song[1]] && !arrived(song, others)) [songs addObject:song];
    return [songs filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSArray *song, id _) { return ![now.played containsObject:song[1]]; }]];
}

#pragma mark - One thing at a time

// `then` gets the answer, or NSNull after kLimit. A look asked for in between comes after it.
- (void)ask:(void (^)(void (^answer)(id)))what then:(void (^)(id answer))then {
    _asking = YES;
    __block BOOL over = NO;
    void (^end)(id) = ^(id answer) {
        if (over) return;
        over = YES;
        self->_asking = NO;
        then(answer);
        if (self->_again && !self->_asking) [self look];
    };
    what(end);
    [_player after:kLimit do:^{ end(NSNull.null); }];
}

- (BOOL)isNow:(SGDJQueueNow *)now {
    return [now isKindOfClass:SGDJQueueNow.class] && [now.context isEqualToString:_context] && !(_old && [now.revision isEqualToString:_old]);
}

- (void)look {
    if (_asking || _edit) { _again = YES; return; }
    _again = NO;
    [self ask:^(void (^answer)(id)) { [self->_player readQueue:answer]; } then:^(SGDJQueueNow *now) {
        // An edit made during the read is looked at when it has settled.
        if (self->_edit) { self->_again = YES; return; }
        if (![self isNow:now]) { [self retry]; return; }
        if ([self owns:now.context]) [self session:now];
        else [self other:now];
    }];
}

// A second later, kTries times. After that the next change of the player's state starts over.
- (void)retry {
    if (!_tries) { [self addEnds:NO]; return; }
    if (_due) return;
    _tries--;
    _due = YES;
    [_player after:1 do:^{
        self->_due = NO;
        [self look];
    }];
}

- (void)addEnds:(BOOL)added {
    void (^done)(BOOL) = _addedDone;
    _added = nil;
    _addedDone = nil;
    if (done) done(added);
}

// Spotify refuses when the queue changed since it was read.
- (void)write:(NSArray *)next in:(SGDJQueueNow *)now then:(void (^)(BOOL written))then {
    [self ask:^(void (^answer)(id)) { [self->_player write:next in:now done:answer]; } then:^(id problem) {
        if (!problem) {
            NSString *old = self->_old = now.revision;
            [self->_player after:kStale do:^{ if (self->_old == old) self->_old = nil; }];
        }
        then(!problem);
    }];
}

#pragma mark - What plays

- (void)plays:(NSString *)context playing:(BOOL)playing {
    if (!context) return;
    if (![context isEqualToString:_context]) {
        _launched = !_context;
        _restored = _launched && !playing;
        _context = context;
        _filled = _settled = NO;
        _waiting = nil;
        _edit = nil;
        [self addEnds:NO];
        // The first of two starts in a row can be the one that plays.
        if ([_started containsObject:context] && ![_sessions containsObject:context]) {
            _sessions = @[context, _sessions.lastObject];
            _save(@{kSongs: _songs, kSessions: _sessions});
        }
        if (_last) [self queueIs:_last];   // it can be reported before the session is
    }
    _tries = kTries;
    if (!_settled || [self owns:context]) [self look];
}

- (void)queueIs:(SGDJQueueNow *)now {
    _last = now;
    if ([self owns:_context] && [self isNow:now]) [self keep:[self songsWith:now filled:_filled]];
}

// A session's own id, and those it took over.
- (NSArray<NSString *> *)ids:(NSString *)context { return [[context substringFromIndex:_mark.length] componentsSeparatedByString:@":"]; }

- (void)start:(void (^)(NSString *))play { [self start:play waited:0]; }

- (void)start:(void (^)(NSString *))play waited:(double)waited {
    __block BOOL over = NO;
    void (^then)(SGDJQueueNow *) = ^(SGDJQueueNow *now) {
        if (over) return;
        over = YES;
        BOOL nothing = now && !now.context && waited >= kNothing;   // right after a launch Spotify may still bring something back
        if (![self isNow:now] && !nothing) now = [self isNow:self->_last] ? self->_last : nil;
        if (now) play([self addressAfter:now]);
        else if (waited >= kLimit) play(nil);
        else [self->_player after:0.5 do:^{ [self start:play waited:waited + 0.5]; }];
    };
    [_player readQueue:then];
    [_player after:kLimit do:^{ if (!over) { over = YES; play(nil); } }];
}

// A new session's address, with what waits in `now` stored. It names the sessions of other devices whose songs are stored
// here from now on, so those devices forget them.
- (NSString *)addressAfter:(SGDJQueueNow *)now {
    NSString *address = [_mark stringByAppendingString:NSUUID.UUID.UUIDString];
    if ([now.context hasPrefix:_mark]) {
        NSArray *ids = [self ids:now.context];
        if ([self owns:now.context]) ids = [ids subarrayWithRange:NSMakeRange(1, ids.count - 1)];
        for (NSString *taken in ids) address = [address stringByAppendingFormat:@":%@", taken];
    }
    [_started addObject:address];
    _sessions = [self owns:now.context] ? @[now.context, address] : @[address];
    _songs = [self songsWith:now filled:[now.context hasPrefix:_mark]];
    _save(@{kSongs: _songs, kSessions: _sessions});
    return address;
}

- (void)session:(SGDJQueueNow *)now {
    NSArray<id<SGDJQueued>> *next = now.next;
    if (!_filled && _tries && !SGDJLeft(next, now.context, now.played)) {
        [self keep:[self songsWith:now filled:NO]];
        [self retry];
        return;
    }
    _filled = YES;
    NSSet *there = [NSSet setWithArray:[next valueForKey:@"UID"]];
    NSArray<NSArray *> *songs = [self songsWith:now filled:YES];
    [self keep:songs];
    NSMutableArray<NSArray *> *gone = [NSMutableArray array];
    for (NSArray *song in songs) if (![there containsObject:song[1]]) [gone addObject:song];

    BOOL started = [_started containsObject:now.context];
    NSMutableArray<id<SGDJQueued>> *whole = [next mutableCopy];
    if (!_settled && (started || (_restored && gone.count == songs.count))) {
        NSUInteger end = [next indexOfObjectPassingTest:^BOOL(id<SGDJQueued> song, NSUInteger i, BOOL *stop) { return SGDJIsAutoplay(song); }];
        for (NSArray *song in gone) [whole insertObject:[_player song:song[0] uid:song[1]] atIndex:end == NSNotFound ? whole.count : end++];
    }
    // Everything queued before a session started is behind it.
    if (!_waiting) {
        NSMutableSet *all = [NSMutableSet set];
        for (NSArray *song in songs) [all addObject:song[1]];
        _waiting = started ? all : SGDJWaiting(whole, _mark, now.played);
    }
    if (_settled && !_added) return;

    NSArray *sorted = SGDJQueue(whole, _added, _mark, now.context, _waiting, now.played);
    void (^settle)(void) = ^{
        self->_settled = YES;
        [self addEnds:YES];
    };
    if ([sorted isEqualToArray:next]) { settle(); return; }
    [self write:sorted in:now then:^(BOOL written) {
        if (![now.context isEqualToString:self->_context]) return;
        if (written) settle();
        else [self retry];
    }];
}

// Something else plays, or a session of another device.
- (void)other:(SGDJQueueNow *)now {
    BOOL session = [now.context hasPrefix:_mark];
    if (session) { [self putBackIn:now]; return; }
    NSArray *without = SGDJQueue(now.next, nil, _mark, nil, nil, now.played);
    if ([without isEqualToArray:now.next]) { [self putBackIn:now]; return; }
    [self write:without in:now then:^(BOOL written) {
        if (![now.context isEqualToString:self->_context]) return;
        if (!written && self->_tries) { [self retry]; return; }
        if (written) now.next = without;
        [self putBackIn:now];
    }];
}

- (void)putBackIn:(SGDJQueueNow *)now {
    BOOL theirs = !_off && [now.context hasPrefix:_mark];
    if (theirs) {
        // That device keeps the songs behind its session, and all of those it took over.
        for (NSString *session in _sessions) if ([[self ids:now.context] containsObject:[self ids:session][0]]) [self keep:@[]];
    }
    NSMutableDictionary<NSString *, id<SGDJQueued>> *there = [NSMutableDictionary dictionary];
    for (id<SGDJQueued> song in now.next) if ([self isListeners:song]) there[song.UID] = song;
    NSCountedSet<NSString *> *others = [self othersIn:[now.next arrayByAddingObjectsFromArray:now.before]];
    NSCountedSet<NSString *> *toCome = [self othersIn:now.next], *same = [NSCountedSet set];
    NSMutableArray<NSArray *> *songs = [NSMutableArray array], *gone = [NSMutableArray array];
    for (NSArray *song in _songs) {
        id<SGDJQueued> found = there[song[1]];
        if ([now.played containsObject:song[1]] || (found && (theirs || [found.provider isEqualToString:@"queue"]))) continue;
        // While Spotify was closed here, another device may have put it back.
        BOOL returned = _launched && song.count == 2 && [toCome countForObject:song[0]] > [same countForObject:song[0]];
        [same addObject:song[0]];
        if (!found && (returned || arrived(song, others))) continue;
        [songs addObject:song];
        if (!found) [gone addObject:song];
    }
    [self keep:songs];
    // One that is there as a song of the session is about to be dropped with it.
    if (!theirs && gone.count < songs.count && _tries) { [self retry]; return; }
    _settled = theirs || !songs.count;
    if (theirs || !gone.count) return;
    // Each is marked with the copies of it that are in the queue before it, by which it is known to have arrived.
    NSMutableArray<NSArray *> *sent = [NSMutableArray array];
    for (NSArray *song in gone) {
        [sent addObject:@[song[0], song[1], @([others countForObject:song[0]])]];
        [others addObject:song[0]];
    }
    for (NSArray *song in sent) [songs replaceObjectAtIndex:[songs indexOfObjectPassingTest:^BOOL(NSArray *one, NSUInteger i, BOOL *stop) { return [one[1] isEqualToString:song[1]]; }] withObject:song];
    [self keep:songs];
    [self putBack:sent in:now.context];
}

// At the end of the hand-made queue, one after the other: together they land in any order. The rest waits for the next
// change after an error.
- (void)putBack:(NSArray<NSArray *> *)songs in:(NSString *)context {
    if (!songs.count || ![context isEqualToString:_context]) return;
    [self ask:^(void (^answer)(id)) { [self->_player queueSong:songs[0][0] done:answer]; } then:^(id problem) {
        if (problem) return;
        [self forget:songs[0][1]];
        self->_settled = !self->_songs.count;
        [self putBack:[songs subarrayWithRange:NSMakeRange(1, songs.count - 1)] in:context];
    }];
}

#pragma mark - The listener's edits

- (void)listenerSet:(NSArray<NSString *> *)uids {
    if (![self owns:_context]) return;
    NSUInteger edit = ++_edits;
    _edit = [NSSet setWithArray:uids];
    // A read right after it can still give the queue before it.
    [_player after:1 do:^{ if (self->_edit && edit == self->_edits) [self readEdit]; }];
}

- (void)readEdit {
    if (_asking) { [_player after:1 do:^{ if (self->_edit) [self readEdit]; }]; return; }
    NSSet<NSString *> *edit = _edit;
    [self ask:^(void (^answer)(id)) { [self->_player readQueue:answer]; } then:^(SGDJQueueNow *now) {
        if (self->_edit != edit) return;   // edited again, or something else plays
        self->_edit = nil;
        self->_again = YES;
        if (![now isKindOfClass:SGDJQueueNow.class] || ![now.context isEqualToString:self->_context]) return;
        NSSet *there = [NSSet setWithArray:[now.next valueForKey:@"UID"]];
        // Only what was in the queue can have been taken out: a song that is not back in it yet stays stored.
        if (self->_settled) for (NSArray *song in self->_songs) if (![edit containsObject:song[1]] && ![there containsObject:song[1]]) [self forget:song[1]];
        self->_waiting = SGDJWaiting(now.next, self->_mark, now.played);
    }];
}

#pragma mark - Sets

- (void)left:(void (^)(NSUInteger))done {
    if ([self owns:_context] && (_asking || _edit || _due)) {   // each of them ends
        [_player after:0.5 do:^{ [self left:done]; }];
        return;
    }
    if (!_settled || ![self owns:_context]) { done(NSNotFound); return; }
    [self ask:^(void (^answer)(id)) { [self->_player readQueue:answer]; } then:^(SGDJQueueNow *now) {
        done([self isNow:now] ? SGDJLeft(now.next, now.context, now.played) : NSNotFound);
    }];
}

- (void)add:(NSArray<id<SGDJQueued>> *)songs to:(NSString *)context done:(void (^)(BOOL))done {
    if (![self owns:context] || ![context isEqualToString:_context]) { done(NO); return; }
    [self addEnds:NO];
    _added = songs;
    _addedDone = done;
    _tries = kTries;
    [self look];
}

@end
