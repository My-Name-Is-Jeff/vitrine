// How a set reaches the player (measured on Spotify 9.1.90, simulator, 2026-12-22):
//  - The first set is a context of the mod's own, spotify:internal:vitrine-dj:<id>, with the songs in it. Under a playlist's
//    address the core asks the server for the songs instead, and a context made by +contextForURI: carries a url that
//    does the same, so only the uri is set. Its id is new at each start: under the address already playing, the core
//    starts the song that is on again and leaves out the new songs.
//  - Later sets are written into the queue as songs of the context. -updateWithContext: answers yes and adds nothing.
//    The core keeps them as it keeps hand-queued songs, in whatever is played next, so they are taken out there.
// Both of Spotify's messages (SGDJMessages.h) pass SPTEsperantoCosmosTransport, the core's one door for them.
#import "Core/SGCore.h"
#import "Core/SGLanguage.h"
#import "Headers/SPTPlayer.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "Shared/AlbumQueue/AlbumQueue.h"
#import "Shared/ListeningStats/ListeningStats.h"
#import "Shared/ListeningStats/SGPlayLog.h"
#import "Shared/LyricsTranslation/LyricsTranslation.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/SpotifyMetadata/SpotifyMetadata.h"
#import "SGDJMessages.h"
#import "SGDJSets.h"
#import "VitrineDJ.h"

static NSString *const kContext = @"spotify:internal:vitrine-dj:";
static NSString *const kDaylist = @"spotify:playlist:37i9dQZF1EP6YuccBxUcC1";
static NSString *const kSearch = @"spotify:search:";
static NSString *const kAIRequest = @"vitrine:request";
enum { kRecent = 300, kMostPlayed = 50, kGiveUpAfter = 3, kAISongs = 15 };

@interface SPTPlayerTrack (SGVitrineDJ)
+ (instancetype)trackWithURI:(NSURL *)uri andUID:(NSString *)uid;
@property (nonatomic, copy) NSString *provider;
@end
@interface SPTPlayerContextPage : NSObject
@property (nonatomic, copy) NSArray *tracks;
@end
@interface SPTPlayerContext : NSObject
@property (nonatomic, copy) NSURL *URI;
@property (nonatomic, copy) NSArray *pages;
@property (nonatomic, copy) NSDictionary *metadata;
@end
@interface SPTPlayerOptionOverrides : NSObject
@property (nonatomic, copy) NSNumber *repeatingContext, *repeatingTrack, *shufflingContext;
@end
@interface SPTPlayOptions : NSObject
@property (nonatomic, copy) SPTPlayerOptionOverrides *playerOptionsOverride;
@end
@interface SPTPlayerQueueImplementation : NSObject <NSCopying>
@property (nonatomic, copy) NSArray *nextTracks;
@end
@protocol SGVitrineDJPlayer <SPTPlayer>
- (id)playContext:(SPTPlayerContext *)context options:(SPTPlayOptions *)options;
- (void)getQueueWithCallback:(void (^)(SPTPlayerQueueImplementation *queue))callback;
- (id)setQueue:(SPTPlayerQueueImplementation *)queue;
@end
@interface SPTEsperantoLifetimeImpl : NSObject
- (instancetype)initWithCancelBlock:(void (^)(void))block;
@end

@interface SGVitrineDJ : NSObject <SGPlayerStateObserver>
@end

static SGVitrineDJ *sDJ;                              // set where the hooks are installed
static NSMutableArray<SGDJSource *> *sSources;        // nil until the first set
static NSMutableDictionary<NSString *, NSNumber *> *sLists;   // sections and searches still to be read for playlists, and their kinds
static SGDJSource *sRequest;                          // what the user asked for, first until it runs out
static NSUInteger sSet, sStart;                       // sets picked since launch, and starts asked for
static NSString *sLast;                               // the source of the last set
static NSMutableDictionary<NSString *, NSString *> *sFrom;   // a song's source
static SPTPlayerState *sPlaying;                      // the last state of a session of ours
static NSString *sContext;                            // what played at the last change, ours or not
static BOOL sAdding;

