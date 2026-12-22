// Who sings when, from the song's lyrics: which stretches Karaoke takes the vocals out of when the user sings one part
// of a duet or wants the backing vocals kept, and the long breaks the voice model can rest through. Only lyrics with
// times say so; the sides of a duet and the backing vocals are the source's (SGKaraokeLine's align, voice and backing).
// All times in milliseconds of the song, as index sets.
#import <Foundation/Foundation.h>

@class SGKaraokeLine;

// The part the user sings: every voice, or one side of a duet as the lyrics lay it out. A song whose lyrics have one
// side is every voice whatever is chosen.
typedef NS_ENUM(NSInteger, SGSingPart) { SGSingPartAll, SGSingPartFirst, SGSingPartSecond };

// When the user's part is sung, a little early and late so its first and last sounds are in it; nil without times.
NSIndexSet *SGSingMine(NSArray<SGKaraokeLine *> *lines, SGSingPart part, BOOL keepBacking);
// When only what stays is sung: the other side's lines, and the backing vocals with `keepBacking`. Never in `mine`.
NSIndexSet *SGSingOthers(NSArray<SGKaraokeLine *> *lines, SGSingPart part, BOOL keepBacking, NSIndexSet *mine);
// The ms after `ms` at which `set` next begins or ends; -1 for never.
NSInteger SGSingNextTurn(NSIndexSet *set, NSInteger ms);
// The long break `ms` is in, or the next one: a stretch with none of `mine`, well clear of the singing around it and of
// the song's ends, where a crossfade plays another song. Length 0 for none.
NSRange SGSingBreak(NSIndexSet *mine, NSInteger ms, NSInteger duration);
