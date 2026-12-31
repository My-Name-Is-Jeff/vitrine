#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "SGRAccent.h"
#import "SGRAccentSwatches.h"
#import "SGRGlassLook.h"
#import "SGRHeaderInfo.h"
#import "SGRMiniatures.h"
#import "SGRSideways.h"
#import "Redesigned/Theme/AppLook.h"

// A switch where the device has the private APIs legacy glass leans on (SGLegacyGlassAvailable()); where
// it has not, a row that says so, and panes stay a plain blur.
static SGModRow *legacyGlassRow(void) {
    if (SGLegacyGlassAvailable()) {
        NSString *subtitle = [NSString stringWithFormat:SGL(@"An approximation of iOS 26's glass for the navbar and round buttons, on iOS %@."),
                              UIDevice.currentDevice.systemVersion];
        SGModRow *row = SGFormerly(SGOptionRow(@"Liquid Glass", subtitle, SGKeyLegacyGlass), @"Legacy Liquid Glass");
        row.subtitleTranslated = YES;
        // Every pane is made one way or the other at launch (SGUseLegacyGlass), so a change waits for the restart.
        return SGWithSymbol(SGNeedsRestart(row), @"cube.transparent");
    }
    NSString *reason = [NSString stringWithFormat:SGL(@"This phone (iOS %@) doesn't have the private APIs it leans on, so glass panes stay a plain blur."), UIDevice.currentDevice.systemVersion];
    SGModRow *row = SGExplainRow(SGStatActionRow(@"Liquid Glass", nil, ^NSString *{ return @"Unavailable"; }, nil), nil, ^NSString *{ return reason; });
    return SGWithStyle(SGWithSymbol(SGFormerly(row, @"Legacy Liquid Glass"), @"cube.transparent"), SGActionStylePlain);
}

// Full bleed covers and the CD cover (SGRHeaderInfo.h) as the three looks it chooses between: the square cover, the
// full width one, and the square with a CD or a vinyl record beside it.
static NSInteger coverLook(void) {
    if (SGHidden(SGRKeyAlbumDisc)) return SGHidden(SGRKeyDiscVinyl) ? 3 : 2;
    return SGEnabled(SGRKeyFullBleedCovers) ? 1 : 0;
}

static SGModRow *coverRow(void) {
    SGModRow *row = SGPictureRow(@"Album and playlist covers", @[@"Square", @"Full width", @"CD cover", @"Vinyl"], ^NSInteger { return coverLook(); },
                                 ^(NSInteger index) {
        BOOL disc = index >= 2, vinyl = index == 3, fullBleed = index == 1;
        if (SGHidden(SGRKeyDiscVinyl) != vinyl) SGSetEnabled(SGRKeyDiscVinyl, vinyl);
        if (SGHidden(SGRKeyAlbumDisc) != disc) SGSetEnabled(SGRKeyAlbumDisc, disc);
        if (SGEnabled(SGRKeyFullBleedCovers) != fullBleed) SGSetEnabled(SGRKeyFullBleedCovers, fullBleed);
    }, ^UIImage *(NSInteger index, CGSize size) {
        SGRMiniature looks[] = {SGRMiniatureSquareCover, SGRMiniatureFullCover, SGRMiniatureDiscCover, SGRMiniatureVinylCover};
        return SGRMiniatureImage(looks[index], size);
    });
    row.pictureSize = CGSizeMake(72, 96);
    row.picturesLead = YES;
    row.subtitle = @"An animated cover still fills the top";
    row.searchTerms = @[@"Cover", @"Full bleed covers", @"CD cover", @"Vinyl"];   // its names before
    return row;
}

// An imported file can hold any number.
SGRSaveLook SGRSaveLookPicked(void) {
    NSInteger look = SGInt(SGRKeySaveLook, SGRSaveLookCircle);
    return look == SGRSaveLookPlain || look == SGRSaveLookStar ? look : SGRSaveLookCircle;
}

static SGModRow *saveRow(void) {
    SGModRow *row = SGPictureRow(@"Save button", @[@"Circle", @"No circle", @"Star"], ^NSInteger { return SGRSaveLookPicked(); },
                                 ^(NSInteger index) { SGSetInt(SGRKeySaveLook, index); }, ^UIImage *(NSInteger index, CGSize size) {
        SGRMiniature looks[] = {SGRMiniatureCircledTick, SGRMiniaturePlainTick, SGRMiniatureStarTick};
        return SGRMiniatureImage(looks[index], size);
    });
    row.pictureSize = CGSizeMake(72, 96);
    row.picturesLead = YES;
    row.subtitle = @"On songs, albums and playlists, before and after you save them";
    row.searchTerms = @[@"Like"];
    return SGNeedsRestart(SGFormerly(row, @"Plain checkmark"));
}

