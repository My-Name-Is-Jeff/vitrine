#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Shared/AnimatedArtwork/AnimatedArtwork.h"
#import "Redesigned/Kit/SGRMiniatures.h"
#import "Redesigned/Kit/SGRRestingCovers.h"
#import "Album.h"
#import "Shared/AlbumPreview/AlbumPreview.h"

UIViewController *SGRAlbumSettingsPage(void) {
    NSArray<SGModSection *> *sections = @[
        SGNotedSection(@"Apple Music", @[
            SGSwitchRow(@"Animated covers", @"At the top of an album that has one, about 5 MB each", SGRKeyAlbumMotion),
            SGAppliesAtOnce(SGOptionRow(@"Animated covers on Home and Search", @"One at a time when you stop scrolling or typing, only on Wi-Fi", SGRKeyRestingCovers)),
            SGRWithLooks(SGSwitchRow(@"Album notes", @"What Apple Music writes about an album, above its tracks, and its genre", SGRKeyAlbumNotes), SGRMiniatureNoNote, SGRMiniatureNote),
            SGAppliesAtOnce(SGOptionRow(@"Download in Low Data Mode", @"Also for the player and the lock screen", SGKeyMotionLowData)),
        ], @"Only the names of albums and artists are sent to Apple Music. With animated covers on Home and Search, that includes albums that are only on screen and the top result of a search. "
                          @"A cover stays still in Low Power Mode."),
        SGSection(@"Tracks", @[
            SGRWithLooks(SGSwitchRow(@"Track numbers", @"The number of each track, before its title", SGRKeyAlbumTrackNumbers), SGRMiniatureTracks, SGRMiniatureTrackNumbers),
            SGRWithLooks(SGAppliesAtOnce(SGOptionRow(@"Play counts", @"How often each track was played on Spotify, under its title", SGRKeyAlbumPlayCounts)), SGRMiniatureTracks, SGRMiniaturePlayCounts),
            SGFormerly(SGHiddenAtFirstRow(@"Artist under every track", @"Even when it is the album's own", SGRKeyAlbumHideTrackArtists), @"Repeated track artists"),
        ]),
        SGNotedSection(@"Under an album's tracks", @[
            SGHiddenAtFirstRow(@"More by the artist", nil, SGRKeyAlbumHideMoreBy),
            SGHiddenAtFirstRow(@"Related music videos", nil, SGRKeyAlbumHideVideos),
            SGHiddenAtFirstRow(@"Concerts", nil, SGRKeyAlbumHideConcerts),
            SGHiddenAtFirstRow(@"Merch", nil, SGRKeyAlbumHideMerch),
            SGHiddenAtFirstRow(@"You might also like", nil, SGRKeyAlbumHideYouMightLike),
            SGHiddenAtFirstRow(@"Everything else", @"Any other section Spotify sends", SGRKeyAlbumHideOther),
        ], @"Vitrine recognizes sections by their English names. With Spotify in another language, Everything else controls them all."),
    ];
    return SGAlbumPreviewSettings(YES, SGRestartNote, sections, @{
        SGRKeyAlbumMotion: @(SGAlbumPreviewMotion), SGRKeyRestingCovers: @(SGAlbumPreviewRestingMotion),
        SGRKeyAlbumNotes: @(SGAlbumPreviewNotes), SGKeyMotionLowData: @(SGAlbumPreviewLowData),
        SGRKeyAlbumTrackNumbers: @(SGAlbumPreviewNumbers), SGRKeyAlbumPlayCounts: @(SGAlbumPreviewCounts),
        SGRKeyAlbumHideTrackArtists: @(SGAlbumPreviewArtists), SGRKeyAlbumHideMoreBy: @(SGAlbumPreviewRelated),
        SGRKeyAlbumHideVideos: @(SGAlbumPreviewRelated), SGRKeyAlbumHideConcerts: @(SGAlbumPreviewRelated),
        SGRKeyAlbumHideMerch: @(SGAlbumPreviewRelated), SGRKeyAlbumHideYouMightLike: @(SGAlbumPreviewRelated),
        SGRKeyAlbumHideOther: @(SGAlbumPreviewRelated),
    });
}
