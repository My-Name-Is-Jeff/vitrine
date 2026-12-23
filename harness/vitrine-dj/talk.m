// The DJ's sentence from its first word to the song's return: SGDJTalk.m and the mixing of SpeedPitch.x (build/voice.inc,
// copied from there by build.sh), against a stand-in for Spotify's player and output on a made-up clock.
#import <AudioToolbox/AudioToolbox.h>
#import <Foundation/Foundation.h>
#import <mach/mach_time.h>
#import <stdatomic.h>
#import "Shared/VitrineDJ/SGDJShow.h"
#import "Shared/VitrineDJ/SGDJTalk.h"
#import "talk.h"

static double sNow;
static mach_timebase_info_data_t sBase;
static uint64_t ticks(void) {
    if (!sBase.denom) mach_timebase_info(&sBase);
    return (uint64_t)((sNow + 1000) * 1e9 * sBase.denom / sBase.numer);
}
#define mach_continuous_time ticks

typedef struct { atomic_uint_fast64_t rateBits; atomic_uint flags, channels, bytes; } Format;
static float sg_gainNow = 1;
static BOOL sFades;
static BOOL SGPlayerFades(void) { return sFades; }
static double rateOf(Format *format) { return 48000; }
static float readSample(const void *data, UInt32 i, UInt32 bytes, BOOL isFloat, UInt32 fraction) { return ((const float *)data)[i]; }
static void writeSample(void *data, UInt32 i, float value, UInt32 bytes, BOOL isFloat, UInt32 fraction) { ((float *)data)[i] = value; }
#include "build/voice.inc"

static int sFailed;
#define CHECK(ok, ...) do { BOOL ok_ = (ok); if (!ok_) sFailed++; printf("%s  ", ok_ ? "ok  " : "FAIL"); printf(__VA_ARGS__); printf("\n"); } while (0)

enum { kFrames = 960, kRate = 48000 };          // a buffer of 0.02 s
static const float kSong = 0.5f, kVoice = 0.25f;

// Spotify: what plays, where it is, and whether its output runs here.
static NSString *sSong;
static BOOL sPaused, sHere, sLosesSeek, sFlagged;   // whether its output flags a buffer without sound
static double sLength, sPosition, sReported, sLoads;     // the time at which a song that loads has sound
static double sSeekAt, sSeekTo;                 // a seek under way, carried out 0.2 s later
static double sOld, sLeft;                      // the song's old place, still in the output until then, and the loudest it was
static SGDJTalk *sTalk;
static NSString *sOutcome;
static int sSeeks;
// What was heard since the talk began: the loudest that the song was under the voice, seconds of the voice, and where in
// the song it was first heard whole again.
static double sUnder, sSpoken, sBackAt;
static double sBegan;                           // the voice's first word
static float sOut;                              // what is heard now: below 0 the voice, else the song

static void seek(double to) { sSeeks++; if (!sLosesSeek) { sSeekAt = sNow + 0.2; sSeekTo = to; } }

static void look(void) {
    if (!sTalk) return;
    SGDJTalkStep step = [sTalk song:sSong plays:!sPaused position:sPosition reported:sReported said:SGPlayerSaid() now:sNow];
    if (step & SGDJTalkRewind) seek(sTalk.back);
    if (!(step & SGDJTalkStop)) return;
    SGPlayerSpeak(nil, 0, NO);
    sOutcome = sTalk.outcome;
    sTalk = nil;
}

static Format sHardware = {.flags = kAudioFormatFlagIsFloat, .bytes = 4, .channels = 1};

static float out0(const float *samples, AudioUnitRenderActionFlags flags) { return flags & kAudioUnitRenderAction_OutputIsSilence ? 0 : samples[kFrames - 1]; }