static double chance(void) { return arc4random_uniform(1u << 30) / (double)(1u << 30); }

static BOOL isOurs(SPTPlayerState *state) { return [SGURIString(state.contextURI) hasPrefix:kContext]; }

static NSDictionary *memory(void) { return [NSUserDefaults.standardUserDefaults dictionaryForKey:SGKeyVitrineDJMemory] ?: @{}; }

static void remember(NSArray *recent, NSDictionary *taste) {
    if (recent.count > kRecent) recent = [recent subarrayWithRange:NSMakeRange(recent.count - kRecent, kRecent)];
    SGPrefsWriteUnmemoized(^{ [NSUserDefaults.standardUserDefaults setObject:@{@"recent": recent ?: @[], @"taste": taste ?: @{}} forKey:SGKeyVitrineDJMemory]; });
}

static void notice(NSString *title) {
    [SGAlbumQueueNotice showIn:nil title:SGL(title) detail:nil symbol:@"exclamationmark.circle"];
}

#pragma mark - Sources

// The songs of the last 30 days in Listening stats, most played first.
static NSArray<NSString *> *mostPlayed(void) {
    int64_t since = (int64_t)NSDate.date.timeIntervalSince1970 - 30 * 86400;
    NSCountedSet<NSString *> *plays = [NSCountedSet set];
    for (SGPlay *play in SGListeningLog().plays) if (play.end >= since && [play.uri hasPrefix:@"spotify:track:"]) [plays addObject:play.uri];
    NSArray *uris = [plays.allObjects sortedArrayUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
        return [@([plays countForObject:b]) compare:@([plays countForObject:a])];
    }];
    return [uris subarrayWithRange:NSMakeRange(0, MIN(uris.count, kMostPlayed))];
}

static void addSource(NSString *uri, SGDJKind kind) {
    if (![[sSources valueForKey:@"uri"] containsObject:uri]) [sSources addObject:[SGDJSource source:uri kind:kind]];
}

// Before each set: a list that did not load is asked again.
static void findSources(void (^done)(void)) {
    if (!sSources) {
        sSources = [NSMutableArray array];
        addSource(kDaylist, SGDJKindNow);
        addSource(@"spotify:playlist:37i9dQZF1DXcBWIGoYBM5M", SGDJKindPopular);   // Today's Top Hits
        addSource(@"spotify:playlist:37i9dQZF1DXbYM3nMM0oPk", SGDJKindPopular);   // Mega Hit Mix
        NSArray *played = mostPlayed();
        if (played.count >= SGDJSetMinimum) {
            addSource(@"vitrine:most-played", SGDJKindFamiliar);
            sSources.lastObject.tracks = played;
        }
        // Made For You's sections are listed at /playlist/v2/genre/0JQ5DAt0tbjZptfcdMSKl3, without names, and "2026 in
        // Music"'s at /playlist/v2/genre/0JQ5DAqbMKFC7do0jUgBzi.
        sLists = [@{
            @"0JQ5DACFo5h0jxzOyHOsIe": @(SGDJKindFamiliar),   // On Repeat, Repeat Rewind, daylist, Spotify's DJ
            @"0JQ5DACFo5h0jxzOyHOsIf": @(SGDJKindNew),        // Discover Weekly, Release Radar
            @"0JQ5DACFo5h0jxzOyHOsIo": @(SGDJKindMix),        // Daily Mixes
            @"0JQ5DACFo5h0jxzOyHOsIc": @(SGDJKindMix),        // moods
            @"0JQ5DACFo5h0jxzOyHOsI9": @(SGDJKindMix),        // genres
            @"0JQ5IMCbQBLmgKhjXC6vSz": @(SGDJKindPopular),    // 2026 Most Streamed: Top Tracks and Top Artists of 2026
            // No page lists these, and their ids differ for each listener.
            [kSearch stringByAppendingString:@"Your Top Songs"]: @(SGDJKindFamiliar),   // one for each year
            [kSearch stringByAppendingString:@"Your All-Time Top Songs"]: @(SGDJKindFamiliar),
        } mutableCopy];
    }
    dispatch_group_t group = dispatch_group_create();
    [[sLists copy] enumerateKeysAndObjectsUsingBlock:^(NSString *list, NSNumber *kind, BOOL *stop) {
        dispatch_group_enter(group);
        void (^read)(NSArray<NSString *> *, BOOL) = ^(NSArray<NSString *> *playlists, BOOL answered) {
            if (answered) [sLists removeObjectForKey:list];
            for (NSString *uri in playlists) if (![uri isEqualToString:SGDJPlaylistURI]) addSource(uri, kind.integerValue);
            dispatch_group_leave(group);
        };
        if ([list hasPrefix:kSearch]) {
            SGSpotifyPlaylistSearch([list substringFromIndex:kSearch.length], ^(NSData *answer, NSInteger status) { read(SGDJOwnPlaylistsIn(answer), answer != nil); });
        } else {
            SGSpotifyJSON([@"playlist/v2/section/" stringByAppendingString:list], ^(id json, NSInteger status) { read(SGDJPlaylistsIn(json), json || status == 404); });
        }
    }];
    dispatch_group_notify(group, dispatch_get_main_queue(), ^{
        SGLog(@"vitrine dj: %lu sources, %lu lists did not load", (unsigned long)sSources.count, (unsigned long)sLists.count);
        done();
    });
}

