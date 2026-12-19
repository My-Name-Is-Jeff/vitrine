#import <os/lock.h>
#import <stdarg.h>
#import "Core/SGLog.h"
#import "Core/SGLRU.h"
#import "Headers/SPTPlayer.h"
#import "Shared/AdBlock/Protobuf.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/LyricsSources/LyricsSources.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/Player/PodcastChapters.h"

NSNotificationName const SGPodcastChaptersDidLoadNotification = @"SGPodcastChaptersDidLoadNotification";

static NSString *const kExtendedMetadataURL = @"https://spclient.wg.spotify.com/extended-metadata/v0/extended-metadata";
static const NSUInteger kCachedEpisodes = 100;
static const NSUInteger kRequestTries = 2;
static const NSTimeInterval kRetryAfter = 3;
static const NSTimeInterval kFailedCooldown = 10.0;
static const NSTimeInterval kTimeoutCooldown = 2.0;

// extended_metadata.proto & extension_kind.proto
static const uint64_t kExtensionPodcastSegments = 4;
static const uint64_t kExtensionDisplaySegments = 38;
static const uint32_t kRequestEntity = 2;
static const uint32_t kEntityURI = 1;
static const uint32_t kEntityQuery = 2;
static const uint32_t kQueryKind = 1;

static const uint32_t kReplyArrays = 2;
static const uint32_t kArrayHeader = 1;
static const uint32_t kArrayStatus = 1;
static const uint32_t kArrayKind = 2;
static const uint32_t kArrayData = 3;
static const uint32_t kDataHeader = 1;
static const uint32_t kDataStatus = 1;
static const uint32_t kDataURI = 2;
static const uint32_t kDataAny = 3;
static const uint32_t kAnyType = 1;
static const uint32_t kAnyValue = 2;

static NSString *const kDisplaySegmentsSuffix = @"spotify.displaysegments.v1.DisplaySegmentsExtension";
static NSString *const kPodcastSegmentsSuffix = @"spotify.podcast_segments.PodcastSegments";

@implementation SGPodcastChapter
@end

static const NSUInteger kTraceLimit = 120;
static os_unfair_lock sg_traceLock = OS_UNFAIR_LOCK_INIT;
static NSMutableArray<NSString *> *sg_traceLines;

static NSString *traceTimestamp(void) {
    static NSDateFormatter *fmt;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        fmt = [NSDateFormatter new];
        fmt.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
        fmt.dateFormat = @"HH:mm:ss.SSS";
    });
    return [fmt stringFromDate:NSDate.date];
}

void SGPodcastChapterTrace(NSString *format, ...) {
    if (!format) return;
    va_list args;
    va_start(args, format);
    NSString *msg = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);
    SGLog(@"%@", msg);
    NSString *entry = [NSString stringWithFormat:@"%@ %@", traceTimestamp(), msg];
    os_unfair_lock_lock(&sg_traceLock);
    if (!sg_traceLines) sg_traceLines = [NSMutableArray array];
    [sg_traceLines addObject:entry];
    if (sg_traceLines.count > kTraceLimit) [sg_traceLines removeObjectAtIndex:0];
    os_unfair_lock_unlock(&sg_traceLock);
}

static NSString *hexPrefix(NSData *data, NSUInteger maxBytes) {
    if (!data.length) return @"empty";
    const uint8_t *bytes = data.bytes;
    NSUInteger n = MIN(data.length, maxBytes);
    NSMutableString *out = [NSMutableString stringWithCapacity:n * 2];
    for (NSUInteger i = 0; i < n; i++) [out appendFormat:@"%02x", bytes[i]];
    return out;
}

static NSArray<SGPBField *> *allOf(NSArray<SGPBField *> *fields, uint32_t number, uint8_t wire) {
    NSMutableArray<SGPBField *> *found = [NSMutableArray array];
    for (SGPBField *field in fields) {
        if (field.number == number && field.wire == wire) [found addObject:field];
    }
    return found;
}

static NSArray<SGPBField *> *messageIn(NSArray<SGPBField *> *fields, uint32_t number) {
    SGPBField *field = allOf(fields, number, 2).firstObject;
    return field ? SGPBParse(field.payload) : nil;
}

static NSInteger int32Varint(SGPBField *field, BOOL *present) {
    if (!field) {
        if (present) *present = NO;
        return 0;
    }
    if (present) *present = YES;
    return (NSInteger)(int32_t)field.varint;
}

