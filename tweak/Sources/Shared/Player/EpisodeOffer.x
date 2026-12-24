// The offer after a sleep timer ended an episode, in the notice that also goes back after a stray tap. When the episode
// plays on with Spotify out of sight (headphones, the Lock Screen, a car), the offer waits ten minutes for it to come to
// the front. What decides about the step and the offer is EpisodeStep.m.
#import "Core/SGCore.h"
#import "Shared/AlbumQueue/AlbumQueue.h"
#import "EpisodeStep.h"
#import "SGPlace.h"

static const double kWaits = 600;

static __weak id sConnect;
static NSDictionary *sWaiting;
static CFAbsoluteTime sWaitsUntil;

BOOL SGPlaysElsewhere(void) {
    id connect = sConnect;
    return [connect respondsToSelector:@selector(isPlayingRemotely)] && ((BOOL (*)(id, SEL))objc_msgSend)(connect, @selector(isPlayingRemotely));
}

static NSString *timeOf(double seconds) {
    long s = seconds;
    return s >= 3600 ? [NSString stringWithFormat:@"%ld:%02ld:%02ld", s / 3600, s / 60 % 60, s % 60] : [NSString stringWithFormat:@"%ld:%02ld", s / 60, s % 60];
}

static void goTo(NSDictionary *place) {
    double seconds = [place[@"seconds"] doubleValue];
    if ([SGURIString(SGPlayerState().track.URI) isEqualToString:place[@"episode"]]) [(id<SPTPlayer>)SGPlayer() seekTo:seconds];
    else {
        SGPlace *to = [SGPlace placeInContext:place[@"context"] track:place[@"episode"] title:nil seconds:seconds];
        [to setValue:@(SGPlayerState().options.shufflingContext) forKey:@"shuffled"];   // as it is
        SGPlayPlace(to);
    }
}

static BOOL inFront(void) {
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes)
        if ([scene isKindOfClass:UIWindowScene.class] && scene.activationState == UISceneActivationStateForegroundActive) return YES;
    return NO;
}

void SGOfferTimerPlace(NSDictionary *place) {
    if (!inFront()) {
        sWaiting = place;
        sWaitsUntil = CFAbsoluteTimeGetCurrent() + kWaits;
        return;
    }
    NSString *title = [NSString stringWithFormat:SGL(@"Go back to %@"), timeOf([place[@"seconds"] doubleValue])];
    [SGAlbumQueueNotice showTitle:title detail:SGL(@"Where you set the timer") spoken:nil symbol:@"arrow.uturn.backward" action:^{ goTo(place); }];
}

%hook SPTEsperantoPlayer
- (id)seekTo:(double)position relative:(long long)relative options:(id)options creatorTimestampPositionMs:(double)creator {
    if (NSThread.isMainThread) SGEpisodeSeeked();
    else dispatch_async(dispatch_get_main_queue(), ^{ SGEpisodeSeeked(); });
    return %orig;
}
%end

%hook _TtC22Connect_AggregatorImpl24ConnectAggregatorService
- (id)provideConnectAggregatorLegacyAPI {
    id connect = %orig;
    sConnect = connect;
    return connect;
}
%end

%ctor {
    %init;
    SGRequireClasses(@[@"SPTEsperantoPlayer", @"_TtC22Connect_AggregatorImpl24ConnectAggregatorService"]);
    [NSNotificationCenter.defaultCenter addObserverForName:UISceneDidActivateNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
        if (!sWaiting || ![note.object isKindOfClass:UIWindowScene.class]) return;
        NSDictionary *place = sWaiting;
        sWaiting = nil;
        // Still an episode, and playing on: a song since then says the listener has moved on.
        SPTPlayerState *state = SGPlayerState();
        if (CFAbsoluteTimeGetCurrent() < sWaitsUntil && [SGURIString(state.track.URI) hasPrefix:@"spotify:episode:"]) SGOfferTimerPlace(place);
    }];
}