static void nextSet(NSUInteger failures, void (^done)(NSArray<NSString *> *songs));

// A source as the log names it: without the words of a request.
static NSString *logged(SGDJSource *source) {
    return [source.uri hasPrefix:kSearch] || [source.uri isEqualToString:kAIRequest] ? @"a request" : source.uri;
}

// A set from `source`, or from the next one when it has too few songs left or did not load.
static void setFrom(SGDJSource *source, NSUInteger failures, void (^done)(NSArray<NSString *> *songs)) {
    if (!source.tracks) {
        SGSpotifyJSON([@"context-resolve/v1/" stringByAppendingString:source.uri], ^(id json, NSInteger status) {
            NSArray *tracks = SGDJTracksIn(json);
            if (tracks.count >= SGDJSetMinimum) {
                source.tracks = tracks;
                setFrom(source, failures, done);
                return;
            }
            SGLog(@"vitrine dj: nothing from %@", logged(source));
            if (source == sRequest) sRequest = nil;
            if (json || status == 404) [sSources removeObject:source];
            else source.missed = YES;   // it may load for a later set
            nextSet(failures + 1, done);
        });
        return;
    }
    NSDictionary *kept = memory();
    NSArray *recent = kept[@"recent"] ?: @[];
    NSArray *songs = SGDJPickSongs(source, [NSSet setWithArray:recent], ^{ return chance(); });
    if (!songs.count) {
        source.spent = YES;
        if (source == sRequest) sRequest = nil;
        nextSet(failures, done);
        return;
    }
    remember([recent arrayByAddingObjectsFromArray:songs], kept[@"taste"]);
    for (NSString *song in songs) sFrom[song] = source.uri;
    // A radio of one of the familiar songs, for a set of new ones.
    if (source.kind == SGDJKindFamiliar) {
        NSString *station = [@"spotify:station:track:" stringByAppendingString:[songs.firstObject substringFromIndex:@"spotify:track:".length]];
        addSource(station, SGDJKindNew);
    }
    sLast = source.uri;
    sSet++;
    SGLog(@"vitrine dj: set %lu, %lu songs from %@", (unsigned long)sSet, (unsigned long)songs.count, logged(source));
    done(songs);
}