static NSArray<SGPodcastChapter *> *finalizeChapters(NSMutableArray<SGPodcastChapter *> *chapters, NSInteger episodeDurationMs) {
    if (!chapters.count) return @[];
    [chapters sortUsingComparator:^NSComparisonResult(SGPodcastChapter *a, SGPodcastChapter *b) {
        if (a.startMs < b.startMs) return NSOrderedAscending;
        if (a.startMs > b.startMs) return NSOrderedDescending;
        return NSOrderedSame;
    }];
    NSMutableArray<SGPodcastChapter *> *valid = [NSMutableArray arrayWithCapacity:chapters.count];
    for (NSUInteger i = 0; i < chapters.count; i++) {
        SGPodcastChapter *ch = chapters[i];
        if (ch.endMs <= ch.startMs) {
            if (i + 1 < chapters.count && chapters[i + 1].startMs > ch.startMs) {
                ch.endMs = chapters[i + 1].startMs;
            } else if (i + 1 == chapters.count) {
                if (episodeDurationMs > ch.startMs) ch.endMs = episodeDurationMs;
                else {
                    ch.endMs = 0; // open-ended final chapter; resolved against state.duration
                    [valid addObject:ch];
                    continue;
                }
            }
        }
        if (ch.endMs > ch.startMs) [valid addObject:ch];
    }
    // A single segment spanning the entire episode is indistinguishable from End of Episode
    // (or is a placeholder wrapper on a chapterless podcast); never show End of Chapter for it.
    if (valid.count == 1) {
        SGPodcastChapter *only = valid.firstObject;
        BOOL startsAtBeginning = only.startMs <= 1000;
        BOOL endsAtEpisodeEnd = only.endMs <= 0 || (episodeDurationMs > 0 && labs(only.endMs - episodeDurationMs) <= 2000);
        if (startsAtBeginning && endsAtEpisodeEnd) return @[];
    }
    return valid;
}

static NSArray<SGPodcastChapter *> *parseDisplaySegments(NSArray<SGPBField *> *fields) {
    if (!fields) return @[];
    NSInteger epDurMs = MAX((NSInteger)0, int32Varint(allOf(fields, 3, 0).firstObject, NULL));
    SGPBField *deco = SGPBFirst(fields, 5);
    BOOL hasChaptersDecoration = deco && (deco.wire != 0 || deco.varint != 0);
    NSArray<SGPBField *> *rawSegments = allOf(fields, 2, 2);
    BOOL hasExplicitChapterType = NO;
    for (SGPBField *segField in rawSegments) {
        NSArray<SGPBField *> *seg = SGPBParse(segField.payload);
        if (seg && allOf(seg, 2, 0).firstObject.varint == 3) {
            hasExplicitChapterType = YES;
            break;
        }
    }

    NSMutableArray<SGPodcastChapter *> *chapters = [NSMutableArray array];
    NSInteger cursorMs = 0;
    for (SGPBField *segField in rawSegments) {
        NSArray<SGPBField *> *seg = SGPBParse(segField.payload);
        if (!seg) continue;
        uint64_t type = allOf(seg, 2, 0).firstObject.varint;
        BOOL hasDur = NO, hasStart = NO, hasStop = NO;
        NSInteger durMs = MAX((NSInteger)0, int32Varint(allOf(seg, 3, 0).firstObject, &hasDur));
        NSInteger rawStart = int32Varint(allOf(seg, 4, 0).firstObject, &hasStart);
        NSInteger rawStop = int32Varint(allOf(seg, 5, 0).firstObject, &hasStop);
        NSInteger startMs = (hasStart && rawStart >= 0) ? rawStart : cursorMs;
        NSInteger endMs = (hasStop && rawStop > startMs) ? rawStop : (hasDur && durMs > 0 ? startMs + durMs : 0);
        cursorMs = (endMs > startMs) ? endMs : (cursorMs + durMs);

        NSString *title = SGPBText(allOf(seg, 6, 2).firstObject) ?: @"";
        NSString *chapterURI = SGPBText(allOf(seg, 10, 2).firstObject) ?: @"";
        BOOL isChapter = (type == 3) || (!hasExplicitChapterType && hasChaptersDecoration && type == 0 && (title.length > 0 || chapterURI.length > 0));
        if (!isChapter) continue;

        SGPodcastChapter *ch = [SGPodcastChapter new];
        ch.title = title;
        ch.startMs = MAX((NSInteger)0, startMs);
        ch.endMs = MAX((NSInteger)0, endMs);
        [chapters addObject:ch];
    }
    return finalizeChapters(chapters, epDurMs);
}

