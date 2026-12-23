#import "SGDJVoice.h"
#import <AVFoundation/AVFoundation.h>
#import "Core/SGCore.h"
#import "Core/SGLanguage.h"
#import "Headers/SPTPlayer.h"
#import "Shared/AdBlock/Protobuf.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/Lossless/SGLossless.h"
#import "Shared/Player/SpeedPitch.h"
#import "Shared/Sing/Sing.h"
#import "Shared/SpotifyMetadata/SpotifyMetadata.h"
#import "SGDJMessages.h"
#import "SGDJTalk.h"
#import "VitrineDJ.h"

static const double kLongestMade = 3;    // seconds a start waits for its sentence, which can still be said after that
static const double kLatestStart = 3;    // seconds into the song after which one that comes late is not said alone any more
enum { kTrackName = 2, kTrackArtist = 4, kArtistName = 2 };

// The song a sentence is made for, until it is said or left out, and the sentence once it is ready.
static NSString *sSong;
static NSData *sSamples;
static double sRate, sSinging;
static NSArray<NSString *> *sLast;   // its lines
static SGDJTalk *sTalk;     // the sentence being said
static NSTimer *sLooks;     // follows it

#pragma mark - The voice

// The best installed voice of `language`: premium before enhanced, and a male one of the same quality first. With only
// basic voices it is the language's default, as the other basic ones are old robot voices.
static AVSpeechSynthesisVoice *voiceFor(NSString *language) {
    language = @{@"zh-Hans": @"zh-CN", @"zh-Hant": @"zh-TW"}[language] ?: language;
    BOOL region = [language containsString:@"-"];
    AVSpeechSynthesisVoice *best;
    for (AVSpeechSynthesisVoice *voice in AVSpeechSynthesisVoice.speechVoices) {
        if (voice.quality == AVSpeechSynthesisVoiceQualityDefault || ![region ? voice.language : SGDJBaseOf(voice.language) isEqualToString:language]) continue;
        BOOL male = voice.gender == AVSpeechSynthesisVoiceGenderMale && best.gender != AVSpeechSynthesisVoiceGenderMale;
        if (voice.quality > best.quality || (voice.quality == best.quality && male)) best = voice;
    }
    NSString *own = AVSpeechSynthesisVoice.currentLanguageCode;
    return best ?: [AVSpeechSynthesisVoice voiceWithLanguage:[SGDJBaseOf(own) isEqualToString:language] ? own : language];
}

// `samples` at another rate, by straight lines between them, which speech over music does not show.
static NSData *resampled(NSData *samples, double from, double to) {
    NSUInteger count = samples.length / sizeof(float), wanted = (NSUInteger)(count * to / from);
    if (from == to || !count) return samples;
    NSMutableData *out = [NSMutableData dataWithLength:wanted * sizeof(float)];
    const float *in = samples.bytes;
    float *written = out.mutableBytes;
    for (NSUInteger i = 0; i < wanted; i++) {
        double at = i * from / to;
        NSUInteger whole = MIN((NSUInteger)at, count - 1);
        written[i] = in[whole] + (in[MIN(whole + 1, count - 1)] - in[whole]) * (float)(at - whole);
    }
    return out;
}

// The pieces of SGDJPieces one after the other. `done` runs on the main queue, with mono floats; nil when nothing could
// be said.
static void render(NSArray<NSArray<NSString *> *> *pieces, NSUInteger index, NSString *language, NSMutableData *said, double saidRate, void (^done)(NSData *samples, double rate)) {
    if (index == pieces.count) { done(said.length ? said : nil, saidRate); return; }
    BOOL foreign = pieces[index].count > 1;
    AVSpeechUtterance *utterance = [AVSpeechUtterance speechUtteranceWithString:pieces[index][0]];
    utterance.voice = voiceFor(foreign ? pieces[index][1] : language);
    utterance.prefersAssistiveTechnologySettings = !foreign;   // the listener's own voice for spoken text, where one is set
    NSMutableData *samples = [NSMutableData data];
    __block double rate = 0;
    __block AVSpeechSynthesizer *speaking = [AVSpeechSynthesizer new];   // it says nothing more once it is let go
    [speaking writeUtterance:utterance toBufferCallback:^(AVAudioBuffer *buffer) {
        AVAudioPCMBuffer *pcm = (AVAudioPCMBuffer *)buffer;
        if (pcm.frameLength) {
            rate = pcm.format.sampleRate;
            if (pcm.floatChannelData) [samples appendBytes:pcm.floatChannelData[0] length:pcm.frameLength * sizeof(float)];
            else if (pcm.int16ChannelData) for (AVAudioFrameCount i = 0; i < pcm.frameLength; i++) {
                float value = pcm.int16ChannelData[0][i] / 32768.0f;
                [samples appendBytes:&value length:sizeof value];
            }
            return;
        }
        // An empty buffer ends the piece, and can come twice.
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!speaking) return;
            speaking = nil;
            if (rate) [said appendData:resampled(samples, rate, saidRate ?: rate)];
            render(pieces, index + 1, language, said, saidRate ?: rate, done);
        });
    }];
}