static void nextSet(NSUInteger failures, void (^done)(NSArray<NSString *> *songs)) {
    if (failures >= kGiveUpAfter) { done(nil); return; }
    NSDictionary *kept = memory();
    SGDJSource *source = sRequest ?: SGDJNextSource(sSources, sSet, sLast, kept[@"taste"], ^{ return chance(); });
    if (!source && [[sSources valueForKey:@"spent"] containsObject:@YES]) {
        // Every song of every source was played lately: start over.
        remember(nil, kept[@"taste"]);
        for (SGDJSource *spent in sSources) spent.spent = NO;
        source = SGDJNextSource(sSources, sSet, sLast, kept[@"taste"], ^{ return chance(); });
    }
    if (source) setFrom(source, failures, done);
    else done(nil);
}

static void newSet(void (^done)(NSArray<NSString *> *songs)) {
    findSources(^{
        for (SGDJSource *source in sSources) source.missed = NO;
        nextSet(0, done);
    });
}

#pragma mark - Playing

// Songs of the session at `context`. Each uid starts with that address, by which dropLeftovers knows them, and is new
// each time: a session goes on after a relaunch, and the core tells songs apart by it.
static NSArray<SPTPlayerTrack *> *tracksFor(NSArray<NSString *> *songs, NSString *context) {
    NSMutableArray *tracks = [NSMutableArray array];
    for (NSString *song in songs) {
        SPTPlayerTrack *track = [NSClassFromString(@"SPTPlayerTrack") trackWithURI:[NSURL URLWithString:song] andUID:[NSString stringWithFormat:@"%@:%@", context, NSUUID.UUID.UUIDString]];
        if (track) [tracks addObject:track];
    }
    return tracks;
}

