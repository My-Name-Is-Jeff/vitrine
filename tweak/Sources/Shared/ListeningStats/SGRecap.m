#import "Core/SGCore.h"
#import "StatsPages.h"
#import "SGRecap.h"

static UIColor *recapColor(CGFloat red, CGFloat green, CGFloat blue) {
    return [UIColor colorWithRed:red green:green blue:blue alpha:1];
}

static void recapText(NSString *text, CGRect rect, CGFloat size, UIFontWeight weight, UIColor *color, NSTextAlignment alignment) {
    NSMutableParagraphStyle *style = [NSMutableParagraphStyle new];
    style.alignment = alignment;
    style.lineBreakMode = NSLineBreakByTruncatingTail;
    [text drawWithRect:rect options:NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingTruncatesLastVisibleLine
             attributes:@{NSFontAttributeName: [UIFont systemFontOfSize:size weight:weight],
                          NSForegroundColorAttributeName: color, NSParagraphStyleAttributeName: style} context:nil];
}

static void recapPanel(CGRect rect) {
    UIBezierPath *path = [UIBezierPath bezierPathWithRoundedRect:rect cornerRadius:22];
    [[UIColor.whiteColor colorWithAlphaComponent:.075] setFill];
    [path fill];
    [[UIColor.whiteColor colorWithAlphaComponent:.18] setStroke];
    path.lineWidth = .7;
    [path stroke];
}

static void recapList(NSArray<SGStatEntry *> *entries, NSString *title, CGFloat y) {
    recapPanel(CGRectMake(36, y, 468, 232));
    recapText(title, CGRectMake(56, y + 15, 428, 28), 21, UIFontWeightSemibold, UIColor.whiteColor, NSTextAlignmentNatural);
    for (NSUInteger i = 0; i < MIN(entries.count, 5); i++) {
        SGStatEntry *entry = entries[i];
        NSString *name = entry.detail.length ? [NSString stringWithFormat:@"%@ · %@", entry.name, entry.detail] : entry.name;
        NSString *line = [NSString stringWithFormat:@"%02lu   %@", (unsigned long)i + 1, name];
        recapText(line, CGRectMake(56, y + 54 + 33 * i, 428, 28), 17, UIFontWeightMedium, UIColor.whiteColor, NSTextAlignmentNatural);
    }
}

UIImage *SGRecapImage(SGStats *stats, SGTimes *times, NSString *period) {
    if (!stats.plays) return nil;
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.scale = 2;
    format.opaque = YES;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(540, 960) format:format];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *render) {
        CGContextRef context = render.CGContext;
        UIColor *ink = recapColor(.035, .053, .10), *violet = recapColor(.13, .09, .26), *teal = recapColor(.035, .20, .19);
        NSArray *colors = @[(__bridge id)ink.CGColor, (__bridge id)violet.CGColor, (__bridge id)teal.CGColor];
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        CGGradientRef gradient = CGGradientCreateWithColors(space, (__bridge CFArrayRef)colors, NULL);
        CGContextDrawLinearGradient(context, gradient, CGPointZero, CGPointMake(540, 960), 0);
        CGGradientRelease(gradient);
        CGColorSpaceRelease(space);

        UIColor *mint = recapColor(.64, 1, .84), *soft = recapColor(.69, .77, .87);
        recapText(@"VITRINE  /  RECAP", CGRectMake(36, 44, 468, 26), 16, UIFontWeightSemibold, mint, NSTextAlignmentCenter);
        recapText(SGL(@"Listening stats"), CGRectMake(36, 78, 468, 46), 32, UIFontWeightBold, UIColor.whiteColor, NSTextAlignmentCenter);
        recapText(period, CGRectMake(36, 129, 468, 28), 17, UIFontWeightMedium, soft, NSTextAlignmentCenter);
        recapPanel(CGRectMake(36, 174, 468, 178));
        recapText(SGL(@"Listening time"), CGRectMake(56, 187, 428, 27), 19, UIFontWeightMedium, soft, NSTextAlignmentNatural);
        recapText(stats.ms ? SGStatsDuration(stats.ms) : SGStatsNoTime, CGRectMake(56, 216, 428, 66), 47, UIFontWeightBold, mint, NSTextAlignmentNatural);
        recapText(SGStatsPlays(stats.plays), CGRectMake(56, 282, 428, 29), 22, UIFontWeightSemibold, UIColor.whiteColor, NSTextAlignmentNatural);
        if (times.compared) {
            NSString *earlier = [NSString stringWithFormat:@"%@: %@", SGL(@"Earlier"), SGStatsDuration(times.msBefore)];
            recapText(earlier, CGRectMake(56, 313, 428, 24), 15, UIFontWeightRegular, soft, NSTextAlignmentNatural);
        }
        recapList(stats.artists, SGL(@"Top artists"), 368);
        recapList(stats.tracks, SGL(@"Top tracks"), 616);
        recapText(@"VITRINE", CGRectMake(36, 885, 468, 28), 19, UIFontWeightSemibold, mint, NSTextAlignmentCenter);
    }];
}
