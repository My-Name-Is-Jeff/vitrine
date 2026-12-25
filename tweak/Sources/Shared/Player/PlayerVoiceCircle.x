// Moves the circle of Spotify's DJ screen with Vitrine DJ's voice.
//
// Spotify's core measures what plays and sends the loudness to the screen: spotify.analyzer_esperanto.proto.AnalyzerService,
// SubLoudness, a value of 0 to 255 for each 0.04 s. DJVisualizationMediator keeps the values under their playback id. While a
// narration plays, a timer of Spotify's takes the value at the place that the state tells: "visualization.position_as_of_timestamp"
// (ms) and "visualization.playback_speed" of the track's metadata, from the state's timestamp on. DJMNarrationEventSource starts
// and stops that timer.
//
// Both listen to the player itself, not to the platform that is told of the DJ (PlayerState.x), so they knew only of the song, which
// is silent under our voice. Here they are told of the DJ too. The mediator is given the clip's own loudness, all of it at the first
// word, under a playback id of the clip's own, and how much of the clip is said. Spotify's timer and drawing do the rest.
//
// Read in 9.2.10 (822DE92A-98B6-334D-9B6B-32553FAA105B): 0x103afc1d8 tells of a narration's start and end, 0x10080d538 starts the timer,
// 0x10080db88 is its work, 0x10080e6dc finds the value for a place, 0x103b151fc makes the mediator's state, 0x103b15aac divides by 255 and
// 0x103b14714 by the remote limit (0.33).
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "PlayerVoice.h"
#import "SpeedPitch.h"
#import "VoiceLevels.h"

NSNotificationName const SGPlayerVoiceDidBeginNotification = @"SGPlayerVoiceDidBegin";

@protocol SGStateListener <NSObject>
- (void)player:(id)player stateDidChange:(SPTPlayerState *)state fromState:(SPTPlayerState *)from;
@end

// A listener of Spotify's, what it was told last, and what it was given for that. Main queue, as all here.
typedef struct {
    __weak id<SGStateListener> listener;
    __weak id player;
    SPTPlayerState *told, *given;
} Told;
static Told sMediator, sSource;
static BOOL (^sLoudness)(NSData *response);   // what the mediator hears the loudness with
static uint32_t sNumber;                      // the voice that the circle has
static int sRestarts;                         // how often Spotify's timer was started again for it
static NSData *sLevels;
static BOOL sBegins;                          // the narration is told as one that begins now
static NSString *sPlayback;

NSData *SGPlayerVoiceLevels(void) { return SGPlayerVoice() && SGPlayerSaid() >= 0 ? sLevels : nil; }

// Notes that `listener` is given `given` for `state`, and returns what it was given before that.
static SPTPlayerState *give(Told *to, id listener, id player, SPTPlayerState *state, SPTPlayerState *from, SPTPlayerState *given) {
    SPTPlayerState *before = to->listener == listener && to->given != to->told ? to->given : from;
    to->listener = listener;
    to->player = player;
    to->told = state;
    to->given = given;
    return before;
}

static void retell(Told *to) {
    SPTPlayerState *told = to->told;
    if (told) [to->listener player:to->player stateDidChange:told fromState:told];
}

// The DJ's state with the clock of the clip in it.
static SPTPlayerState *moving(SPTPlayerState *state) {
    double said = SGPlayerSaid();
    SPTPlayerState *shown = SGPlayerVoiceShown(state);
    if (shown == state || !sLevels || said < 0) return state;
    id track = [(id<NSCopying>)shown.track copyWithZone:nil], moves = [(id<NSCopying>)shown copyWithZone:nil];
    NSMutableDictionary *metadata = [shown.track.metadata mutableCopy];
    metadata[@"visualization.position_as_of_timestamp"] = [NSString stringWithFormat:@"%.0f", said * 1000];
    metadata[@"visualization.playback_speed"] = @"1";
    [track setValue:metadata forKey:@"metadata"];
    [moves setValue:track forKey:@"track"];
    [moves setValue:sPlayback forKey:@"playbackId"];
    [moves setValue:NSDate.date forKey:@"timestamp"];
    return moves;
}

// The fields below are read as plain references. The Swift type records of these versions show that they are (visualizer: a
// protocol for classes only, djSpeakingAnimationDriver and visualizationView: classes, timer: NSTimer?, none weak). Another
// version could keep something else there, and reading that would crash, so none is read in it.
static BOOL fieldsKnown(void) {
    static BOOL known;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        known = [@[@"9.1.78", @"9.1.88", @"9.1.90", @"9.2.2", @"9.2.4", @"9.2.6", @"9.2.10"]
            containsObject:[NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @""];
    });
    return known;
}

static void *field(void *object, const char *name) {
    Ivar ivar = object && fieldsKnown() ? class_getInstanceVariable(object_getClass((__bridge id)object), name) : NULL;
    return ivar ? *(void **)((char *)object + ivar_getOffset(ivar)) : NULL;
}

