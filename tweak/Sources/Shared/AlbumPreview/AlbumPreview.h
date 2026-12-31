#import "Settings/SGModPage.h"

// Only the presentation of existing settings, not album data or playback.
// The two Album settings pages supply their own rows/keys, so the preview
// reads the same defaults and inverted values as the controls themselves.
typedef NS_ENUM(NSInteger, SGAlbumPreviewRole) {
    SGAlbumPreviewBackdrop, SGAlbumPreviewMotion, SGAlbumPreviewRestingMotion,
    SGAlbumPreviewNotes, SGAlbumPreviewLowData, SGAlbumPreviewExplore,
    SGAlbumPreviewAdd, SGAlbumPreviewDownload, SGAlbumPreviewMore,
    SGAlbumPreviewNumbers, SGAlbumPreviewCounts, SGAlbumPreviewArtists,
    SGAlbumPreviewRelated,
};

UIViewController *SGAlbumPreviewSettings(BOOL redesigned, NSString *intro,
    NSArray<SGModSection *> *sections, NSDictionary<NSString *, NSNumber *> *roles);
