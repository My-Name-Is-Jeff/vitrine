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
#import "Shared/LyricsSources/LyricsSources.h"
#import "Shared/LyricsTranslation/LyricsTranslation.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/SpotifyMetadata/SpotifyMetadata.h"
#import "SGDJMessages.h"
#import "SGDJRequest.h"
#import "SGDJSets.h"
#import "SGDJVoice.h"
#import "VitrineDJ.h"

static NSString *const kContext = @"spotify:internal:vitrine-dj:";
static NSString *const kDaylist = @"spotify:playlist:37i9dQZF1EP6YuccBxUcC1";
static NSString *const kSearch = @"spotify:search:";
static NSString *const kRequest = @"vitrine:request";
static NSString *const kQueue = @"queue";             // in the memory
static NSString *const kMost = @"vitrine:most-played";
enum { kRecent = 300, kMostPlayed = 50, kGiveUpAfter = 3, kAISongs = 15, kCrossfade = 15, kTrackArtist = 4, kArtistName = 2 };

@interface SGDJReading : NSObject   // SGDJReading.swift
+ (void)of:(NSString *)request done:(void (^)(SGDJReading *reading))done;
@property (nonatomic, copy) NSArray<NSString *> *names, *avoid, *searches;
@end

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
@property (nonatomic, readonly) SPTPlayerTrack *track;
@property (nonatomic, copy) NSArray *nextTracks;
@end
@interface SPTask : NSObject
- (id)addErrorCallback:(void (^)(NSError *error))callback;
- (id)addFinallyCallback:(void (^)(void))callback;
@end
@protocol SGVitrineDJPlayer <SPTPlayer>
- (id)playContext:(SPTPlayerContext *)context options:(SPTPlayOptions *)options;
- (void)getQueueWithCallback:(void (^)(SPTPlayerQueueImplementation *queue))callback;
- (SPTask *)setQueue:(SPTPlayerQueueImplementation *)queue;
- (SPTask *)addToQueue:(SPTPlayerTrack *)track;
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
static NSNumber *sKind;                               // or one of the DJ's own kinds
static NSString *sAsked;                              // the words of that request, for "more upbeat" after it
static NSString *sSaid;                               // what the listener typed
static NSMutableSet<NSString *> *sTried;              // what it was played from, left out when the listener skips on
static void (^sNext)(void);                           // plays the next thing that fits it; nil when there is none
static NSUInteger sSkips, sMisses;                    // songs skipped in a row, and matches given up for that
static NSString *sWithout;                            // the artist the user does not want, until they ask for music again
static NSUInteger sSet, sStart;                       // sets picked since launch, and starts asked for
static NSString *sHeard;                              // the last song of an ordinary set that played to its end, this session
static SGDJSource *sRadio;                            // the radio made from it or from another familiar song
static NSString *sLast;                               // the source of the last set
static NSMutableDictionary<NSString *, NSString *> *sFrom;   // a song's source
static SPTPlayerState *sPlaying;                      // the last state of a session of ours
static const NSUInteger kTries = 5;                   // at a refused write, or a session not filled in yet
static NSString *sContext;                            // what played at the last change, ours or not
static BOOL sAdding;
static BOOL sFilled;                                  // the core has the session's songs in the queue
static BOOL sWriting;                                 // a write is under way, and a read can still give the queue before it
static BOOL sRestored;                                // the queue was looked at once since the launch
static NSSet<NSString *> *sWaiting;                   // what the listener had queued when the DJ started, by uid

static double chance(void) { return arc4random_uniform(1u << 30) / (double)(1u << 30); }

static BOOL isOurs(SPTPlayerState *state) { return [SGURIString(state.contextURI) hasPrefix:kContext]; }

static NSDictionary *memory(void) { return [NSUserDefaults.standardUserDefaults dictionaryForKey:SGKeyVitrineDJMemory] ?: @{}; }

static void store(NSString *key, id value) {
    NSMutableDictionary *kept = [memory() mutableCopy];
    kept[key] = value;
    SGPrefsWriteUnmemoized(^{ [NSUserDefaults.standardUserDefaults setObject:kept forKey:SGKeyVitrineDJMemory]; });
}
static void remember(NSArray *recent) {
    store(@"recent", recent.count > kRecent ? [recent subarrayWithRange:NSMakeRange(recent.count - kRecent, kRecent)] : recent);
}

static void notice(NSString *title) {
    [SGAlbumQueueNotice showIn:nil title:SGL(title) detail:nil symbol:@"exclamationmark.circle"];
}

static NSString *filled(NSString *format, NSString *name) { return [SGL(format) stringByReplacingOccurrencesOfString:@"%@" withString:name]; }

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

