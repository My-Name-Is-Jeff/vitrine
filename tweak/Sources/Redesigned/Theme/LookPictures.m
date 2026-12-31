// The app looks' row on the Appearance page, and the small drawing of each on its card.
#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "AppLook.h"
#import "Shared/PreviewArtwork/SGPreviewArtwork.h"

// Hundredths of the card's width, down as well as across.
static CGRect at(CGSize card, CGFloat x, CGFloat y, CGFloat w, CGFloat h) {
    CGFloat unit = card.width / 100;
    return CGRectMake(x * unit, y * unit, w * unit, h * unit);
}
static void block(CGRect frame, UIColor *color, CGFloat corner) {
    [color setFill];
    [[UIBezierPath bezierPathWithRoundedRect:frame cornerRadius:corner] fill];
}

// Use real example release art, retaining the theme’s own corner and overlay treatment.
// The colored plate is only a network-failure fallback.
static void sampleCover(CGRect box, UIColor *color, BOOL round, NSInteger variant, UIImage *artwork) {
    CGFloat r=round?box.size.width/2:box.size.width*.12;
    CGContextRef ctx=UIGraphicsGetCurrentContext(); CGContextSaveGState(ctx);
    [[UIBezierPath bezierPathWithRoundedRect:box cornerRadius:r] addClip];
    if (artwork) { [artwork drawInRect:box]; CGContextRestoreGState(ctx); return; }
    block(box,[color colorWithAlphaComponent:.85],r);
    CGFloat w=box.size.width,h=box.size.height;
    block(CGRectMake(box.origin.x,box.origin.y+.59*h,w,.41*h),[UIColor colorWithWhite:0 alpha:.40],0);
    CGRect light=CGRectMake(box.origin.x+w*(variant%2?.15:.55),box.origin.y+.13*h,w*.29,w*.29);
    block(light,[UIColor colorWithWhite:1 alpha:.72],w*.145);
    UIColor *shadow=[UIColor colorWithWhite:0 alpha:.50];
    UIBezierPath *ridge=[UIBezierPath bezierPath];
    [ridge moveToPoint:CGPointMake(box.origin.x,CGRectGetMaxY(box))];
    [ridge addLineToPoint:CGPointMake(box.origin.x,box.origin.y+h*.59)];
    [ridge addLineToPoint:CGPointMake(box.origin.x+w*.38,box.origin.y+h*.28)];
    [ridge addLineToPoint:CGPointMake(box.origin.x+w*.75,box.origin.y+h*.64)];
    [ridge addLineToPoint:CGPointMake(CGRectGetMaxX(box),box.origin.y+h*.39)];
    [ridge addLineToPoint:CGPointMake(CGRectGetMaxX(box),CGRectGetMaxY(box))];
    [ridge closePath]; [shadow setFill]; [ridge fill];
    CGContextRestoreGState(ctx);
}
static void miniatureSymbol(NSString *symbol, CGRect frame, UIColor *color, CGFloat weightSize) {
    UIImage *image=[[UIImage systemImageNamed:symbol withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:weightSize weight:UIImageSymbolWeightMedium]] imageWithTintColor:color renderingMode:UIImageRenderingModeAlwaysOriginal];
    [image drawInRect:frame];
}
// Library in the look: its own backdrop and bars, drawn small.
static UIImage *lookPicture(SGRLookKind kind, CGSize size, NSArray *artworks) {
    SGRLook *look = SGRLookOfKind(kind);
    CGFloat foot = size.height / size.width * 100;
    UIImage *backdrop = look ? look.backdrop(size, NO) : nil;
    // The bars' drawings have rims in points: they are drawn at a phone's size and shrunk.
    UIImage *plate = look ? look.plate(CGSizeMake(300, 48), 24) : nil, *chosen = look ? look.chosen(look.nameless ? CGSizeMake(40, 40) : CGSizeMake(90, 40)) : nil;
    UIColor *ink = look.ink ?: UIColor.whiteColor, *dim = look.dimInk ?: [UIColor colorWithWhite:1 alpha:0.55];
    NSArray<NSNumber *> *covers = @[@0x7A5CF0, @0xE0564E, @0x2F9E8F, @0xE8A33C];
    return [[[UIGraphicsImageRenderer alloc] initWithSize:size] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        block((CGRect){CGPointZero, size}, look.ground ?: UIColor.blackColor, 0);
        if (look.pixels) CGContextSetInterpolationQuality(context.CGContext, kCGInterpolationNone);
        [backdrop drawInRect:(CGRect){CGPointZero, size}];
        CGContextSetInterpolationQuality(context.CGContext, kCGInterpolationDefault);
        // Actual title text (rather than a gray bar) gives the theme's foreground contrast and font a useful sample.
        UIFont *title = [UIFont boldSystemFontOfSize:size.width * 0.115];
        if (look.type) title = look.type(title);
        NSMutableParagraphStyle *paragraph = [NSMutableParagraphStyle new];
        paragraph.lineBreakMode = NSLineBreakByTruncatingTail;
        [SGL(@"Library") drawWithRect:at(size, 8, 7, 84, 16) options:NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingTruncatesLastVisibleLine
                          attributes:@{NSFontAttributeName: title, NSForegroundColorAttributeName: ink, NSParagraphStyleAttributeName: paragraph} context:nil];
        for (int i = 0; i < 4; i++) {
            CGFloat y = 26 + i * 19;
            CGRect cover = at(size, 8, y, 15, 15);
            id art = artworks[i];
            sampleCover(cover, SGColorRGB(covers[i].integerValue), look.round, i, [art isKindOfClass:UIImage.class] ? art : nil);
            if (look.round) [look.overCover(cover.size, 0) drawInRect:cover];
            block(at(size, 29, y + 3, i % 2 ? 34 : 44, 3.5), ink, 1);
            block(at(size, 29, y + 9, i % 2 ? 26 : 22, 2.5), dim, 1);
        }
        CGRect bar = at(size, 6, foot - 20, 88, 14), tab = at(size, 8, foot - 18.4, 24, 10.8);
        if (look) {
            [plate drawInRect:bar];
            [chosen drawInRect:look.nameless ? CGRectMake(CGRectGetMidX(tab) - tab.size.height / 2, tab.origin.y, tab.size.height, tab.size.height) : tab];
        } else {
            block(bar, [UIColor colorWithWhite:0.16 alpha:1], bar.size.height / 2);
            block(tab, [UIColor colorWithWhite:0.28 alpha:1], tab.size.height / 2);
        }
        for (int i = 0; i < 4; i++) {
            UIColor *glyph = i == 0 ? look.chosenGlyph ?: SGColorRGB(0x1ED760) : look.barInk ?: UIColor.whiteColor;
            miniatureSymbol((@[@"house.fill",@"magnifyingglass",@"books.vertical.fill",@"plus"])[i], at(size, 16 + i * 20.6, foot - 16.2, 7.5, 7.5), glyph, size.width*.08);
        }
    }];
}

