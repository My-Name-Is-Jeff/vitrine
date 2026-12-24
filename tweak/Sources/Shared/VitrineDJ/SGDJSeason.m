#import "SGDJSeason.h"
#import "Shared/ListeningStats/SGPlayLog.h"

enum { kPlays = 3, kDays = 30, kLists = 3 };

SGDJAbout SGDJSeasonAt(double now, NSTimeZone *zone) {
    NSCalendar *calendar = [NSCalendar calendarWithIdentifier:NSCalendarIdentifierGregorian];
    calendar.timeZone = zone;
    NSDateComponents *day = [calendar components:NSCalendarUnitMonth | NSCalendarUnitDay fromDate:[NSDate dateWithTimeIntervalSince1970:now]];
    if (day.month == 12 && day.day <= 26) return SGDJAboutChristmas;
    if (day.month == 10 && day.day >= 24) return SGDJAboutHalloween;
    return SGDJAboutNothing;
}

NSString *SGDJSeasonWord(SGDJAbout season) { return season == SGDJAboutHalloween ? @"Halloween" : @"Christmas"; }

BOOL SGDJAsksForSeason(NSString *words, SGDJAbout season) {
    if (season != SGDJAboutChristmas && season != SGDJAboutHalloween) return NO;
    static NSString *const kChristmas = @"\\b(?:christmas|x-?mas|carols|(?:holiday|noel) (?:music|songs?|hits)|navidad|navideñ[ao]s?|villancicos?|noël|weihnacht\\w*|natal(?:e|izi[aeo]?|in[ao]s?)?|kerst(?:mis|muziek|liedjes|nummers|hits)?"
                                          "|święta|świąteczn\\w*|boż\\w+ narodzeni\\w+|kolędy?|рождеств\\w*|новогодн\\w*|giáng sinh)\\b|クリスマス|크리스마스|캐럴|圣诞";
    static NSString *const kHalloween = @"\\bhalloween|хэллоуин|хеллоуин|ハロウィン|할로윈|핼러윈|万圣";
    BOOL (^has)(NSString *) = ^BOOL(NSString *pattern) { return [words ?: @"" rangeOfString:pattern options:NSRegularExpressionSearch | NSCaseInsensitiveSearch].location != NSNotFound; };
    return !has(@"^\\W*(?:please |dj )*(?:stop|don['’]?t|do not|never|enough)\\b") && has(season == SGDJAboutHalloween ? kHalloween : kChristmas);
}

BOOL SGDJPlaysSeason(NSArray<SGPlay *> *plays, NSArray<NSArray<NSString *> *> *lists, int64_t now) {
    NSMutableSet<NSString *> *songs = [NSMutableSet set];
    for (NSArray *list in lists) [songs addObjectsFromArray:list];
    NSUInteger count = 0;
    for (SGPlay *play in plays) count += play.end >= now - kDays * 86400 && [songs containsObject:play.uri];
    return count >= kPlays;
}

NSArray<NSString *> *SGDJEditorial(NSArray<NSString *> *playlists) {
    NSArray *made = [playlists filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"SELF BEGINSWITH 'spotify:playlist:37i9dQZF1DX' OR SELF BEGINSWITH 'spotify:playlist:37i9dQZF1DW'"]];
    return [made subarrayWithRange:NSMakeRange(0, MIN(made.count, (NSUInteger)kLists))];
}

NSInteger SGDJYearAt(double now, NSTimeZone *zone) {
    NSCalendar *calendar = [NSCalendar calendarWithIdentifier:NSCalendarIdentifierGregorian];
    calendar.timeZone = zone;
    NSDateComponents *day = [calendar components:NSCalendarUnitYear | NSCalendarUnitMonth | NSCalendarUnitDay fromDate:[NSDate dateWithTimeIntervalSince1970:now]];
    if (day.month == 1) return day.year - 1;
    return day.month == 12 || (day.month == 11 && day.day >= 25) ? day.year : 0;
}

NSArray<NSString *> *SGDJGenresOf(NSArray<NSDictionary<NSString *, NSNumber *> *> *songs) {
    // The genres that the editors had a list for in 2026, by the words of Spotify's songs.
    static NSDictionary<NSString *, NSString *> *genres;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        genres = @{@"pop": @"Pop", @"dance pop": @"Pop", @"electropop": @"Pop", @"hip hop": @"Hip-Hop", @"rap": @"Hip-Hop", @"trap": @"Hip-Hop", @"pop rap": @"Hip-Hop", @"r&b": @"R&B",
                   @"country": @"Country", @"dance": @"Dance", @"edm": @"Dance", @"house": @"Dance", @"techno": @"Dance", @"electronic": @"Dance", @"rock": @"Rock", @"alternative rock": @"Rock",
                   @"pop rock": @"Rock", @"indie": @"Indie", @"indie pop": @"Indie", @"indie rock": @"Indie", @"latin": @"Latin", @"reggaeton": @"Latin", @"trap latino": @"Latin", @"metal": @"Metal",
                   @"heavy metal": @"Metal", @"metalcore": @"Metal", @"jazz": @"Jazz"};
    });
    NSCountedSet<NSString *> *counted = [NSCountedSet set];
    for (NSDictionary<NSString *, NSNumber *> *words in songs) {
        NSString *most;
        for (NSString *word in words) if (genres[word] && (!most || words[word].doubleValue > words[most].doubleValue)) most = word;
        if (most) [counted addObject:genres[most]];
    }
    NSArray<NSString *> *common = [counted.allObjects sortedArrayUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
        NSUInteger x = [counted countForObject:a], y = [counted countForObject:b];
        return x == y ? [a compare:b] : x > y ? NSOrderedAscending : NSOrderedDescending;
    }];
    common = [common filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSString *genre, NSDictionary *bindings) { return [counted countForObject:genre] * 5 >= songs.count; }]];
    return [common subarrayWithRange:NSMakeRange(0, MIN(common.count, (NSUInteger)2))];
}

NSArray<NSString *> *SGDJBestOf(NSString *name) {
    static NSRegularExpression *form;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ form = [NSRegularExpression regularExpressionWithPattern:@"\\bBest (?!Songs |Albums )(\\S.*?)(?: & .*?)?(?: Songs)? of (20\\d\\d)$" options:0 error:nil]; });
    NSTextCheckingResult *match = name ? [form firstMatchInString:name options:0 range:NSMakeRange(0, name.length)] : nil;
    if (!match) return nil;
    NSString *genre = [name substringWithRange:[match rangeAtIndex:1]];
    return @[[genre isEqualToString:@"Heavy"] ? @"Metal" : genre, [name substringWithRange:[match rangeAtIndex:2]]];
}