// The mixes of one section, which count as one together: a section of 50 would leave the six Daily Mixes no turn.
static void addMixes(NSArray<NSString *> *playlists) {
    for (NSString *uri in playlists) {
        SGDJSource *mix = [SGDJSource source:uri kind:SGDJKindMix];
        mix.share = 1.0 / playlists.count;
        if (![[sSources valueForKey:@"uri"] containsObject:uri]) [sSources addObject:mix];
    }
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
            addSource(kMost, SGDJKindFamiliar);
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
            @"0JQ5DACFo5h0jxzOyHOsIa": @(SGDJKindMix),        // artists
            @"0JQ5DACFo5h0jxzOyHOsIb": @(SGDJKindMix),        // decades
            @"0JQ5DATaxswzruE2nWp3Lr": @(SGDJKindMix),        // 50 more moods and activities: Cooking Mix, Road Trip Mix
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
            if (kind.integerValue == SGDJKindMix) addMixes(playlists);
            else for (NSString *uri in playlists) if (![uri isEqualToString:SGDJPlaylistURI]) addSource(uri, kind.integerValue);
            dispatch_group_leave(group);
        };
        if ([list hasPrefix:kSearch]) {
            SGSpotifySearch(@"playlist", [list substringFromIndex:kSearch.length], ^(NSData *answer) { read(SGDJOwnPlaylistsIn(answer), answer != nil); });
        } else {
            SGSpotifyJSON([@"playlist/v2/section/" stringByAppendingString:list], ^(id json, NSInteger status) { read(SGDJPlaylistsIn(json), json || status == 404); });
        }
    }];
    dispatch_group_notify(group, dispatch_get_main_queue(), ^{
        SGLog(@"vitrine dj: %lu sources, %lu lists did not load", (unsigned long)sSources.count, (unsigned long)sLists.count);
        done();
    });
}

typedef void (^SetDone)(NSArray<NSString *> *songs, SGDJSource *source);   // nil for no songs
static void nextSet(NSUInteger failures, SetDone done);

// A source as the log names it: without the words of a request.
static NSString *logged(SGDJSource *source) {
    return [source.uri isEqualToString:kRequest] ? @"a request" : source.uri;
}

// `songs` but those of the artist the user does not want; nil when their artists could not be read.
static void withoutArtist(NSArray<NSString *> *songs, void (^done)(NSArray<NSString *> *songs)) {
    NSString *name = SGLyricsFoldedText(sWithout);
    if (!name.length) { done(songs); return; }
    SGSpotifyMetadata(SGMetadataRequest(songs, @[@(SGMetadataTrack)]), ^(NSData *data, NSInteger status, NSError *error) {
        NSMutableSet<NSString *> *wanted = [NSMutableSet set];
        SGMetadataEach(data, ^(NSString *uri, uint64_t kind, NSArray<SGPBField *> *track) {
            for (SGPBField *field in track) {
                if (field.number == kTrackArtist && [SGLyricsFoldedText(SGPBText(SGPBFirst(SGPBParse(field.payload), kArtistName))) isEqualToString:name]) return;
            }
            [wanted addObject:uri];
        });
        NSArray *kept = wanted.count || status == 200 ? [songs filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"SELF IN %@", wanted]] : nil;
        dispatch_async(dispatch_get_main_queue(), ^{ done(kept); });
    });
}

// A set from `source`, or from the next one when it has too few songs left or did not load.
static void setFrom(SGDJSource *source, NSUInteger failures, SetDone done) {
    if (!source.tracks) {
        SGSpotifyJSON([@"context-resolve/v1/" stringByAppendingString:source.uri], ^(id json, NSInteger status) {
            NSArray *tracks = SGDJTracksIn(json);
            if (tracks.count >= SGDJSetMinimum) {
                source.tracks = tracks;
                source.name = SGDJNameIn(json);
                setFrom(source, failures, done);
                return;
            }
            SGLog(@"vitrine dj: nothing from %@", logged(source));
            if (json || status == 404) [sSources removeObject:source];
            else source.missed = YES;   // it may load for a later set
            nextSet(failures + 1, done);
        });
        return;
    }
    NSDictionary *kept = memory();
    NSArray *recent = kept[@"recent"] ?: @[];
    // What was asked for plays from its top: the first songs of a playlist fit the words better than any five of it.
    NSArray *songs = SGDJPickSongs(source, [NSSet setWithArray:recent], ^{ return source == sRequest ? 0 : chance(); });
    if (!songs.count) {
        source.spent = YES;
        if (source == sRequest) sRequest = nil;
        nextSet(failures, done);
        return;
    }
    remember([recent arrayByAddingObjectsFromArray:songs]);
    // What was asked for says nothing about what the listener likes at other times, so it is not scored (learn).
    BOOL asked = source == sRequest || sKind;
    for (NSString *song in songs) sFrom[song] = asked ? kRequest : source.uri;
    // One radio at a time, or they would crowd out Discover Weekly and Release Radar.
    SGDJSource *radio = source.kind == SGDJKindFamiliar && !asked ? SGDJRadio(source, [NSSet setWithArray:memory()[@"recent"]], sHeard, ^{ return chance(); }) : nil;
    if (radio) {
        if (sRadio) [sSources removeObject:sRadio];
        [sSources addObject:sRadio = radio];
    }
    sLast = source.uri;
    sSet++;
    withoutArtist(songs, ^(NSArray<NSString *> *kept) {
        SGLog(@"vitrine dj: set %lu, %lu songs from %@", (unsigned long)sSet, (unsigned long)kept.count, logged(source));
        if (kept.count >= SGDJSetMinimum || (kept.count && kept.count == songs.count)) done(kept, source);
        else nextSet(failures + 1, done);
    });
}