// The redesign's rows of the Appearance page (App/Pages.m): the accent's color circles (SGRAccentSwatches.m) first.
// AMOLED has no row: the redesign is always black.
NSArray<SGModRow *> *SGRAppearanceRows(void) {
    NSMutableArray<SGModRow *> *rows = [@[
        SGRAccentRow(),
        saveRow(),
        coverRow(),
        SGRLookRow(),
    ] mutableCopy];
    // An iPad's Spotify turns by itself.
    if (UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPhone) {
        [rows addObject:SGWithSymbol(SGNeedsRestart(SGOptionRow(@"Landscape app", @"Every page turns with the phone, not only the player", SGRKeyAppLandscape)), @"rotate.right")];
    }
    // From iOS 26 the system draws the glass itself, so the switch gets no row.
    if (SGBelowiOS26()) [rows addObject:legacyGlassRow()];
    return rows;
}

// A small hand-drawn illustration, not a screenshot of the material. The page's live sample uses UIKit's real glass.
static UIImage *glassChoicePicture(NSInteger index, CGSize size) {
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:size];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        CGRect bounds = (CGRect){CGPointZero, size};
        [[UIColor colorWithRed:0.11 green:0.2 blue:0.38 alpha:1] setFill];
        UIRectFill(bounds);
        [[UIColor colorWithRed:0.32 green:0.42 blue:0.78 alpha:1] setFill];
        [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(size.width * 0.27, -size.height * 0.24, size.height * 1.15, size.height * 1.15)] fill];
        [[UIColor colorWithRed:0.21 green:0.69 blue:0.57 alpha:1] setFill];
        [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(-size.height * 0.28, size.height * 0.30, size.height, size.height)] fill];
        CGRect material = CGRectInset(bounds, size.width * 0.13, size.height * 0.31);
        UIBezierPath *path = [UIBezierPath bezierPathWithRoundedRect:material cornerRadius:material.size.height / 2];
        [[UIColor colorWithWhite:0.10 alpha:index == 1 ? 0.18 : 0.62] setFill];
        [path fill];
        [[UIColor colorWithWhite:1 alpha:index == 1 ? 0.65 : 0.36] setStroke];
        path.lineWidth = 1;
        [path stroke];
        // A compact foreground glyph makes the contrast difference apparent.
        CGFloat line = material.size.height * 0.22, centerX = CGRectGetMidX(material), centerY = CGRectGetMidY(material);
        UIBezierPath *plus = [UIBezierPath bezierPath];
        [plus moveToPoint:CGPointMake(centerX - line, centerY)];
        [plus addLineToPoint:CGPointMake(centerX + line, centerY)];
        [plus moveToPoint:CGPointMake(centerX, centerY - line)];
        [plus addLineToPoint:CGPointMake(centerX, centerY + line)];
        plus.lineWidth = 1.8;
        plus.lineCapStyle = kCGLineCapRound;
        [UIColor.whiteColor setStroke];
        [plus stroke];
    }];
}

SGModSection *SGRGlassSection(void) {
    if (SGBelowiOS26()) return nil;
    SGModRow *style = SGPictureRow(@"Glass", @[@"Regular", @"Clear"], ^NSInteger { return SGRGlassStyle(); },
                                 ^(NSInteger index) { SGSetInt(SGRKeyGlassStyle, index); },
                                 ^UIImage *(NSInteger index, CGSize size) { return glassChoicePicture(index, size); });
    style.pictureSize = CGSizeMake(100, 72);
    style.picturesLead = YES;
    // The picture picker's restart bookkeeping compares the stored value with its value before the first pick.
    SGNeedsRestart(style);
    return SGNotedSection(@"Liquid Glass", @[
        SGWithSymbol(style, @"circle.lefthalf.filled"),
        SGWithSymbol(SGOptionRow(@"Tint glass", @"A light tint of the accent color", SGRKeyGlassTint), @"drop"),
        SGWithSymbol(SGOptionRow(@"Glass reacts to touch", @"The skip and Add to Queue notices swell and shimmer under a finger", SGRKeyGlassTouch), @"hand.tap"),
    ], @"Clear lets more of the page through. It can make text harder to read. The tab bar keeps the system's glass. Its color is on the Tab bar & mini player page.");
}
