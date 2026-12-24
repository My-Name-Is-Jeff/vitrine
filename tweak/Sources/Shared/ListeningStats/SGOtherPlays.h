// The songs of the account's own list of recent plays that this phone's log does not have: what other devices played. The
// list (spotify:list:recents:page, a playlist message) says of a song when the next one took its place, and neither how
// long it was heard nor where. What is read of it is kept in a file beside the log, as the list lets go of songs, and
// playsBeside: works out the plays each time, so turning the switch off or importing an export later leaves nothing behind.
// Foundation only, so the Mac harness (harness/listening-stats) runs it.
//
// The file is text, a line for each thing learned, appended to:
//     played <tab> at <tab> uri                                         a song or an episode of the list
//     song <tab> uri <tab> length in ms <tab> title <tab> artist <tab> album
//     left <tab> at                                                     this phone's player went on from a song
//     erased <tab> at                                                   the history was erased; nothing up to then counts
//
// Threading: an SGOtherPlays belongs to its log's queue (SGPlayLog's others). The parsers are pure.
#import <Foundation/Foundation.h>
#import "SGPlayLog.h"

@interface SGListedPlay : NSObject
@property (nonatomic) int64_t at;   // Unix seconds, when what played next took its place
@property (nonatomic, copy) NSString *uri;
@end

// The songs and episodes in the server's reply; nil when it is not that list or holds none.
NSArray<SGListedPlay *> *SGListedPlaysIn(NSData *reply);

@interface SGSongName : NSObject
@property (nonatomic) int64_t ms;   // the song's length, 0 when not known
@property (nonatomic, copy) NSString *title, *artist, *album;
@end

// What a reply to SGMetadataRequest says of each track, by URI.
NSDictionary<NSString *, SGSongName *> *SGSongNamesIn(NSData *reply);

@interface SGOtherPlays : NSObject
- (instancetype)initWithPath:(NSString *)path;
// Keeps the ones not here yet, and answers how many that was.
- (NSUInteger)take:(NSArray<SGListedPlay *> *)listed;
// The songs that can be plays and have no name yet, which playsBeside: leaves out until name: brings it.
- (NSArray<NSString *> *)unnamed;
- (void)name:(NSDictionary<NSString *, SGSongName *> *)songs;
- (void)leftAt:(int64_t)at;
// The plays that are none of `own`, the log's. A song of the list is one of the log's when:
//   - this phone's player went on from a song in that same moment, or a play of the log ended then, whatever the address,
//     as Spotify can list a song under another one;
//   - the log has a play of the same song within 90 s, or since the song listed before it, which a pause makes longer.
// What was played between the first and the last play of an export of Spotify's is in that export, from every device.
// How long a song was heard is the time since the song before it. Under 30 s it was skipped and is no play. As long as the
// song, it was heard to its end; shorter, it was left early. Longer means a pause or a break: the play counts with no
// listening time, at the moment the song would have ended, as nobody knows which of those hours it was heard in.
- (NSArray<SGPlay *> *)playsBeside:(NSArray<SGPlay *> *)own;
- (void)eraseAt:(int64_t)now;
// Lets go of what was read from the file; the next ask reads it again.
- (void)forget;
@end
