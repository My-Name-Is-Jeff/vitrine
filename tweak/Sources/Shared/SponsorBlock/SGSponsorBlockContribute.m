// See SGSponsorBlockContribute.h.
#import "SGSponsorBlockContribute.h"

@implementation SGSponsorBlockDraft
- (instancetype)init {
    if (!(self = [super init])) return nil;
    _identifier = NSUUID.UUID.UUIDString;
    _start = _end = -1;
    _category = @"sponsor";
    _action = @"skip";
    return self;
}
@end

NSArray<NSString *> *SGSponsorBlockActions(NSString *category) {
    if ([category isEqualToString:@"sponsor"] || [category isEqualToString:@"selfpromo"]) return @[@"skip", @"mute", @"full"];
    if ([category isEqualToString:@"exclusive_access"]) return @[@"full"];
    return @[@"skip", @"mute"];
}

#pragma mark - the user id

static NSString *origin(NSString *server) {
    NSURLComponents *parts = [NSURLComponents componentsWithString:server];
    NSString *scheme = parts.scheme.lowercaseString;
    NSNumber *port = parts.port ?: ([scheme isEqualToString:@"http"] ? @80 : @443);
    return [NSString stringWithFormat:@"%@://%@:%@", scheme, parts.host.lowercaseString, port];
}

NSString *SGSponsorBlockServerName(NSString *server) {
    NSURLComponents *parts = [NSURLComponents componentsWithString:server];
    BOOL usual = !parts.port || parts.port.intValue == ([parts.scheme.lowercaseString isEqualToString:@"http"] ? 80 : 443);
    return usual ? parts.host.lowercaseString : [NSString stringWithFormat:@"%@:%@", parts.host.lowercaseString, parts.port];
}

static NSDictionary *userIDs(void) {
    return [NSUserDefaults.standardUserDefaults dictionaryForKey:SGKeySponsorBlockUserIDs] ?: @{};
}

NSString *SGSponsorBlockUserID(NSString *server) {
    NSString *stored = userIDs()[origin(server)];
    return SGSponsorBlockUserIDIsValid(stored) ? stored : nil;
}

static NSString *otherOrigin(NSString *server) {
    if (SGSponsorBlockUserID(server)) return nil;
    NSString *last = [NSUserDefaults.standardUserDefaults stringForKey:SGKeySponsorBlockUserIDServer];
    return userIDs()[last] ? last : userIDs().allKeys.firstObject;
}

NSString *SGSponsorBlockOtherUserIDServer(NSString *server) {
    NSString *other = otherOrigin(server);
    return other ? SGSponsorBlockServerName(other) : nil;
}

static void storeUserID(NSString *userID, NSString *server) {
    NSMutableDictionary *all = [userIDs() mutableCopy];
    all[origin(server)] = userID;
    [NSUserDefaults.standardUserDefaults setObject:all forKey:SGKeySponsorBlockUserIDs];
    if (userID) [NSUserDefaults.standardUserDefaults setObject:origin(server) forKey:SGKeySponsorBlockUserIDServer];
}

void SGSponsorBlockUseOtherUserID(NSString *server) {
    NSString *other = otherOrigin(server);
    if (other) storeUserID(userIDs()[other], server);
}

// The server takes 30 characters or more and ignores shorter ids without a word. 64 hex digits is the
// public id (the private one hashed), which would submit as somebody new.
BOOL SGSponsorBlockUserIDIsValid(NSString *text) {
    if (text.length < 30 || text.length > 128) return NO;
    if ([text rangeOfCharacterFromSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].location != NSNotFound) return NO;
    NSCharacterSet *notHex = [NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdef"].invertedSet;
    return text.length != 64 || [text rangeOfCharacterFromSet:notHex].location != NSNotFound;
}

BOOL SGSponsorBlockSetUserID(NSString *text, NSString *server) {
    NSString *trimmed = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!SGSponsorBlockUserIDIsValid(trimmed)) return NO;
    storeUserID(trimmed, server);
    return YES;
}

NSString *SGSponsorBlockMakeUserID(NSString *server) {
    NSString *stored = SGSponsorBlockUserID(server);
    if (stored) return stored;
    static const char characters[] = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789";
    NSMutableString *made = [NSMutableString stringWithCapacity:36];
    for (int i = 0; i < 36; i++) [made appendFormat:@"%c", characters[arc4random_uniform(sizeof(characters) - 1)]];
    storeUserID(made, server);
    return made;
}