#pragma mark - When it speaks

// Why the voice is silent now, nil when it is not. Karaoke, Stage and Lossless put sound of their own in the output,
// which the voice was not tested with.
static NSString *silence(void) {
    if (UIAccessibilityIsVoiceOverRunning()) return @"VoiceOver is on";
    if (SGSingRuns()) return @"Karaoke or Stage is on";
    if (SGFlag(SGKeyLossless, NO)) return @"Lossless is on";
    if (SGPlayerFades()) return @"the sleep timer fades the sound";
    return SGFlag(SGKeyVitrineDJVoice, NO) ? nil : @"DJ voice was switched off";
}

// The set that starts with sSong is not announced.
static void leaveOut(NSString *why) {
    if (!sSong) return;
    SGLog(@"vitrine dj: a set is not announced, %@", why);
    sSong = nil;
    sSamples = nil;
}

static void look(SPTPlayerState *state) {
    BOOL alone = sTalk.alone;
    SGDJTalkStep step = [sTalk song:SGURIString(state.track.URI) plays:state.isPlaying && !state.isPaused position:state.position
                           reported:state.timestamp.timeIntervalSinceReferenceDate said:SGPlayerSaid() now:CFAbsoluteTimeGetCurrent()];
    if (step & SGDJTalkRewind) [(id<SPTPlayer>)SGPlayer() seekTo:sTalk.back];
    if (!(step & SGDJTalkStop)) return;
    SGPlayerSpeak(nil, 0, NO);
    if (sTalk.outcome) SGLog(@"vitrine dj: the sentence ends after %.1f s, %@", SGPlayerSaid(), sTalk.outcome);
    else if (alone) SGLog(@"vitrine dj: the song starts at %.1f s after the sentence", state.position);
    sTalk = nil;
    [sLooks invalidate];
    sLooks = nil;
}

// Says the sentence that waits, over the first bars of its song when it is over before the singing starts, else alone.
static void say(SPTPlayerState *state) {
    double length = sSamples.length / sizeof(float) / sRate, position = state.position;
    BOOL alone = !SGDJFitsIntro(length, position, sSinging, SGPlayerSpeed());
    SGLog(@"vitrine dj: the sentence is said %@ at %.1f s, singing from %.1f s", alone ? @"before the song" : @"over the song", position, sSinging);
    sTalk = [[SGDJTalk alloc] initWithSong:sSong length:length alone:alone position:position now:CFAbsoluteTimeGetCurrent()];
    SGPlayerSpeak(sSamples, sRate, alone);
    sSong = nil;
    sSamples = nil;
    [sLooks invalidate];
    // timer: exact (the listener hears the time between the last word and the song; it ends with the sentence)
    sLooks = [NSTimer timerWithTimeInterval:0.1 repeats:YES block:^(NSTimer *timer) { look(SGPlayerState()); }];
    [NSRunLoop.mainRunLoop addTimer:sLooks forMode:NSRunLoopCommonModes];
}

void SGDJVoiceFollow(SPTPlayerState *state) {
    if (sTalk) look(state);
    if (!sSamples || !state.isPlaying || state.isPaused || ![SGURIString(state.track.URI) isEqualToString:sSong]) return;
    NSString *why = silence();
    if (why) leaveOut(why);
    else say(state);
}

