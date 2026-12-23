// Vitrine DJ's voice: records what is said before a set (SGDJLines.h) with Apple's speech synthesis. SGDJShow.h decides when it is
// said.
#import <Foundation/Foundation.h>
#import "SGDJLines.h"
#import "SGDJShow.h"

// Why nothing is said now, nil when something can be.
NSString *SGDJVoiceSilence(void);
// Starts the speech engine, once a launch: the first sentence takes up to 2 s with it, and a later one 0.2 s. Main queue.
void SGDJVoiceWake(void);
// Fills in the introduction of `set` and the start of its first song's singing. `names` holds those that SGDJFactsOf added for
// `facts`, and {song} and {artist} when they are known: else Spotify is asked. The clip stays nil when it could not be made. Main queue.
void SGDJRecord(SGDJSet *set, SGDJFacts facts, NSDictionary<NSString *, NSString *> *names, dispatch_block_t done);
