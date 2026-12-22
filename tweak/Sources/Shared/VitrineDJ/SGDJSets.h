// What Vitrine DJ plays next: which of its sources a set comes from, and which songs of it. Foundation only, so the
// Mac harness (harness/vitrine-dj) builds it as the tweak does.
#import <Foundation/Foundation.h>

typedef NS_ENUM(NSInteger, SGDJKind) {
    SGDJKindNow,        // daylist
    SGDJKindFamiliar,   // On Repeat, Repeat Rewind, Your Top Songs, the most played songs of Listening stats
    SGDJKindNew,        // Discover Weekly, Release Radar, radio of familiar songs
    SGDJKindMix,        // Daily Mixes, and the mood, genre, artist, decade and activity mixes
    SGDJKindPopular,    // Today's Top Hits, Mega Hit Mix, Top Tracks of 2026
};

enum { SGDJSetSize = 5, SGDJSetMinimum = 3 };

@interface SGDJSource : NSObject
+ (instancetype)source:(NSString *)uri kind:(SGDJKind)kind;
@property (nonatomic, copy) NSString *uri;   // what Spotify lists the songs of: a playlist, a station or a search
@property (nonatomic) SGDJKind kind;
@property (nonatomic, copy) NSArray<NSString *> *tracks;   // nil until loaded
@property (nonatomic, copy) NSString *first;   // starts the source's first set, played lately or not
@property (nonatomic) double share;   // its chance beside the others of its kind, 1 unless set
@property (nonatomic) BOOL ordered;   // an album, played from its start in its order
@property (nonatomic) BOOL spent;   // too few songs left that were not played lately
@property (nonatomic) BOOL missed;   // did not load for the set being picked
@end

// The source of set number `set` (from 0): the kinds take turns, a kind with no source left is passed over, and the
// source of the last set comes again only when it is the only one. `share` and `taste` weigh the sources of one
// kind, each point of `taste` doubling the chance. `random` answers 0 up to 1. Nil when every source is spent or missed.
SGDJSource *SGDJNextSource(NSArray<SGDJSource *> *sources, NSUInteger set, NSString *last,
                           NSDictionary<NSString *, NSNumber *> *taste, double (^random)(void));
// Up to SGDJSetSize of the source's songs, none of them in `recent`; empty when fewer than SGDJSetMinimum are left. Takes what
// `first` and `ordered` ask for off the source.
NSArray<NSString *> *SGDJPickSongs(SGDJSource *source, NSSet<NSString *> *recent, double (^random)(void));
// The radio that a set from `known`, a source of familiar songs, brings: of `heard`, a song played to its end in this
// session, or of a song of `known` that was not played lately, which then opens the radio's first set. Nil when there is
// neither.
SGDJSource *SGDJRadio(SGDJSource *known, NSSet<NSString *> *recent, NSString *heard, double (^random)(void));
// The source's taste after one of its songs was left: a skip costs more than a finish earns, within -3 to 3.
double SGDJTasteAfter(double taste, BOOL skipped);
// The songs of a context-resolve answer, in its order, each once.
NSArray<NSString *> *SGDJTracksIn(id json);
// The playlists of a Made For You section.
NSArray<NSString *> *SGDJPlaylistsIn(id json);
// The playlists of a search answer that Spotify made for this listener alone, in its order. Their ids start with
// 37i9dQZEVX (Your Top Songs 2025 and 2026, read 2026-12-22); other listeners' copies and Spotify's public ones do not.
NSArray<NSString *> *SGDJOwnPlaylistsIn(NSData *answer);