void SGSponsorBlockResetUserID(NSString *server) {
    storeUserID(nil, server);
}

#pragma mark - drafts

// The overlay asks on layout passes, so what is stored is read once and kept; only storeDrafts writes it.
static NSDictionary *sg_drafts;

static NSDictionary *allDrafts(void) {
    if (!sg_drafts) sg_drafts = [NSUserDefaults.standardUserDefaults dictionaryForKey:SGKeySponsorBlockDrafts] ?: @{};
    return sg_drafts;
}

NSArray<SGSponsorBlockDraft *> *SGSponsorBlockDrafts(NSString *episodeID) {
    NSMutableArray<SGSponsorBlockDraft *> *drafts = [NSMutableArray array];
    NSArray *stored = episodeID ? allDrafts()[episodeID] : nil;
    if (![stored isKindOfClass:NSArray.class]) return drafts;
    for (NSDictionary *entry in stored) {
        if (![entry isKindOfClass:NSDictionary.class]) continue;
        SGSponsorBlockDraft *draft = [SGSponsorBlockDraft new];
        draft.identifier = entry[@"id"];
        draft.start = [entry[@"start"] doubleValue];
        draft.end = [entry[@"end"] doubleValue];
        draft.category = entry[@"category"];
        draft.action = entry[@"action"];
        [drafts addObject:draft];
    }
    return drafts;
}

static void storeDrafts(NSArray<SGSponsorBlockDraft *> *drafts, NSString *episodeID) {
    NSMutableDictionary *all = [allDrafts() mutableCopy];
    NSMutableArray *entries = [NSMutableArray array];
    for (SGSponsorBlockDraft *draft in drafts) {
        [entries addObject:@{@"id": draft.identifier, @"start": @(draft.start), @"end": @(draft.end),
                             @"category": draft.category, @"action": draft.action}];
    }
    all[episodeID] = entries.count ? entries : nil;
    sg_drafts = all;
    [NSUserDefaults.standardUserDefaults setObject:all forKey:SGKeySponsorBlockDrafts];
}

static void replaceDraft(SGSponsorBlockDraft *draft, NSString *episodeID, BOOL keep) {
    if (!episodeID.length) return;
    NSMutableArray<SGSponsorBlockDraft *> *drafts = [SGSponsorBlockDrafts(episodeID) mutableCopy];
    NSUInteger index = [drafts indexOfObjectPassingTest:^BOOL(SGSponsorBlockDraft *other, NSUInteger i, BOOL *stop) {
        return [other.identifier isEqualToString:draft.identifier];
    }];
    if (index != NSNotFound) [drafts removeObjectAtIndex:index];
    if (keep) [drafts insertObject:draft atIndex:index == NSNotFound ? drafts.count : index];
    storeDrafts(drafts, episodeID);
}

void SGSponsorBlockSaveDraft(SGSponsorBlockDraft *draft, NSString *episodeID) {
    replaceDraft(draft, episodeID, YES);
}

void SGSponsorBlockDeleteDraft(SGSponsorBlockDraft *draft, NSString *episodeID) {
    replaceDraft(draft, episodeID, NO);
}

NSString *SGSponsorBlockDraftProblem(SGSponsorBlockDraft *draft, double duration) {
    if (![SGSponsorBlockActions(draft.category) containsObject:draft.action]) return @"This category does not allow this action";
    if ([draft.action isEqualToString:@"full"]) return nil;
    if (draft.start < 0) return @"Mark the start";
    if (draft.end < 0) return @"Mark the end";
    if (draft.end <= draft.start) return @"The end must be after the start";
    if ([draft.category isEqualToString:@"sponsor"] && [draft.action isEqualToString:@"skip"] && draft.end - draft.start < 1) {
        return @"A sponsor segment must be at least 1 second long";
    }
    if (duration > 0 && draft.end > duration + 0.5) return @"The end is past the end of the episode";
    return nil;
}

#pragma mark - the requests

