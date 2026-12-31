#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Shared/SettingsPreview/ScreenPreview.h"
#import "Playlist.h"
#import "Shared/PreviewArtwork/SGPreviewArtwork.h"

static UIView *playlistPreview(NSInteger context, NSArray<SGModRow *> *rows) {
    if (context == 0) {
        return SGPlaylistPreviewHero(SGPreviewShown(rows,SGHidePlaylistArtwork,YES),1,
            SGPreviewShown(rows,SGKeyPlaylistBackdrop,NO),SGPreviewShown(rows,SGHidePlaylistCreator,YES),
            SGPreviewShown(rows,SGHidePlaylistLength,YES),SGPreviewShown(rows,SGHidePlaylistDescription,YES),
            SGPreviewShown(rows,SGHidePlaylistAddTo,YES),@{@"artwork":SGHidePlaylistArtwork,@"creator":SGHidePlaylistCreator,
            @"length":SGHidePlaylistLength,@"description":SGHidePlaylistDescription,@"backdrop":SGKeyPlaylistBackdrop});
    }
    NSMutableArray *items = [NSMutableArray array];
    NSArray *keys = context == 1 ? @[SGHidePlaylistVideo, SGHidePlaylistAddTo, SGHidePlaylistDownload, SGHidePlaylistShare, SGHidePlaylistMore] : @[SGHidePlaylistPills, SGHidePlaylistFind];
    NSArray *icons = context == 1 ? @[@"play.rectangle", @"plus.circle", @"arrow.down.circle", @"square.and.arrow.up", @"ellipsis"] : @[@"capsule", @"magnifyingglass"];
    for (SGModRow *row in rows) {
        NSUInteger i = [keys indexOfObject:row.key ?: @""];
        if (i != NSNotFound && SGPreviewShown(rows, row.key, YES)) [items addObject:SGPreviewTile(SGL(row.title), icons[i], row.key)];
    }
    if (context == 2) for (NSString *title in @[@"Starboy",@"I Feel It Coming",@"Die For You",@"Party Monster",@"Reminder"]) [items addObject:SGPlaylistPreviewTrack(title)];
    if (!items.count) [items addObject:SGPreviewLabel(SGL(@"None"), 14, UIFontWeightRegular, SGPreviewSecondary())];
    return SGPreviewStack(items, UILayoutConstraintAxisVertical, 6);
}

UIViewController *SGPlaylistSettingsPage(void) {
    NSArray *sections = @[
        SGSection(@"Header", @[
            SGOptionRow(@"Artwork background", nil, SGKeyPlaylistBackdrop),
            SGShownRow(@"Cover artwork", nil, SGHidePlaylistArtwork),
            SGShownRow(@"Description", nil, SGHidePlaylistDescription),
            SGShownRow(@"Creator and collaborators", nil, SGHidePlaylistCreator),
            SGShownRow(@"Length and saves", nil, SGHidePlaylistLength),
        ]),
        SGSection(@"Buttons", @[
            SGShownRow(@"Video", nil, SGHidePlaylistVideo),
            SGShownRow(@"Add to library", nil, SGHidePlaylistAddTo),
            SGShownRow(@"Download", nil, SGHidePlaylistDownload),
            SGShownRow(@"Share", nil, SGHidePlaylistShare),
            SGFormerly(SGShownRow(@"More options", nil, SGHidePlaylistMore), @"More"),
        ]),
        SGSection(@"Above the tracks", @[
            SGShownRow(@"Curation pills", nil, SGHidePlaylistPills),
            SGShownRow(@"Find and sort bar", nil, SGHidePlaylistFind),
        ]),
    ];
    return SGScreenPreviewHeroPage(@"Playlists", nil, sections, nil, @[@"Header", @"Buttons", @"Tracks"], @[@0,@1,@2], ^UIView *(NSInteger context, NSArray<SGModRow *> *rows) {
        return playlistPreview(context, rows);
    });
}