// What Spotify's search lists for `words`: its address, as context-resolve takes it.
static NSString *searchFor(NSString *words) {
    words = [[words componentsSeparatedByString:@" "] componentsJoinedByString:@"+"];
    return [kSearch stringByAppendingString:[words stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789+-._~"]]];
}

// The session of start number `start`, unless another one was asked for since.
static void play(NSUInteger start) {
    newSet(^(NSArray<NSString *> *songs) {
        if (start != sStart) return;
        id<SGVitrineDJPlayer> player = SGPlayer();
        if (!songs || !player) { notice(@"Vitrine DJ found no songs. Try again."); return; }
        NSString *address = [kContext stringByAppendingString:NSUUID.UUID.UUIDString];
        SPTPlayerContextPage *page = [NSClassFromString(@"SPTPlayerContextPage") new];
        page.tracks = tracksFor(songs, address);
        SPTPlayerContext *context = [NSClassFromString(@"SPTPlayerContext") new];
        context.URI = [NSURL URLWithString:address];
        context.pages = @[page];
        context.metadata = @{@"context_description": SGDJName};
        sPlaying = nil;   // the song a new set cuts off was not skipped
        // Repeat would play these five songs over and over, and no set would follow.
        SPTPlayerOptionOverrides *plain = [NSClassFromString(@"SPTPlayerOptionOverrides") new];
        plain.repeatingContext = plain.repeatingTrack = plain.shufflingContext = @NO;
        SPTPlayOptions *options = [NSClassFromString(@"SPTPlayOptions") new];
        options.playerOptionsOverride = plain;
        [player playContext:context options:options];
    });
}

// The AI provider that picks the songs for a request, nil for Spotify's search.
static NSString *requestAI(void) {
    NSString *stored = [NSUserDefaults.standardUserDefaults stringForKey:SGKeyVitrineDJRequests];
    return [SGAIListProviders() containsObject:stored] ? stored : nil;
}

// The AI names songs, and Spotify's search finds each: its first song for a title and artist (10 of 10 right, 2026-12-22).
static void askAI(NSString *provider, NSString *request, NSUInteger start) {
    NSString *prompt = [NSString stringWithFormat:@"You are a radio DJ. A listener asked for: \"%@\". Name %d songs that fit it best, "
        @"only real ones that are on Spotify. Stay with an artist, album or song the listener names "
        @"and what goes well with it; else use many artists. Never name a song twice. Write each as its title, a space and its main artist, with nothing else.",
        request, kAISongs];
    SGAIAskForList(provider, prompt, kAISongs, @"songs", ^(NSArray<NSString *> *names, NSString *problem) {
        if (start != sStart) return;
        // In the banner: a dialog would go away with the DJ's sheet, still closing when an answer is quick.
        if (!names) { notice(problem); return; }
        NSMutableDictionary<NSString *, NSString *> *found = [NSMutableDictionary dictionary];
        dispatch_group_t group = dispatch_group_create();
        for (NSString *name in names) {
            dispatch_group_enter(group);
            SGSpotifyJSON([@"context-resolve/v1/" stringByAppendingString:searchFor(name)], ^(id json, NSInteger status) {
                found[name] = SGDJTracksIn(json).firstObject;
                dispatch_group_leave(group);
            });
        }
        dispatch_group_notify(group, dispatch_get_main_queue(), ^{
            if (start != sStart) return;
            NSMutableOrderedSet<NSString *> *songs = [NSMutableOrderedSet orderedSet];
            for (NSString *name in names) if (found[name]) [songs addObject:found[name]];
            SGLog(@"vitrine dj: found %lu of the %lu songs an AI named", (unsigned long)songs.count, (unsigned long)names.count);
            if (songs.count < SGDJSetMinimum) { notice(@"Vitrine DJ found no songs. Try again."); return; }
            sRequest = [SGDJSource source:kAIRequest kind:SGDJKindNow];
            sRequest.tracks = songs.array;
            play(start);
        });
    });
}

void SGVitrineDJStart(NSString *request) {
    if (!sDJ) { notice(@"Restart Spotify to turn on Vitrine DJ."); return; }
    NSUInteger start = ++sStart;
    request = [request stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSString *provider = request.length ? requestAI() : nil;
    if (provider) {
        // An answer takes seconds, and what plays goes on until then.
        [SGAlbumQueueNotice showIn:nil title:[NSString stringWithFormat:SGL(@"%@ is picking songs"), SGAIProviderName(provider)] detail:nil symbol:@"sparkles"];
        askAI(provider, request, start);
        return;
    }
    // A search answers a request in words with songs, as Spotify's own search does.
    sRequest = request.length ? [SGDJSource source:searchFor(request) kind:SGDJKindNow] : nil;
    play(start);
}

// The queue and the address of the context that plays. Main queue.
static void queueNow(void (^use)(SPTPlayerQueueImplementation *queue, NSString *context)) {
    id<SGVitrineDJPlayer> player = SGPlayer();
    [player getQueueWithCallback:^(SPTPlayerQueueImplementation *queue) {
        dispatch_async(dispatch_get_main_queue(), ^{ use(queue, SGURIString(player.state.contextURI)); });
    }];
}

// Takes the songs of an earlier session out of the queue.
static void dropLeftovers(void) {
    queueNow(^(SPTPlayerQueueImplementation *queue, NSString *context) {
        NSMutableArray<SPTPlayerTrack *> *kept = [NSMutableArray array];
        for (SPTPlayerTrack *track in queue.nextTracks) {
            if (![track.UID hasPrefix:kContext] || (context && [track.UID hasPrefix:context])) [kept addObject:track];
        }
        if (kept.count == queue.nextTracks.count) return;
        SGLog(@"vitrine dj: took %lu songs of an earlier session out", (unsigned long)(queue.nextTracks.count - kept.count));
        SPTPlayerQueueImplementation *shorter = [queue copy];
        shorter.nextTracks = kept;
        [(id<SGVitrineDJPlayer>)SGPlayer() setQueue:shorter];
    });
}

static NSUInteger left(NSArray<SPTPlayerTrack *> *tracks) {
    NSUInteger count = 0;
    for (SPTPlayerTrack *track in tracks) if ([track.provider isEqualToString:@"context"]) count++;
    return count;
}

// The next set, once few songs are left. The state's future is only a first look: it holds two songs at most when the
// DJ queue switch is off (DJQueue.x), so the queue itself decides.
static void addSet(void) {
    sAdding = YES;
    queueNow(^(SPTPlayerQueueImplementation *before, NSString *context) {
        if (![context hasPrefix:kContext] || left(before.nextTracks) >= SGDJSetMinimum) { sAdding = NO; return; }
        newSet(^(NSArray<NSString *> *songs) {
            if (!songs) { sAdding = NO; return; }
            NSArray<SPTPlayerTrack *> *tracks = tracksFor(songs, context);
            for (SPTPlayerTrack *track in tracks) track.provider = @"context";
            queueNow(^(SPTPlayerQueueImplementation *queue, NSString *now) {   // again: it moved on while the songs loaded
                sAdding = NO;
                if (![now isEqualToString:context]) return;
                SPTPlayerQueueImplementation *longer = [queue copy];
                longer.nextTracks = [queue.nextTracks ?: @[] arrayByAddingObjectsFromArray:tracks];
                [(id<SGVitrineDJPlayer>)SGPlayer() setQueue:longer];
            });
        });
    });
}

static void learn(SPTPlayerState *left) {
    NSString *source = sFrom[SGURIString(left.track.URI) ?: @""];
    if (![source hasPrefix:@"spotify:playlist:"]) return;
    NSDictionary *kept = memory();
    NSMutableDictionary *taste = [NSMutableDictionary dictionaryWithDictionary:kept[@"taste"]];
    // Heard as Listening stats counts a play.
    taste[source] = @(SGDJTasteAfter([taste[source] doubleValue], !SGPlayCounts(left.position, left.duration)));
    remember(kept[@"recent"], taste);
}

@implementation SGVitrineDJ
- (void)playerStateDidChange:(SPTPlayerState *)state {
    NSString *context = SGURIString(state.contextURI);
    if (context && ![context isEqualToString:sContext]) {
        sContext = context;
        dropLeftovers();
    }
    SPTPlayerState *before = sPlaying;
    sPlaying = isOurs(state) ? state : nil;
    if (!sPlaying) return;
    if (before && ![SGURIString(before.track.URI) isEqualToString:SGURIString(state.track.URI)]) learn(before);
    if (!sAdding && state.isPlaying && left(state.future) < SGDJSetMinimum) addSet();
}
@end

#pragma mark - In Spotify's DJ's place

// Whether the session is a DJ's, by which Spotify's DJ screen shows itself. Spotify reads it from the context's metadata
// (lexicon_set_type, your_dj), which the core writes anew when it restores a session, so it cannot be set there.
%hook SPTPlayerState
- (BOOL)isEndless {
    return %orig || isOurs(self);
}
%end

// The DJ button fades out and takes no touches unless the song is the DJ's and the DJ has a set to go on to. Ours
// always has one.
%hook _TtC16Endless_AIDJImpl18AIDJPredicatesImpl
- (BOOL)isFromAIDJWithState:(SPTPlayerState *)state {
    return isOurs(state) || %orig;
}
%end

%hook _TtC16Endless_AIDJImpl17CompositeJumpable
- (void)findJumpWithCompletion:(void (^)(SPTPlayerState *state, BOOL found))completion {
    SPTPlayerState *state = SGPlayerState();
    if (completion && isOurs(state)) completion(state, YES);
    else %orig;
}
%end

%hook SPTEsperantoCosmosTransport
- (id)callSingle:(NSString *)service method:(NSString *)method payload:(NSData *)payload onResponse:(void (^)(NSData *))done {
    NSString *prompt;
    if (![method isEqualToString:@"Play"] || ![service isEqualToString:@"spotify.playlist_esperanto.proto.PlaylistPlayService"] ||
        !SGDJPlayRequest(payload, &prompt)) return %orig;
    dispatch_async(dispatch_get_main_queue(), ^{
        SGVitrineDJStart(prompt);
        if (done) done(SGDJPlayAnswer());
    });
    return [[NSClassFromString(@"SPTEsperantoLifetimeImpl") alloc] initWithCancelBlock:^{}];
}
- (id)callStream:(NSString *)service method:(NSString *)method payload:(NSData *)payload onResponse:(BOOL (^)(NSData *))next {
    if (![method isEqualToString:@"StreamAll"] || ![service isEqualToString:@"spotify.your_library_esperanto.proto.YourLibraryService"]) return %orig;
    SGDJLibraryPart part = SGDJLibraryPartOf(payload);
    if (part == SGDJLibraryOther) return %orig;
    // The lists whose first rows hold Spotify's own DJ, which got no row more. Asked and answered on any thread.
    static NSMutableSet<NSData *> *holding;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ holding = [NSMutableSet set]; });
    NSData *list = SGDJLibraryList(payload);
    if (part == SGDJLibraryLater) {
        @synchronized (holding) { if ([holding containsObject:list]) return %orig; }
        payload = SGDJLibraryShifted(payload);
    }
    BOOL (^withDJ)(NSData *) = ^BOOL(NSData *answer) {
        if (![answer isKindOfClass:NSData.class]) return next(answer);
        BOOL held = NO;
        NSData *changed = SGDJLibraryAnswer(answer, part, &held);
        if (part == SGDJLibraryFirst) @synchronized (holding) {
            if (held) [holding addObject:list];
            else [holding removeObject:list];
        }
        return next(changed ?: answer);
    };
    return %orig(service, method, payload, withDJ);
}
%end

SGModSection *SGVitrineDJSettingsSection(void) {
    SGModRow *start = SGActionRow(@"Start Vitrine DJ", @"Plays a set now", ^{ SGVitrineDJStart(nil); });
    NSArray<NSString *> *providers = SGAIListProviders();
    NSMutableArray<NSString *> *names = [NSMutableArray arrayWithObject:@"Spotify's search"];
    for (NSString *provider in providers) [names addObject:SGAIProviderName(provider)];
    SGModRow *requests = SGMenuRow(@"Song requests", names, ^NSString *{ return SGAIProviderName(requestAI()) ?: names[0]; }, ^(NSInteger index) {
        NSString *provider = index ? providers[(NSUInteger)index - 1] : nil;
        if (provider) [NSUserDefaults.standardUserDefaults setObject:provider forKey:SGKeyVitrineDJRequests];
        else [NSUserDefaults.standardUserDefaults removeObjectForKey:SGKeyVitrineDJRequests];
        NSString *problem = provider ? SGAIProviderProblem(provider) : nil;
        if (problem) SGShowNotice(nil, SGAIProviderName(provider), problem);
    });
    requests.subtitle = @"Who picks songs for what you ask the DJ";
    start.waitsOn = requests.waitsOn = SGKeyVitrineDJ;
    return SGNotedSection(SGDJName, @[
        SGNeedsRestart(SGOptionRow(SGDJName, @"A DJ made on your phone, in place of Spotify's", SGKeyVitrineDJ)), requests, start,
    ], @"Vitrine DJ plays sets of five songs in Spotify's DJ screen, without a voice. Sets take turns between songs you know, "
       @"new ones, your mixes and the charts, and favor the mixes you skip less. It has a row in Your Library, "
       @"and the DJ button in the player starts another set or takes a request. "
       @"Spotify's search matches titles and artists. An AI understands moods too: it gets the words of your request, on your own key from API keys.");
}

%ctor {
    if (!SGHidden(SGKeyVitrineDJ)) return;
    %init;
    SGRequireClasses(@[@"SPTPlayerState", @"_TtC16Endless_AIDJImpl18AIDJPredicatesImpl",
                       @"_TtC16Endless_AIDJImpl17CompositeJumpable", @"SPTEsperantoCosmosTransport", @"SPTEsperantoLifetimeImpl",
                       @"SPTPlayerContext", @"SPTPlayerContextPage", @"SPTPlayOptions", @"SPTPlayerOptionOverrides"]);
    sFrom = [NSMutableDictionary dictionary];
    sDJ = [SGVitrineDJ new];
    SGAddPlayerStateObserver(sDJ);
}
