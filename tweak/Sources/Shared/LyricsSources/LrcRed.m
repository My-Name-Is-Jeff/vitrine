// LRC.RED, the widest of the sources that serve Apple Music's own TTML: millions of recordings, word timed, line timed or
// with no timing, each filed under its ISRC, and no key to ask for (https://lrc.red/api). With Spotify's ISRC for the track,
// that file is asked for first, the exact recording. When there is none, or it has no timing, the search by title and artist
// follows, so it needs a source before it in the order — or the player — to have named the track. The search answers with
// ISRCs, and the TTML is a request of its own.
//
// Its key is still "binilyrics", the name it had while its API was BiniLyrics', as every stored order, pick and saved
// answer has it.
//
// The API is free on two conditions (https://lrc.red/api#rules): a User-Agent that says who asks, and a credit that links back
// to lrc.red wherever its lyrics show, whatever Show source says.
#import "Core/SGCore.h"
#import "Shared/Haptics/Haptics.h"
#import "LyricsSources.h"

static NSString *const kSite = @"https://lrc.red";
static NSString *const kSearch = @"https://lrc.red/search.json";
static NSString *const kByISRC = @"https://lrc.red/s/%@.ttml";
#ifndef SG_VERSION
#define SG_VERSION "dev"
#endif
static NSString *const kAgent = @"Vitrine/" SG_VERSION " (+https://github.com/My-Name-Is-Jeff/vitrine)";
// A recording is only taken when its length is this close to the track's, so the words fall on the
// same beat. The search is by name, and a live or sped up cut of the same song is a different take.
static const NSInteger kLengthSlack = 4;
// The search does not say how a recording is timed, so this many are read for one timed by the word.
static const NSUInteger kReadMost = 3;

static NSDictionary<NSString *, NSString *> *headers(void) {
    return @{@"User-Agent": kAgent};
}

// The rows of a TTML with no times, an empty one between two parts of the song.
@interface SGLrcRedRows : NSObject <NSXMLParserDelegate>
@property (nonatomic, strong) NSMutableArray<NSString *> *rows;
@property (nonatomic, strong) NSMutableString *row;
@end

@implementation SGLrcRedRows

- (void)parser:(NSXMLParser *)parser didStartElement:(NSString *)element namespaceURI:(NSString *)uri
 qualifiedName:(NSString *)qualified attributes:(NSDictionary<NSString *, NSString *> *)attributes {
    if ([element isEqualToString:@"p"]) self.row = [NSMutableString string];
    else if ([element isEqualToString:@"div"] && self.rows.lastObject.length) [self.rows addObject:@""];
}

- (void)parser:(NSXMLParser *)parser foundCharacters:(NSString *)text {
    [self.row appendString:text];
}

