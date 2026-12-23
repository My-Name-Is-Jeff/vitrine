// Vitrine DJ's voice: before a set, one of its sentences (SGDJLines.h) in Apple's speech synthesis, over the first bars
// of the set's first song. It is left out where it would talk over the singing.
#import <Foundation/Foundation.h>
#import "SGDJLines.h"
@class SPTPlayerState;

// Makes the sentence for a set that starts with `song`. `names` holds what the listener asked for ("request") and the
// name of the set's playlist ("playlist"), as far as `facts` need them. Main queue.
void SGDJAnnounce(NSString *song, SGDJFacts facts, NSDictionary<NSString *, NSString *> *names);
// What plays now, nil when it is not the DJ's: says the sentence when its song plays, and ends it with the song or a
// pause. Main queue.
void SGDJVoiceFollow(SPTPlayerState *state);
