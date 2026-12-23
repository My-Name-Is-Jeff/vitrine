// What Vitrine DJ says before a set: what the set is, then which song starts it, each in one of its ready-made lines with
// the names filled in. A line is used only when what it says is known to be true. Foundation only: harness/vitrine-dj checks
// it on the Mac.
#import <Foundation/Foundation.h>
#import "SGDJSets.h"
@class SGPlay;

typedef NS_OPTIONS(NSUInteger, SGDJFacts) {
    SGDJFactAsked = 1 << 0,        // the set answers a request, and nothing else is said of it
    SGDJFactKnown = 1 << 1,        // songs the listener knows
    SGDJFactMostPlayed = 1 << 2,   // the most played songs of Listening stats
    SGDJFactNew = 1 << 3,          // Discover Weekly or Release Radar
    SGDJFactPopular = 1 << 4,      // a chart
    SGDJFactListed = 1 << 5,       // the name of the playlist is known, and it is no mix
    SGDJFactDecade = 1 << 6,       // the mix of a decade
    SGDJFactPast = 1 << 7,         // which is not the present one
    SGDJFactGenre = 1 << 8,        // the mix of a genre
    SGDJFactMood = 1 << 9,         // the mix of a mood or an activity
    SGDJFactUsual = 1 << 10,       // a mix close to what the listener plays, of which nothing else can be said
    SGDJFactLike = 1 << 11,        // the radio of a song or artist whose name is known, or an artist's mix
    SGDJFactListening = 1 << 12,   // and the listener played that one lately (SGDJListened)
    SGDJFactAround = 1 << 13,      // a song's radio, and the set starts with that song
};

// What is true of a set of `source` that starts with `song`. `asked` is for a request of the listener's, `listened` is SGDJListened's
// answer, and `year` is the present one. Adds the names that the lines for these facts have places for to `names`.
SGDJFacts SGDJFactsOf(SGDJSource *source, BOOL asked, NSString *song, NSSet<NSString *> *listened, NSInteger year, NSMutableDictionary<NSString *, NSString *> *names);
// What a mix is about, taken out of its name: "Rock" of "Rock Mix", and the number alone of "60s Mix", since other languages write
// something else after it. Nil when the name has another form, as it can in another language. The DJ never says "Mix".
NSString *SGDJTopic(SGDJAbout about, NSString *name);
// The addresses of the songs and the names of the artists that the listener played three times or more in the 7 days before `now`
// (Unix seconds). Once can be chance, or a song of the DJ's own, and what is older is not "lately".
NSSet<NSString *> *SGDJListened(NSArray<SGPlay *> *plays, int64_t now);
// What the DJ says, a line in English for each part: what the set is, and its first song. None of them is in `last`, what it said
// before. {song}, {artist}, {request}, {playlist}, {decade}, {genre}, {mood} and {seed} stand for names, so that each language
// can put them where they belong. The translations are in Core/Languages.
NSArray<NSString *> *SGDJIntroduction(SGDJFacts facts, NSArray<NSString *> *last, double (^random)(void));
// What is said before the introduction of a set, or while it is not ready yet.
typedef NS_ENUM(NSInteger, SGDJLead) {
    SGDJLeadGreeting,   // the DJ has not played for a while
    SGDJLeadChange,     // the listener left the set before, and something else comes
    SGDJLeadRequest,    // what the listener asked for is looked up
};
enum { SGDJLeads = SGDJLeadRequest + 1 };
// A line in English for `lead`, not the one of it that was said before.
NSString *SGDJLeadLine(SGDJLead lead, NSString *last, double (^random)(void));
// Every line of `lead`, for the harness.
NSArray<NSString *> *SGDJLeadLines(SGDJLead lead);
// The sentence in pieces, in order: @[text, language] for a name that a voice of `voice` cannot read, as it is written in
// another script ("热恋冰淇淋" in an English sentence), else @[text].
NSArray<NSArray<NSString *> *> *SGDJPieces(NSString *line, NSDictionary<NSString *, NSString *> *names, NSString *voice);
// A song's title as one says it: "Creep", not "Creep - 2017 Remaster" or "Creep (feat. X)".
NSString *SGDJSpokenTitle(NSString *title);
// "pt" of "pt-BR".
NSString *SGDJBaseOf(NSString *language);
// Every line that says what a set is, and every one that brings in its first song, for the harness.
NSArray<NSString *> *SGDJSetLines(void);
NSArray<NSString *> *SGDJFirstSongLines(void);
// When the singing starts, in seconds, in Spotify's answer to color-lyrics/v2/track/<id>; -1 when it does not say.
double SGDJSingingStart(id json);
