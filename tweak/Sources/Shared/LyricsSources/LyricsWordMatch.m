// The words a source stars out (f**k, ****), taken from the same place in another source's lyrics. The two songs are
// laid against each other word by word, and a starred word takes the one opposite it only when that fits the letters
// that show and stands between the same words. Nothing is guessed: a word no source has there stays starred.
//
// Measured on 2026-12-23 over 26 explicit songs: Apple's lyrics (BiniLyrics, Unison) star some words on half of them,
// NetEase, QQ Music and KuGou on most, PetitLyrics on a few, Musixmatch and LRCLIB on none; 97 % of BiniLyrics' could
// be filled. Known words starred out on purpose came back as another word in 0 of 1065 with letters showing and in
// 4 % with none, nearly all of those the same word spelled another way.
//
// Which sources are asked, and when, is LyricsWords.m's.
#import "LyricsSources.h"

// Two sources time the same line up to a few seconds apart. Past this it is another turn of a chorus.
static const NSInteger kFarMs = 8000;
// Two songs' words multiplied: about ten times the longest rap's. A reply past it is no song, and is not laid out.
static const NSUInteger kMostCells = 1 << 25;

typedef struct {
    uint32_t word, stem;   // numbers of the folded word and of its first four letters, 0 for no stem
    uint32_t row;
    int32_t start;         // the line's, in ms, -1 when it has none
    NSRange range;         // in the row's text
    BOOL masked, leads;    // starred out; the first word of its row
} SGToken;

// A song as its rows, a line's backing vocals a row after the line's own, and the words in them.
@interface SGWordSheet : NSObject
@property (nonatomic, strong) NSMutableArray<NSString *> *rows;
@property (nonatomic, strong) NSMutableData *tokens;
@property (nonatomic) NSUInteger masked;
@end

@implementation SGWordSheet
- (instancetype)init {
    if (!(self = [super init])) return nil;
    _rows = [NSMutableArray array];
    _tokens = [NSMutableData data];
    return self;
}
- (const SGToken *)words { return _tokens.bytes; }
- (NSUInteger)count { return _tokens.length / sizeof(SGToken); }
@end

static BOOL isStar(unichar c) {
    return c == '*' || c == 0xFF0A;
}

static BOOL isApostrophe(unichar c) {
    return c == '\'' || c == 0x2019;
}

static NSCharacterSet *lettersAndDigits(void) {
    return NSCharacterSet.alphanumericCharacterSet;
}

static BOOL isLetter(unichar c) {
    return [NSCharacterSet.letterCharacterSet characterIsMember:c];
}

// A word as two sources are compared by: small letters without accents or apostrophes, each star as *.
static NSString *folded(NSString *word) {
    NSMutableString *bare = [NSMutableString stringWithCapacity:word.length];
    for (NSUInteger i = 0; i < word.length; i++) {
        unichar c = [word characterAtIndex:i];
        if (!isApostrophe(c)) [bare appendFormat:@"%C", (unichar)(isStar(c) ? '*' : c)];
    }
    return [bare stringByFoldingWithOptions:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch | NSWidthInsensitiveSearch locale:nil];
}

// Two stars or more in a word, or one between two letters. A single star at a word's end marks a footnote, and stars
// at both ends set a word apart (*hums*).
static BOOL isMasked(NSString *bare) {
    NSUInteger length = bare.length;
    if (length < 2) return NO;
    BOOL letters = [bare rangeOfCharacterFromSet:lettersAndDigits()].location != NSNotFound;
    if (letters && isStar([bare characterAtIndex:0]) && isStar([bare characterAtIndex:length - 1])) return NO;
    if ([bare containsString:@"**"]) return YES;
    for (NSUInteger i = 1; i + 1 < length; i++) {
        if (isStar([bare characterAtIndex:i]) && isLetter([bare characterAtIndex:i - 1]) && isLetter([bare characterAtIndex:i + 1])) return YES;
    }
    return NO;
}

static uint32_t numberOf(NSString *word, NSMutableDictionary<NSString *, NSNumber *> *numbers) {
    NSNumber *number = numbers[word];
    if (!number) numbers[word] = number = @(numbers.count + 1);
    return number.unsignedIntValue;
}