// 0.02 s of all of it.
static void step(void) {
    sNow += 0.02;
    if (sSeekAt && sNow >= sSeekAt) { sPosition = sSeekTo; sReported = sNow; sSeekAt = 0; look(); sOld = sNow + 0.02; sLoads = sOld + 0.04; }
    BOOL old = sNow < sOld;   // the output is a buffer behind
    BOOL sounds = !sPaused && (sNow >= sLoads || old);
    sOut = 0;
    if (sounds && !old) sPosition += 0.02;
    if (sHere && !sPaused) {
        static float samples[kFrames];
        for (int i = 0; i < kFrames; i++) samples[i] = sounds ? kSong : sFlagged ? 9 : 0;   // what a flagged buffer holds is not to be heard
        AudioBufferList data = {1, {{1, sizeof samples, samples}}};
        AudioUnitRenderActionFlags flags = sounds || !sFlagged ? 0 : kAudioUnitRenderAction_OutputIsSilence;
        mixVoice(&sHardware, &flags, kFrames, &data, sounds);
        if (old) sLeft = MAX(sLeft, out0(samples, flags));
        // The voice is negative, so that the two can be told apart.
        float out = sOut = out0(samples, flags);
        if (out < -0.01f) sSpoken += 0.02;
        if (sTalk && SGPlayerSaid() > 0 && sBegan < 0) sBegan = sNow;
        // The song goes down in the first 0.05 s of a voice said alone, when it had sound before.
        BOOL first = sBegan < 0 || (sNow - sBegan < 0.05 && !sLoads);
        if (sTalk && !first && SGPlayerSaid() < sLength) sUnder = MAX(sUnder, out + kVoice);
        if (out > kSong * 0.99f && sBackAt < 0) sBackAt = sPosition;
    }
}
static void run(double seconds) {
    for (double end = sNow + seconds; sNow < end - 0.001;) {
        step();
        if (fmod(sNow + 0.001, 0.1) < 0.02) look();
    }
}

static void begin(double length, double position, BOOL alone) {
    sSong = @"a"; sPaused = sLosesSeek = sFades = NO; sHere = YES; sOld = 0;
    sPosition = position; sReported = sNow; sLoads = sSeekAt = 0; sSeeks = 0; sOutcome = nil;
    SGPlayerSpeak(nil, 0, NO);
    run(1);
    sPosition = position; sUnder = sSpoken = sLeft = 0; sBackAt = sBegan = -1; sLength = length;
    NSMutableData *samples = [NSMutableData dataWithLength:(NSUInteger)(length * 24000) * sizeof(float)];
    for (NSUInteger i = 0; i < samples.length / sizeof(float); i++) ((float *)samples.mutableBytes)[i] = -kVoice;
    sTalk = [[SGDJTalk alloc] initWithSong:sSong length:length alone:alone position:position now:sNow];
    SGPlayerSpeak(samples, 24000, alone);
}
static BOOL near(double a, double b) { return fabs(a - b) < 0.16; }
// Whether the music plays on as loud as it is, with no voice left.
static BOOL loud(void) {
    double spoken = sSpoken;
    sBackAt = -1;
    run(0.5);
    BOOL back = sBackAt >= 0;
    run(3);
    return back && !sTalk && sSpoken - spoken < 0.2 && sg_duckNow == 1;
}

