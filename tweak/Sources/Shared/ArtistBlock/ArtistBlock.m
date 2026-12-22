#import "ArtistBlock.h"
#import "Headers/SPTPlayer.h"

NSString *const SGArtistURI = @"uri";
NSString *const SGArtistName = @"name";
NSString *const SGSongArtist = @"artist";

static const NSInteger kMaxCredits = 32;

// More than an album side by one artist in a playlist, few enough that an endless list stops in seconds.
const NSInteger SGSkipsInARow = 10;
// A track heard for longer than this was not skipped: the next skip starts a new run.
static const CFTimeInterval kSkipGap = 10;

BOOL SGSkipRunTakes(SGSkipRun *run, BOOL blocked, CFTimeInterval now) {
    if (!blocked || now - run->last > kSkipGap) run->skips = 0;
    if (!blocked || run->skips >= SGSkipsInARow) return NO;
    run->skips++;
    run->last = now;
    return YES;
}

static NSArray<NSDictionary *> *listAt(NSString *key) {
    return [NSUserDefaults.standardUserDefaults arrayForKey:key] ?: @[];
}

static BOOL listed(NSString *key, NSString *uri) {
    return uri.length && [[listAt(key) valueForKey:SGArtistURI] containsObject:uri];
}

static void add(NSString *key, NSDictionary *item) {
    if (listed(key, item[SGArtistURI])) return;
    [NSUserDefaults.standardUserDefaults setObject:[listAt(key) arrayByAddingObject:item] forKey:key];
}

static void removeFrom(NSString *key, NSString *uri) {
    NSPredicate *other = [NSPredicate predicateWithBlock:^BOOL(NSDictionary *item, NSDictionary *bindings) {
        return ![item[SGArtistURI] isEqualToString:uri];
    }];
    [NSUserDefaults.standardUserDefaults setObject:[listAt(key) filteredArrayUsingPredicate:other] forKey:key];
}

NSArray<NSDictionary *> *SGBlockedArtists(void) {
    return listAt(SGKeyArtistBlockList);
}

BOOL SGArtistBlocked(NSString *uri) {
    return listed(SGKeyArtistBlockList, uri);
}

void SGBlockArtist(NSDictionary *artist) {
    add(SGKeyArtistBlockList, artist);
}

void SGUnblockArtist(NSString *uri) {
    removeFrom(SGKeyArtistBlockList, uri);
}

NSArray<NSDictionary *> *SGBlockedSongs(void) {
    return listAt(SGKeySongBlockList);
}

BOOL SGSongBlocked(NSString *uri) {
    return listed(SGKeySongBlockList, uri);
}

void SGBlockSong(NSString *uri, NSString *title, NSString *artist) {
    if (!uri.length) return;
    add(SGKeySongBlockList, @{SGArtistURI: uri, SGArtistName: title.length ? title : uri, SGSongArtist: artist ?: @""});
    SGSkipIfPlaying(uri);
}

void SGUnblockSong(NSString *uri) {
    removeFrom(SGKeySongBlockList, uri);
}

static NSString *uriString(id value) {
    if ([value isKindOfClass:NSURL.class]) return ((NSURL *)value).absoluteString;
    return [value isKindOfClass:NSString.class] ? value : nil;
}

static void addArtist(NSMutableArray<NSDictionary *> *artists, NSString *uri, NSString *name) {
    if (![uri hasPrefix:@"spotify:artist:"]) return;
    for (NSDictionary *artist in artists) {
        if ([artist[SGArtistURI] isEqualToString:uri]) return;
    }
    [artists addObject:@{SGArtistURI: uri, SGArtistName: name.length ? name : uri}];
}

static NSString *nameString(id value) {
    return [value isKindOfClass:NSString.class] ? value : nil;
}

NSArray<NSDictionary *> *SGArtistsOfTrack(id object) {
    if (![object respondsToSelector:@selector(artistURI)] || ![object respondsToSelector:@selector(metadata)]) return @[];
    SPTPlayerTrack *track = object;
    NSDictionary *metadata = [track.metadata isKindOfClass:NSDictionary.class] ? track.metadata : nil;
    NSMutableArray<NSDictionary *> *artists = [NSMutableArray array];
    addArtist(artists, uriString(track.artistURI), nameString(track.artistName));
    addArtist(artists, uriString(metadata[@"artist_uri"]), nameString(metadata[@"artist_name"]));
    for (NSInteger i = 1; i < kMaxCredits; i++) {
        NSString *uri = uriString(metadata[[NSString stringWithFormat:@"artist_uri:%ld", (long)i]]);
        if (!uri) break;
        addArtist(artists, uri, nameString(metadata[[NSString stringWithFormat:@"artist_name:%ld", (long)i]]));
    }
    return artists;
}
