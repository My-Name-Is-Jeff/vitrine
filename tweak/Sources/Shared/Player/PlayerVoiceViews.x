// What Spotify looks up by the song's address and not in the player's state, while the DJ speaks before the song (PlayerVoice.h): the
// title and the artist in the player, and the cover in the now playing bar and on the Lock Screen. The song keeps its address, so they stay the song's.
// Here the two labels are written over, and get Spotify's text back when the song is heard, and the other covers
// are Spotify's circle.
//
// A marquee writes its label again only when it is asked for its height or laid out after a new song (PlayerTitle.x).
#import <MediaPlayer/MediaPlayer.h>
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Core/SGViewTree.h"
#import "NowPlayingExtras.h"
#import "PlayerVoice.h"

static NSHashTable<UIView *> *sMarquees;   // the title's and the artist's, of each of Spotify's players
static char kTheirsKey;                    // on a label that was written over: Spotify's text

static NSString *textFor(UIView *marquee) {
    NSString *name = marquee.accessibilityIdentifier;
    return [name isEqualToString:@"now-playing-title-label"] ? @"DJ" : [name isEqualToString:@"now-playing-subtitle-label"] ? @"" : nil;
}

static UILabel *labelIn(UIView *marquee) {
    for (UIView *view in marquee.subviews) if ([view isKindOfClass:UILabel.class]) return (UILabel *)view;
    return nil;
}

static void rewrite(UIView *marquee) {
    NSString *text = textFor(marquee);
    UILabel *label = text ? labelIn(marquee) : nil;
    if (!label) return;
    NSAttributedString *theirs = objc_getAssociatedObject(label, &kTheirsKey);
    BOOL ours = theirs && [label.text ?: @"" isEqualToString:text];
    if (!SGPlayerVoice()) {
        if (ours) label.attributedText = theirs;
        if (theirs) objc_setAssociatedObject(label, &kTheirsKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    NSAttributedString *now = label.attributedText;
    if (ours || !now.length) return;
    objc_setAssociatedObject(label, &kTheirsKey, now, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    label.attributedText = [[NSAttributedString alloc] initWithString:text attributes:[now attributesAtIndex:0 effectiveRange:NULL]];
}

%hook _TtCE14Encore_TextKitO16EncoreFoundation6Encore12MarqueeLabel
- (CGSize)intrinsicContentSize {
    CGSize size = %orig;
    if (SGPlayerVoice()) rewrite((UIView *)self);
    return size;
}

- (void)layoutSubviews {
    UIView *marquee = (UIView *)self;
    if (textFor(marquee)) {
        [sMarquees addObject:marquee];
        if (SGPlayerVoice()) [marquee intrinsicContentSize];   // or this pass writes the song's title and measures that
    }
    %orig;
}
%end

// The circle that Spotify's DJ screen draws, in its colors.
static UIImage *circle(void) {
    static UIImage *image;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        CGRect bounds = CGRectMake(0, 0, 200, 200);
        image = [[[UIGraphicsImageRenderer alloc] initWithBounds:bounds] imageWithActions:^(UIGraphicsImageRendererContext *context) {
            [[UIColor colorWithRed:0x0A / 255.0 green:0x59 / 255.0 blue:0xB8 / 255.0 alpha:1] setFill];
            [context fillRect:bounds];
            UIBezierPath *path = [UIBezierPath bezierPathWithOvalInRect:CGRectInset(bounds, 45, 45)];
            path.lineWidth = 14;
            [[UIColor colorWithRed:0x19 / 255.0 green:0xE6 / 255.0 blue:0x8C / 255.0 alpha:1] setStroke];
            [path stroke];
        }];
    });
    return image;
}

// The Lock Screen's picture, on the info that has the DJ's title only.
static void coverInfo(void) {
    UIImage *image = SGPlayerVoice() ? circle() : nil;
    SGNowPlayingSetExtras(@"voice", image ? @{MPMediaItemPropertyArtwork: [[MPMediaItemArtwork alloc] initWithBoundsSize:image.size requestHandler:^(CGSize size) { return image; }]} : nil, image ? @"DJ" : nil);
}

static __weak UIView *sBar;
static __weak UIImageView *sCover;

static void coverBar(void) {
    static char kCardKey, kImageKey;
    if (!SGPlayerVoice()) {
        [sCover removeFromSuperview];
        return;
    }
    UIView *holder = SGFindIdentifier(SGFindIdentifier(sBar, @"SPTNowPlayingBar", &kCardKey), @"Encore.ImageView", &kImageKey);
    if (!holder || (sCover && sCover.superview == holder)) return;
    [sCover removeFromSuperview];
    UIImageView *cover = [[UIImageView alloc] initWithImage:circle()];
    cover.frame = holder.bounds;
    cover.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    cover.contentMode = UIViewContentModeScaleAspectFill;
    cover.clipsToBounds = YES;
    [holder addSubview:cover];
    sCover = cover;
}

%hook _TtC18NowPlaying_BarImpl27NowPlayingBarViewController
- (void)viewDidLayoutSubviews {
    %orig;
    sBar = ((UIViewController *)self).viewIfLoaded;
    if (SGPlayerVoice()) coverBar();
}
%end

%ctor {
    sMarquees = [NSHashTable weakObjectsHashTable];
    %init;
    [NSNotificationCenter.defaultCenter addObserverForName:SGPlayerVoiceDidChangeNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
        for (UIView *marquee in sMarquees.allObjects) {
            rewrite(marquee);
            [marquee invalidateIntrinsicContentSize];
            [marquee setNeedsLayout];
        }
        coverBar();
        coverInfo();
    }];
}