// `numbers` is shared by the two songs compared, so the same word has the same number in both.
static void addRow(SGWordSheet *sheet, NSString *text, NSInteger start, NSMutableDictionary<NSString *, NSNumber *> *numbers) {
    uint32_t row = (uint32_t)sheet.rows.count;
    [sheet.rows addObject:text];
    BOOL leads = YES;
    for (NSUInteger i = 0; i < text.length;) {
        NSUInteger from = i;
        while (i < text.length) {
            unichar c = [text characterAtIndex:i];
            if (!isStar(c) && !isApostrophe(c) && ![lettersAndDigits() characterIsMember:c]) break;
            i++;
        }
        if (i == from) {
            i++;
            continue;
        }
        NSRange range = NSMakeRange(from, i - from);
        NSString *bare = folded([text substringWithRange:range]);
        BOOL masked = isMasked(bare);
        if (!masked) bare = [bare stringByReplacingOccurrencesOfString:@"*" withString:@""];
        if (!bare.length) continue;
        SGToken token = {numberOf(bare, numbers), bare.length >= 4 ? numberOf([bare substringToIndex:4], numbers) : 0, row, (int32_t)start, range, masked, leads};
        [sheet.tokens appendBytes:&token length:sizeof token];
        sheet.masked += masked;
        leads = NO;
    }
}

static SGWordSheet *sheetOf(NSArray<SGKaraokeLine *> *lines, NSMutableDictionary<NSString *, NSNumber *> *numbers) {
    SGWordSheet *sheet = [SGWordSheet new];
    for (SGKaraokeLine *line in lines) {
        BOOL timed = line.timing != SGKaraokeTimingNone;
        addRow(sheet, SGKaraokeLineText(line), timed ? line.start : -1, numbers);
        if (line.backing) addRow(sheet, SGKaraokeLineText(line.backing), timed ? line.backing.start : -1, numbers);
    }
    return sheet;
}

NSUInteger SGLyricsMaskedWords(NSArray<NSString *> *texts) {
    NSUInteger masked = 0;
    for (NSString *text in texts) {
        if (![text containsString:@"*"] && ![text containsString:@"\uFF0A"]) continue;
        SGWordSheet *sheet = [SGWordSheet new];
        addRow(sheet, text, -1, [NSMutableDictionary dictionary]);
        masked += sheet.masked;
    }
    return masked;
}

// Whether the word can be the starred one: as long, with the letters that show where they show. Four stars with at
// most two letters after them (an 's) are Apple's mark for a word of any length.
static BOOL fits(NSString *mask, NSString *word) {
    if ([word rangeOfCharacterFromSet:NSCharacterSet.letterCharacterSet.invertedSet].location != NSNotFound) return NO;
    NSUInteger stars = 0;
    while (stars < mask.length && [mask characterAtIndex:stars] == '*') stars++;
    NSString *after = [mask substringFromIndex:stars];
    if (stars == 4 && after.length <= 2 && ![after containsString:@"*"]) return word.length >= after.length + 2 && (!after.length || [word hasSuffix:after]);
    if (word.length != mask.length) return NO;
    for (NSUInteger i = 0; i < mask.length; i++) {
        unichar c = [mask characterAtIndex:i];
        if (c != '*' && c != [word characterAtIndex:i]) return NO;
    }
    return YES;
}

enum { kSame = 6, kFits = 4, kNear = 2, kGap = -2, kOther = -3, kNever = -100 };

