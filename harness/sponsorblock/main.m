// Submitting and voting, against mock.py: the id rules, the drafts, the two requests and the refusals.
// The server address is build.sh's local mock, never a real server.
#import <Foundation/Foundation.h>
#import "Shared/SponsorBlock/SGSponsorBlockContribute.h"

static int failures;
#define CHECK(condition) do { if (!(condition)) { failures++; printf("FAIL line %d: %s\n", __LINE__, #condition); } } while (0)

static NSString *server;

static NSString *send(NSURLRequest *request) {
    __block BOOL done = NO;
    __block NSString *result = nil;
    SGSponsorBlockSend(request, ^(NSString *refusal) { result = refusal; done = YES; });
    while (!done) [NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
    return result;
}

static NSDictionary *lastPost(void) {
    NSData *data = [NSData dataWithContentsOfURL:[NSURL URLWithString:[server stringByAppendingString:@"/_last"]]];
    return [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
}

static SGSponsorBlockDraft *draft(NSString *category, NSString *action, double start, double end) {
    SGSponsorBlockDraft *made = [SGSponsorBlockDraft new];
    made.category = category;
    made.action = action;
    made.start = start;
    made.end = end;
    return made;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        server = @(argv[1]);
        if (![server hasPrefix:@"http://127.0.0.1:"]) return 2;
        NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
        [defaults removeObjectForKey:SGKeySponsorBlockUserID];
        [defaults removeObjectForKey:SGKeySponsorBlockDrafts];

        // The id: none until asked for, then one that stays; what may be pasted.
        CHECK(SGSponsorBlockUserID() == nil);
        NSString *made = SGSponsorBlockMakeUserID();
        CHECK(made.length == 36 && [made isEqualToString:SGSponsorBlockMakeUserID()]);
        CHECK(!SGSponsorBlockSetUserID(@"too short") && !SGSponsorBlockSetUserID(@"abcdefghijklmnopqrstuvwxyz abcdef"));
        CHECK(!SGSponsorBlockSetUserID([@"" stringByPaddingToLength:64 withString:@"0f" startingAtIndex:0]));   // a public id
        CHECK([SGSponsorBlockUserID() isEqualToString:made]);
        CHECK(SGSponsorBlockSetUserID(@"  abcdefghijklmnopqrstuvwxyz1234\n") && [SGSponsorBlockUserID() isEqualToString:@"abcdefghijklmnopqrstuvwxyz1234"]);
        SGSponsorBlockResetUserID();
        CHECK(SGSponsorBlockUserID() == nil && ![SGSponsorBlockMakeUserID() isEqualToString:made]);

        // Drafts: several to an episode, replaced by identifier, gone only when deleted.
        SGSponsorBlockDraft *first = draft(@"sponsor", @"skip", 10, -1), *second = draft(@"intro", @"mute", 0, 5);
        SGSponsorBlockSaveDraft(first, @"ep");
        SGSponsorBlockSaveDraft(second, @"ep");
        first.end = 20;
        SGSponsorBlockSaveDraft(first, @"ep");
        NSArray<SGSponsorBlockDraft *> *stored = SGSponsorBlockDrafts(@"ep");
        CHECK(stored.count == 2 && [stored[0].identifier isEqualToString:first.identifier] && stored[0].end == 20);
        CHECK([[defaults dictionaryForKey:SGKeySponsorBlockDrafts][@"ep"] count] == 2);
        CHECK(SGSponsorBlockDrafts(@"other").count == 0);
        SGSponsorBlockDeleteDraft(first, @"ep");
        CHECK(SGSponsorBlockDrafts(@"ep").count == 1);
        SGSponsorBlockDeleteDraft(second, @"ep");
        CHECK([defaults dictionaryForKey:SGKeySponsorBlockDrafts][@"ep"] == nil);

        // What the server would refuse.
        CHECK(!SGSponsorBlockDraftProblem(draft(@"sponsor", @"skip", 1, 2), 100));
        CHECK(!SGSponsorBlockDraftProblem(draft(@"sponsor", @"full", -1, -1), 100));
        CHECK(!SGSponsorBlockDraftProblem(draft(@"intro", @"skip", 1, 1.2), 0));
        CHECK(SGSponsorBlockDraftProblem(draft(@"sponsor", @"skip", 1, 1.2), 100));
        CHECK(SGSponsorBlockDraftProblem(draft(@"intro", @"skip", -1, 5), 100));
        CHECK(SGSponsorBlockDraftProblem(draft(@"intro", @"skip", 5, -1), 100));
        CHECK(SGSponsorBlockDraftProblem(draft(@"intro", @"skip", 5, 5), 100));
        CHECK(SGSponsorBlockDraftProblem(draft(@"intro", @"full", 1, 5), 100));
        CHECK(SGSponsorBlockDraftProblem(draft(@"intro", @"skip", 1, 101), 100));

        // A submission as the server reads it. A custom address ending in /api is not doubled.
        NSString *user = SGSponsorBlockUserID(), *slashApi = [server stringByAppendingString:@"/api"];
        CHECK(send(SGSponsorBlockSubmitRequest(slashApi, @"ep", draft(@"sponsor", @"skip", 1.23456, 9), 100, user, @"Vitrine/test")) == nil);
        NSDictionary *post = lastPost(), *body = post[@"body"];
        CHECK([post[@"path"] isEqualToString:@"/api/skipSegments"] && [post[@"agent"] isEqualToString:@"Vitrine/test"]);
        CHECK([body[@"service"] isEqualToString:@"Spotify"] && [body[@"videoID"] isEqualToString:@"ep"]);
        CHECK([body[@"userID"] isEqualToString:user] && [body[@"userAgent"] isEqualToString:@"Vitrine/test"]);
        CHECK([body[@"videoDuration"] doubleValue] == 100);
        NSDictionary *segment = [body[@"segments"] firstObject];
        CHECK(([segment[@"segment"] isEqualToArray:@[@1.235, @9]]));
        CHECK([segment[@"category"] isEqualToString:@"sponsor"] && [segment[@"actionType"] isEqualToString:@"skip"]);
        CHECK(send(SGSponsorBlockSubmitRequest(server, @"ep", draft(@"sponsor", @"full", 3, 4), 0, user, @"Vitrine/test")) == nil);
        body = lastPost()[@"body"];
        CHECK(body[@"videoDuration"] == nil && ([[body[@"segments"] firstObject][@"segment"] isEqualToArray:@[@0, @0]]));

        // Votes go in the query: a type, or a category and no type.
        CHECK(send(SGSponsorBlockVoteRequest(server, @"uuid", SGSponsorBlockVoteUndo, nil, user, @"Vitrine/test")) == nil);
        post = lastPost();
        CHECK(([post[@"query"] isEqualToDictionary:@{@"UUID": @"uuid", @"userID": user, @"type": @"20"}]));
        CHECK(send(SGSponsorBlockVoteRequest(server, @"uuid", SGSponsorBlockVoteWrong, @"intro", user, @"Vitrine/test")) == nil);
        CHECK(([lastPost()[@"query"] isEqualToDictionary:@{@"UUID": @"uuid", @"userID": user, @"category": @"intro"}]));

        // Refusals carry the server's own words and the status.
        SGSponsorBlockDraft *fine = draft(@"sponsor", @"skip", 1, 9);
        NSString *refusal = send(SGSponsorBlockSubmitRequest(server, @"refuse-409", fine, 100, user, @"Vitrine/test"));
        CHECK([refusal isEqualToString:@"Segment has already been submitted before. (409)"]);
        CHECK([send(SGSponsorBlockSubmitRequest(server, @"refuse-403", fine, 100, user, @"Vitrine/test")) containsString:@"mock reason (403)"]);
        CHECK([send(SGSponsorBlockVoteRequest(server, @"refuse-429", SGSponsorBlockVoteRight, nil, user, @"Vitrine/test")) hasSuffix:@"(429)"]);
        CHECK([send(SGSponsorBlockVoteRequest(server, @"uuid", SGSponsorBlockVoteRight, nil, @"short", @"Vitrine/test")) containsString:@"30 characters"]);
        refusal = send(SGSponsorBlockVoteRequest(server, @"refuse-502", SGSponsorBlockVoteRight, nil, user, @"Vitrine/test"));
        CHECK([refusal hasSuffix:@"(502)"] && ![refusal containsString:@"<"]);
        CHECK(send(SGSponsorBlockVoteRequest(@"http://127.0.0.1:1", @"uuid", SGSponsorBlockVoteRight, nil, user, @"Vitrine/test")) != nil);   // nobody there

        [defaults removeObjectForKey:SGKeySponsorBlockUserID];
        [defaults removeObjectForKey:SGKeySponsorBlockDrafts];
        printf(failures ? "%d failed\n" : "all passed\n", failures);
        return failures != 0;
    }
}
