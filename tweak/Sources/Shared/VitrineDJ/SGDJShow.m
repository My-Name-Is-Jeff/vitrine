#import "SGDJShow.h"
#import "SGDJTalk.h"

static const double kSettled = 10;     // seconds a set has played before the next one is made: not in the seconds of its own start
static const double kLongestWait = 2;  // a start waits so long for its introduction once its songs are picked
static const double kLatestStart = 3;  // seconds since the set's first song began, after which its introduction is left out
static const double kStopped = 1;      // a session that has run out reports it for so long
static const double kStarts = 15;      // the longest from the command to play until the song
static const double kHeard = 5;        // seconds of a song after which the session works
enum { kRestarts = 3 };                // in a row with no song heard: offline, or songs that do not play

@implementation SGDJClip
+ (instancetype)clip:(NSData *)samples rate:(double)rate {
    SGDJClip *clip = [self new];
    clip->_samples = samples;
    clip->_rate = rate;
    clip->_length = samples.length / sizeof(float) / rate;
    return clip;
}
@end
@implementation SGDJSet
@end
@implementation SGDJNow
@end

// A set that is to play at once.
@interface SGDJStart : NSObject
@property (nonatomic, strong) SGDJSet *set;       // nil until picked
@property (nonatomic) double picked;
@property (nonatomic) BOOL itself;                // the session ran out, and nobody asked
@property (nonatomic) BOOL told;                  // the player was told to play it
@property (nonatomic, copy) NSString *context;    // what played then
@end
@implementation SGDJStart
@end

@implementation SGDJShow {
    id<SGDJStudio> _studio;
    SGDJNow *_now;
    double _began;                // when the set that plays did
    SGDJSet *_next;
    BOOL _picking, _added, _adding;   // of _next
    NSString *_failed;            // the song at which nothing was found for it
    SGDJStart *_start;
    SGDJSet *_due;                // that began, and whose introduction can still be said
    BOOL _first;                  // it goes before the song: the set was asked for
    double _heardAt;              // when its first song was first seen playing, 0 until then
    SGDJTalk *_talk;
    NSUInteger _restarts;
}

- (instancetype)initWithStudio:(id<SGDJStudio>)studio {
    if (!(self = [super init])) return nil;
    _studio = studio;
    return self;
}

- (BOOL)talks { return _talk != nil; }

#pragma mark - The next set

- (void)forget {
    if (_next) [_studio unpick:_next];
    _next = nil;
    _added = NO;
}

- (void)pick {
    _picking = YES;
    [_studio pick:^(SGDJSet *set) {
        self->_picking = NO;
        SGDJStart *start = self->_start.set ? nil : self->_start;
        if (start) {
            if (set) { [self record:set]; [self start:start with:set]; return; }
            self->_start = nil;
            [self->_studio foundNothing];
            return;
        }
        if (!set) { self->_failed = self->_now.song; return; }
        self->_next = set;
        self->_added = NO;
        [self record:set];
        [self look];
    }];
}

- (void)record:(SGDJSet *)set {
    NSString *speech = set.spoken = _studio.silence ? nil : _studio.speech;
    set.recorded = !speech;
    set.clip = nil;
    if (speech) [_studio record:set done:^{
        if (set.spoken != speech) return;   // recorded again since
        set.recorded = YES;
        [self go];
        [self speak];
    }];
}

// What the session needs now.
- (void)look {
    if (_start || !_now.mine || !_now.plays || _now.paused) return;
    if (_next && !_added && ![_next.made isEqualToString:_studio.conditions]) [self forget];
    if (_next && !_studio.silence && ![_next.spoken isEqualToString:_studio.speech]) [self record:_next];
    BOOL few = _now.left < SGDJSetMinimum;
    if (!_next) {
        if (!_picking && (few || _studio.clock - _began >= kSettled) && ![_failed isEqualToString:_now.song]) [self pick];
        return;
    }
    if (_added || _adding || !few) return;
    // The report is only a first look, and the queue itself decides.
    SGDJSet *next = _next;
    NSString *context = _now.context;
    _adding = YES;
    [_studio left:^(NSUInteger left) {
        self->_adding = NO;
        if (left >= SGDJSetMinimum || next != self->_next || self->_start) return;   // NSNotFound as well
        self->_adding = self->_added = YES;
        [self->_studio add:next to:context done:^(BOOL added) {
            self->_adding = NO;
            if (!added && next == self->_next) self->_added = NO;
        }];
    }];
}

#pragma mark - A set that plays at once

- (void)start:(BOOL)fresh {
    _restarts = 0;
    if (fresh) {
        [self forget];
        _picking = NO;
    }
    [self startItself:NO];
}

- (void)startItself:(BOOL)itself {
    SGDJStart *start = _start = [SGDJStart new];
    start.itself = itself;
    if (_next && ![_next.made isEqualToString:_studio.conditions]) [self forget];
    SGDJSet *next = _next;
    _next = nil;
    _added = NO;
    if (next) [self start:start with:next];
    else if (!_picking) [self pick];
}

- (void)start:(SGDJStart *)start with:(SGDJSet *)set {
    start.set = set;
    start.picked = _studio.clock;
    [_studio after:kLongestWait do:^{ [self go]; }];
    [self go];
}