// For each word of `a`, the word of `b` opposite it in the best way to lay the two songs side by side in order, -1 for
// none. nil when the two together are too long to be songs.
static NSData *opposites(SGWordSheet *a, SGWordSheet *b, NSArray<NSString *> *words) {
    NSUInteger n = a.count, m = b.count;
    if (!n || !m || n > kMostCells / m) return nil;
    const SGToken *of = a.words, *from = b.words;
    NSMutableData *path = [NSMutableData dataWithLength:(n + 1) * (m + 1)];
    NSMutableData *scores = [NSMutableData dataWithLength:2 * (m + 1) * sizeof(int32_t)], *fitting = [NSMutableData dataWithLength:m];
    enum { kPair = 0, kSkipOurs, kSkipTheirs };
    uint8_t *steps = path.mutableBytes, *fit = fitting.mutableBytes;
    int32_t *above = scores.mutableBytes, *row = above + m + 1;
    for (NSUInteger j = 1; j <= m; j++) {
        above[j] = (int32_t)j * kGap;
        steps[j] = kSkipTheirs;
    }
    for (NSUInteger i = 1; i <= n; i++) {
        SGToken ours = of[i - 1];
        uint8_t *step = steps + i * (m + 1);
        row[0] = (int32_t)i * kGap;
        step[0] = kSkipOurs;
        if (ours.masked) {
            for (NSUInteger j = 0; j < m; j++) fit[j] = !from[j].masked && fits(words[ours.word], words[from[j].word]);
        }
        for (NSUInteger j = 1; j <= m; j++) {
            const SGToken *theirs = &from[j - 1];
            int32_t best = above[j] + kGap;
            step[j] = kSkipOurs;
            if (row[j - 1] + kGap > best) {
                best = row[j - 1] + kGap;
                step[j] = kSkipTheirs;
            }
            int32_t pair = ours.word == theirs->word ? (ours.masked ? kNear : kSame)
                         : ours.masked ? (fit[j - 1] ? kFits : kNever)
                         : ours.stem && ours.stem == theirs->stem ? kNear : kOther;
            if (ours.start >= 0 && theirs->start >= 0 && labs((long)ours.start - theirs->start) > kFarMs) pair = kNever;
            if (above[j - 1] + pair >= best) {
                best = above[j - 1] + pair;
                step[j] = kPair;
            }
            row[j] = best;
        }
        int32_t *spare = above;
        above = row;
        row = spare;
    }
    NSMutableData *found = [NSMutableData dataWithLength:n * sizeof(int32_t)];
    int32_t *opposite = found.mutableBytes;
    memset(opposite, 0xFF, found.length);
    for (NSUInteger i = n, j = m; i && j;) {
        uint8_t step = steps[i * (m + 1) + j];
        if (step == kPair) opposite[--i] = (int32_t)--j;
        else if (step == kSkipOurs) i--;
        else j--;
    }
    return found;
}

// Whether the words around ours at `i` and theirs at `j` say it is the same place: the nearest one either side that is
// not starred itself is the same word in both, or the song ends there. With a letter of the word showing, one side
// and another word close by will do.
static BOOL samePlace(SGWordSheet *a, SGWordSheet *b, const int32_t *opposite, NSInteger i, NSInteger j, BOOL letters) {
    const SGToken *of = a.words, *from = b.words;
    NSInteger n = (NSInteger)a.count, m = (NSInteger)b.count;
    BOOL (^same)(NSInteger, NSInteger) = ^BOOL(NSInteger x, NSInteger y) {
        return x >= 0 && x < n && y >= 0 && y < m && opposite[x] == y && !of[x].masked && !from[y].masked
            && (of[x].word == from[y].word || (of[x].stem && of[x].stem == from[y].stem));
    };
    NSUInteger sides = 0, close = 0;
    for (NSInteger way = -1; way <= 1; way += 2) {
        NSInteger x = i + way, y = j + way;
        while (x >= 0 && x < n && of[x].masked && opposite[x] == y) {
            x += way;
            y += way;
        }
        sides += x < 0 || x >= n || same(x, y);
        for (NSInteger d = 1; d <= 3; d++) close += same(i + way * d, j + way * d);
    }
    return letters ? sides && close >= 2 : sides == 2 && close;
}

#pragma mark - writing the word

static BOOL isUpper(NSString *letter) {
    return ![letter isEqualToString:letter.lowercaseString];
}

// A line in capitals gives its words capitals.
static BOOL shouts(NSString *row) {
    NSUInteger upper = 0;
    for (NSUInteger i = 0; i < row.length; i++) {
        NSString *letter = [row substringWithRange:NSMakeRange(i, 1)];
        if (![letter isEqualToString:letter.uppercaseString]) return NO;
        upper += isUpper(letter);
    }
    return upper >= 2;
}

