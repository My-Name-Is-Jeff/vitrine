// The Stage page (Mod Settings > Sound > Stage, and Karaoke's page), under either look: the stage drawn at its top, each
// part dragged to its place (SGStageView.m), its switch and what it is doing, the venue, Head tracking, and the voice
// model it shares with Karaoke (SGSingModelPicker.m). Everything is heard at once.
#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "Sing.h"
#import "SGSingModelPicker.h"

@interface SGStagePage : SGModPage
@property (nonatomic, readonly) SGStageView *stage;
@end

@implementation SGStagePage

- (void)viewDidLoad {
    [super viewDidLoad];
    _stage = [[SGStageView alloc] initWithFrame:CGRectMake(0, 0, self.tableView.bounds.size.width, 0)];
    [self leadWithPreview:_stage below:nil];
}

@end

static NSString *percent(double value) {
    return [NSString stringWithFormat:@"%.0f%%", value];
}

static SGModRow *numberRow(NSString *title, NSString *key, double low, double high, double step, NSString *(^format)(double)) {
    SGModRow *row = SGSliderRow(title, nil, low, high, step, ^double { return SGStageNumber(key); }, ^(double value) {
        [NSUserDefaults.standardUserDefaults setDouble:value forKey:key];
        SGStageChanged();
    }, format);
    row.waitsOn = SGKeyStage;
    return row;
}

UIViewController *SGStageSettingsPage(BOOL linksToKaraoke) {
    __block __weak SGStagePage *page;
    SGModRow *on = SGOptionRow(@"Stage", nil, SGKeyStage);
    on.changed = ^(BOOL value) {
        SGSetStageOn(value);
        [page.stage refresh];
    };
    SGModRow *status = SGStatActionRow(@"Status", nil, ^NSString *{ return SGStageStatusText(); }, ^{
        SGShowNotice(page, SGL(@"Stage"), SGStageStatusDetail() ?: SGStageStatusText());
    });
    SGModRow *back = SGActionRow(@"Put every part back", nil, ^{
        SGStageResetSpots();
        [page.stage placeMarksAnimated:YES];
    });
    // By SGStageVenue's numbers.
    SGModRow *venue = SGChoiceRow(@"Venue", nil, SGKeyStageVenue, @[@"Off", @"Voice only", @"Studio", @"Club", @"Concert hall", @"Open air"], SGStageVenueOff);
    venue.choiceNotes = @[@"The song as recorded, with no room around it", @"A small room around the singer, and none around the band",
                          @"A small, bright room", @"A low, dark room, close around you", @"A large hall that rings for two seconds",
                          @"No walls, with a faint echo from far off"];
    venue.chosen = ^(NSInteger index) { SGStageChanged(); };
    venue.waitsOn = SGKeyStage;
    SGModRow *head = SGOptionRow(@"Head tracking", @"With AirPods, the stage stays in place as you turn your head", SGKeyStageHead);
    head.changed = ^(BOOL value) {
        SGSetStageHead(value);
        [page.stage refresh];
    };
    head.waitsOn = SGKeyStage;
    SGModRow *front = numberRow(@"Back in front", SGKeyStageFront, 5, 60, 1, ^NSString *(double value) { return [NSString stringWithFormat:SGL(@"After %.0f s"), value]; });
    front.waitsOn = SGKeyStageHead;
    head.visible = front.visible = ^BOOL { return SGStageHeadAvailable(); };
    // The aliases are what settings search finds on the picker.
    SGModRow *model = SGStatRow(@"Voice model", nil);
    __block SGSingModelPicker *picker = nil;
    model.cell = ^UITableViewCell *(UITableView *table) {
        if (!picker) picker = [[SGSingModelPicker alloc] initWithChange:^{
            // Stage's switch goes off with a removed model, and the parts drawn follow the chosen one.
            [page.tableView reloadData];
            [page.stage refresh];
        }];
        [picker refresh];
        return picker;
    };
    NSMutableArray<SGModSection *> *sections = [NSMutableArray arrayWithObjects:
        SGNotedSection(nil, @[on, status, back],
                       @"Stage plays each part of a song from where you place it. A part left in its own place plays exactly as recorded. "
                       @"Stage works with or without Karaoke, and best with headphones. "
                       @"Stage uses more battery and can warm the iPhone."),
        SGNotedSection(@"Venue", @[venue,
            numberRow(@"Room", SGKeyStageRoom, 0, 100, 5, ^NSString *(double value) { return percent(value); }),
            numberRow(@"Instruments width", SGKeyStageWidth, 0, 200, 5, ^NSString *(double value) { return percent(value); }),
        ], @"Venue is the place the song seems to play in, and Room is how much of it you hear. Instruments width spreads everything but the voice "
           @"wider than the recording, or narrows it below 100%."),
        SGNotedSection(@"Head tracking", @[head, front],
                       @"This needs headphones that track your head: AirPods Pro, AirPods 3 or later, or AirPods Max. It asks for Motion & Fitness "
                       @"the first time. Back in front is how long you stay turned before the stage is ahead of you again. While iOS's Spatialize "
                       @"Stereo is on, iOS already holds the song in place, and the stage does not turn."),
        SGNotedSection(@"Voice model", @[model],
                       @"Stage and Karaoke share this model. Instruments tells the voice, the drums, the bass and the rest apart. The other two tell "
                       @"only the voice from the band. No model is downloaded until you tap its button."),
        nil];
    if (linksToKaraoke) {
        SGModRow *karaoke = SGPageRow(@"Karaoke", ^UIViewController *{ return SGSingSettingsPage(); });
        karaoke.subtitle = @"The levels of the vocals and the instruments";
        karaoke.value = ^NSString *{ return SGSingSummary(); };
        [sections addObject:SGSection(nil, @[karaoke])];
    }
    SGStagePage *made = [[SGStagePage alloc] initWithTitle:@"Stage" intro:nil sections:sections footer:nil];
    page = made;
    return made;
}