static void checkTalks(void) {
    CHECK(SGDJFitsIntro(5.2, 0.1, 9, 1) && SGDJFitsIntro(4.9, 0, -1, 1), "a sentence goes over an intro that is long enough");
    CHECK(!SGDJFitsIntro(7, 0, 8, 1.5) && SGDJFitsIntro(7, 0, 5, 0.5), "a song that plays faster reaches the singing sooner");
    CHECK(SGDJFitsIntro(4.9, 0, -1, 1.5) && !SGDJFitsIntro(5.2, 0, -1, 0.5), "where nothing tells the singing the sentence is as long as it is said");
    CHECK(!SGDJFitsIntro(5.2, 1.4, 3.9, 1) && !SGDJFitsIntro(5.2, 0, -1, 1) && !SGDJFitsIntro(5.2, 10, 30, 1), "not over the singing, and not a long one where nothing tells the singing");

    begin(5, 0, NO);
    run(6);
    CHECK(sSpoken > 4.7 && sSpoken < 5.1, "over an intro: %.2f s of 5 said", sSpoken);   // the music goes down in its first 0.35 s
    CHECK(!sSeeks && near(sPosition, 6), "the song goes on under it");
    CHECK(!sOutcome && loud(), "and is loud again after it");

    for (int alone = 0; alone < 2; alone++) {
        begin(4, 0, alone);
        run(0.12);
        sSong = @"before"; look();
        sSong = @"a"; run(alone ? 5 : 4.5);
        CHECK(sSpoken > 3.7 && !sOutcome && loud(), "one late report of the song before does not cut it off (%s)", alone ? "before the song" : "over it");

        begin(4, 0, alone);
        run(0.12);
        sSong = @"b"; sPosition = 0; sReported = sNow; look();
        run(1);
        CHECK([sOutcome isEqualToString:@"another song plays"] && !sSeeks && sSpoken < 0.8 && loud(), "a skip right after the change does (%s)", alone ? "before the song" : "over it");
    }

    begin(5, 0, NO);
    sHere = NO; run(7); sHere = YES;
    CHECK([sOutcome isEqualToString:@"no sound on this phone"] && !sSeeks && loud(), "nothing is said over an intro on another device");

    begin(5, 0.1, YES);
    run(5.6);
    CHECK(near(sSpoken, 5) && sUnder < 0.001, "before a song that sings at once: %.2f s of 5 said, with the song silent under it", sSpoken);
    run(0.3);
    CHECK(sSeeks == 1 && !sTalk && !sOutcome && sBackAt >= 0 && sBackAt < 0.08, "the song then starts over, heard from %.2f s", sBackAt);
    CHECK(sLeft < 0.001, "with nothing of its old place in between");
    CHECK(loud(), "and plays on");

    begin(5, 0, YES);
    sLoads = sNow + 3;
    run(9);
    CHECK(near(sSpoken, 5) && sUnder < 0.001 && sBackAt < 0.2 && loud(), "a song that loads for 3 s: the sentence waits for it, and nothing of the song is heard before");

    begin(5, 0, YES);
    run(1);
    sLoads = sNow + 2;
    run(5);
    CHECK(near(sSpoken, 5) && sBackAt < 0.2 && loud(), "a gap in the song does not stop the sentence");

    begin(5, 12, YES);
    run(5.6);
    CHECK(sBackAt >= 12 && sBackAt < 12.3, "a song that AutoMix began at 12 s starts there again");

    begin(5, 0, YES);
    run(2);
    sSong = @"b"; sPosition = 0; sReported = sNow; look();
    CHECK([sOutcome isEqualToString:@"another song plays"] && !sSeeks && loud() && near(sPosition, 3.5), "a skip ends it at once, and the next song is left where it is");

    begin(5, 0, YES);
    run(2);
    sPaused = YES; look(); run(20);
    CHECK([sOutcome isEqualToString:@"the song was paused"] && sSeeks == 1 && sPosition == 0, "a pause or a phone call ends it, and the song waits at its start");
    sPaused = NO; look();
    CHECK(loud() && near(sPosition, 3.5), "and plays from there");

    begin(5, 0, YES);
    sLoads = sNow + 2;
    run(1);
    sPaused = YES; look(); run(1); sPaused = NO; run(3);
    CHECK([sOutcome isEqualToString:@"the song was paused"] && !sSeeks && sSpoken == 0 && loud(), "nothing is said after a pause that came before the first word");

    begin(5, 0, YES);
    run(2);
    sPosition = 60; sReported = sNow; look();
    CHECK(!sSeeks && loud() && near(sPosition, 63.5), "a listener who moves the song stays where they went");

    begin(5, 0, YES);
    sHere = NO;
    run(7);
    CHECK([sOutcome isEqualToString:@"no sound on this phone"] && !sSeeks, "a song on another device is left alone");
    sHere = YES;
    CHECK(loud(), "and the phone has its sound when it comes back");

    begin(5, 0, YES);
    run(2);
    sHere = NO; run(2);
    CHECK([sOutcome isEqualToString:@"the sound of this phone stopped"] && !sSeeks, "nor is one that moves to another device");
    sHere = YES;
    CHECK(loud(), "and the phone has its sound then too");

    begin(5, 0, YES);
    run(2);
    sHere = NO; run(0.8); sHere = YES;
    run(4.5);
    CHECK(near(sSpoken, 5) && sSeeks == 1 && sBackAt < 0.2 && loud(), "a short stop, as headphones are plugged in, only holds it up");

    begin(5, 0, YES);
    sLosesSeek = YES;
    run(7);
    CHECK([sOutcome isEqualToString:@"the song did not go back to its start"] && loud(), "a seek that Spotify loses leaves the song playing");

    begin(5, 0, YES);
    sTalk = nil;   // nobody ends it
    run(7.5);
    CHECK(sBackAt > 0 && loud(), "the output brings the music back by itself 2 s after the last word");

    begin(5, 0, YES);
    run(2);
    sFades = YES;
    run(3);
    CHECK(sBackAt > 0, "the sleep timer's fade ends it");
    CHECK(loud(), "and the song goes on");

    begin(5, 0, YES);
    run(2);
    sSong = @"b"; look();
    begin(3, 0, NO);
    run(0.6);
    CHECK(near(sg_duckNow, kUnderVoice), "a sentence over an intro after one that was cut off has music under it again");
}

