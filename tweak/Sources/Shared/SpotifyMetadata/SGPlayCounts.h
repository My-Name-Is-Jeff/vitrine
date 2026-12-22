// How often each track was played on Spotify, out of a reply with each track's SGMetadataTrack and SGMetadataReputation
// (SGExtendedMetadata.h). The count is OnPlatformReputationTrait's field 3: for "Espresso" it was 3,294,567,486, the number
// Spotify's own artist page showed (9.1.78, 2026-12-21). Foundation only, for harness/haptics/track.m.
#import <Foundation/Foundation.h>

// By the track's title, as a row of the album shows it. Two tracks of one title with different counts are both left out,
// since a row cannot be told from the other's by its title.
NSDictionary<NSString *, NSNumber *> *SGPlayCountsIn(NSData *reply);
