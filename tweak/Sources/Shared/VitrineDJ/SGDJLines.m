#import "SGDJLines.h"
#import <NaturalLanguage/NaturalLanguage.h>

typedef struct { SGDJFacts needs; __unsafe_unretained NSString *text; } Line;
// Each says what the set is, then which song starts it, in sentences of their own. Those that need nothing are for a set of which nothing is known.
// Every fact has two or more, so that none comes twice in a row.
static const Line kLines[] = {
    {0, @"Let's start a new set. First up, {song} by {artist}."},
    {0, @"Here's a new set. First, {song} by {artist}."},
    {0, @"Time for a new set. We start with {song} by {artist}."},
    {SGDJFactAsked, @"You asked for {request}. We start with {song} by {artist}."},
    {SGDJFactAsked, @"Here's what I found for {request}. First, {song} by {artist}."},
    {SGDJFactKnown, @"Here are a few songs you already know. First, {song} by {artist}."},
    {SGDJFactKnown, @"Back to something familiar. We start with {song} by {artist}."},
    {SGDJFactMostPlayed, @"Here are some of your most played songs. First, {song} by {artist}."},
    {SGDJFactMostPlayed, @"Let's hear the songs you play a lot. We start with {song} by {artist}."},
    {SGDJFactNew, @"Time for something new. We start with {song} by {artist}."},
    {SGDJFactNew, @"Here are some songs you may not have heard yet. First, {song} by {artist}."},
    {SGDJFactNew, @"Let's find something new. First up, {artist} with {song}."},
    {SGDJFactPopular, @"Here's what a lot of people are playing. First, {song} by {artist}."},
    {SGDJFactPopular, @"On to something popular. We start with {song} by {artist}."},
    {SGDJFactListed, @"This set comes from {playlist}. First, {song} by {artist}."},
    {SGDJFactListed, @"Let's hear some of {playlist}. We start with {song} by {artist}."},
    {SGDJFactLike, @"Here's more like {seed}. First up, {song} by {artist}."},
    {SGDJFactLike, @"If you like {seed}, this is for you. We start with {song} by {artist}."},
    {SGDJFactLike, @"Here are some songs in the style of {seed}. First, {song} by {artist}."},
    {SGDJFactAround, @"Let's build a set around one song. It's {song} by {artist}."},
    {SGDJFactAround, @"Here's one song, and more like it. First, {song} by {artist}."},
};
enum { kLineCount = sizeof kLines / sizeof kLines[0] };

NSArray<NSString *> *SGDJLines(void) {
    NSMutableArray *all = [NSMutableArray array];
    for (NSUInteger i = 0; i < kLineCount; i++) [all addObject:kLines[i].text];
    return all;
}

NSString *SGDJLine(SGDJFacts facts, NSString *last, double (^random)(void)) {
    NSMutableArray<NSString *> *able = [NSMutableArray array];
    for (NSUInteger i = 0; i < kLineCount; i++) {
        SGDJFacts needs = kLines[i].needs;
        BOOL fits = facts & SGDJFactAsked ? needs == SGDJFactAsked : needs ? (needs & facts) != 0 : !facts;
        if (fits && ![kLines[i].text isEqualToString:last]) [able addObject:kLines[i].text];
    }
    return able[MIN((NSUInteger)(random() * able.count), able.count - 1)];
}

NSString *SGDJBaseOf(NSString *language) { return [language componentsSeparatedByString:@"-"].firstObject; }

// The language of a name in a script of its own, nil for one in Latin letters, which every voice reads.
static NSString *scriptOf(NSString *name) {
    static NSCharacterSet *other;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableCharacterSet *letters = [NSCharacterSet.letterCharacterSet mutableCopy];
        [letters removeCharactersInRange:NSMakeRange(0, 0x370)];          // Latin
        [letters removeCharactersInRange:NSMakeRange(0x1E00, 0x100)];     // Latin with two accents, as in Vietnamese
        [letters removeCharactersInRange:NSMakeRange(0xFF21, 0x3A)];      // full-width Latin
        other = letters;
    });
    return [name rangeOfCharacterFromSet:other].location == NSNotFound ? nil : [NLLanguageRecognizer dominantLanguageForString:name];
}

NSArray<NSArray<NSString *> *> *SGDJPieces(NSString *line, NSDictionary<NSString *, NSString *> *names, NSString *voice) {
    NSMutableArray<NSArray<NSString *> *> *pieces = [NSMutableArray array];
    NSMutableString *text = [NSMutableString string];
    void (^end)(void) = ^{
        // Punctuation alone, left between two names, is not said.
        if ([text rangeOfCharacterFromSet:NSCharacterSet.alphanumericCharacterSet].location != NSNotFound) [pieces addObject:@[[text copy]]];
        [text setString:@""];
    };
    NSScanner *scanner = [NSScanner scannerWithString:line];
    scanner.charactersToBeSkipped = nil;
    while (!scanner.atEnd) {
        NSString *plain, *key;
        if ([scanner scanUpToString:@"{" intoString:&plain]) [text appendString:plain];
        if (![scanner scanString:@"{" intoString:NULL]) break;
        [scanner scanUpToString:@"}" intoString:&key];
        [scanner scanString:@"}" intoString:NULL];
        NSString *name = names[key] ?: @"", *language = scriptOf(name);
        if (!language || [SGDJBaseOf(language) isEqualToString:SGDJBaseOf(voice)]) { [text appendString:name]; continue; }
        end();
        [pieces addObject:@[name, language]];
    }
    end();
    return pieces;
}

NSString *SGDJSpokenTitle(NSString *title) {
    static NSRegularExpression *extra;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *words = @"(feat\\.?|ft\\.?|with|remaster(ed)?|live|version|edit|mix|remix|mono|stereo|deluxe|from|bonus|acoustic)";
        extra = [NSRegularExpression regularExpressionWithPattern:[NSString stringWithFormat:@"\\s+([(\\[][^)\\]]*\\b%@\\b[^)\\]]*[)\\]]|-\\s[^-]*\\b%@\\b.*$)", words, words]
                                                          options:NSRegularExpressionCaseInsensitive error:NULL];
    });
    return !title ? nil : [extra stringByReplacingMatchesInString:title options:0 range:NSMakeRange(0, title.length) withTemplate:@""];
}

double SGDJSingingStart(id json) {
    NSDictionary *lyrics = [json isKindOfClass:NSDictionary.class] ? json[@"lyrics"] : nil;
    if (![lyrics isKindOfClass:NSDictionary.class] || ![lyrics[@"lines"] isKindOfClass:NSArray.class] || [lyrics[@"syncType"] isEqual:@"UNSYNCED"]) return -1;
    for (NSDictionary *line in lyrics[@"lines"]) {
        if (![line isKindOfClass:NSDictionary.class] || ![line[@"words"] isKindOfClass:NSString.class]) return -1;
        if ([line[@"words"] rangeOfCharacterFromSet:NSCharacterSet.letterCharacterSet].location != NSNotFound) return [line[@"startTimeMs"] doubleValue] / 1000;   // not "♪"
    }
    return -1;
}