static NSArray<SGPodcastChapter *> *parsePodcastSegments(NSArray<SGPBField *> *fields) {
    if (!fields) return @[];
    NSInteger epDurMs = MAX((NSInteger)0, int32Varint(allOf(fields, 7, 0).firstObject, NULL));
    NSMutableArray<SGPodcastChapter *> *chapters = [NSMutableArray array];
    NSInteger cursorMs = 0;
    for (SGPBField *segField in allOf(fields, 2, 2)) {
        NSArray<SGPBField *> *seg = SGPBParse(segField.payload);
        if (!seg) continue;
        uint64_t type = allOf(seg, 5, 0).firstObject.varint;
        BOOL hasStart = NO, hasStop = NO, hasDur = NO;
        NSInteger rawStart = int32Varint(allOf(seg, 2, 0).firstObject, &hasStart);
        NSInteger rawStop = int32Varint(allOf(seg, 3, 0).firstObject, &hasStop);
        NSInteger durMs = MAX((NSInteger)0, int32Varint(allOf(seg, 4, 0).firstObject, &hasDur));
        NSInteger startMs = (hasStart && rawStart >= 0) ? rawStart : cursorMs;
        NSInteger endMs = (hasStop && rawStop > startMs) ? rawStop : (hasDur && durMs > 0 ? startMs + durMs : 0);
        cursorMs = (endMs > startMs) ? endMs : (cursorMs + durMs);

        if (type != 4) continue; // SegmentType.PODCAST_CHAPTER
        SGPodcastChapter *ch = [SGPodcastChapter new];
        ch.title = SGPBText(allOf(seg, 6, 2).firstObject) ?: @"";
        ch.startMs = MAX((NSInteger)0, startMs);
        ch.endMs = MAX((NSInteger)0, endMs);
        [chapters addObject:ch];
    }
    return finalizeChapters(chapters, epDurMs);
}

NSData *SGPodcastChaptersRequest(NSString *episodeURI) {
    NSData *displayQuery = SGPBSerialize(@[SGPBVarint(kQueryKind, kExtensionDisplaySegments)]);
    NSData *podcastQuery = SGPBSerialize(@[SGPBVarint(kQueryKind, kExtensionPodcastSegments)]);
    NSData *entity = SGPBSerialize(@[
        SGPBString(kEntityURI, episodeURI ?: @""),
        SGPBBytes(kEntityQuery, displayQuery),
        SGPBBytes(kEntityQuery, podcastQuery),
    ]);
    return SGPBSerialize(@[SGPBBytes(kRequestEntity, entity)]);
}

static NSString *describeFieldsCompact(NSArray<SGPBField *> *fields, NSUInteger limit) {
    NSMutableArray<NSString *> *tags = [NSMutableArray array];
    NSUInteger count = 0;
    for (SGPBField *f in fields ?: @[]) {
        if (count++ >= limit) {
            [tags addObject:@"…"];
            break;
        }
        if (f.wire == 0) [tags addObject:[NSString stringWithFormat:@"%u:v=%llu", f.number, f.varint]];
        else [tags addObject:[NSString stringWithFormat:@"%u:w%u(%lu)", f.number, f.wire, (unsigned long)f.payload.length]];
    }
    return [tags componentsJoinedByString:@","];
}

static NSString *describeSegmentsShape(NSArray<SGPBField *> *fields) {
    NSString *top = describeFieldsCompact(fields, 8);
    NSArray<SGPBField *> *raw = allOf(fields, 2, 2);
    if (!raw.count) return [NSString stringWithFormat:@"0 segs top=[%@]", top];
    NSArray<SGPBField *> *first = SGPBParse(raw.firstObject.payload);
    return [NSString stringWithFormat:@"%lu segs top=[%@] first=[%@]",
            (unsigned long)raw.count, top, describeFieldsCompact(first, 12)];
}

static BOOL typeURLMatches(NSString *typeURL, NSString *suffix) {
    if (!typeURL.length) return NO;
    return [typeURL isEqualToString:suffix] || [typeURL hasSuffix:[@"/" stringByAppendingString:suffix]];
}

