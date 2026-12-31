#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Shared/SettingsPreview/ScreenPreview.h"
#import "Redesigned/Kit/SGRHeaderInfo.h"
#import "Playlist.h"
#import "Shared/PreviewArtwork/SGPreviewArtwork.h"

static UIView *preview(NSInteger context) {
    if (!context) {
        BOOL disc=SGHidden(SGRKeyAlbumDisc), vinyl=SGHidden(SGRKeyDiscVinyl);
        NSInteger style=disc?(vinyl?3:2):SGEnabled(SGRKeyFullBleedCovers)?1:0;
        return SGPlaylistPreviewHero(YES,style,NO,YES,YES,YES,YES,@{});
    }
    BOOL glass = SGHidden(SGRKeyPlaylistGlassChips), add = SGHidden(SGRKeyGlassAddButtons);
    UIStackView *chips = SGPreviewStack(@[SGPreviewTile(SGL(@"Add"), @"plus", nil), SGPreviewTile(SGL(@"Edit"), @"pencil", nil)], UILayoutConstraintAxisHorizontal, 8);
    chips.distribution = UIStackViewDistributionFillEqually; chips.accessibilityIdentifier = SGRKeyPlaylistGlassChips;
    if (glass) for (UIView *v in chips.arrangedSubviews) { v.layer.cornerRadius = 12; v.backgroundColor = [UIColor colorWithWhite:1 alpha:0.22]; }
    UIView *addRow = SGPreviewTile(SGL(@"Add songs"), @"plus", SGRKeyGlassAddButtons);
    if (add) { addRow.layer.cornerRadius = 12; addRow.backgroundColor = [UIColor colorWithWhite:1 alpha:0.22]; }
    NSMutableArray *list = [NSMutableArray arrayWithObjects:chips, addRow, nil];
    for (NSString *title in @[@"Starboy",@"I Feel It Coming",@"Die For You",@"Party Monster",@"Reminder"]) [list addObject:SGPlaylistPreviewTrack(title)];
    return SGPreviewStack(list, UILayoutConstraintAxisVertical, 5);
}

UIViewController *SGRPlaylistSettingsPage(void) {
    SGModRow *cover = SGRCoverAppearanceRow();
    SGModRow *chips = SGOptionRow(@"Glass playlist chips", @"Liked Songs' genres and a playlist's Add, Mix and Edit on Liquid Glass", SGRKeyPlaylistGlassChips);
    SGModRow *add = SGOptionRow(@"Glass add buttons", @"Add songs in a playlist and Import in Local Files on Liquid Glass", SGRKeyGlassAddButtons);
    chips.visible = add.visible = ^BOOL { return SGRedesignAvailable(); };
    NSArray *sections = @[SGSection(@"Header", @[cover]), SGSection(@"Tracks", @[chips, add])];
    return SGScreenPreviewHeroPage(@"Playlists", SGRestartNote, sections, nil, @[@"Header", @"Tracks"], @[@0,@1], ^UIView *(NSInteger context, NSArray<SGModRow *> *rows) { return preview(context); });
}
