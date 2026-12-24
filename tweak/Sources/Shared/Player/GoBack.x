// The rules of the notice. A play command that Spotify's screens send for one song of an album or playlist (a row, which
// has a song to skip to; Play and shuffle have none) ends what played. The notice offers the old place when
//  - the listener had settled into it: 30 s played since they last chose something, and the song was not about to end;
//  - it played on this iPhone, outside a Jam, and the app was in front;
//  - the song tapped is not one from a search, which was looked for.
// Nothing here runs for a position report but two pointer writes.
#import "Core/SGCore.h"
#import "Shared/AlbumQueue/AlbumQueue.h"
#import "PlayerState.h"
#import "SGAccount.h"
#import "SGAlbumPlaces.h"
#import "SGFollowing.h"

static const double kAnswer = 15;   // seconds for Spotify to play what was tapped, on a slow connection

@interface SGPlaceKeeper : NSObject <SGPlayerStateObserver>
@end

static SGPlaceKeeper *sKeeper;
static SPTPlayerState *sLast, *sBefore;   // the last two reports: the song a change cut off is in the first of them
static SGFollowing *sFollowing;
static SGPlace *sCutOff;                  // what a tap ends, until the player says so
static CFTimeInterval sTapped;
static SGPlace *sOffered;                 // what the notice goes back to
static NSString *sContinues;              // the album that goes on from its page
static BOOL sOurs;                        // the command under way is SGPlayPlace's
static __weak id sConnect;
static __weak UIViewController *sJam;

#pragma mark - what plays

static SGMoment *momentOf(SPTPlayerState *state) {
    if (!state) return nil;
    SGMoment *moment = [SGMoment new];
    moment.context = SGURIString(state.contextURI);
    moment.track = SGURIString(state.track.URI);
    moment.title = state.track.trackTitle;
    // Not -position: that runs Speed and pitch's clock, which a state already replaced would set back (SpeedPitch.x).
    double since = state.isPaused || !state.isPlaying ? 0 : -state.timestamp.timeIntervalSinceNow * state.playbackSpeed;
    moment.position = MIN(state.positionAsOfTimestamp + since, state.duration);
    moment.duration = state.duration;
    moment.playing = state.isPlaying && !state.isPaused;
    moment.shuffled = state.options.shufflingContext;
    moment.fromContext = [state.track.provider isEqualToString:@"context"];
    for (SPTPlayerTrack *next in state.future) {
        // The end of the album or playlist. What the core lists after it is its next round (SleepTimer.m).
        if ([SGURIString(next.URI) isEqualToString:@"spotify:delimiter"]) break;
        if (![next.provider isEqualToString:@"context"]) continue;
        moment.nextTrack = SGURIString(next.URI);
        moment.nextTitle = next.trackTitle;
        break;
    }
    return moment;
}

static BOOL playsElsewhere(void) {
    id connect = sConnect;
    return [connect respondsToSelector:@selector(isPlayingRemotely)] && ((BOOL (*)(id, SEL))objc_msgSend)(connect, @selector(isPlayingRemotely));
}

#pragma mark - albums left part way

static NSDictionary *places(void) { return [NSUserDefaults.standardUserDefaults dictionaryForKey:SGKeyAlbumPlaces]; }

static BOOL inJam(void) { return sJam.viewIfLoaded.window != nil; }

// On another device too: it is the same listener. Not in a Jam, where others choose.
static void keep(SGMoment *moment) {
    if (!sFollowing.inOrder || inJam()) return;
    NSDictionary *before = places(), *after = SGAlbumPlacesLeft(before, SGAccount(), moment, NSDate.date.timeIntervalSince1970);
    if (after == before || [after isEqualToDictionary:before]) return;
    SGPrefsWriteUnmemoized(^{ [NSUserDefaults.standardUserDefaults setObject:after forKey:SGKeyAlbumPlaces]; });
}

SGPlace *SGAlbumPlace(NSString *album) {
    if (!album || [SGURIString(SGPlayerState().contextURI) isEqualToString:album]) return nil;
    NSDictionary *kept = SGAlbumPlaceIn(places(), SGAccount(), album, NSDate.date.timeIntervalSince1970);
    return kept ? [SGPlace placeInContext:album track:kept[@"track"] title:kept[@"title"] seconds:[kept[@"seconds"] doubleValue]] : nil;
}

void SGContinueAlbum(SGPlace *place) {
    sContinues = place.context;
    sOurs = YES;
    if (!SGPlayPlace(place)) sContinues = nil;
    sOurs = NO;
}

NSString *SGPlaceLine(SGPlace *place) {
    return [NSString stringWithFormat:@"%@, %@", place.title, SGPlaceTime(place.seconds)];
}

NSString *SGPlaceSpoken(SGPlace *place) {
    NSDateComponentsFormatter *formatter = [NSDateComponentsFormatter new];
    formatter.unitsStyle = NSDateComponentsFormatterUnitsStyleFull;
    formatter.allowedUnits = NSCalendarUnitHour | NSCalendarUnitMinute | NSCalendarUnitSecond;
    return [NSString stringWithFormat:@"%@, %@", place.title, [formatter stringFromTimeInterval:floor(place.seconds)]];
}