#pragma mark - A session (SGDJShow.m)

static double sPicks, sRecords, sSpeech;        // seconds until a set is picked and its introduction recorded, below 0 for never; and how long that is
static BOOL sNoSongs, sPlays, sOneByOne;        // whether a session plays or has run out, and whether a report has two songs to come at most
static int sMade, sUnpicked, sPlayed, sNothing; // sets picked, and let go; sessions started, and starts that found nothing
static NSString *sContext, *sSettings, *sTongue, *sWhy;
static NSArray<NSString *> *sSession;           // its songs
static NSMutableArray<NSString *> *sQueue;
static NSMutableArray<NSArray *> *sLater;       // @[time, block]
static NSMutableArray<NSString *> *sLines;      // of the log
static double sChanged;                         // when the queue last did
static SGDJShow *sShow;

static SGDJNow *nowPlaying(void) {
    SGDJNow *now = [SGDJNow new];
    now.song = sSong; now.context = sContext; now.mine = [sContext hasPrefix:@"dj"];
    now.plays = sPlays; now.paused = sPlays && sPaused; now.position = sPosition; now.reported = sReported;
    NSUInteger left = 0;
    for (NSString *song in sQueue) left += [song hasPrefix:@"s"];
    now.left = sOneByOne ? MIN(left, 2u) : left;
    return now;
}
static void plays(NSString *song, double position) {
    double left = sPosition;
    sSong = song; sPosition = position; sReported = sNow; sSeekAt = 0; sChanged = sNow;
    [sShow now:nowPlaying() left:left];
}
static void later(double seconds, dispatch_block_t block) { if (seconds >= 0) [sLater addObject:@[@(sNow + seconds), [block copy]]]; }

@interface Studio : NSObject <SGDJStudio>
@end
@implementation Studio {
    int _ask;
}
- (double)clock { return sNow; }
- (NSString *)conditions { return sSettings; }
- (NSString *)silence { return sWhy; }
- (NSString *)speech { return sTongue; }
- (double)speed { return 1; }
- (double)said { return SGPlayerSaid(); }
- (void)after:(double)seconds do:(dispatch_block_t)block { later(seconds, block); }
- (void)pick:(void (^)(SGDJSet *))done {
    int ask = ++_ask;
    later(sPicks, ^{
        if (ask != self->_ask) return;
        if (sNoSongs) { done(nil); return; }
        SGDJSet *set = [SGDJSet new];
        int number = ++sMade;
        NSMutableArray *songs = [NSMutableArray array];
        for (char c = 'a'; c < 'f'; c++) [songs addObject:[NSString stringWithFormat:@"s%d%c", number, c]];
        set.songs = songs; set.made = sSettings;
        done(set);
    });
}
- (void)record:(SGDJSet *)set done:(dispatch_block_t)done {
    double length = sSpeech;
    later(sRecords, ^{
        NSMutableData *samples = [NSMutableData dataWithLength:(NSUInteger)(length * 24000) * sizeof(float)];
        for (NSUInteger i = 0; i < samples.length / sizeof(float); i++) ((float *)samples.mutableBytes)[i] = -kVoice;
        set.clip = [SGDJClip clip:samples rate:24000];
        set.singing = -1;
        done();
    });
}
- (void)unpick:(SGDJSet *)set { sUnpicked++; }
// As the keeper: not while the queue changed in the last second.
- (void)left:(void (^)(NSUInteger))done {
    if (sNow - sChanged < 1) { later(0.5, ^{ [self left:done]; }); return; }
    NSUInteger left = 0;
    for (NSString *song in sQueue) left += [song hasPrefix:@"s"];
    done(left);
}
- (void)add:(SGDJSet *)set to:(NSString *)context done:(void (^)(BOOL))done {
    later(0.2, ^{
        BOOL added = [context isEqualToString:sContext];
        if (added) { [sQueue addObjectsFromArray:set.songs]; sChanged = sNow; }
        done(added);
    });
}
- (void)play:(SGDJSet *)set done:(void (^)(BOOL))done {
    later(0.3, ^{
        done(YES);
        sPlayed++;
        sContext = [NSString stringWithFormat:@"dj%d", sPlayed];
        sSession = set.songs;
        sQueue = [[set.songs subarrayWithRange:NSMakeRange(1, set.songs.count - 1)] mutableCopy];
        sPlays = YES; sPaused = NO;
        sLoads = sNow + 0.4;
        plays(set.songs[0], 0);
    });
}
- (void)foundNothing { sNothing++; }
- (void)say:(SGDJClip *)clip alone:(BOOL)alone { SGPlayerSpeak(clip.samples, clip.rate, alone); }
- (void)seek:(double)to { seek(to); }
- (void)log:(NSString *)line { [sLines addObject:line]; }
@end