static void nextSet(NSUInteger failures, SetDone done) {
    if (failures >= kGiveUpAfter) { done(nil, nil); return; }
    NSDictionary *kept = memory();
    SGDJSource *source = sRequest;
    if (!source && sKind) {
        source = SGDJNextSource([sSources filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"kind == %@", sKind]], sSet, sLast, kept[@"taste"], ^{ return chance(); });
        if (!source) sKind = nil;
    }
    if (!source) source = SGDJNextSource(sSources, sSet, sLast, kept[@"taste"], ^{ return chance(); });
    if (!source && [[sSources valueForKey:@"spent"] containsObject:@YES]) {
        // Every song of every source was played lately: start over.
        remember(@[]);
        for (SGDJSource *spent in sSources) spent.spent = NO;
        source = SGDJNextSource(sSources, sSet, sLast, kept[@"taste"], ^{ return chance(); });
    }
    if (source) setFrom(source, failures, done);
    else done(nil, nil);
}

static void newSet(SetDone done) {
    findSources(^{
        for (SGDJSource *source in sSources) source.missed = NO;
        nextSet(0, done);
    });
}

#pragma mark - Playing

// Songs of the session at `context`. Each uid starts with that address, by which sortQueue knows them, and is new
// each time: a session goes on after a relaunch, and the core tells songs apart by it.
static NSArray<SPTPlayerTrack *> *tracksFor(NSArray<NSString *> *songs, NSString *context) {
    NSMutableArray *tracks = [NSMutableArray array];
    for (NSString *song in songs) {
        SPTPlayerTrack *track = [NSClassFromString(@"SPTPlayerTrack") trackWithURI:[NSURL URLWithString:song] andUID:[NSString stringWithFormat:@"%@:%@", context, NSUUID.UUID.UUIDString]];
        if (track) [tracks addObject:track];
    }
    return tracks;
}

// The sentence for a set, of what is known to be true of it.
static void announce(NSArray<NSString *> *songs, SGDJSource *source) {
    BOOL request = source == sRequest, playlist = [source.uri hasPrefix:@"spotify:playlist:"];
    SGDJFacts facts = request && source.name ? SGDJFactAsked : 0;
    if (!request && source.kind == SGDJKindFamiliar) facts |= SGDJFactKnown;
    if ([source.uri isEqualToString:kMost]) facts |= SGDJFactMostPlayed;
    if (playlist && source.kind == SGDJKindNew) facts |= SGDJFactNew;   // a radio plays known songs too
    if (playlist && source.kind == SGDJKindPopular) facts |= SGDJFactPopular;
    if (playlist && source.name) facts |= SGDJFactListed;
    SGDJAnnounce(songs[0], facts, source.name ? @{request ? @"request" : @"playlist": source.name} : @{});
}

// The uids of the song that plays and those before it.
static NSSet<NSString *> *played(void) {
    SPTPlayerState *state = SGPlayerState();
    NSMutableSet *uids = [NSMutableSet setWithArray:[state.reverse valueForKey:@"UID"] ?: @[]];
    if (state.track.UID) [uids addObject:state.track.UID];
    return uids;
}

// The queue and the address of the context that plays. Main queue. The queue is nil when the core has none yet, right after
// the launch, or still the one of an earlier song.
static void queueNow(void (^use)(SPTPlayerQueueImplementation *queue, NSString *context)) {
    id<SGVitrineDJPlayer> player = SGPlayer();
    [player getQueueWithCallback:^(SPTPlayerQueueImplementation *queue) {
        dispatch_async(dispatch_get_main_queue(), ^{
            NSString *uid = player.state.track.UID;
            use(uid && [queue.track.UID isEqualToString:uid] ? queue : nil, SGURIString(player.state.contextURI));
        });
    }];
}