NSArray<SGPodcastChapter *> *SGPodcastChaptersInReply(NSData *reply, NSString *episodeURI, BOOL *answered) {
    if (answered) *answered = NO;
    NSArray<SGPBField *> *root = SGPBParse(reply);
    if (!root) {
        SGPodcastChapterTrace(@"chapters: %@ bad protobuf (%luB, %@)", episodeURI, (unsigned long)reply.length, hexPrefix(reply, 16));
        return nil;
    }

    NSArray<SGPBField *> *arrays = allOf(root, kReplyArrays, 2);
    NSArray<SGPodcastChapter *> *displayChapters = nil;
    NSArray<SGPodcastChapter *> *podcastChapters = nil;
    BOOL anyAnswered = NO;
    BOOL sawError = NO;
    NSMutableArray<NSString *> *diag = [NSMutableArray array];

    for (SGPBField *arrayField in arrays) {
        NSArray<SGPBField *> *array = SGPBParse(arrayField.payload);
        if (!array) continue;
        NSArray<SGPBField *> *arrayHeader = messageIn(array, kArrayHeader);
        SGPBField *arrayStatusField = allOf(arrayHeader, kArrayStatus, 0).firstObject;
        uint64_t arrayKind = allOf(array, kArrayKind, 0).firstObject.varint;
        if (arrayStatusField && arrayStatusField.varint != 0 && arrayStatusField.varint != 200) {
            sawError = YES;
            [diag addObject:[NSString stringWithFormat:@"k%llu:arrStatus=%llu", arrayKind, arrayStatusField.varint]];
            continue;
        }
        if (arrayKind != 0 && arrayKind != kExtensionDisplaySegments && arrayKind != kExtensionPodcastSegments) continue;

        for (SGPBField *dataField in allOf(array, kArrayData, 2)) {
            NSArray<SGPBField *> *data = SGPBParse(dataField.payload);
            if (!data) continue;
            NSString *uri = SGPBText(allOf(data, kDataURI, 2).firstObject);
            if (episodeURI.length && uri.length && ![uri isEqualToString:episodeURI]) {
                [diag addObject:[NSString stringWithFormat:@"k%llu:uriMismatch=%@", arrayKind, uri]];
                continue;
            }

            NSArray<SGPBField *> *dataHeader = messageIn(data, kDataHeader);
            uint64_t dataStatus = allOf(dataHeader, kDataStatus, 0).firstObject.varint;
            if (dataStatus == 204 || dataStatus == 404) {
                anyAnswered = YES;
                [diag addObject:[NSString stringWithFormat:@"k%llu:status=%llu", arrayKind, dataStatus]];
                continue;
            }
            if (dataStatus != 0 && dataStatus != 200) {
                sawError = YES;
                [diag addObject:[NSString stringWithFormat:@"k%llu:status=%llu", arrayKind, dataStatus]];
                continue;
            }

            NSArray<SGPBField *> *any = messageIn(data, kDataAny);
            if (!any) {
                if (dataStatus == 200) anyAnswered = YES;
                [diag addObject:[NSString stringWithFormat:@"k%llu:status=%llu(noAny)", arrayKind, dataStatus]];
                continue;
            }
            NSString *typeURL = SGPBText(allOf(any, kAnyType, 2).firstObject);
            SGPBField *value = allOf(any, kAnyValue, 2).firstObject;
            NSArray<SGPBField *> *inner = value ? SGPBParse(value.payload) : nil;
            if (typeURLMatches(typeURL, kDisplaySegmentsSuffix) && inner) {
                anyAnswered = YES;
                displayChapters = parseDisplaySegments(inner);
                if (!displayChapters.count) {
                    [diag addObject:[NSString stringWithFormat:@"display:%@", describeSegmentsShape(inner)]];
                }
            } else if (typeURLMatches(typeURL, kPodcastSegmentsSuffix) && inner) {
                anyAnswered = YES;
                podcastChapters = parsePodcastSegments(inner);
                if (!podcastChapters.count) {
                    [diag addObject:[NSString stringWithFormat:@"podcast:%@", describeSegmentsShape(inner)]];
                }
            } else {
                [diag addObject:[NSString stringWithFormat:@"k%llu:type=%@", arrayKind, typeURL ?: @"(nil)"]];
            }
        }
    }

    if (displayChapters.count) {
        if (answered) *answered = YES;
        return displayChapters;
    }
    if (podcastChapters.count) {
        if (answered) *answered = YES;
        return podcastChapters;
    }
    if (!anyAnswered || sawError) {
        if (answered) *answered = NO;
        SGPodcastChapterTrace(@"chapters: %@ unanswered (%luB, %lu arr, %@)",
                              episodeURI, (unsigned long)reply.length, (unsigned long)arrays.count,
                              diag.count ? [diag componentsJoinedByString:@"; "] : [NSString stringWithFormat:@"root=[%@]", describeFieldsCompact(root, 6)]);
        return nil;
    }
    if (answered) *answered = YES;
    SGPodcastChapterTrace(@"chapters: %@ parsed 0 (%luB, %@)",
                          episodeURI, (unsigned long)reply.length,
                          diag.count ? [diag componentsJoinedByString:@"; "] : @"no diag");
    return @[];
}

