// The DJ's sentence from its first word to the song's return: SGDJTalk.m and the mixing of SpeedPitch.x (build/voice.inc,
// copied from there by build.sh), against a stand-in for Spotify's player and output on a made-up clock.
#import <AudioToolbox/AudioToolbox.h>
#import <Foundation/Foundation.h>
#import <mach/mach_time.h>
#import <stdatomic.h>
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
    if (sounds && !old) sPosition += 0.02;
    if (sHere && !sPaused) {
        static float samples[kFrames];
        for (int i = 0; i < kFrames; i++) samples[i] = sounds ? kSong : sFlagged ? 9 : 0;   // what a flagged buffer holds is not to be heard
        AudioBufferList data = {1, {{1, sizeof samples, samples}}};
        AudioUnitRenderActionFlags flags = sounds || !sFlagged ? 0 : kAudioUnitRenderAction_OutputIsSilence;
        mixVoice(&sHardware, &flags, kFrames, &data, sounds);
        if (old) sLeft = MAX(sLeft, out0(samples, flags));
        // The voice is negative, so that the two can be told apart.
        float out = out0(samples, flags);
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

int DJTalkChecks(void) {
    checkTalks();
    printf("The same with an output that flags its silence:\n");
    sFlagged = YES;
    checkTalks();
    return sFailed;
}
