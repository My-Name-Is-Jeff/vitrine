#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Artist.h"
#import "Shared/SettingsPreview/ArtistPreview.h"

UIViewController *SGRArtistSettingsPage(void) {
    NSArray<SGModSection *> *sections = @[
        SGNotedSection(@"Header", @[
            SGSwitchRow(@"Artist logos", @"In place of the name on an artist's page", SGRKeyArtistLogo),
        ], @"Only the artist's name is sent to Apple Music."),
        SGSection(@"On an artist's page", @[
            SGHiddenAtFirstRow(@"Videos", @"In the Music list, and in the Video tab", SGRKeyArtistHideVideos),
            SGHiddenAtFirstRow(@"Music, Video and Merch tabs", @"Off shows the Music list alone", SGRKeyArtistHideTabs),
            SGShownRow(@"Artist pick", nil, SGRKeyArtistHidePick),
            SGShownRow(@"Release countdown", @"The pre-save of an upcoming release", SGRKeyArtistHideCountdown),
            SGShownRow(@"About", nil, SGRKeyArtistHideAbout),
        ]),
    ];
    return SGArtistPreviewPage(SGRestartNote, sections, @{@"logo":SGRKeyArtistLogo});
}