static SGLRU<NSString *, NSArray<SGPodcastChapter *> *> *chaptersCache(void) {
    static SGLRU<NSString *, NSArray<SGPodcastChapter *> *> *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        cache = [[SGLRU alloc] initWithLimit:kCachedEpisodes];
        cache.spare = ^BOOL(NSString *key, NSArray<SGPodcastChapter *> *obj) {
            return [key isEqualToString:SGURIString(SGPlayerState().track.URI)];
        };
    });
    return cache;
}

static NSMutableDictionary<NSString *, NSMutableArray<void (^)(NSArray<SGPodcastChapter *> *)> *> *waitingMap(void) {
    static NSMutableDictionary<NSString *, NSMutableArray<void (^)(NSArray<SGPodcastChapter *> *)> *> *map;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        map = [NSMutableDictionary dictionary];
    });
    return map;
}

static NSMutableDictionary<NSString *, NSDate *> *failedUntilMap(void) {
    static NSMutableDictionary<NSString *, NSDate *> *map;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        map = [NSMutableDictionary dictionary];
    });
    return map;
}

static NSMutableDictionary<NSString *, NSDate *> *deferCooldownMap(void) {
    static NSMutableDictionary<NSString *, NSDate *> *map;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        map = [NSMutableDictionary dictionary];
    });
    return map;
}

static BOOL isCoolingDown(NSMutableDictionary<NSString *, NSDate *> *map, NSString *episodeURI) {
    NSDate *until = map[episodeURI];
    if (!until) return NO;
    if (until.timeIntervalSinceNow > 0) return YES;
    [map removeObjectForKey:episodeURI];
    return NO;
}

static void finishFetchOnMain(NSString *episodeURI, NSArray<SGPodcastChapter *> *chapters, BOOL cacheResult) {
    if (cacheResult && chapters) {
        chaptersCache()[episodeURI] = chapters;
        [failedUntilMap() removeObjectForKey:episodeURI];
        [deferCooldownMap() removeObjectForKey:episodeURI];
    } else if (!cacheResult) {
        failedUntilMap()[episodeURI] = [NSDate dateWithTimeIntervalSinceNow:kFailedCooldown];
    }
    NSArray<void (^)(NSArray<SGPodcastChapter *> *)> *callbacks = [waitingMap()[episodeURI] copy];
    [waitingMap() removeObjectForKey:episodeURI];
    for (void (^cb)(NSArray<SGPodcastChapter *> *) in callbacks) {
        cb(chapters);
    }
    if (cacheResult) {
        [NSNotificationCenter.defaultCenter postNotificationName:SGPodcastChaptersDidLoadNotification object:episodeURI];
    }
}

static BOOL isOfflineError(NSError *error) {
    if (![error.domain isEqualToString:NSURLErrorDomain]) return NO;
    return error.code == NSURLErrorNotConnectedToInternet
        || error.code == NSURLErrorNetworkConnectionLost
        || error.code == NSURLErrorTimedOut;
}

