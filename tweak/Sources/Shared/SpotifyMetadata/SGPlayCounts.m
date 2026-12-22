#import "SGPlayCounts.h"
#import "SGExtendedMetadata.h"

// Track.name; OnPlatformReputationTrait's play count.
enum { kTrackName = 2, kReputationPlays = 3 };

NSDictionary<NSString *, NSNumber *> *SGPlayCountsIn(NSData *reply) {
    NSMutableDictionary<NSString *, NSString *> *titles = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSString *, NSNumber *> *plays = [NSMutableDictionary dictionary];
    SGMetadataEach(reply, ^(NSString *uri, uint64_t kind, NSArray<SGPBField *> *message) {
        if (kind == SGMetadataTrack) titles[uri] = SGPBText(SGPBFirst(message, kTrackName));
        SGPBField *count = kind == SGMetadataReputation ? SGPBFirst(message, kReputationPlays) : nil;
        if (count && count.wire == 0 && count.varint) plays[uri] = @(count.varint);
    });
    NSMutableDictionary<NSString *, NSNumber *> *counts = [NSMutableDictionary dictionary];
    [titles enumerateKeysAndObjectsUsingBlock:^(NSString *uri, NSString *title, BOOL *stop) {
        NSNumber *count = plays[uri] ?: @0;
        // 0 stands for not known, and for two of one title that differ.
        counts[title] = !counts[title] || [counts[title] isEqual:count] ? count : @0;
    }];
    [counts removeObjectsForKeys:[counts allKeysForObject:@0]];
    return counts;
}
