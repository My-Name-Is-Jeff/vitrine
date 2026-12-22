// Album redesign: how often each track was played on Spotify, on the row's second line, where Spotify's artist page has it.
// Off until switched on, as the Music app's rows have a title alone. The counts are Spotify's own
// (Shared/SpotifyMetadata), asked for once a page, and matched to a row by its title.
//
// The line is a label of the mod's on the row, over the place of Spotify's artists, which go by alpha (AlbumRows.x): the
// count alone where the artists only repeat the album's, else before them.
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Shared/SpotifyMetadata/SpotifyMetadata.h"
#import "Album.h"

static char kCountsKey, kLabelKey;

@interface SGRAlbumPlays : NSObject
@property (nonatomic, copy) NSString *albumID;
@property (nonatomic, copy) NSDictionary<NSString *, NSNumber *> *counts;   // nil until they came
@end
@implementation SGRAlbumPlays
@end

BOOL SGRAlbumCountsOn(void) { return SGFlag(SGRKeyAlbumPlayCounts, NO); }

void SGRAlbumAskCounts(UIView *page, NSString *albumID, void (^arrived)(void)) {
    if (!SGRAlbumCountsOn()) return;
    SGRAlbumPlays *plays = objc_getAssociatedObject(page, &kCountsKey);
    if ([plays.albumID isEqualToString:albumID]) return;
    plays = [SGRAlbumPlays new];
    plays.albumID = albumID;
    objc_setAssociatedObject(page, &kCountsKey, plays, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    __weak UIView *weakPage = page;
    __weak SGRAlbumPlays *weakPlays = plays;
    SGSpotifyPlayCounts([@"spotify:album:" stringByAppendingString:albumID], ^(NSDictionary<NSString *, NSNumber *> *counts) {
        SGRAlbumPlays *now = weakPlays;
        if (!now || objc_getAssociatedObject(weakPage, &kCountsKey) != now) return;
        now.counts = counts ?: @{};
        arrived();
    });
}

NSString *SGRAlbumCountOf(UIView *page, NSString *title, BOOL *coming) {
    SGRAlbumPlays *plays = SGRAlbumCountsOn() ? objc_getAssociatedObject(page, &kCountsKey) : nil;
    *coming = plays && !plays.counts;
    NSNumber *count = title ? plays.counts[title] : nil;
    return count ? [NSNumberFormatter localizedStringFromNumber:count numberStyle:NSNumberFormatterDecimalStyle] : nil;
}

void SGRAlbumLayCount(UIView *row, UILabel *artists, NSString *text, CGFloat end) {
    UILabel *label = objc_getAssociatedObject(row, &kLabelKey);
    if (!label) {
        label = [UILabel new];
        label.isAccessibilityElement = NO;
        label.textColor = SGRSecondary();
        objc_setAssociatedObject(row, &kLabelKey, label, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    BOOL rtl = row.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    label.textAlignment = rtl ? NSTextAlignmentRight : NSTextAlignmentLeft;
    if (![label.font isEqual:artists.font]) label.font = artists.font;
    if (![label.text isEqualToString:text]) label.text = text;
    CGRect place = [artists convertRect:artists.bounds toView:row];
    CGFloat start = rtl ? CGRectGetMaxX(place) : place.origin.x;
    CGRect frame = CGRectMake(MIN(start, end), place.origin.y, fabs(end - start), place.size.height);
    if (!CGRectEqualToRect(label.frame, frame)) label.frame = frame;
    if (label.superview != row) [row addSubview:label];
}

void SGRAlbumRemoveCount(UIView *row) {
    [(UIView *)objc_getAssociatedObject(row, &kLabelKey) removeFromSuperview];
}