static void askSpotify(NSString *episodeURI, NSUInteger triesLeft) {
    SGPodcastChapterTrace(@"chapters: waiting headers for %@ (tries=%lu)", episodeURI, (unsigned long)triesLeft);
    SGSpclientHeaders(^(NSDictionary<NSString *, NSString *> *headers) {
        NSArray<NSString *> *headerNames = [headers.allKeys sortedArrayUsingSelector:@selector(compare:)];
        SGPodcastChapterTrace(@"chapters: headers ready (%@)", headerNames.count ? [headerNames componentsJoinedByString:@","] : @"none");
        NSURL *url = [NSURL URLWithString:kExtendedMetadataURL];
        NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
        request.HTTPMethod = @"POST";
        request.timeoutInterval = 10.0;
        [headers enumerateKeysAndObjectsUsingBlock:^(NSString *name, NSString *value, BOOL *stop) {
            [request setValue:value forHTTPHeaderField:name];
        }];
        [request setValue:@"application/x-protobuf" forHTTPHeaderField:@"Content-Type"];
        [request setValue:@"application/x-protobuf" forHTTPHeaderField:@"Accept"];
        [NSURLProtocol setProperty:@YES forKey:SGLyricsOwnRequestKey inRequest:request];
        request.HTTPBody = SGPodcastChaptersRequest(episodeURI);
        SGPodcastChapterTrace(@"chapters: requesting %@ (tries=%lu)", episodeURI, (unsigned long)triesLeft);

        [[NSURLSession.sharedSession dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
            NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
            BOOL answered = NO;
            NSArray<SGPodcastChapter *> *chapters = (status == 200 && !error && data.length)
                ? SGPodcastChaptersInReply(data, episodeURI, &answered)
                : nil;
            dispatch_async(dispatch_get_main_queue(), ^{
                if (answered) {
                    SGPodcastChapterTrace(@"chapters: %@ reply %ld (%luB) -> %lu chapters", episodeURI, (long)status, (unsigned long)data.length, (unsigned long)chapters.count);
                    finishFetchOnMain(episodeURI, chapters ?: @[], YES);
                    return;
                }
                if (triesLeft > 1 && !isOfflineError(error) && (status == 0 || status >= 500 || status == 401 || status == 429)) {
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kRetryAfter * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                        askSpotify(episodeURI, triesLeft - 1);
                    });
                    return;
                }
                SGPodcastChapterTrace(@"chapters: %@ unavailable (status %ld, %luB, %@)", episodeURI, (long)status, (unsigned long)data.length, error.localizedDescription ?: @"");
                finishFetchOnMain(episodeURI, nil, NO);
            });
        }] resume];
    });
}

NSArray<SGPodcastChapter *> *SGPodcastChaptersForURI(NSString *episodeURI) {
    if (![episodeURI isKindOfClass:NSString.class] || ![episodeURI hasPrefix:@"spotify:episode:"]) return nil;
    return chaptersCache()[episodeURI];
}

BOOL SGPodcastChaptersCanDefer(NSString *episodeURI) {
    if (![episodeURI isKindOfClass:NSString.class] || ![episodeURI hasPrefix:@"spotify:episode:"]) return NO;
    if (chaptersCache()[episodeURI]) return NO;
    if (isCoolingDown(failedUntilMap(), episodeURI)) return NO;
    if (isCoolingDown(deferCooldownMap(), episodeURI)) return NO;
    return YES;
}

void SGPodcastChaptersPrefetch(NSString *episodeURI) {
    SGPodcastChaptersFetch(episodeURI, 0, nil);
}

void SGPodcastChaptersFetch(NSString *episodeURI, NSTimeInterval timeout,
                            void (^done)(NSArray<SGPodcastChapter *> *chapters)) {
    if (![episodeURI isKindOfClass:NSString.class] || ![episodeURI hasPrefix:@"spotify:episode:"]) {
        if (done) {
            if ([NSThread isMainThread]) done(nil);
            else dispatch_async(dispatch_get_main_queue(), ^{ done(nil); });
        }
        return;
    }

    void (^runOnMain)(void) = ^{
        NSArray<SGPodcastChapter *> *cached = chaptersCache()[episodeURI];
        if (cached) {
            if (done) done(cached);
            return;
        }
        if (isCoolingDown(failedUntilMap(), episodeURI) && !waitingMap()[episodeURI]) {
            if (done) done(nil);
            return;
        }
        __block BOOL called = NO;
        void (^finish)(NSArray<SGPodcastChapter *> *) = ^(NSArray<SGPodcastChapter *> *chapters) {
            if (called) return;
            called = YES;
            if (done) done(chapters);
        };
        void (^waiterBlock)(NSArray<SGPodcastChapter *> *) = done ? [finish copy] : nil;
        if (timeout > 0) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(timeout * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                if (waiterBlock) {
                    [waitingMap()[episodeURI] removeObjectIdenticalTo:waiterBlock];
                }
                if (!called && !chaptersCache()[episodeURI]) {
                    deferCooldownMap()[episodeURI] = [NSDate dateWithTimeIntervalSinceNow:kTimeoutCooldown];
                }
                finish(chaptersCache()[episodeURI]);
            });
        }
        NSMutableArray *waiters = waitingMap()[episodeURI];
        if (waiters) {
            if (waiterBlock) [waiters addObject:waiterBlock];
            return;
        }
        waiters = [NSMutableArray array];
        if (waiterBlock) [waiters addObject:waiterBlock];
        waitingMap()[episodeURI] = waiters;
        askSpotify(episodeURI, kRequestTries);
    };

    if ([NSThread isMainThread]) runOnMain();
    else dispatch_async(dispatch_get_main_queue(), runOnMain);
}