// Plays the start's set once its introduction is there. What plays goes on until then.
- (void)go {
    SGDJStart *start = _start;
    if (!start.set || start.told) return;
    if (!start.set.recorded) {
        if (_studio.clock - start.picked < kLongestWait) return;
        [_studio log:@"the first song does not wait longer for its introduction"];
    }
    start.told = YES;
    start.context = _now.context;
    [_studio play:start.set done:^(BOOL starts) {
        if (start != self->_start) return;
        if (!starts) { self->_start = nil; return; }
        [self->_studio after:kStarts do:^{ if (start == self->_start) self->_start = nil; }];
    }];
}

// The queue is empty. Spotify goes back to the session's first song and stops, and the songs behind that one count as to come
// again, so nothing else would ask for a set.
- (void)ranOut {
    if (_start || !_now.mine || _now.plays || _now.paused) return;
    if (++_restarts > kRestarts) {
        [_studio log:@"the session has run out, and none of its songs was heard"];
        [_studio foundNothing];
        return;
    }
    [_studio log:@"the session has run out, and the next set starts"];
    [self startItself:YES];
}

#pragma mark - What plays

- (void)now:(SGDJNow *)now left:(double)position {
    SGDJNow *before = _now;
    _now = now;
    BOOL changed = !before || ![now.song isEqualToString:before.song] || ![now.context isEqualToString:before.context];
    if (before.mine && changed && position >= kHeard) _restarts = 0;
    if (now.mine) {
        SGDJStart *start = _start.told && now.plays && ![now.context isEqualToString:_start.context] ? _start : nil;
        if ([start.set.songs containsObject:now.song]) [self begins:start.set first:!start.itself];
        else if (_added && [_next.songs containsObject:now.song]) [self begins:_next first:NO];
        else if ([_next.songs containsObject:now.song]) [self forget];   // the listener played it meanwhile
        else if (!before.mine && !_start) [self settle];                 // back after a launch or an album
    } else if (!_start) {
        [self forget];   // something else plays
        _due = nil;
    }
    [self speak];
    if (now.mine && !now.plays && !now.paused && before.mine && before.plays && !before.paused && [before.context isEqualToString:now.context])
        [_studio after:kStopped do:^{ [self ranOut]; }];
    [self look];
}

- (void)begins:(SGDJSet *)set first:(BOOL)first {
    if (set == _next) {
        _next = nil;
        _added = NO;
    }
    _start = nil;
    _due = [_now.song isEqualToString:set.songs[0]] ? set : nil;
    _first = first;
    _heardAt = 0;
    if (_due) [_studio after:kLatestStart + 0.5 do:^{ [self speak]; }];   // the log says when it came too late
    [self settle];
}

- (void)settle {
    _began = _studio.clock;
    [_studio after:kSettled do:^{ [self look]; }];
}

#pragma mark - The introduction

- (void)position:(SGDJNow *)now {
    if (![now.song isEqualToString:_now.song]) return;
    _now = now;
    [self speak];
}

- (void)leaveOut:(NSString *)why {
    [_studio log:[@"a set is not announced, " stringByAppendingString:why]];
    _due = nil;
}

// Says what is due when its song plays: over the first bars of a set that follows by itself when it ends before the singing
// starts, else before the song.
- (void)speak {
    if (_talk) [self talk];
    if (_talk || !_due || !_now.plays || _now.paused || ![_now.song isEqualToString:_due.songs[0]]) return;
    if (!_heardAt) _heardAt = _studio.clock;
    BOOL late = _studio.clock - _heardAt > kLatestStart;
    NSString *why = _studio.silence;
    if (why) { [self leaveOut:why]; return; }
    // The song of a set that was asked for has waited already, and never starts before the voice.
    if (!_due.recorded && !_first && !late) return;
    if (late || !_due.recorded) { [self leaveOut:@"its introduction came too late"]; return; }
    if (!_due.clip) { [self leaveOut:@"it could not be made"]; return; }
    SGDJClip *clip = _due.clip;
    BOOL alone = _first || !SGDJFitsIntro(clip.length, _now.position, _due.singing, _studio.speed);
    [_studio log:[NSString stringWithFormat:@"the introduction is said %@ at %.1f s, singing from %.1f s", alone ? @"before the song" : @"over the song", _now.position, _due.singing]];
    _talk = [[SGDJTalk alloc] initWithSong:_now.song length:clip.length alone:alone position:_now.position now:_studio.clock];
    [_studio say:clip alone:alone];
    _due = nil;
}

- (void)talk {
    SGDJTalkStep step = [_talk song:_now.song plays:_now.plays && !_now.paused position:_now.position reported:_now.reported said:_studio.said now:_studio.clock];
    if (step & SGDJTalkRewind) [_studio seek:_talk.back];
    if (!(step & SGDJTalkStop)) return;
    [_studio say:nil alone:NO];
    if (_talk.outcome) [_studio log:[NSString stringWithFormat:@"the introduction ends after %.1f s, %@", _studio.said, _talk.outcome]];
    else if (_talk.alone) [_studio log:[NSString stringWithFormat:@"the song starts at %.1f s after the introduction", _now.position]];
    _talk = nil;
}

@end