// The session of start number `start`, unless another one was asked for since. `title` and `detail` say what was
// understood of a request.
static void play(NSUInteger start, NSString *title, NSString *detail) {
    newSet(^(NSArray<NSString *> *songs, SGDJSource *source) {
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
        sSkips = 0;
        announce(songs, source);
        // Not when nothing of the kind asked for was left, and the set is another kind's.
        if (title && (sRequest || sKind || sWithout)) [SGAlbumQueueNotice showIn:nil title:title detail:detail symbol:@"sparkles"];
        queueNow(^(SPTPlayerQueueImplementation *queue, NSString *playing) {
            if (start != sStart) return;
            sWaiting = queue ? SGDJWaiting(queue.nextTracks, kContext) : nil;
            // What waits behind an earlier session goes with it (SGDJDropped), so the new one brings it along.
            if (queue && [playing hasPrefix:kContext]) {
                NSPredicate *dropped = [NSPredicate predicateWithFormat:@"provider == 'context' AND UID IN %@", sWaiting];
                page.tracks = [page.tracks arrayByAddingObjectsFromArray:[queue.nextTracks filteredArrayUsingPredicate:dropped]];
            }
            [player playContext:context options:options];
        });
    });
}

// The AI provider that picks the songs for a request, nil unless the listener chose one.
static NSString *requestAI(void) {
    NSString *stored = [NSUserDefaults.standardUserDefaults stringForKey:SGKeyVitrineDJRequests];
    return [SGAIListProviders() containsObject:stored] ? stored : nil;
}

#pragma mark - Requests

// Songs for a request that were found, from now on. `asked` is the request as the DJ says it, nil when it says nothing of it.
static void playRequest(NSUInteger start, NSArray<NSString *> *songs, SGDJChoice *choice, NSString *asked, NSString *title, NSString *detail) {
    sRequest = [SGDJSource source:kRequest kind:SGDJKindNow];
    sRequest.tracks = songs;
    sRequest.name = asked;
    sRequest.first = choice.first;
    sRequest.ordered = choice.heard == SGDJHeardAlbum;
    sKind = nil;
    play(start, title, detail);
}

// The AI names songs, and Spotify's search finds each. `name` is the request for the banner.
static void askAI(NSString *provider, NSString *request, NSString *name, NSUInteger start) {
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
            SGSpotifySearch(@"track", name, ^(NSData *answer) {
                found[name] = SGDJSongNamed(name, SGDJFoundIn(answer)).uri;
                dispatch_group_leave(group);
            });
        }
        dispatch_group_notify(group, dispatch_get_main_queue(), ^{
            if (start != sStart) return;
            NSMutableOrderedSet<NSString *> *songs = [NSMutableOrderedSet orderedSet];
            for (NSString *name in names) if (found[name]) [songs addObject:found[name]];
            SGLog(@"vitrine dj: found %lu of the %lu songs an AI named", (unsigned long)songs.count, (unsigned long)names.count);
            if (songs.count < SGDJSetMinimum) { notice(@"Vitrine DJ found no songs. Try again."); return; }
            playRequest(start, songs.array, nil, name, filled(@"Playing %@", name), filled(@"Picked by %@", SGAIProviderName(provider)));
        });
    });
}

static void nothingElse(NSString *said) {
    sNext = nil;
    [SGAlbumQueueNotice showIn:nil title:filled(@"Nothing else fits “%@”", said) detail:SGL(@"Ask for it in other words.") symbol:@"exclamationmark.circle"];
}

// Plays what `said` was understood as. A request for songs that Spotify does not list says so, and what plays goes on.
static void playChoice(SGDJChoice *choice, NSString *said, NSUInteger start) {
    NSMutableDictionary<NSString *, NSArray *> *loaded = [NSMutableDictionary dictionary];
    dispatch_group_t group = dispatch_group_create();
    for (NSString *source in choice.sources) {
        dispatch_group_enter(group);
        SGSpotifyJSON([@"context-resolve/v1/" stringByAppendingString:source], ^(id json, NSInteger status) {
            loaded[source] = SGDJTracksIn(json);
            dispatch_group_leave(group);
        });
    }
    dispatch_group_notify(group, dispatch_get_main_queue(), ^{
        if (start != sStart) return;
        NSMutableArray<NSArray<NSString *> *> *lists = [NSMutableArray array];
        for (NSString *source in choice.sources) [lists addObject:loaded[source] ?: @[]];
        NSArray<NSString *> *songs = SGDJTurns(lists);
        SGLog(@"vitrine dj: a request heard as %ld, %lu songs", (long)choice.heard, (unsigned long)songs.count);
        if (!songs.count) {
            if (sTried.count) nothingElse(said);
            else [SGAlbumQueueNotice showIn:nil title:filled(@"Nothing found for “%@”", said) detail:SGL(@"Try an artist, a song, a mood or a genre.") symbol:@"exclamationmark.circle"];
            return;
        }
        [sTried addObjectsFromArray:choice.sources];
        if (choice.first) [sTried addObject:choice.first];
        NSMutableArray *details = [NSMutableArray array];
        NSMutableArray *names = [NSMutableArray array];
        for (NSString *source in choice.sources) if (choice.lists[source]) [names addObject:choice.lists[source]];
        if (names.count) [details addObject:[names componentsJoinedByString:@", "]];
        if (sWithout) [details insertObject:filled(@"Without %@", sWithout) atIndex:0];
        // "You asked for Hello, so let's start with Hello" says it twice.
        NSString *asked = choice.heard == SGDJHeardSong || choice.heard == SGDJHeardLike ? nil : choice.name;
        playRequest(start, songs, choice, asked, filled(choice.heard == SGDJHeardLike ? @"Playing songs like %@" : @"Playing %@", choice.name),
                    details.count ? [details componentsJoinedByString:@" · "] : nil);
    });
}