static NSInteger metadataIntMs(NSDictionary *metadata, NSString *key) {
    id value = metadata[key];
    if (!value) return -1;
    if ([value isKindOfClass:NSNumber.class] || [value isKindOfClass:NSString.class]) {
        return [value integerValue];
    }
    return -1;
}

SGPodcastChapter *SGPodcastChapterAt(SPTPlayerState *state, NSInteger positionMs) {
    SPTPlayerTrack *track = state.track;
    NSString *uri = SGURIString(track.URI);
    if (![uri hasPrefix:@"spotify:episode:"]) return nil;

    double duration = [state respondsToSelector:@selector(duration)] ? state.duration : 0;
    NSInteger durationMs = duration > 0 ? llround(duration * 1000.0) : 0;
    NSArray<SGPodcastChapter *> *cached = SGPodcastChaptersForURI(uri);
    if (cached != nil) {
        if (!cached.count) return nil;
        if (cached.count == 1 && durationMs > 0) {
            SGPodcastChapter *only = cached.firstObject;
            if (only.startMs <= 1000 && (only.endMs <= 0 || labs(only.endMs - durationMs) <= 2000)) {
                return nil;
            }
        }
        SGPodcastChapter *(^resolve)(SGPodcastChapter *) = ^SGPodcastChapter *(SGPodcastChapter *ch) {
            if (durationMs > ch.startMs && (ch.endMs <= 0 || ch.endMs > durationMs)) {
                SGPodcastChapter *copy = [SGPodcastChapter new];
                copy.title = ch.title;
                copy.startMs = ch.startMs;
                copy.endMs = durationMs;
                return copy;
            }
            return ch;
        };
        if (positionMs < 0) return resolve(cached.firstObject);
        for (SGPodcastChapter *ch in cached) {
            NSInteger endMs = ch.endMs > 0 ? ch.endMs : durationMs;
            if (ch.startMs <= positionMs && (endMs <= 0 || positionMs < endMs)) return resolve(ch);
        }
        SGPodcastChapter *last = cached.lastObject;
        NSInteger lastEndMs = last.endMs > 0 ? last.endMs : durationMs;
        if (positionMs >= last.startMs && (lastEndMs <= 0 || positionMs <= lastEndMs)) return resolve(last);
        return nil;
    }

    NSDictionary *metadata = [track respondsToSelector:@selector(metadata)] ? track.metadata : nil;
    if ([metadata isKindOfClass:NSDictionary.class]) {
        NSInteger startMs = metadataIntMs(metadata, @"chapter.start_position_in_milliseconds");
        NSInteger endMs = metadataIntMs(metadata, @"chapter.end_position_in_milliseconds");
        if (startMs >= 0 && endMs > startMs) {
            if (durationMs > startMs && endMs > durationMs) endMs = durationMs;
            BOOL spansWholeEpisode = startMs <= 1000 && durationMs > 0 && labs(endMs - durationMs) <= 2000;
            if (!spansWholeEpisode && (positionMs < 0 || (positionMs >= startMs && positionMs <= endMs))) {
                SGPodcastChapter *ch = [SGPodcastChapter new];
                id title = metadata[@"chapter.title"];
                ch.title = [title isKindOfClass:NSString.class] ? title : @"";
                ch.startMs = startMs;
                ch.endMs = endMs;
                return ch;
            }
        }
    }
    return nil;
}

