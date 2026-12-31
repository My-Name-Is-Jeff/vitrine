#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Album.h"
#import "Shared/AlbumPreview/AlbumPreview.h"

UIViewController *SGAlbumSettingsPage(void) {
    NSArray<SGModSection *> *sections = @[
        SGSection(@"Header", @[
            SGOptionRow(@"Artwork background", nil, SGKeyAlbumBackdrop),
            SGShownRow(@"Explore (video deck)", nil, SGHideAlbumExplore),
            SGShownRow(@"Add to library", nil, SGHideAlbumAddTo),
            SGShownRow(@"Download", nil, SGHideAlbumDownload),
            SGShownRow(@"More options", nil, SGHideAlbumMore),
        ]),
        SGNotedSection(@"On the page", @[
            SGShownRow(@"More by the artist", nil, SGHideAlbumMoreBy),
            SGShownRow(@"Related music videos", nil, SGHideAlbumVideos),
            SGShownRow(@"Concerts", nil, SGHideAlbumConcerts),
            SGShownRow(@"Merch", nil, SGHideAlbumMerch),
            SGShownRow(@"You might also like", nil, SGHideAlbumYouMightLike),
        ], @"Works only with Spotify in English."),
    ];
    return SGAlbumPreviewSettings(NO, nil, sections, @{
        SGKeyAlbumBackdrop: @(SGAlbumPreviewBackdrop), SGHideAlbumExplore: @(SGAlbumPreviewExplore),
        SGHideAlbumAddTo: @(SGAlbumPreviewAdd), SGHideAlbumDownload: @(SGAlbumPreviewDownload),
        SGHideAlbumMore: @(SGAlbumPreviewMore), SGHideAlbumMoreBy: @(SGAlbumPreviewRelated),
        SGHideAlbumVideos: @(SGAlbumPreviewRelated), SGHideAlbumConcerts: @(SGAlbumPreviewRelated),
        SGHideAlbumMerch: @(SGAlbumPreviewRelated), SGHideAlbumYouMightLike: @(SGAlbumPreviewRelated),
    });
}