void SGDJVoiceWake(void) {
    static BOOL woken;
    if (woken || silence()) return;
    woken = YES;
    NSString *language = SGLanguageInUse();
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        render(@[@[SGDJName]], 0, language, [NSMutableData data], 0, ^(NSData *samples, double rate) {});
    });
}

void SGDJAnnounce(NSString *song, SGDJFacts facts, NSDictionary<NSString *, NSString *> *names, void (^ready)(void)) {
    if (!SGFlag(SGKeyVitrineDJVoice, NO)) { if (ready) ready(); return; }
    leaveOut(@"another set came before it was said");
    sSong = song;
    sSinging = -1;
    NSString *why = silence();
    if (why) { leaveOut(why); if (ready) ready(); return; }
    static NSUInteger asks;
    NSUInteger ask = ++asks;
    __block void (^waiting)(void) = ready;
    void (^start)(void) = ^{
        void (^go)(void) = waiting;
        waiting = nil;
        if (go) go();
    };
    void (^fail)(NSString *) = ^(NSString *why) {
        if (ask == asks) leaveOut(why);
        start();
    };
    if (ready) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kLongestMade * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (waiting) SGLog(@"vitrine dj: the first song does not wait longer for its sentence");
        start();
    });
    NSMutableDictionary<NSString *, NSString *> *all = [NSMutableDictionary dictionaryWithDictionary:names];
    CFAbsoluteTime asked = CFAbsoluteTimeGetCurrent();
    dispatch_group_t group = dispatch_group_create();
    dispatch_group_enter(group);
    SGSpotifyMetadata(SGMetadataRequest(@[song], @[@(SGMetadataTrack)]), ^(NSData *data, NSInteger status, NSError *error) {
        SGMetadataEach(data, ^(NSString *uri, uint64_t kind, NSArray<SGPBField *> *track) {
            all[@"song"] = SGDJSpokenTitle(SGPBText(SGPBFirst(track, kTrackName)));
            all[@"artist"] = SGPBText(SGPBFirst(SGPBParse(SGPBFirst(track, kTrackArtist).payload), kArtistName));
        });
        dispatch_group_leave(group);
    });
    dispatch_group_enter(group);
    NSString *lyrics = [NSString stringWithFormat:@"color-lyrics/v2/track/%@?format=json&vocalRemoval=false&market=from_token", [song componentsSeparatedByString:@":"].lastObject];
    SGSpotifyJSON(lyrics, ^(id json, NSInteger status) {
        if (ask == asks) sSinging = SGDJSingingStart(json);
        dispatch_group_leave(group);
    });
    dispatch_group_notify(group, dispatch_get_main_queue(), ^{
        if (ask != asks || !sSong) return;
        if (!all[@"song"] || !all[@"artist"]) { fail(@"Spotify did not name its song"); return; }
        NSArray<NSString *> *lines = SGDJIntroduction(facts, sLast, ^{ return arc4random_uniform(1u << 30) / (double)(1u << 30); });
        NSMutableArray<NSString *> *shown = [NSMutableArray array];
        for (NSString *line in lines) [shown addObject:SGL(line)];
        NSString *language = SGLanguageInUse();
        render(SGDJPieces([shown componentsJoinedByString:@" "], all, language), 0, language, [NSMutableData data], 0, ^(NSData *samples, double rate) {
            if (ask != asks || !sSong) return;
            if (!samples) { fail(@"the phone could not speak its sentence"); return; }
            SGLog(@"vitrine dj: a sentence of %.1f s was ready after %.1f s", samples.length / sizeof(float) / rate, CFAbsoluteTimeGetCurrent() - asked);
            sLast = lines;
            sSamples = samples;
            sRate = rate;
            if (waiting) { start(); return; }
            // The song can play already: that of a first set did not wait longer, and the listener can skip on to a later set.
            SPTPlayerState *state = SGPlayerState();
            if ([SGURIString(state.track.URI) isEqualToString:song] && state.position > kLatestStart &&
                !SGDJFitsIntro(samples.length / sizeof(float) / rate, state.position, sSinging, SGPlayerSpeed())) leaveOut(@"its song had begun");
            else SGDJVoiceFollow(state);
        });
    });
}