// The seconds go by, and what is heard is written down.
static NSMutableArray<NSArray *> *sParts;       // @[what, from, its place in the song]
static void live(double seconds) {
    for (double end = sNow + seconds; sNow < end - 0.001;) {
        step();
        NSString *what = sOut < -0.01f ? @"voice" : sOut > kSong * 0.99f ? sSong : sOut == 0 ? @"silence" : sParts.lastObject[0] ?: @"silence";
        if (![what isEqualToString:sParts.lastObject[0]]) [sParts addObject:@[what, @(sNow), @(sPosition)]];
        for (NSArray *due in [sLater copy]) if ([due[0] doubleValue] <= sNow) { [sLater removeObjectIdenticalTo:due]; ((dispatch_block_t)due[1])(); }
        // At each tenth of a second, and when the song is back at its start.
        if (sShow.talks && (sReported == sNow || fmod(sNow + 0.001, 0.1) < 0.02)) [sShow position:nowPlaying()];
    }
}
// Since `from`, without what was shorter than 0.5 s.
static NSString *heard(double from) {
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    [sParts enumerateObjectsUsingBlock:^(NSArray *part, NSUInteger i, BOOL *stop) {
        double end = i + 1 < sParts.count ? [sParts[i + 1][1] doubleValue] : sNow;
        if (end <= from || end - MAX(from, [part[1] doubleValue]) < 0.5 || [part[0] isEqualToString:parts.lastObject]) return;
        [parts addObject:part[0]];
    }];
    return [parts componentsJoinedByString:@" "];
}
// How long after `from` `what` was first heard, and where in the song that was.
static double heardAt(NSString *what, double from, double *place) {
    for (NSArray *part in sParts) if ([part[1] doubleValue] >= from && [part[0] isEqualToString:what]) { if (place) *place = [part[2] doubleValue]; return [part[1] doubleValue] - from; }
    return -1;
}
static BOOL logged(NSString *words) { return [[sLines componentsJoinedByString:@"\n"] containsString:words]; }

static void skip(void) {
    if (sQueue.count) {
        NSString *next = sQueue[0];
        [sQueue removeObjectAtIndex:0];
        sLoads = 0;
        plays(next, 0);
        return;
    }
    // It ran out: back to its first song, stopped, with the others to come again.
    sPlays = NO; sPaused = YES;
    sQueue = [[sSession subarrayWithRange:NSMakeRange(1, sSession.count - 1)] mutableCopy];
    plays(sSession[0], 0);
}
static void skips(int songs, double each) { while (songs--) { skip(); live(each); } }
// Nothing of the DJ's yet: an album plays.
static void fresh(void) {
    SGPlayerSpeak(nil, 0, NO);
    sLater = [NSMutableArray array]; sLines = [NSMutableArray array]; sParts = [NSMutableArray array];
    sHere = sPlays = YES; sPaused = sLosesSeek = sFades = sNoSongs = sOneByOne = NO;
    sLoads = sSeekAt = sOld = 0;
    sPicks = 0.5; sRecords = 1; sSpeech = 3;
    sMade = sUnpicked = sPlayed = sNothing = 0;
    sSettings = @"account"; sTongue = @"en"; sWhy = nil;
    sContext = @"album"; sQueue = [NSMutableArray array];
    sTalk = nil;
    sShow = [[SGDJShow alloc] initWithStudio:[Studio new]];
    plays(@"album", 50);
    live(1);
}
// The first set plays, and the second is ready.
static void started(void) { fresh(); [sShow start:NO]; live(15); }