// What Spotify's search has for `request`, nil when it could not be asked.
static void hear(SGDJRequest *request, void (^done)(SGDJHearing *hearing)) {
    SGDJHearing *hearing = [SGDJHearing new];
    hearing.request = request;
    dispatch_group_t group = dispatch_group_create();
    dispatch_group_enter(group);
    SGSpotifySearch(request.artist ? @"artist" : @"artist,track,album,playlist", request.words, ^(NSData *answer) {
        hearing.found = answer ? SGDJFoundIn(answer) : nil;
        dispatch_group_leave(group);
    });
    if (!request.artist) {
        dispatch_group_enter(group);
        SGSpotifySearch(@"playlist", SGDJMixWords(request.words), ^(NSData *answer) { hearing.mixes = SGDJFoundIn(answer); dispatch_group_leave(group); });
    }
    dispatch_group_notify(group, dispatch_get_main_queue(), ^{ done(hearing.found ? hearing : nil); });
}

// Looks up what Apple's model read in the request.
static void look(SGDJReading *reading, SGDJHearing *hearing, NSString *said, NSUInteger start, void (^done)(void)) {
    hearing.names = reading.names;
    NSMutableDictionary<NSString *, SGDJHearing *> *heard = [NSMutableDictionary dictionary];
    dispatch_group_t group = dispatch_group_create();
    for (NSString *search in reading.searches) {
        SGDJRequest *other = [SGDJRequest new];
        other.words = search;
        dispatch_group_enter(group);
        hear(other, ^(SGDJHearing *one) { heard[search] = one; dispatch_group_leave(group); });
    }
    // Left out in another language than English, which SGDJRead does not know: "reggaeton sin Bad Bunny".
    NSString *without = hearing.request.without ? nil : SGDJNameSaid(reading.avoid, said), *named = SGDJNameSaid(reading.names, said);
    if (without) {
        dispatch_group_enter(group);
        SGSpotifySearch(@"artist", without, ^(NSData *answer) {
            if (start == sStart) sWithout = SGDJArtistNamed(without, SGDJFoundIn(answer)).name;
            dispatch_group_leave(group);
        });
    }
    if (named) {
        dispatch_group_enter(group);
        SGSpotifySearch(@"artist", named, ^(NSData *answer) { hearing.artist = SGDJArtistNamed(named, SGDJFoundIn(answer)); dispatch_group_leave(group); });
    }
    dispatch_group_notify(group, dispatch_get_main_queue(), ^{
        NSMutableArray *searched = [NSMutableArray array];
        for (NSString *search in reading.searches) if (heard[search]) [searched addObject:heard[search]];
        hearing.searched = searched;
        done();
    });
}

// Plays what fits the request best, while Apple's model reads it. Its reading counts when the words themselves name
// nothing that Spotify has: it is slower, and no better at what they do name.
static void answer(SGDJRequest *request, NSString *said, NSUInteger start) {
    sNext = ^{ answer(request, said, start); };
    __block SGDJReading *reading;
    __block SGDJHearing *open;
    dispatch_group_t group = dispatch_group_create();
    dispatch_group_enter(group);
    [SGDJReading of:said done:^(SGDJReading *read) { reading = read; dispatch_group_leave(group); }];
    dispatch_group_enter(group);
    hear(request, ^(SGDJHearing *hearing) {
        SGDJChoice *best = hearing ? SGDJBest(hearing, sTried) : nil;
        if (start != sStart) {}
        else if (!hearing) notice(@"Vitrine DJ found no songs. Try again.");
        else if (best && !best.loose) playChoice(best, said, start);
        else open = hearing;
        dispatch_group_leave(group);
    });
    dispatch_group_notify(group, dispatch_get_main_queue(), ^{
        if (start == sStart && open) look(reading, open, said, start, ^{ if (start == sStart) playChoice(SGDJBest(open, sTried), said, start); });
    });
}