#pragma mark - the notice

static NSString *offerTitle(SGPlace *place) {
    if ([place.track hasPrefix:@"spotify:episode:"]) return SGL(@"Go back to episode");
    if ([place.context hasPrefix:@"spotify:album:"]) return SGL(@"Go back to album");
    if ([place.context hasPrefix:@"spotify:playlist:"]) return SGL(@"Go back to playlist");
    return SGL(@"Go back to song");
}

static void offer(SGPlace *place) {
    sOffered = place;
    [SGAlbumQueueNotice showTitle:offerTitle(place) detail:SGPlaceLine(place) spoken:SGPlaceSpoken(place) symbol:@"arrow.uturn.backward" action:^{
        sOffered = nil;
        sOurs = YES;
        SGPlayPlace(place);
        sOurs = NO;
    }];
}

BOOL SGOffersGoBack(void) { return sOffered && [SGAlbumQueueNotice shows:offerTitle(sOffered)]; }

static void withdraw(void) {
    sCutOff = nil;
    if (SGOffersGoBack()) [SGAlbumQueueNotice hideTitled:offerTitle(sOffered)];
    sOffered = nil;
}

// Before the command is sent, while the old song still plays. Main thread.
static void tapped(NSString *context, BOOL oneSong) {
    sCutOff = nil;
    if (sOurs) return;
    sContinues = nil;
    BOOL up = SGOffersGoBack();
    // Play, or a song from a search: chosen, so there is nothing to go back from.
    if (up && !SGTapIsStray(context, oneSong)) withdraw();
    if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive || playsElsewhere() || inJam()) return;
    sTapped = CACurrentMediaTime();
    // A second wrong tap keeps the way back to what was listened to.
    SPTPlayerState *state = SGPlayerState();
    if (up) sCutOff = sOffered;
    else if (SGTapEnds(momentOf(state), [sFollowing settledAt:sTapped], context, oneSong)) sCutOff = [SGPlace placeIn:state];
}

#pragma mark - the player

@implementation SGPlaceKeeper

- (void)playerStateDidReport:(SPTPlayerState *)state {
    sBefore = sLast;
    sLast = state;
}

- (void)playerStateDidChange:(SPTPlayerState *)state {
    CFTimeInterval now = CACurrentMediaTime();
    SGMoment *before = momentOf(sBefore), *after = momentOf(state);
    BOOL moved = ![before.context isEqualToString:after.context];
    if (moved || (before.playing && !after.playing && [before.track isEqualToString:after.track])) keep(before);
    [sFollowing went:before to:after at:now];
    if (sContinues && [after.context isEqualToString:sContinues]) {
        sFollowing.inOrder = YES;
        sContinues = nil;
    }
    if (!moved && ![before.track isEqualToString:after.track]) keep(after);
    if (!moved) return;

    if ([after.track hasPrefix:@"spotify:ad:"] || [after.context hasPrefix:@"spotify:internal:"] || playsElsewhere()) {
        withdraw();
        return;
    }
    SGPlace *place = sCutOff;
    sCutOff = nil;
    if (place && now - sTapped < kAnswer && ![place.context isEqualToString:after.context]) offer(place);
    else if ([sOffered.context isEqualToString:after.context]) withdraw();
}

- (void)leavesFront {
    if (sLast) keep(momentOf(sLast));
}

- (void)accountChanged {
    withdraw();
    sLast = sBefore = nil;
    sContinues = nil;
    sFollowing = [SGFollowing new];
}

@end

%hook SPTEsperantoPlayer
- (id)executePlayCommand:(id)context options:(id)options loggingParams:(id)params origin:(id)origin {
    NSString *uri = SGURIString([context valueForKey:@"URI"]);
    BOOL oneSong = [options valueForKey:@"skipTo"] != nil;
    if (NSThread.isMainThread) tapped(uri, oneSong);
    else dispatch_async(dispatch_get_main_queue(), ^{ tapped(uri, oneSong); });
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

// The strip on the mini player that a Jam puts there.
%hook _TtC19Jam_AttachmentsImpl21HatRootViewController
- (void)viewDidLoad {
    %orig;
    sJam = (UIViewController *)self;
}
%end

%ctor {
    %init;
    SGRequireClasses(@[@"SPTEsperantoPlayer", @"_TtC22Connect_AggregatorImpl24ConnectAggregatorService", @"_TtC19Jam_AttachmentsImpl21HatRootViewController"]);
    sFollowing = [SGFollowing new];
    sKeeper = [SGPlaceKeeper new];
    SGAddPlayerStateObserver(sKeeper);
    [NSNotificationCenter.defaultCenter addObserver:sKeeper selector:@selector(accountChanged) name:SGAccountChanged object:nil];
    [NSNotificationCenter.defaultCenter addObserver:sKeeper selector:@selector(leavesFront) name:UIApplicationDidEnterBackgroundNotification object:nil];
}
