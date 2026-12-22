// Submitting and voting on SponsorBlock: the private user id, the drafts and the two requests. Foundation
// only, so harness/sponsorblock builds it for the Mac against a mock server.
// Request shapes adapted from EeveeSpotify Reincarnated's SponsorBlockReporter (GPL-3.0); the rules are
// SponsorBlockServer's (postSkipSegments.ts, voteOnSponsorTime.ts).
#import <Foundation/Foundation.h>

#define SGKeySponsorBlockContribute @"spotifyglass.sponsorblock.contribute"   // off until switched on
// Both are this install's (SGPrefsKeyIsInstallState): a settings export never carries them.
#define SGKeySponsorBlockUserID     @"spotifyglass.sponsorblock.userID"
#define SGKeySponsorBlockDrafts     @"spotifyglass.sponsorblock.drafts"

typedef NS_ENUM(NSInteger, SGSponsorBlockVote) {
    SGSponsorBlockVoteWrong = 0,
    SGSponsorBlockVoteRight = 1,
    SGSponsorBlockVoteUndo = 20,
};

// A segment marked and not yet sent. A time below 0 is not marked yet.
@interface SGSponsorBlockDraft : NSObject
@property (nonatomic, copy) NSString *identifier;
@property (nonatomic) double start, end;
@property (nonatomic, copy) NSString *category, *action;   // action: skip, mute or full
@end

// The actions the server takes for a category; the first is the usual one.
NSArray<NSString *> *SGSponsorBlockActions(NSString *category);

// The private id, never logged or shown. Nil until the first submission or vote makes one.
NSString *SGSponsorBlockUserID(void);
NSString *SGSponsorBlockMakeUserID(void);       // the stored one, or a new one stored now
BOOL SGSponsorBlockUserIDIsValid(NSString *text);
BOOL SGSponsorBlockSetUserID(NSString *text);   // NO, and nothing stored, for an invalid one
void SGSponsorBlockResetUserID(void);

// Oldest first. Saving replaces the draft with the same identifier.
NSArray<SGSponsorBlockDraft *> *SGSponsorBlockDrafts(NSString *episodeID);
void SGSponsorBlockSaveDraft(SGSponsorBlockDraft *draft, NSString *episodeID);
void SGSponsorBlockDeleteDraft(SGSponsorBlockDraft *draft, NSString *episodeID);
// Why the server would refuse the draft, in English, or nil. `duration` 0 is unknown.
NSString *SGSponsorBlockDraftProblem(SGSponsorBlockDraft *draft, double duration);

NSURLRequest *SGSponsorBlockSubmitRequest(NSString *server, NSString *episodeID, SGSponsorBlockDraft *draft,
                                          double duration, NSString *userID, NSString *userAgent);
// A vote of `type`, or, with a category, a vote to move the segment there.
NSURLRequest *SGSponsorBlockVoteRequest(NSString *server, NSString *uuid, SGSponsorBlockVote type, NSString *category,
                                        NSString *userID, NSString *userAgent);

// Sends once, with no retry. On the main queue: nil when the server accepted it, else its own reason.
void SGSponsorBlockSend(NSURLRequest *request, void (^completion)(NSString *refusal));
