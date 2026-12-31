// Standalone UIKit demonstration of the contextual preview components. No media or Spotify host is needed.
#import <UIKit/UIKit.h>
#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Redesigned/Player/PlayerContextPreview.h"
#import "Redesigned/Player/Player.h"
#import "Redesigned/Player/PlayerChorus.h"
#import "Redesigned/Player/PlayerQuality.h"
#import "Native/Player/NowPlaying.h"

extern void SGFixtureShowTrack(NSString *title,NSString *artist,UIColor *color,BOOL playing,double elapsed);

static UIView *part(UIView *view, NSString *identifier) {
    if ([view.accessibilityIdentifier isEqualToString:identifier]) return view;
    for (UIView *child in view.subviews) { UIView *v = part(child, identifier); if (v) return v; }
    return nil;
}
static NSArray<UIView *> *allViews(UIView *view) {
    if (!view) return @[];
    NSMutableArray *all = [NSMutableArray arrayWithObject:view];
    for (UIView *child in view.subviews) [all addObjectsFromArray:allViews(child)];
    return all;
}

@interface DemoPage : SGModPage
@property (nonatomic, strong) SGRPlayerContextPreview *contextPreview;
@property (nonatomic, strong) UIView *demoBackground;
@end
@implementation DemoPage
- (void)viewDidLoad {
    [super viewDidLoad];
    self.demoBackground = [UIView new];
    self.demoBackground.backgroundColor = SGColorRGB(0x263957);
    self.demoBackground.layer.cornerRadius = 24;
    self.demoBackground.clipsToBounds = YES;
    self.demoBackground.accessibilityIdentifier = @"original-background-fixture";
    UILabel *label = [UILabel new];
    label.text = @"Artwork / background fixture";
    label.textColor = UIColor.whiteColor; label.textAlignment = NSTextAlignmentCenter;
    label.translatesAutoresizingMaskIntoConstraints = NO;
    [self.demoBackground addSubview:label];
    [NSLayoutConstraint activateConstraints:@[
        [label.centerXAnchor constraintEqualToAnchor:self.demoBackground.centerXAnchor],
        [label.centerYAnchor constraintEqualToAnchor:self.demoBackground.centerYAnchor],
    ]];
    self.contextPreview = [[SGRPlayerContextPreview alloc] initWithBackground:self.demoBackground provider:^SGPlayerPreviewState {
        return SGRPlayerControlsPreviewState();
    }];
    [self leadWithPreview:self.contextPreview below:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(prefsChanged:) name:NSUserDefaultsDidChangeNotification object:nil];
}
- (void)prefsChanged:(NSNotification *)note {
    __weak DemoPage *weak = self;
    dispatch_async(dispatch_get_main_queue(), ^{ [weak.contextPreview refreshAfterSettingsChangePreferBackground:NO]; });
}
- (CGFloat)layOutHeaderForWidth:(CGFloat)width {
    UIEdgeInsets margins = self.tableView.layoutMargins;
    self.contextPreview.frame = CGRectMake(margins.left, 12, MAX(1, width - margins.left - margins.right), 224);
    return CGRectGetMaxY(self.contextPreview.frame);
}
@end

static SGModPage *redesignedPage(void) {
    // The real context and provider, on the ordinary settings framework; the background is a synthetic fixture.
    NSArray *rows = @[
        SGSwitchRow(@"Queue in the player", nil, SGRKeyPlayerQueue),
        SGSwitchRow(@"Lyrics line", nil, SGRKeyPlayerLyricLine),
        SGSwitchRow(@"Volume slider", nil, SGRKeyPlayerVolume),
        SGSwitchRow(@"Show choruses", nil, SGRKeyPlayerChoruses),
        SGOptionRow(@"Streaming quality under the progress bar", nil, SGRKeyPlayerQuality),
        SGOptionRow(@"Buttons in the cover's color", nil, SGRKeyPlayerFollowsCover),
        SGSwitchRow(@"Color the device button", nil, SGRKeyPlayerLitDevice),
        SGOptionRow(@"Device name", nil, SGRKeyPlayerDeviceName),
        SGOptionRow(@"Spotify's icons", nil, SGRKeyPlayerSpotifyIcons),
        SGShownRow(@"Shuffle", nil, SGRKeyPlayerHideShuffle),
        SGShownRow(@"Repeat", nil, SGRKeyPlayerHideRepeat),
    ];
    return [[DemoPage alloc] initWithTitle:@"Player" intro:nil sections:@[SGSection(@"Controls", rows)] footer:nil];
}
static SGModPage *nativePage(void) {
    return [[SGModPage alloc] initWithTitle:@"Player" intro:SGRestartNote sections:SGNativePlayerScreenSections(@[]) footer:nil];
}