static void start(SGDJRequest *request, NSString *said, NSUInteger number) {
    if (request.playing) {
        SPTPlayerTrack *track = SGPlayerState().track;
        NSString *uri = SGURIString(track.URI);
        SGDJChoice *like = [SGDJChoice new];
        like.heard = SGDJHeardLike;
        like.name = track.trackTitle ?: @"";
        like.sources = [uri hasPrefix:@"spotify:track:"] ? @[[@"spotify:station:track:" stringByAppendingString:[uri substringFromIndex:@"spotify:track:".length]]] : @[];
        playChoice(like, said, number);
        return;
    }
    if (request.kind) {
        sKind = request.kind;
        sRequest = nil;
        NSString *title = request.kind.integerValue == SGDJKindNew ? @"Playing something new" : request.kind.integerValue == SGDJKindFamiliar ? @"Playing songs you know" : @"Playing what is popular";
        sNext = ^{ play(number, nil, nil); };   // from another source of the kind
        play(number, SGL(title), nil);
        return;
    }
    NSString *before = request.change ? sAsked : nil;
    sAsked = request.words;
    if (!before) { answer(request, said, number); return; }
    // With what was asked before, when something fits both: "jazz", then "more upbeat".
    SGDJRequest *both = [SGDJRequest new];
    both.words = [NSString stringWithFormat:@"%@ %@", before, request.words];
    NSString *together = [NSString stringWithFormat:@"%@, %@", before, said];
    hear(both, ^(SGDJHearing *hearing) {
        if (number != sStart) return;
        SGDJChoice *choice = hearing ? SGDJBest(hearing, sTried) : nil;
        if (choice && !choice.loose) {
            sAsked = both.words;
            sNext = ^{ answer(both, together, number); };
            playChoice(choice, both.words, number);
        } else {
            answer(request, together, number);
        }
    });
}

