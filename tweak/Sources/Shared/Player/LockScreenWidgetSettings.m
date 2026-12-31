// The original player settings, with a pinned, entirely local example.
#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "PlayerSettings.h"
#import "Shared/SettingsPreview/ScreenPreview.h"
#import "Shared/AnimatedArtwork/AnimatedArtwork.h"
#import "Shared/AnimatedArtwork/SGLyricsClipPicture.h"
#import "Shared/LockScreenLyrics/LockScreenLyrics.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/PreviewArtwork/SGPreviewArtwork.h"

static UIView *stylePreview(NSInteger variant) {
    static NSCache<NSNumber *, UIImage *> *cache; static dispatch_once_t once;
    dispatch_once(&once, ^{ cache = [NSCache new]; cache.countLimit = 5; });
    UIImage *image = [cache objectForKey:@(variant)];
    if (!image) { image = SGLyricsClipPicture(variant, CGSizeMake(88, 88)); if (image) [cache setObject:image forKey:@(variant)]; }
    UIImageView *view = [[UIImageView alloc] initWithImage:image]; view.contentMode = UIViewContentModeScaleAspectFill;
    view.clipsToBounds = YES; view.layer.cornerRadius = 9; SGPreviewWidth(view, 88); SGPreviewHeight(view, 88);
    return view;
}
static UIView *starboy(CGFloat side) {
    UIImageView *view=[[UIImageView alloc] initWithImage:SGPreviewCachedArtwork(SGPreviewStarboyArtwork)];
    view.backgroundColor=SGColorRGB(0x171723); view.contentMode=UIViewContentModeScaleAspectFill;
    view.clipsToBounds=YES; view.layer.cornerRadius=side*.15; SGPreviewWidth(view,side); SGPreviewHeight(view,side);
    __weak UIImageView *weak=view;
    SGPreviewLoadArtwork(SGPreviewStarboyArtwork,^(UIImage *artwork){ if(artwork) weak.image=artwork; });
    return view;
}
static UIView *lockPreview(NSInteger context, NSArray<SGModRow *> *rows) {
    UIColor *white = UIColor.whiteColor, *muted = SGPreviewSecondary();
    SGLockArtwork mode = SGLockScreenArtwork();
    if (mode < SGLockArtworkOff || mode > SGLockArtworkMotionLyrics) mode = SGLockArtworkOff;
    BOOL words = SGPreviewShown(rows, SGKeyLockScreenLyrics, NO);
    BOOL translated = words && SGPreviewShown(rows, SGKeyLockScreenTranslation, NO);
    BOOL artistInTitle = words && SGPreviewShown(rows, SGKeyLockScreenArtistInTitle, NO);
    BOOL star = mode != SGLockArtworkOff && SGPreviewShown(rows, SGKeyLockScreenStar, NO);
    NSDate *now=[NSDate date]; NSDateFormatter *formatter=[NSDateFormatter new];
    formatter.dateFormat=[NSDateFormatter dateFormatFromTemplate:@"EEEEdMMMM" options:0 locale:NSLocale.currentLocale];
    UILabel *date=SGPreviewLabel([formatter stringFromDate:now],16,UIFontWeightSemibold,white);
    date.textAlignment=NSTextAlignmentCenter;
    NSString *timeFormat=[NSDateFormatter dateFormatFromTemplate:@"jmm" options:0 locale:NSLocale.currentLocale];
    formatter.dateFormat=[[timeFormat stringByReplacingOccurrencesOfString:@"a" withString:@""] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    UILabel *clock=SGPreviewLabel([formatter stringFromDate:now],78,UIFontWeightLight,[UIColor colorWithWhite:1 alpha:.9]);
    clock.textAlignment=NSTextAlignmentCenter; SGPreviewHeight(clock,84);
    NSString *title=artistInTitle ? @"Starboy · The Weeknd" : @"Starboy";
    UIView *art=starboy(40);
    UILabel *name=SGPreviewLabel(title,14,UIFontWeightSemibold,white); name.accessibilityIdentifier=SGKeyLockScreenArtistInTitle;
    UILabel *sub=SGPreviewLabel(words?(translated?@"Sobre el agua tranquila":@"Across the quiet water"):@"The Weeknd",12,UIFontWeightRegular,muted);
    sub.accessibilityIdentifier=SGKeyLockScreenLyrics;
    UIStackView *track=SGPreviewStack(@[art,SGPreviewStack(@[name,sub],UILayoutConstraintAxisVertical,3)],UILayoutConstraintAxisHorizontal,8);
    if (star) { UIImageView *icon=SGPreviewIcon(@"star.fill",UIColor.systemYellowColor,19); icon.accessibilityIdentifier=SGKeyLockScreenStar; [track addArrangedSubview:icon]; }
    UIProgressView *progress=[UIProgressView new]; progress.progress=.34; progress.tintColor=white; progress.trackTintColor=[UIColor colorWithWhite:1 alpha:.2]; SGPreviewHeight(progress,5);
    UILabel *elapsed=SGPreviewLabel(@"1:12",11,UIFontWeightRegular,muted),*remaining=SGPreviewLabel(@"-2:18",11,UIFontWeightRegular,muted);
    UIStackView *times=SGPreviewStack(@[elapsed,remaining],UILayoutConstraintAxisHorizontal,0); times.distribution=UIStackViewDistributionEqualSpacing;
    NSMutableArray *player=[NSMutableArray arrayWithObject:track];
    BOOL videoShown=context==0&&SGPreviewShown(rows,SGKeyHideLockScreenVideoLabel,YES);
    if (videoShown) {
        UILabel *video=SGPreviewLabel(SGL(@"Video available"),10,UIFontWeightMedium,muted);
        video.accessibilityIdentifier=SGKeyHideLockScreenVideoLabel; [player addObject:video];
    }
    [player addObjectsFromArray:@[progress,times]];
    UIStackView *card=SGPreviewStack(player,UILayoutConstraintAxisVertical,5);
    card.layoutMarginsRelativeArrangement=YES; card.layoutMargins=UIEdgeInsetsMake(14,12,10,12);
    card.backgroundColor=SGColorRGB(0x1B1E2A); card.layer.cornerRadius=23; card.layer.cornerCurve=kCACornerCurveContinuous;
    UIView *space=[UIView new]; SGPreviewHeight(space,context==0?(videoShown?18:31):0);
    NSMutableArray *scene=[NSMutableArray arrayWithArray:@[date,clock,space]];
    if (context == 1) {
        NSInteger style = SGInt(SGKeyLockScreenLyricsStyle, 0);
        NSInteger variant = mode == SGLockArtworkOff ? 0 : (style >= 0 && style < 5 ? style : 0);
        UIView *large = SGLockArtworkShowsLyrics(mode) ? stylePreview(variant) : starboy(88);
        large.accessibilityIdentifier = SGKeyLockScreenLyricsStyle;
        UILabel *type = SGPreviewLabel(SGL(SGLockScreenArtworkSummary()), 12, UIFontWeightSemibold, white);
        NSArray *labels = SGLockArtworkShowsLyrics(mode) ? @[type, SGPreviewLabel(@"Across the quiet water", 13, UIFontWeightMedium, white)] : @[type];
        NSMutableArray *text = [labels mutableCopy];
        if (SGLockArtworkShowsLyrics(mode) && SGPreviewShown(rows, SGKeyLockScreenLyricsTranslation, NO))
            [text addObject:SGPreviewLabel(@"Sobre el agua tranquila", 11, UIFontWeightRegular, muted)];
        UIStackView *artRow = SGPreviewStack(@[large, SGPreviewStack(text, UILayoutConstraintAxisVertical, 5)], UILayoutConstraintAxisHorizontal, 12);
        artRow.alignment = UIStackViewAlignmentCenter;
        // A still representative sample, not the system's actual animation, cover or widget.
        [scene addObject:artRow];
        UIStackView *mini = SGPreviewStack(@[SGPreviewLabel(title, 12, UIFontWeightSemibold, white), SGPreviewIcon(star ? @"star.fill" : @"pause.fill", white, 19)], UILayoutConstraintAxisHorizontal, 8);
        if (star) mini.accessibilityIdentifier = SGKeyLockScreenStar;
        [scene addObject:mini];
    } else [scene addObject:card];
    return SGPreviewStack(scene, UILayoutConstraintAxisVertical, 2);
}

// Widget first: the line in place of the artist (on the Lyrics page too, the same switch) and Like and dislike,
// the one lock screen control a song gets, which the Artwork section's star takes the place of
// (Shared/AnimatedArtwork/LockScreenStar.x locks the flag off). Spotify's flags for podcasts, audiobooks and its
// own lock screen artwork stay on the All flags page: the Artwork section is the mod's.
UIViewController *SGLockScreenWidgetPage(void) {
    SGModRow *likes = SGFlagRow(@"Like and dislike buttons", @"ios-feature-lockscreen.like_dislike_enabled");
    SGModRow *video = SGFormerly(SGShownRow(@"“Video available” label", @"Spotify's label for a song or episode with a video", SGKeyHideLockScreenVideoLabel), @"Video available");
    // The star is there from iOS 26 on, so nothing locks the buttons below it.
    NSString *note = nil;
    if (@available(iOS 26.0, *)) note = @"Like and dislike buttons are off while Star button switches artwork and lyrics is on: the star takes their place.";
    return SGScreenPreviewHeroPage(@"Lock screen", SGRestartNote, @[
        SGNotedSection(@"Player", @[SGLockScreenLyricsRow(), SGLockScreenArtistInTitleRow(), SGLockScreenTranslationRow(), likes, video], note),
        SGSection(@"Artwork", SGLockScreenMotionRows()),
    ], nil, @[@"Player", @"Artwork"], @[@0, @1], ^UIView *(NSInteger context, NSArray<SGModRow *> *rows) { return lockPreview(context, rows); });
}