@interface App : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@property (nonatomic, strong) SGModPage *page;
@property (nonatomic, strong) NSMutableArray<NSString *> *results;
@property (nonatomic) NSUInteger failures;
@end
@implementation App
- (void)check:(BOOL)ok text:(NSString *)message {
    if (!ok) self.failures++;
    NSString *line = [NSString stringWithFormat:@"%@ %@", ok ? @"PASS" : @"FAIL", message];
    [self.results addObject:line]; NSLog(@"%@", line);
}
- (NSIndexPath *)pathFor:(NSString *)title {
    for (NSUInteger i = 0; i < self.page.settingsSections.count; i++) {
        NSArray<SGModRow *> *rows = self.page.settingsSections[i].rows;
        for (NSUInteger j = 0; j < rows.count; j++) if ([rows[j].title isEqualToString:title]) return [NSIndexPath indexPathForRow:(NSInteger)j inSection:(NSInteger)i];
    }
    return nil;
}
- (UITableViewCell *)showPath:(NSIndexPath *)path {
    UITableView *table = self.page.tableView;
    [table scrollToRowAtIndexPath:path atScrollPosition:UITableViewScrollPositionMiddle animated:NO];
    [table layoutIfNeeded];
    return [table cellForRowAtIndexPath:path];
}
- (void)toggle:(NSString *)title on:(BOOL)on {
    for (UIView *view in allViews([self showPath:[self pathFor:title]])) if ([view isKindOfClass:UISwitch.class]) {
        UISwitch *control = (UISwitch *)view;
        [control setOn:on animated:NO];
        [control sendActionsForControlEvents:UIControlEventValueChanged];
        return;
    }
}
- (void)finish {
    NSString *report = [NSString stringWithFormat:@"%lu checks, %lu failures\n%@\n", (unsigned long)self.results.count,
                        (unsigned long)self.failures, [self.results componentsJoinedByString:@"\n"]];
    NSString *documents = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    [report writeToFile:[documents stringByAppendingPathComponent:@"verification.txt"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
    NSLog(@"%@", report);
}
- (void)verifyRedesign {
    DemoPage *page = (DemoPage *)self.page;
    SGRPlayerContextPreview *context = page.contextPreview;
    UIView *preview = context.controls;
    [self check:context.mode == 0 && page.demoBackground.window && !preview.window text:@"background is the initial context; controls sample is detached"];
    CGFloat headerHeight = page.tableView.tableHeaderView.bounds.size.height;
    [self toggle:@"Queue in the player" on:NO];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 500 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        [self check:context.mode == 1 && preview.window && !page.demoBackground.window text:@"changing actual queue switch selects controls and detaches background"];
        [self check:part(preview, @"preview-queue").hidden && !part(preview, @"preview-artwork").hidden text:@"queue off shows representative artwork"];
        [self check:!part(preview, @"preview-focus").hidden text:@"changed region is visually outlined"];
        [self toggle:@"Queue in the player" on:YES];
        [self toggle:@"Lyrics line" on:NO];
        [self toggle:@"Volume slider" on:NO];
        [self toggle:@"Show choruses" on:NO];
        [self toggle:@"Streaming quality under the progress bar" on:YES];
        [self toggle:@"Device name" on:YES];
        [self toggle:@"Buttons in the cover's color" on:YES];
        [self toggle:@"Color the device button" on:NO];
        [self toggle:@"Spotify's icons" on:YES];
        [self toggle:@"Shuffle" on:NO];
        [self toggle:@"Repeat" on:NO];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 600 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
            [self check:!part(preview, @"preview-queue").hidden && part(preview, @"preview-artwork").hidden text:@"queue on demonstrates queue replacing cover"];
            [self check:part(preview, @"preview-lyrics").hidden && !SGEnabled(SGRKeyPlayerLyricLine) text:@"lyrics line visibility follows its existing saved preference"];
            [self check:part(preview, @"preview-volume").hidden && !SGEnabled(SGRKeyPlayerVolume) text:@"volume slider disappears when switched off"];
            [self check:part(preview, @"preview-chorus-marker").hidden text:@"chorus markers disappear from progress"];
            [self check:!part(preview, @"preview-quality").hidden text:@"quality option shows a representative label, not a measured bitrate"];
            [self check:!part(preview, @"preview-device-name").hidden text:@"device-name sample follows the switch"];
            UIImageView *queueButton = (UIImageView *)part(preview, @"preview-queue-button");
            UIImageView *deviceButton = (UIImageView *)part(preview, @"preview-device");
            [self check:[queueButton.tintColor isEqual:SGColorRGB(0xEFA7CC)] && [deviceButton.tintColor isEqual:queueButton.tintColor]
                        text:@"cover-color control sample and unlit device use the example cover color"];
            [self check:[part(preview, @"preview-buttons").accessibilityValue isEqualToString:@"Spotify's icons"]
                        text:@"icon preference is represented without copying proprietary glyphs"];
            [self check:part(preview, @"preview-shuffle").hidden && part(preview, @"preview-repeat").hidden text:@"shuffle and repeat obey existing visibility settings"];
            [self toggle:@"Lyrics line" on:YES];
            [self toggle:@"Volume slider" on:YES];
            [self toggle:@"Show choruses" on:YES];
            [self toggle:@"Shuffle" on:YES];
            [self toggle:@"Repeat" on:YES];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 500 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
                [self check:!part(preview, @"preview-lyrics").hidden && !part(preview, @"preview-volume").hidden &&
                            !part(preview, @"preview-chorus-marker").hidden text:@"restoring options restores sample elements"];
                [self check:!part(preview, @"preview-shuffle").hidden && !part(preview, @"preview-repeat").hidden text:@"restored controls reappear"];
                CGFloat offset = page.tableView.contentOffset.y;
                [context refreshAfterSettingsChangePreferBackground:YES];
                [page.view layoutIfNeeded];
                [self check:context.mode == 0 && page.demoBackground.window && !preview.window text:@"a background preference follows the background context"];
                [self check:fabs(page.tableView.tableHeaderView.bounds.size.height - headerHeight) < 1 &&
                            fabs(page.tableView.contentOffset.y - offset) < 1 text:@"context selection keeps header height and scroll offset"];
                [self check:part(context, @"player-preview-mode").hidden text:@"the preview does not show a redundant context selector"];
                [context accessibilityActivate];
                [self check:context.mode == 1 && preview.window && !preview.userInteractionEnabled text:@"tapping the sample opens the noninteractive controls scene"];
                [page.tableView setContentOffset:CGPointMake(0, -page.tableView.adjustedContentInset.top) animated:NO];
                [page.view layoutIfNeeded];
                SGFixtureShowTrack(@"Paper Lantern",@"Fixture Artist",UIColor.systemBlueColor,YES,60);
                UIImage *first=((UIImageView *)part(preview,@"preview-track-cover")).image;
                [self check:[((UILabel *)part(preview,@"preview-track-title")).text isEqual:@"Paper Lantern"] &&
                            [((UILabel *)part(preview,@"preview-track-artist")).text isEqual:@"Fixture Artist"] &&
                            [((UILabel *)part(preview,@"preview-elapsed")).text isEqual:@"1:00"] &&
                            [part(preview,@"preview-play").accessibilityLabel isEqual:@"Pause"] text:@"current track metadata, progress and play state are live"];
                SGFixtureShowTrack(@"Morning Glass",@"Second Fixture",UIColor.systemOrangeColor,NO,12);
                [self check:[((UILabel *)part(preview,@"preview-track-title")).text isEqual:@"Morning Glass"] &&
                            [((UILabel *)part(preview,@"preview-track-artist")).text isEqual:@"Second Fixture"] &&
                            ((UIImageView *)part(preview,@"preview-track-cover")).image!=first &&
                            [((UILabel *)part(preview,@"preview-elapsed")).text isEqual:@"0:12"] &&
                            [part(preview,@"preview-play").accessibilityLabel isEqual:@"Play"] text:@"changing the current fixture updates artwork, title, time and glyph without playback"];
                SGFixtureShowTrack(@"Late Cover",@"Fixture Artist",nil,NO,0);
                UIImage *waiting=((UIImageView *)part(preview,@"preview-track-cover")).image;
                [context.controls showCurrentArtwork:first forTrackURI:@"fixture:Paper Lantern"];
                [self check:((UIImageView *)part(preview,@"preview-track-cover")).image==waiting text:@"late artwork from a prior track is rejected"];
                UIImage *arrived=[[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(24,24)] imageWithActions:^(UIGraphicsImageRendererContext *c){ [UIColor.systemTealColor setFill]; UIRectFill(CGRectMake(0,0,24,24)); }];
                [context.controls showCurrentArtwork:arrived forTrackURI:@"fixture:Late Cover"];
                [self check:((UIImageView *)part(preview,@"preview-track-cover")).image==arrived text:@"artwork arriving after the track update immediately fills the current preview"];
                [self finish];
            });
        });
    });
}