static void checkShow(void) {
    printf("A session:\n");
    double place = 0, from;

    fresh(); from = sNow;
    [sShow start:NO]; live(10);
    CHECK([heard(from) isEqualToString:@"album voice s1a"] && heardAt(@"s1a", from, &place) > 0 && place < 0.1, "a set that was asked for: the voice, then the song from its start (%s)", heard(from).UTF8String);
    CHECK(sMade == 1, "no set is made in the seconds of the start");
    live(5);
    CHECK(sMade == 2 && sPlayed == 1 && sQueue.count == 4, "10 s later the next one is ready, and is not in the queue yet");

    from = sNow;
    [sShow start:NO]; live(1.2);
    CHECK([sSong isEqualToString:@"s2a"] && heardAt(@"voice", from, NULL) >= 0 && heardAt(@"voice", from, NULL) < 1 && sMade == 2, "asked for another one, it plays at once, with its introduction after %.1f s", heardAt(@"voice", from, NULL));
    live(20);
    CHECK([heard(from) hasSuffix:@"voice s2a"] && sMade == 3, "and the one after that is made (%s)", heard(from).UTF8String);
    skips(2, 1.5); live(1.5);
    CHECK(sQueue.count == 7 && sMade == 3, "a set goes in the queue when under three songs are left");
    skips(2, 1); from = sNow; skip(); live(8);
    CHECK([heard(from) isEqualToString:@"voice s3a"] && logged(@"over the song"), "a set that follows by itself is announced over its first bars (%s)", heard(from).UTF8String);

    fresh(); [sShow start:NO]; sSpeech = 6; live(16); skips(2, 1.5); live(1.5); skips(2, 1); from = sNow; skip(); live(12);
    CHECK([heard(from) isEqualToString:@"voice s2a"] && !logged(@"over the song") && heardAt(@"s2a", from + 1, &place) > 0 && place < 0.2, "and before the song when it is too long for them (%s)", heard(from).UTF8String);

    // Slow and never.
    for (int never = 0; never < 2; never++) {
        fresh(); sRecords = never ? -1 : 10; from = sNow;
        [sShow start:NO]; live(20);
        CHECK([heard(from) hasPrefix:@"album"] && [heard(from) hasSuffix:@"s1a"] && ![heard(from) containsString:@"voice"] && near(heardAt(@"s1a", from, &place), 0.5 + 2 + 0.3 + 0.4) && place < 0.1, "asked for, and the introduction %s: the song starts without it after %.1f s, and nothing is said later", never ? "never comes" : "takes 10 s", heardAt(@"s1a", from, NULL));
        CHECK(logged(@"too late"), "the log says so");
        fresh(); [sShow start:NO]; live(8); sRecords = never ? -1 : 10; live(5); skips(2, 1); live(1);
        CHECK(sQueue.count == 7, "a set waits for no introduction to go in the queue");
        skips(2, 0.4); from = sNow; skip(); live(20);
        CHECK([heard(from) isEqualToString:@"s2a"] && logged(@"too late"), "one that follows by itself is not announced in the middle of its song (%s)", heard(from).UTF8String);
    }

    // The queue runs out.
    started(); skips(4, 0.3);
    from = sNow; skip(); live(8);
    CHECK([sSong isEqualToString:@"s2a"] && sPlays && heardAt(@"voice", from, NULL) >= 0 && heardAt(@"voice", from, NULL) < 2.5, "skipped to the end before a set was in the queue: the next one starts by itself, heard after %.1f s", heardAt(@"voice", from, NULL));
    CHECK([heard(from) hasSuffix:@"voice s2a"], "with its introduction (%s)", heard(from).UTF8String);
    fresh(); [sShow start:NO]; live(3); sPicks = 2;
    skips(5, 0.2); live(12);
    CHECK(sPlays && sPlayed == 2, "also before the next one was made");
    started(); skips(4, 0.3);
    sPaused = YES; plays(sSong, sPosition); sPlays = NO; plays(sSession[0], 0); live(5);
    CHECK(sPlayed == 1, "not when the listener had paused");
    started(); sContext = @"album"; sQueue = [NSMutableArray array]; plays(@"album", 0); live(1);
    CHECK(sUnpicked == 1, "what was ready is let go when something else plays");
    sPlays = NO; sPaused = YES; plays(@"album", 0); live(20);
    CHECK(sPlayed == 1 && sMade == 2, "and nothing starts or is made after that");
    started(); skips(4, 0.3); skip(); sContext = @"album"; sPlays = YES; sPaused = NO; plays(@"album", 0); live(5);
    CHECK(sPlayed == 1, "nor when something else is started just then");
    fresh(); sContext = @"dj0"; sSession = @[@"s0a", @"s0b"]; sPlays = NO; sPaused = YES;
    sShow = [[SGDJShow alloc] initWithStudio:[Studio new]];
    plays(@"s0a", 0); live(20);
    CHECK(!sPlayed && !sMade, "a session that comes back after a launch and has run out stays as it is");
    sPlays = YES; sPaused = NO; sQueue = [@[@"s0b"] mutableCopy]; plays(@"s0a", 0); live(12);
    CHECK(sMade == 1 && sQueue.count == 6, "one that plays after a launch gets its next set");

    started(); sNoSongs = YES; skips(5, 0.3); live(30);
    CHECK(sPlayed == 2 && !sNothing && [sSong isEqualToString:@"s2a"], "offline: what was ready plays");
    skips(5, 0.3); live(60);
    CHECK(sPlayed == 2 && sNothing == 1 && !sPlays, "and with nothing more the listener is told once");
    started();
    for (int i = 0; i < 100 && !sNothing; i++) { if (sPlays) skip(); live(0.4); }
    live(60);
    CHECK(sPlayed == 4 && sNothing == 1, "songs that never play are not started over and over (%d sessions)", sPlayed);

    // What no longer fits.
    started(); [sShow start:YES]; live(5);
    CHECK(sUnpicked == 1 && sMade == 3 && [sSong isEqualToString:@"s3a"], "a request does not get the set that was ready");
    started(); sSettings = @"another account"; [sShow start:NO]; live(5);
    CHECK(sUnpicked == 1 && [sSong isEqualToString:@"s3a"], "nor does a start with other settings");
    started(); sTongue = @"de"; sSpeech = 4; plays(sSong, 20); live(2); from = sNow;
    [sShow start:NO]; live(8);
    CHECK(sMade == 2 && [heard(from) hasSuffix:@"voice s2a"] && near(heardAt(@"s2a", from + 1, NULL) + 1 - heardAt(@"voice", from, NULL), 4.2), "another language is spoken with the same set");
    started(); [sQueue insertObject:@"s2c" atIndex:0]; skip(); live(1);
    CHECK(sUnpicked == 1 && sMade == 3, "a set of which a song was played meanwhile is made anew");
    fresh(); [sShow start:NO]; live(8); sPaused = YES; plays(sSong, sPosition); live(100);
    CHECK(sMade == 1, "nothing is made while the listener has paused");
    started(); sOneByOne = YES; skip(); live(10);
    CHECK(sMade == 2 && sQueue.count == 3, "a report with two songs to come does not fill the queue");
    fresh(); [sShow start:NO]; live(0.2); [sShow start:YES]; live(8);
    CHECK(sPlayed == 1 && sMade == 1, "two starts in a row play once");
    started(); sWhy = @"VoiceOver is on"; from = sNow; [sShow start:NO]; live(5);
    CHECK([heard(from) hasSuffix:@"s2a"] && ![heard(from) containsString:@"voice"] && logged(@"VoiceOver is on"), "nothing is said while the voice is to be silent (%s)", heard(from).UTF8String);
}

int DJTalkChecks(void) {
    checkTalks();
    printf("The same with an output that flags its silence:\n");
    sFlagged = YES;
    checkTalks();
    checkShow();
    return sFailed;
}