@interface SGPodcastChapterWatcher : NSObject <SGPlayerStateObserver>
@end

@implementation SGPodcastChapterWatcher
- (void)playerStateDidChange:(SPTPlayerState *)state {
    NSString *uri = SGURIString(state.track.URI);
    if ([uri hasPrefix:@"spotify:episode:"]) {
        double dur = [state respondsToSelector:@selector(duration)] ? state.duration : 0;
        SGPodcastChapterTrace(@"chapters: state track=%@ dur=%.1fs paused=%d", uri, dur, state.isPaused);
        SGPodcastChaptersPrefetch(uri);
    }
}
@end

__attribute__((constructor)) static void sg_watchPodcastChapters(void) {
    static SGPodcastChapterWatcher *watcher;
    watcher = [SGPodcastChapterWatcher new];
    SGAddPlayerStateObserver(watcher);
    dispatch_async(dispatch_get_main_queue(), ^{
        NSString *uri = SGURIString(SGPlayerState().track.URI);
        if ([uri hasPrefix:@"spotify:episode:"]) SGPodcastChaptersPrefetch(uri);
    });
}

NSString *SGPodcastChaptersDiagnosticsText(void) {
    NSMutableString *out = [NSMutableString string];
    SPTPlayerState *state = SGPlayerState();
    NSString *uri = SGURIString(state.track.URI);
    BOOL isEpisode = [uri hasPrefix:@"spotify:episode:"];
    NSInteger posMs = SGKaraokePositionMs();
    double duration = [state respondsToSelector:@selector(duration)] ? state.duration : 0;
    SPTSleepTimer *native = [state respondsToSelector:@selector(sleepTimer)] ? state.sleepTimer : nil;
    NSInteger nativeType = [native respondsToSelector:@selector(type)] ? native.type : -1;
    NSArray<SGPodcastChapter *> *cached = isEpisode ? SGPodcastChaptersForURI(uri) : nil;
    SGPodcastChapter *cur = isEpisode ? SGPodcastChapterAt(state, posMs) : nil;

    [out appendFormat:@"track=%@ isEpisode=%d dur=%.1fs posMs=%ld paused=%d nativeTimer=%ld\n",
     uri ?: @"(nil)", isEpisode, duration, (long)posMs, state.isPaused, (long)nativeType];
    [out appendFormat:@"cached=%@ currentChapter=%@\n",
     cached ? [NSString stringWithFormat:@"%lu", (unsigned long)cached.count] : @"nil",
     cur ? [NSString stringWithFormat:@"'%@'[%ld..%ld]", cur.title ?: @"", (long)cur.startMs, (long)cur.endMs] : @"nil"];

    NSDictionary *meta = [state.track respondsToSelector:@selector(metadata)] ? state.track.metadata : nil;
    if ([meta isKindOfClass:NSDictionary.class]) {
        NSMutableArray<NSString *> *keys = [NSMutableArray array];
        for (id key in meta.allKeys) {
            if (![key isKindOfClass:NSString.class]) continue;
            NSString *k = key;
            if ([k containsString:@"chapter"] || [k containsString:@"segment"] || [k containsString:@"creator_timestamp"]) {
                id v = meta[k];
                if ([v isKindOfClass:NSNumber.class] || ([v isKindOfClass:NSString.class] && [k containsString:@"position"])) {
                    [keys addObject:[NSString stringWithFormat:@"%@=%@", k, v]];
                } else {
                    [keys addObject:k];
                }
            }
        }
        [keys sortUsingSelector:@selector(compare:)];
        [out appendFormat:@"metadataKeys=[%@]\n", [keys componentsJoinedByString:@", "]];
    }
    [out appendFormat:@"optionsSheetClass=%@\n", NSClassFromString(@"_TtC30PlaybackControl_SleepTimerImpl21OptionsViewController") ? @"found" : @"MISSING"];

    os_unfair_lock_lock(&sg_traceLock);
    NSArray<NSString *> *lines = [sg_traceLines copy];
    os_unfair_lock_unlock(&sg_traceLock);
    if (lines.count) {
        [out appendString:[lines componentsJoinedByString:@"\n"]];
        [out appendString:@"\n"];
    } else {
        [out appendString:@"(no chapter/sleep-timer events recorded this launch)\n"];
    }
    return out;
}
