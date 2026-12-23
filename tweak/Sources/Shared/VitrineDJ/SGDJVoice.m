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
#import "VitrineDJ.h"

static const double kLatestEnd = 15;    // seconds into the song by which a sentence must be over
static const double kLongestBlind = 5;  // the longest sentence where nothing says when the singing starts
enum { kTrackName = 2, kTrackArtist = 4, kArtistName = 2 };

// The song a sentence was made for, until it is said or the song is left, and the sentence once it is ready.
static NSString *sSong;
static NSData *sSamples;
static double sRate, sSinging;
static NSString *sLastLine;
static BOOL sSpeaking;

#pragma mark - The voice

static NSString *baseOf(NSString *language) { return [language componentsSeparatedByString:@"-"].firstObject; }

// The best installed voice of `language`: premium before enhanced, and a male one of the same quality first. With only
// basic voices it is the language's default, as the other basic ones are old robot voices.
static AVSpeechSynthesisVoice *voiceFor(NSString *language) {
    language = @{@"zh-Hans": @"zh-CN", @"zh-Hant": @"zh-TW"}[language] ?: language;
    BOOL region = [language containsString:@"-"];
    AVSpeechSynthesisVoice *best;
    for (AVSpeechSynthesisVoice *voice in AVSpeechSynthesisVoice.speechVoices) {
        if (voice.quality == AVSpeechSynthesisVoiceQualityDefault || ![region ? voice.language : baseOf(voice.language) isEqualToString:language]) continue;
        BOOL male = voice.gender == AVSpeechSynthesisVoiceGenderMale && best.gender != AVSpeechSynthesisVoiceGenderMale;
        if (voice.quality > best.quality || (voice.quality == best.quality && male)) best = voice;
    }
    NSString *own = AVSpeechSynthesisVoice.currentLanguageCode;
    return best ?: [AVSpeechSynthesisVoice voiceWithLanguage:[baseOf(own) isEqualToString:language] ? own : language];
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

// Karaoke and Lossless put sound of their own in the output, which the voice was not tested with.
static BOOL wanted(void) {
    return SGFlag(SGKeyVitrineDJVoice, NO) && !UIAccessibilityIsVoiceOverRunning() && !SGSingOn() && !SGFlag(SGKeyLossless, NO);
}

void SGDJVoiceFollow(SPTPlayerState *state) {
    NSString *song = SGURIString(state.track.URI);
    BOOL on = sSong && state.isPlaying && [song isEqualToString:sSong];
    if (sSpeaking) {
        if (on) return;
        sSpeaking = NO;
        sSong = nil;
        SGPlayerSpeak(nil, 0);
    }
    if (!on || !sSamples) return;
    double length = sSamples.length / sizeof(float) / sRate, over = state.position + length;
    float gain = SGPlayerGainNow();   // between 0 and 1 in the sleep timer's fade
    BOOL fits = over <= kLatestEnd && (sSinging < 0 ? length < kLongestBlind : over <= sSinging) && !(gain > 0 && gain < 1) && wanted();
    SGLog(@"vitrine dj: the sentence %@ at %.1f s, singing from %.1f s", fits ? @"is said" : @"is left out", state.position, sSinging);
    if (fits) {
        sSpeaking = YES;
        SGPlayerSpeak(sSamples, sRate);
    } else {
        sSong = nil;
    }
    sSamples = nil;
}

void SGDJAnnounce(NSString *song, SGDJFacts facts, NSDictionary<NSString *, NSString *> *names) {
    if (!wanted()) return;
    sSong = song;
    sSamples = nil;
    sSinging = -1;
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
        if ([sSong isEqualToString:song]) sSinging = SGDJSingingStart(json);
        dispatch_group_leave(group);
    });
    dispatch_group_notify(group, dispatch_get_main_queue(), ^{
        if (![sSong isEqualToString:song] || !all[@"song"] || !all[@"artist"]) return;
        NSString *line = SGDJLine(facts, sLastLine, ^{ return arc4random_uniform(1u << 30) / (double)(1u << 30); });
        NSString *language = SGString(SGKeyLanguage) ?: SGLanguageOfSpotify() ?: @"en";
        render(SGDJPieces(SGL(line), all, language), 0, language, [NSMutableData data], 0, ^(NSData *samples, double rate) {
            if (![sSong isEqualToString:song] || !samples) return;
            SGLog(@"vitrine dj: a sentence of %.1f s was ready after %.1f s", samples.length / sizeof(float) / rate, CFAbsoluteTimeGetCurrent() - asked);
            sLastLine = line;
            sSamples = samples;
            sRate = rate;
            SGDJVoiceFollow(SGPlayerState());
        });
    });
}