// A custom server's own path stays in front, and one saved with its /api is not asked for /api twice.
static NSMutableURLRequest *post(NSString *server, NSString *path, NSArray<NSURLQueryItem *> *query, NSString *userAgent) {
    NSURLComponents *components = [NSURLComponents componentsWithString:server];
    NSString *base = components.path;
    if ([base hasSuffix:@"/api"]) base = [base substringToIndex:base.length - 4];
    components.path = [base stringByAppendingString:path];
    components.queryItems = query;
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:components.URL];
    request.HTTPMethod = @"POST";
    [request setValue:userAgent forHTTPHeaderField:@"User-Agent"];
    return request;
}

static double milliseconds(double seconds) {
    return round(seconds * 1000) / 1000;
}

NSURLRequest *SGSponsorBlockSubmitRequest(NSString *server, NSString *episodeID, SGSponsorBlockDraft *draft,
                                          double duration, NSString *userAgent) {
    NSString *userID = SGSponsorBlockUserID(server);
    if (!userID) return nil;
    // A segment over the whole episode is sent as 0 to 0.
    BOOL full = [draft.action isEqualToString:@"full"];
    NSMutableDictionary *body = [@{
        @"service": @"Spotify",
        @"videoID": episodeID,
        @"userID": userID,
        @"userAgent": userAgent,
        @"segments": @[@{
            @"segment": full ? @[@0, @0] : @[@(milliseconds(draft.start)), @(milliseconds(draft.end))],
            @"category": draft.category,
            @"actionType": draft.action,
        }],
    } mutableCopy];
    if (duration > 0) body[@"videoDuration"] = @(milliseconds(duration));
    NSMutableURLRequest *request = post(server, @"/api/skipSegments", nil, userAgent);
    [request setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    request.HTTPBody = [NSJSONSerialization dataWithJSONObject:body options:0 error:nil];
    return request;
}

NSURLRequest *SGSponsorBlockVoteRequest(NSString *server, NSString *uuid, SGSponsorBlockVote type, NSString *category,
                                        NSString *userAgent) {
    NSString *userID = SGSponsorBlockUserID(server);
    if (!userID) return nil;
    // The server reads a vote from the query alone. A category vote carries no type.
    return post(server, @"/api/voteOnSponsorTime", @[
        [NSURLQueryItem queryItemWithName:@"UUID" value:uuid],
        [NSURLQueryItem queryItemWithName:@"userID" value:userID],
        category ? [NSURLQueryItem queryItemWithName:@"category" value:category]
                 : [NSURLQueryItem queryItemWithName:@"type" value:@(type).stringValue],
    ], userAgent);
}

// A redirect would carry the private id, in the URL or the body, to wherever the server names.
@interface SGSponsorBlockNoRedirect : NSObject <NSURLSessionTaskDelegate>
@end
@implementation SGSponsorBlockNoRedirect
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task willPerformHTTPRedirection:(NSHTTPURLResponse *)response
        newRequest:(NSURLRequest *)request completionHandler:(void (^)(NSURLRequest *))completionHandler {
    completionHandler(nil);
}
@end

void SGSponsorBlockSend(NSURLRequest *request, void (^completion)(NSString *refusal)) {
    if (!request) {
        dispatch_async(dispatch_get_main_queue(), ^{ completion(@"No private ID for this server"); });
        return;
    }
    static NSURLSession *session;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSURLSessionConfiguration *configuration = NSURLSessionConfiguration.ephemeralSessionConfiguration;
        configuration.timeoutIntervalForRequest = 15;
        session = [NSURLSession sessionWithConfiguration:configuration delegate:[SGSponsorBlockNoRedirect new] delegateQueue:nil];
    });
    [[session dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSString *refusal = nil;
        NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
        if (error) {
            refusal = error.localizedDescription;
        } else if (status < 200 || status >= 300) {
            // The server answers a refusal in plain text. A proxy's error page is not a reason.
            NSString *text = [[[NSString alloc] initWithData:data ?: NSData.data encoding:NSUTF8StringEncoding]
                              stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
            if (!text.length || [text hasPrefix:@"<"]) text = [NSHTTPURLResponse localizedStringForStatusCode:status];
            if (text.length > 1000) text = [text substringToIndex:1000];
            refusal = [NSString stringWithFormat:@"%@ (%ld)", text, (long)status];
        }
        dispatch_async(dispatch_get_main_queue(), ^{ completion(refusal); });
    }] resume];
}