SGModRow *SGRLookRow(void) {
    NSArray<NSString *> *choices = @[@"Standard", @"Glossy day", @"Glossy night", @"Pixel night", @"Bubbles"];
    NSInteger (^selected)(void) = ^NSInteger {
        NSInteger stored = SGInt(SGRKeyLook, SGRLookStandard);
        return stored >= 0 && stored < (NSInteger)choices.count ? stored : SGRLookStandard;
    };
    NSString *dawn = @"https://is1-ssl.mzstatic.com/image/thumb/Music116/v4/92/14/e3/9214e352-3322-3708-4903-cf5059c4985f/21UM1IM58861.rgb.jpg/300x300bb.jpg";
    NSArray<NSString *> *urls = @[SGPreviewStarboyArtwork,SGPreviewAfterHoursArtwork,SGPreviewBeautyArtwork,dawn];
    NSMutableArray *artworks = [NSMutableArray arrayWithCapacity:urls.count];
    for (NSString *url in urls) [artworks addObject:SGPreviewCachedArtwork(url) ?: (id)NSNull.null];
    __block NSUInteger generation = 0, pending = urls.count;
    SGModRow *row = SGPictureRow(@"Theme", choices, selected,
                                 ^(NSInteger index) { SGSetInt(SGRKeyLook, index); },
                                 ^UIImage *(NSInteger index, CGSize size) {
                                     NSArray *snapshot;
                                     @synchronized (artworks) { snapshot = [artworks copy]; }
                                     return lookPicture((SGRLookKind)index, size, snapshot);
                                 });
    row.pictureState = ^NSString *{ return [NSString stringWithFormat:@"%lu",(unsigned long)generation]; };
    __weak SGModRow *weakRow = row;
    [urls enumerateObjectsUsingBlock:^(NSString *url, NSUInteger i, BOOL *stop) {
        SGPreviewLoadArtwork(url, ^(UIImage *image) {
            if (image) { @synchronized (artworks) { artworks[i] = image; } }
            if (--pending == 0) {
                generation++;
                SGModRow *updated = weakRow;
                if (updated) [NSNotificationCenter.defaultCenter postNotificationName:@"SGPictureRowArtworkDidLoad" object:updated];
            }
        });
    }];
    row.value = ^NSString *{ return SGL(choices[(NSUInteger)selected()]); };
    row.pictureSize = CGSizeMake(88, 118);
    row.slowPicture = YES;
    // Below iOS 26 the tab bar (TabBarLegacy.x) has one look.
    row.subtitle = SGBelowiOS26() ? @"For Home, Library and the mini player" : @"For Home, Library, the tab bar and the mini player";
    return SGNeedsRestart(SGFormerly(row, @"App look"));
}