void SGVitrineDJStart(NSString *said) {
    if (!sDJ) { notice(@"Restart Spotify to turn on Vitrine DJ."); return; }
    NSUInteger number = ++sStart;
    sTried = [NSMutableSet set];
    sNext = nil;
    sMisses = 0;
    said = [said stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    sSaid = said;
    SGDJRequest *request = SGDJRead(said ?: @"");
    if (!request.words && !request.title && !request.playing && !request.kind) {
        sRequest = nil;
        sKind = nil;
        sAsked = nil;
        play(number, nil, nil);
        return;
    }
    NSString *provider = request.words ? requestAI() : nil;
    if (provider) {
        if (request.change && sAsked) said = [NSString stringWithFormat:@"%@, %@", sAsked, said];
        sAsked = said;
        sWithout = nil;   // the AI reads that in the words
        // An answer takes seconds, and what plays goes on until then.
        [SGAlbumQueueNotice showIn:nil title:[NSString stringWithFormat:SGL(@"%@ is picking songs"), SGAIProviderName(provider)] detail:nil symbol:@"sparkles"];
        askAI(provider, said, request.words, number);
        return;
    }
    if (!request.change) sWithout = nil;
    void (^go)(void) = ^{
        if (!request.without) { start(request, said, number); return; }
        SGSpotifySearch(@"artist", request.without, ^(NSData *answer) {
            if (number != sStart) return;
            sWithout = SGDJArtistNamed(request.without, SGDJFoundIn(answer)).name;
            if (!sWithout) [SGAlbumQueueNotice showIn:nil title:filled(@"No artist called “%@”", request.without) detail:SGL(@"The DJ can leave out artists only.") symbol:@"exclamationmark.circle"];
            else if (request.words) start(request, said, number);
            else play(number, filled(@"Without %@", sWithout), nil);   // goes on with what was asked before
        });
    };
    if (!request.title) { go(); return; }
    SGSpotifySearch(@"artist,track,album,playlist", request.title, ^(NSData *answer) {
        if (number != sStart) return;
        SGDJChoice *titled = SGDJTitled(request.title, SGDJFoundIn(answer));
        sNext = go;
        if (titled) playChoice(titled, said, number);
        else go();
    });
}

// The listener's songs that wait behind the DJ's, by address and uid. Stored, as Spotify may be closed, or another device be
// playing, when the session ends.
static void keepQueue(NSArray<SPTPlayerTrack *> *next) {
    NSMutableArray *songs = [NSMutableArray array];
    for (SPTPlayerTrack *track in next) {
        NSString *uri = SGURIString(track.URI);
        if (uri && track.UID && ![track.UID hasPrefix:kContext]) [songs addObject:@[uri, track.UID]];
    }
    if (![songs isEqualToArray:memory()[kQueue] ?: @[]]) store(kQueue, songs);
}
static NSArray<SPTPlayerTrack *> *keptQueue(void) {
    NSMutableArray *tracks = [NSMutableArray array];
    for (NSArray<NSString *> *song in memory()[kQueue]) [tracks addObject:[NSClassFromString(@"SPTPlayerTrack") trackWithURI:[NSURL URLWithString:song[0]] andUID:song[1]]];
    return tracks;
}

// The songs at the end of the hand-made queue, one after the other: together they land in any order.
static void addToQueue(NSArray<SPTPlayerTrack *> *tracks) {
    if (!tracks.count) return;
    SPTPlayerTrack *track = [NSClassFromString(@"SPTPlayerTrack") trackWithURI:tracks[0].URI andUID:nil];
    [[(id<SGVitrineDJPlayer>)SGPlayer() addToQueue:track] addFinallyCallback:^{ addToQueue([tracks subarrayWithRange:NSMakeRange(1, tracks.count - 1)]); }];
}

// Puts the DJ's songs before the listener's queue while the DJ plays, `added` behind those that are in it, and takes them
// out when something else does. It tries again a second later while the core has no queue yet or has not filled a new
// session in, and when the queue changed between the read and the write, which the core then refuses.
static void sortQueue(NSArray<SPTPlayerTrack *> *added, NSUInteger tries) {
    void (^again)(void) = ^{
        if (added) sAdding = YES;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{ sortQueue(added, tries - 1); });
    };
    queueNow(^(SPTPlayerQueueImplementation *queue, NSString *context) {
        if (added) sAdding = NO;
        if (!queue || sWriting) {
            if (tries) again();
            else sContext = nil;   // at the next change
            return;
        }
        NSString *ours = [context hasPrefix:kContext] ? context : nil;
        NSArray *next = queue.nextTracks ?: @[];
        if (ours && !sFilled && tries && ![[next valueForKey:@"UID"] filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"SELF BEGINSWITH %@", ours]].count) { again(); return; }
        sFilled = YES;
        // A session that a launch restores comes without the listener's songs.
        if (ours && !sRestored) {
            NSArray<SPTPlayerTrack *> *lost = SGDJDropped((NSArray<id<SGDJQueued>> *)keptQueue(), next, played());
            for (SPTPlayerTrack *track in lost) track.provider = @"context";
            next = [next arrayByAddingObjectsFromArray:lost];
        }
        sRestored = YES;
        if (!sWaiting) sWaiting = SGDJWaiting(next, kContext);
        if (added && ![added[0].UID hasPrefix:context ?: @""]) return;   // another session started
        id<SGVitrineDJPlayer> player = SGPlayer();
        NSArray *sorted = SGDJQueue(next, added, kContext, ours, sWaiting, played());
        if (![sorted isEqualToArray:queue.nextTracks ?: @[]]) {
            SGLog(@"vitrine dj: the queue goes from %lu to %lu songs", (unsigned long)queue.nextTracks.count, (unsigned long)sorted.count);
            SPTPlayerQueueImplementation *changed = [queue copy];
            changed.nextTracks = sorted;
            sWriting = YES;
            SPTask *written = [player setQueue:changed];
            [written addFinallyCallback:^{ sWriting = NO; }];
            [written addErrorCallback:^(NSError *error) {
                SGLog(@"vitrine dj: the queue stays as it is: %@", error.localizedDescription);
                if (tries) again();
            }];
        }
        if (ours) { keepQueue(sorted); return; }
        NSArray *dropped = SGDJDropped((NSArray<id<SGDJQueued>> *)keptQueue(), next, played());
        keepQueue(nil);
        if (!dropped.count) return;
        SGLog(@"vitrine dj: %lu of the listener's songs go back in the queue", (unsigned long)dropped.count);
        addToQueue(dropped);
    });
}

static NSUInteger left(NSArray<SPTPlayerTrack *> *tracks, NSString *context) {
    return SGDJLeft((NSArray<id<SGDJQueued>> *)tracks, context, played());
}

// The next set, once few songs are left. The state's future is only a first look: it holds two songs at most when the
// DJ queue switch is off (DJQueue.x), so the queue itself decides.
static void addSet(void) {
    sAdding = YES;
    queueNow(^(SPTPlayerQueueImplementation *before, NSString *context) {
        if (!before || ![context hasPrefix:kContext] || left(before.nextTracks, context) >= SGDJSetMinimum) { sAdding = NO; return; }
        newSet(^(NSArray<NSString *> *songs, SGDJSource *source) {
            if (!songs) { sAdding = NO; return; }
            NSArray<SPTPlayerTrack *> *tracks = tracksFor(songs, context);
            for (SPTPlayerTrack *track in tracks) track.provider = @"context";
            announce(songs, source);
            sortQueue(tracks, kTries);
        });
    });
}