// The letters of `theirs` that go in for the stars of ours, by the place of each star in our row: a run of stars
// shares its letters out along itself, so a word in timed pieces gets each piece's own. The case is our line's.
static void spell(NSString *row, SGToken ours, NSString *theirs, BOOL theyLead, NSMutableDictionary<NSNumber *, NSString *> *into) {
    NSMutableString *letters = [NSMutableString string];
    for (NSUInteger i = 0; i < theirs.length; i++) {
        unichar c = [theirs characterAtIndex:i];
        if (!isApostrophe(c) && !isStar(c)) [letters appendFormat:@"%C", c];
    }
    NSString *mask = [row substringWithRange:ours.range];
    NSUInteger stars = 0, shown = 0;
    for (NSUInteger i = 0; i < mask.length; i++) {
        unichar c = [mask characterAtIndex:i];
        if (isStar(c)) stars++;
        else if (!isApostrophe(c)) shown++;
    }
    if (shouts(row)) {
        [letters setString:letters.uppercaseString];
    } else if (shown && !isStar([mask characterAtIndex:0])) {
        [letters setString:letters.lowercaseString];
    } else {
        // The first letter is a star, so its case is theirs, less what it owes to their line: capitals throughout, or
        // the start of a line that is not one here.
        if ((letters.length > 1 && [letters isEqualToString:letters.uppercaseString]) || (theyLead && !ours.leads)) [letters setString:letters.lowercaseString];
        if (ours.leads) [letters replaceCharactersInRange:NSMakeRange(0, 1) withString:[letters substringToIndex:1].uppercaseString];
    }
    NSUInteger hidden = letters.length - shown, at = 0;   // letters under the stars; the next of theirs
    for (NSUInteger i = 0; i < mask.length;) {
        unichar c = [mask characterAtIndex:i];
        if (!isStar(c)) {
            at += !isApostrophe(c);
            i++;
            continue;
        }
        NSUInteger run = 0;
        while (i + run < mask.length && isStar([mask characterAtIndex:i + run])) run++;
        NSUInteger share = run == stars ? hidden : run;   // several runs are never Apple's mark, so each is as long as it looks
        for (NSUInteger k = 0; k < run; k++) {
            // Rounded up, so with fewer letters than stars it is a later star that gets none.
            NSUInteger start = (k * share + run - 1) / run, end = ((k + 1) * share + run - 1) / run;
            into[@(ours.range.location + i + k)] = [letters substringWithRange:NSMakeRange(at + start, end - start)];
        }
        at += share;
        i += run;
    }
}

// The letters for the stars of `a`, a row's by the row's number; nil when `b` fills none.
static NSDictionary<NSNumber *, NSDictionary<NSNumber *, NSString *> *> *lettersFrom(SGWordSheet *a, SGWordSheet *b, NSDictionary<NSString *, NSNumber *> *numbers) {
    if (!a.masked || !b.count) return nil;
    NSMutableArray<NSString *> *words = [NSMutableArray arrayWithObject:@""];
    for (NSUInteger i = 0; i < numbers.count; i++) [words addObject:@""];
    [numbers enumerateKeysAndObjectsUsingBlock:^(NSString *word, NSNumber *number, BOOL *stop) { words[number.unsignedIntegerValue] = word; }];
    NSData *found = opposites(a, b, words);
    if (!found) return nil;
    const int32_t *opposite = found.bytes;
    const SGToken *of = a.words, *from = b.words;
    NSMutableDictionary<NSNumber *, NSMutableDictionary<NSNumber *, NSString *> *> *rows = [NSMutableDictionary dictionary];
    for (NSUInteger i = 0; i < a.count; i++) {
        SGToken ours = of[i];
        if (!ours.masked || opposite[i] < 0) continue;
        SGToken theirs = from[opposite[i]];
        NSString *mask = words[ours.word], *word = words[theirs.word];
        if (theirs.masked || !fits(mask, word)) continue;
        BOOL letters = [mask rangeOfCharacterFromSet:NSCharacterSet.letterCharacterSet].location != NSNotFound && ![mask hasPrefix:@"****"];
        if (!samePlace(a, b, opposite, (NSInteger)i, opposite[i], letters)) continue;
        NSString *said = [b.rows[theirs.row] substringWithRange:theirs.range];
        if (!rows[@(ours.row)]) rows[@(ours.row)] = [NSMutableDictionary dictionary];
        spell(a.rows[ours.row], ours, said, theirs.leads, rows[@(ours.row)]);
    }
    return rows.count ? rows : nil;
}