- (void)verifyNative {
    // Real native section and row implementation; its unnamed preview is the section's first cell.
    NSIndexPath *first = [NSIndexPath indexPathForRow:0 inSection:1];
    UIView *view = part([self showPath:first], @"player-controls-preview");
    [self check:view.window && !view.userInteractionEnabled text:@"native settings contain the actual inert preview row"];
    [self check:!part(view, @"preview-lyrics").hidden && !part(view, @"preview-shuffle").hidden &&
                !part(view, @"preview-queue-button").hidden text:@"native default visible controls are represented"];
    [self toggle:@"Artwork background" on:YES];
    [self toggle:@"Glass header buttons" on:YES];
    [self toggle:@"Lyrics preview" on:NO];
    [self toggle:@"Shuffle" on:NO];
    [self toggle:@"Queue" on:NO];
    [self toggle:@"Share" on:NO];
    [self toggle:@"Connect to a device" on:NO];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 500 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        UIView *preview = part([self showPath:first], @"player-controls-preview");
        [self check:part(preview, @"preview-lyrics").hidden && SGHidden(SGHideLyricsInline) text:@"native lyrics uses its own hide setting"];
        [self check:SGHidden(SGKeyPlayerBackdrop) && SGHidden(SGKeyPlayer) &&
                    part(preview, @"preview-artwork").layer.borderWidth == 1 text:@"native artwork and header options update representative scene"];
        [self check:part(preview, @"preview-shuffle").hidden && part(preview, @"preview-queue-button").hidden &&
                    part(preview, @"preview-share").hidden && part(preview, @"preview-device").hidden text:@"native control visibility changes preview"];
        [self toggle:@"Shuffle" on:YES]; [self toggle:@"Queue" on:YES]; [self toggle:@"Lyrics preview" on:YES];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 500 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
            UIView *again = part([self showPath:first], @"player-controls-preview");
            [self check:!part(again, @"preview-shuffle").hidden && !part(again, @"preview-queue-button").hidden &&
                        !part(again, @"preview-lyrics").hidden text:@"native restored settings restore displayed controls"];
            [self finish];
        });
    });
}

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    BOOL native = [NSProcessInfo.processInfo.arguments containsObject:@"native"];
    self.results = [NSMutableArray array];
    // This is the harness's isolated preferences domain, not the host application's.
    for (NSString *key in [NSUserDefaults.standardUserDefaults.dictionaryRepresentation.allKeys copy])
        if ([key hasPrefix:@"spotifyglass."]) [NSUserDefaults.standardUserDefaults removeObjectForKey:key];
    SGPrefsChanged();
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.page = native ? nativePage() : redesignedPage();
    self.window.rootViewController = [[UINavigationController alloc] initWithRootViewController:self.page];
    [self.window makeKeyAndVisible];
    if ([NSProcessInfo.processInfo.arguments containsObject:@"verify"]) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 1500 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
            if (native) [self verifyNative]; else [self verifyRedesign];
        });
    }
    return YES;
}
@end

int main(int argc, char **argv) {
    @autoreleasepool { return UIApplicationMain(argc, argv, nil, NSStringFromClass(App.class)); }
}