- (void)parser:(NSXMLParser *)parser didEndElement:(NSString *)element namespaceURI:(NSString *)uri qualifiedName:(NSString *)qualified {
    if (![element isEqualToString:@"p"]) return;
    NSString *row = [self.row stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (row.length) [self.rows addObject:row];
    self.row = nil;
}

@end

static SGLyricsResult *untimedResult(NSString *ttml) {
    NSData *data = [ttml dataUsingEncoding:NSUTF8StringEncoding];
    if (!data) return nil;
    SGLrcRedRows *reader = [SGLrcRedRows new];
    reader.rows = [NSMutableArray array];
    NSXMLParser *parser = [[NSXMLParser alloc] initWithData:data];
    parser.delegate = reader;
    parser.shouldResolveExternalEntities = NO;
    [parser parse];
    if (reader.rows.count && !reader.rows.lastObject.length) [reader.rows removeLastObject];
    return reader.rows.count ? SGLyricsPlainResult(reader.rows) : nil;
}

static SGLyricsResult *timedResult(NSString *ttml) {
    NSArray<SGKaraokeLine *> *lines = SGTTMLLines(ttml);
    if (!lines) return nil;
    SGLyricsResult *result = [SGLyricsResult new];
    result.synced = YES;
    result.wordTimed = [ttml containsString:@"timing=\"Word\""];
    result.karaokeLines = lines;
    NSArray<NSNumber *> *starts;
    NSArray<NSString *> *texts;
    SGLyricsPageLines(lines, &starts, &texts);
    result.starts = starts;
    result.texts = texts;
    return result;
}

// The result for a TTML, nil when it has no lines the page can show.
static SGLyricsResult *resultFor(NSString *ttml) {
    SGLyricsResult *result = [ttml containsString:@"timing=\"None\""] ? untimedResult(ttml) : timedResult(ttml);
    if (!result) return nil;
    SGLyricsLink *link = [SGLyricsLink new];
    link.title = @"lrc.red";
    link.url = [NSURL URLWithString:kSite];
    result.creditLinks = @[link];
    result.creditRequired = YES;
    return result;
}

static void readISRC(NSString *isrc, void (^done)(SGLyricsResult *result)) {
    SGLyricsGetTextThen([NSURL URLWithString:[NSString stringWithFormat:kByISRC, isrc]], headers(), ^id(NSString *ttml) { return resultFor(ttml); }, done);
}

static BOOL isISRC(id value) {
    return [value isKindOfClass:NSString.class] && [value rangeOfString:@"^[A-Za-z0-9]{12}$" options:NSRegularExpressionSearch].location != NSNotFound;
}

static SGLyricsFit fitOf(NSDictionary *hit, SGLyricsQuery *query) {
    NSString *title = hit[@"title"], *artist = hit[@"artist"];
    return SGLyricsRecordFit([title isKindOfClass:NSString.class] ? @[title] : @[], [artist isKindOfClass:NSString.class] ? @[artist] : @[], query.title, query.artist);
}

// The ISRCs to read of what the search found, the title's own first, then the closest in length. Only those whose names fit
// as well as the first's: word timing is no reason to take a song that is less surely the track.
static NSArray<NSString *> *fittingIn(id hits, SGLyricsQuery *query) {
    NSInteger seconds = query.seconds;
    NSInteger (^lengthOf)(NSDictionary *) = ^NSInteger(NSDictionary *hit) {
        id duration = hit[@"duration"];
        return [duration respondsToSelector:@selector(doubleValue)] ? (NSInteger)lround([duration doubleValue]) : 0;
    };
    NSArray<NSDictionary *> *fitting = SGLyricsBestFirst([hits isKindOfClass:NSArray.class] ? hits : @[], SGLyricsFitUnread, ^SGLyricsFit(NSDictionary *hit) {
        if (![hit isKindOfClass:NSDictionary.class] || !isISRC(hit[@"isrc"])) return SGLyricsFitNone;
        if (seconds > 0 && lengthOf(hit) > 0 && labs(lengthOf(hit) - seconds) > kLengthSlack) return SGLyricsFitNone;
        return fitOf(hit, query);
    }, ^NSInteger(NSDictionary *hit) {
        return seconds > 0 ? (lengthOf(hit) > 0 ? labs(lengthOf(hit) - seconds) : 1000) : 0;
    });
    NSMutableArray<NSString *> *isrcs = [NSMutableArray array];
    SGLyricsFit best = fitting.count ? fitOf(fitting[0], query) : SGLyricsFitNone;
    for (NSDictionary *hit in fitting) {
        if (isrcs.count == kReadMost || fitOf(hit, query) != best) break;
        NSString *isrc = hit[@"isrc"];
        if (isrc && ![isrcs containsObject:isrc]) [isrcs addObject:isrc];
    }
    return isrcs;
}

// Reads them in turn up to one timed by the word; `best` is the finest timed so far.
static void readFrom(NSArray<NSString *> *isrcs, NSUInteger index, SGLyricsResult *best, void (^done)(SGLyricsResult *result)) {
    if (best.wordTimed || index >= isrcs.count) {
        done(best);
        return;
    }
    readISRC(isrcs[index], ^(SGLyricsResult *result) {
        BOOL finer = result && (!best || result.wordTimed || (result.synced && !best.synced));
        readFrom(isrcs, index + 1, finer ? result : best, done);
    });
}

static void finish(SGLyricsResult *result, SGLyricsQuery *query, void (^done)(SGLyricsResult *result)) {
    if (result) SGLog(@"lrc.red: %@ has %lu %@ lines", SGLyricsLogName(query), (unsigned long)result.karaokeLines.count,
                      result.wordTimed ? @"word timed" : result.synced ? @"line timed" : @"untimed");
    done(result);
}

// `untimed`: what the track's own ISRC has, which stands unless the search finds a timed one.
static void search(SGLyricsQuery *query, NSString *isrc, SGLyricsResult *untimed, void (^done)(SGLyricsResult *result)) {
    if (!query.title.length || !query.artist.length) {
        if (!untimed) SGLog(@"lrc.red: nothing to search with for %@", query.trackID);
        finish(untimed, query, done);
        return;
    }
    // Every word asked for has to be in the record, which names guests and versions in its own way.
    NSString *title = SGLyricsBareTitle(query.title), *artist = [SGLyricsLeadArtist(query.artist) componentsSeparatedByString:@", "].firstObject;
    NSString *words = [NSString stringWithFormat:@"%@ %@", title.length ? title : query.title, artist];
    SGLyricsGetJSON(SGLyricsURL(kSearch, @{@"q": words}), headers(), ^(id root) {
        NSMutableArray<NSString *> *isrcs = [fittingIn([root isKindOfClass:NSDictionary.class] ? root[@"hits"] : nil, query) mutableCopy];
        if (isrc) [isrcs removeObject:isrc];   // read already
        if (!isrcs.count && !untimed) SGLog(@"lrc.red: nothing within %lds of %@", (long)kLengthSlack, SGLyricsLogName(query));
        readFrom(isrcs, 0, untimed, ^(SGLyricsResult *result) { finish(result, query, done); });
    });
}

SGLyricsAsk SGLrcRedAsk = ^(SGLyricsQuery *query, void (^done)(SGLyricsResult *result)) {
    if (query.trackID.length != 22) {
        search(query, nil, nil, done);
        return;
    }
    // Asked once: the lyrics wait on it, and the search is there when Spotify does not answer.
    SGSpotifyISRC([@"spotify:track:" stringByAppendingString:query.trackID], 1, ^(NSString *isrc) {
        if (!isrc) {
            SGLyricsNoteRefusal(@"binilyrics");   // it was not asked for the file under the ISRC
            search(query, nil, nil, done);
            return;
        }
        readISRC(isrc, ^(SGLyricsResult *result) {
            if (result.synced) {
                finish(result, query, done);
                return;
            }
            SGLog(@"lrc.red: %@ filed under %@, searched by name", result ? @"no times" : @"nothing", isrc);
            search(query, isrc, result, done);
        });
    });
};
