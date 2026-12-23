// What Vitrine DJ says before a set: what the set is and which song starts it, in one of its ready-made sentences with
// the names filled in. A sentence is used only
// when what it says is known to be true. Foundation only: harness/vitrine-dj checks it on the Mac.
#import <Foundation/Foundation.h>

typedef NS_OPTIONS(NSUInteger, SGDJFacts) {
    SGDJFactAsked = 1 << 0,        // the set answers a request, and nothing else is said of it
    SGDJFactKnown = 1 << 1,        // songs the listener knows
    SGDJFactMostPlayed = 1 << 2,   // the most played songs of Listening stats
    SGDJFactNew = 1 << 3,          // Discover Weekly or Release Radar
    SGDJFactPopular = 1 << 4,      // a chart
    SGDJFactListed = 1 << 5,       // the name of the playlist is known
    SGDJFactLike = 1 << 6,         // the radio of a song or artist whose name is known
    SGDJFactAround = 1 << 7,       // a song's radio, and the set starts with that song
};

// A sentence in English that fits `facts` and is not `last`. {song}, {artist}, {request}, {playlist} and {seed} stand for names,
// so that each language can put them where they belong. Its translations are in Core/Languages.
NSString *SGDJLine(SGDJFacts facts, NSString *last, double (^random)(void));
// The sentence in pieces, in order: @[text, language] for a name that a voice of `voice` cannot read, as it is written in
// another script ("热恋冰淇淋" in an English sentence), else @[text].
NSArray<NSArray<NSString *> *> *SGDJPieces(NSString *line, NSDictionary<NSString *, NSString *> *names, NSString *voice);
// A song's title as one says it: "Creep", not "Creep - 2017 Remaster" or "Creep (feat. X)".
NSString *SGDJSpokenTitle(NSString *title);
// "pt" of "pt-BR".
NSString *SGDJBaseOf(NSString *language);
// Every sentence, for the harness.
NSArray<NSString *> *SGDJLines(void);
// When the singing starts, in seconds, in Spotify's answer to color-lyrics/v2/track/<id>; -1 when it does not say.
double SGDJSingingStart(id json);
