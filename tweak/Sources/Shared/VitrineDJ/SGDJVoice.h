// Vitrine DJ's voice: before a set, one of its sentences (SGDJLines.h) in Apple's speech synthesis. It is said over the
// first bars of the set's first song when it ends before the singing starts. Else the song is silent under it, and
// starts over after it (SGDJTalk.h). A set that is not announced has a line in the log that says why.
#import <Foundation/Foundation.h>
#import "SGDJLines.h"
@class SPTPlayerState;

// Starts the speech engine, once a launch: the first sentence takes up to 2 s with it, and a later one 0.2 s. Main queue.
void SGDJVoiceWake(void);
// Makes the sentence for a set that starts with `song`. `names` holds what the listener asked for ("request"), the name of
// the set's playlist ("playlist") and that of the song or artist whose radio it is ("seed"), as far as `facts` need them.
// `ready`, for a set that waits for it, runs once the sentence is there or will not be, after 3 s at the latest. A later one is still
// said when it comes in the song's first seconds. Main queue.
void SGDJAnnounce(NSString *song, SGDJFacts facts, NSDictionary<NSString *, NSString *> *names, void (^ready)(void));
// What plays now, nil when it is not the DJ's: says the sentence when its song plays, and ends it with the song or a
// pause. Main queue.
void SGDJVoiceFollow(SPTPlayerState *state);