static void learn(SPTPlayerState *left) {
    NSString *song = SGURIString(left.track.URI) ?: @"", *source = sFrom[song];
    if (source && ![source isEqualToString:kRequest]) {
        // A crossfade starts the next song some seconds early.
        if (left.duration > 0 && left.position >= left.duration - kCrossfade) sHeard = song;
        else if ([song isEqualToString:sHeard]) sHeard = nil;
    }
    if (![source hasPrefix:@"spotify:playlist:"]) return;
    NSDictionary *kept = memory();
    NSMutableDictionary *taste = [NSMutableDictionary dictionaryWithDictionary:kept[@"taste"]];
    // Heard as Listening stats counts a play.
    taste[source] = @(SGDJTasteAfter([taste[source] doubleValue], !SGPlayCounts(left.position, left.duration)));
    store(@"taste", taste);
}

// A song of what was asked for was left. Two skips in a row mean it was understood wrong: the next thing that fits
// plays, and after two such the listener is asked for other words.
static void judge(SPTPlayerState *left) {
    if (![sFrom[SGURIString(left.track.URI) ?: @""] isEqualToString:kRequest]) return;
    sSkips = SGPlayCounts(left.position, left.duration) ? 0 : sSkips + 1;
    if (sSkips < 2 || !sNext) return;
    sSkips = 0;
    SGLog(@"vitrine dj: two songs of a request skipped");
    if (++sMisses < 2) sNext();
    else nothingElse(sSaid);
}

@implementation SGVitrineDJ
// A song's first state says 0 until it is left: Spotify makes it before the sound runs.
- (void)playerStateDidReport:(SPTPlayerState *)state {
    if ([SGURIString(sPlaying.track.URI) isEqualToString:SGURIString(state.track.URI)]) sPlaying = state;
}
- (void)playerStateDidChange:(SPTPlayerState *)state {
    NSString *context = SGURIString(state.contextURI);
    if (context && ![context isEqualToString:sContext]) {
        sContext = context;
        sFilled = NO;
        sortQueue(nil, kTries);
    }
    SPTPlayerState *before = sPlaying;
    sPlaying = isOurs(state) ? state : nil;
    SGDJVoiceFollow(sPlaying);
    if (!sPlaying) return;
    queueNow(^(SPTPlayerQueueImplementation *queue, NSString *now) { if (sRestored && !sWriting && queue && [now hasPrefix:kContext]) keepQueue(queue.nextTracks); });
    if (before && ![SGURIString(before.track.URI) isEqualToString:SGURIString(state.track.URI)]) { learn(before); judge(before); }
    if (!sAdding && sFilled && state.isPlaying && left(state.future, context) < SGDJSetMinimum) addSet();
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
    NSMutableArray<NSString *> *names = [NSMutableArray arrayWithObject:@"Automatic"];
    for (NSString *provider in providers) [names addObject:SGAIProviderName(provider)];
    SGModRow *requests = SGMenuRow(@"Song requests", names, ^NSString *{ return SGAIProviderName(requestAI()) ?: names[0]; }, ^(NSInteger index) {
        NSString *provider = index ? providers[(NSUInteger)index - 1] : nil;
        if (provider) [NSUserDefaults.standardUserDefaults setObject:provider forKey:SGKeyVitrineDJRequests];
        else [NSUserDefaults.standardUserDefaults removeObjectForKey:SGKeyVitrineDJRequests];
        NSString *problem = provider ? SGAIProviderProblem(provider) : nil;
        if (problem) SGShowNotice(nil, SGAIProviderName(provider), problem);
    });
    requests.subtitle = @"Who picks songs for what you ask the DJ";
    SGModRow *voice = SGOptionRow(@"Voice", @"The DJ says which song starts a set", SGKeyVitrineDJVoice);
    start.waitsOn = requests.waitsOn = voice.waitsOn = SGKeyVitrineDJ;
    return SGNotedSection(SGDJName, @[
        SGNeedsRestart(SGOptionRow(SGDJName, @"A DJ made on your phone, in place of Spotify's", SGKeyVitrineDJ)), requests, voice, start,
    ], @"Vitrine DJ plays sets of five songs in Spotify's DJ screen. Sets take turns between songs you know, "
       @"new ones, your mixes and the charts, and favor the mixes you skip less. It has a row in Your Library, "
       @"and the DJ button in the player starts another set or takes a request. "
       @"Ask for an artist, a song, a mood, a genre or a decade, for songs like another one, or for what to leave out. "
       @"On an iPhone with Apple Intelligence, the phone works out what you mean by itself. "
       @"An AI can pick the songs instead: it gets the words of your request, on your own key from API keys. "
       @"Its voice is one of your iPhone's own. For a better one, open the Settings app, then Accessibility, then Read & Speak or Spoken Content, then Voices, and download an Enhanced or Premium voice for this language.");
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