static NSString *rewritten(NSString *text, NSUInteger offset, NSDictionary<NSNumber *, NSString *> *letters) {
    NSMutableString *full = [NSMutableString string];
    for (NSUInteger i = 0; i < text.length; i++) [full appendString:letters[@(offset + i)] ?: [text substringWithRange:NSMakeRange(i, 1)]];
    return full;
}

static SGKaraokeLine *filledLine(SGKaraokeLine *line, NSDictionary<NSNumber *, NSString *> *letters) {
    NSMutableArray<SGKaraokeWord *> *words = [NSMutableArray arrayWithCapacity:line.words.count];
    NSUInteger offset = 0;   // in the line as SGKaraokeLineText writes it
    for (SGKaraokeWord *word in line.words) {
        if (offset && !word.joined) offset++;
        SGKaraokeWord *full = [SGKaraokeWord new];
        full.text = rewritten(word.text ?: @"", offset, letters);
        full.start = word.start;
        full.end = word.end;
        full.joined = word.joined;
        offset += word.text.length;
        // A word shorter than its stars can leave a later piece with no letter: the piece before is sung through it.
        if (word.text.length && !full.text.length) words.lastObject.end = word.end;
        else [words addObject:full];
    }
    SGKaraokeLine *copy = [line copy];
    copy.words = words;
    return copy;
}

NSArray<SGKaraokeLine *> *SGLyricsFilledLines(NSArray<SGKaraokeLine *> *lines, NSArray<SGKaraokeLine *> *from) {
    NSMutableDictionary<NSString *, NSNumber *> *numbers = [NSMutableDictionary dictionary];
    SGWordSheet *ours = sheetOf(lines, numbers), *theirs = sheetOf(from, numbers);
    NSDictionary<NSNumber *, NSDictionary<NSNumber *, NSString *> *> *letters = lettersFrom(ours, theirs, numbers);
    if (!letters) return nil;
    NSMutableArray<SGKaraokeLine *> *full = [NSMutableArray arrayWithCapacity:lines.count];
    NSUInteger row = 0;
    for (SGKaraokeLine *line in lines) {
        NSDictionary *own = letters[@(row++)], *backing = line.backing ? letters[@(row++)] : nil;
        SGKaraokeLine *copy = own ? filledLine(line, own) : backing ? [line copy] : line;
        if (backing) copy.backing = filledLine(line.backing, backing);
        [full addObject:copy];
    }
    return full;
}

NSArray<NSString *> *SGLyricsFilledTexts(NSArray<NSString *> *texts, NSArray<NSNumber *> *starts, NSArray<SGKaraokeLine *> *from) {
    NSMutableDictionary<NSString *, NSNumber *> *numbers = [NSMutableDictionary dictionary];
    SGWordSheet *ours = [SGWordSheet new];
    // Not synced, every start is 0.
    BOOL timed = starts.count == texts.count && [[starts valueForKeyPath:@"@max.integerValue"] integerValue] > 0;
    for (NSUInteger i = 0; i < texts.count; i++) addRow(ours, texts[i], timed ? starts[i].integerValue : -1, numbers);
    NSDictionary<NSNumber *, NSDictionary<NSNumber *, NSString *> *> *letters = lettersFrom(ours, sheetOf(from, numbers), numbers);
    if (!letters) return nil;
    NSMutableArray<NSString *> *full = [texts mutableCopy];
    [letters enumerateKeysAndObjectsUsingBlock:^(NSNumber *row, NSDictionary<NSNumber *, NSString *> *own, BOOL *stop) {
        full[row.unsignedIntegerValue] = rewritten(texts[row.unsignedIntegerValue], 0, own);
    }];
    return full;
}