static void *visualizer(void) { return field((__bridge void *)sMediator.listener, "visualizer"); }
static void *driver(void) { return field(visualizer(), "djSpeakingAnimationDriver"); }

// Off screen the timer rests for a good reason: the player is closed or covered, or the app is not in front.
static BOOL onScreen(void) {
    UIView *circle = (__bridge UIView *)field(visualizer(), "visualizationView");
    return circle.window && UIApplication.sharedApplication.applicationState == UIApplicationStateActive;
}

// For the log: who listens, and whether Spotify's timer draws.
static NSString *listeners(void) {
    return [NSString stringWithFormat:@"loudness %d, mediator %d told %d, narration %d told %d, driver %d timer %d, on screen %d, fields known %d", sLoudness != nil, sMediator.listener != nil,
            sMediator.given != sMediator.told, sSource.listener != nil, sSource.given != sSource.told, driver() != NULL, field(driver(), "timer") != NULL, onScreen(), fieldsKnown()];
}

void SGPlayerVoiceFollow(void) {
    NSData *samples;
    double rate;
    uint32_t number = SGPlayerSpoken(&samples, &rate);
    if (!SGPlayerVoice() || !number || SGPlayerSaid() < 0) return;
    // The DJ comes on as one song gives way to the next, and Spotify stops the timer once more while the new song's page settles.
    // The narration goes on, so it is told as one that begins, and the mediator tells the place again, which the stop cleared.
    if (number == sNumber && driver() && !field(driver(), "timer") && onScreen() && SGPlayerSaid() < sLevels.length * kSGVoiceLevelLength) {
        if (++sRestarts <= 3) SGLog(@"voice %u: Spotify stopped the circle at %.2f s, it is started again", number, SGPlayerSaid());
        sBegins = YES;
        retell(&sSource);
        sBegins = NO;
        retell(&sMediator);
        return;
    }
    if (number == sNumber) return;
    sNumber = number;
    sRestarts = 0;
    sLevels = SGVoiceLevels(samples, rate);
    sPlayback = [NSUUID.UUID.UUIDString stringByReplacingOccurrencesOfString:@"-" withString:@""].lowercaseString;
    if (sLoudness) sLoudness(SGVoiceLoudnessResponse(sLevels, sPlayback));
    retell(&sMediator);
    int loudest = 0;
    for (NSUInteger i = 0; i < sLevels.length; i++) loudest = MAX(loudest, ((const uint8_t *)sLevels.bytes)[i]);
    SGLog(@"voice %u: the circle gets %lu levels, at most %d, from %.2f s on; %@", number, (unsigned long)sLevels.length, loudest, SGPlayerSaid(), listeners());
    [NSNotificationCenter.defaultCenter postNotificationName:SGPlayerVoiceDidBeginNotification object:nil];
}

%hook SPTEsperantoCosmosTransport
- (id)callStream:(NSString *)service method:(NSString *)method payload:(NSData *)payload onResponse:(BOOL (^)(NSData *))next {
    if ([method isEqualToString:@"SubLoudness"] && [service isEqualToString:@"spotify.analyzer_esperanto.proto.AnalyzerService"]) {
        BOOL (^kept)(NSData *) = [next copy];
        dispatch_async(dispatch_get_main_queue(), ^{ sLoudness = kept; });
    }
    return %orig;
}
%end

%hook _TtC34Endless_DJVisualizationMediatorKit23DJVisualizationMediator
- (void)player:(id)player stateDidChange:(SPTPlayerState *)state fromState:(SPTPlayerState *)from {
    SPTPlayerState *given = moving(state);
    %orig(player, given, give(&sMediator, self, player, state, from, given));
}
%end

%hook _TtC19Endless_DJMusicImpl23DJMNarrationEventSource
- (void)player:(id)player stateDidChange:(SPTPlayerState *)state fromState:(SPTPlayerState *)from {
    SPTPlayerState *given = SGPlayerVoiceShown(state), *before = give(&sSource, self, player, state, from, given);
    %orig(player, given, sBegins ? state : before);
}
%end

%ctor {
    SGRequireClasses(@[@"SPTEsperantoCosmosTransport", @"_TtC34Endless_DJVisualizationMediatorKit23DJVisualizationMediator",
                       @"_TtC19Endless_DJMusicImpl23DJMNarrationEventSource"]);
    %init;
    [NSNotificationCenter.defaultCenter addObserverForName:SGPlayerVoiceDidChangeNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
        if (!SGPlayerVoice()) SGLog(@"voice %u: the DJ leaves the screen at %.2f s, the circle was started again %d times; %@", sNumber, SGPlayerSaid(), sRestarts, listeners());
        sLevels = nil;
        sNumber = 0;
        retell(&sSource);
        if (!SGPlayerVoice()) retell(&sMediator);
    }];
}
