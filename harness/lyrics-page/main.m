// The lyrics page harness: the redesign's Lyrics page as App/Pages.m opens it, its preview playing the sample
// song in the real lyrics view, the presets under it and the sliders' sheet, with one stand-in section under them.
//
// Launch arguments (NSUserDefaults' argument domain):
//   -preset N   stores preset N before the page opens (0 Apple Music, 1 Large, 2 Compact, 3 Calm, 4 Vivid)
//   -sheet S    opens the sliders' sheet S seconds in, as a tap on Adjust style would
//   -check 1    asserts the page's behavior (see runChecks), prints PASS and FAIL lines and quits with the
//               number of failures
#import <UIKit/UIKit.h>
#import "Settings/SGModPage.h"
#import "Core/SGCore.h"
#import "Redesigned/Lyrics/LyricsLook.h"
#import "Redesigned/Lyrics/SGRKaraokeView.h"

static int sg_failures;
static int sg_checks;

static void expect(BOOL ok, NSString *what) {
    sg_checks++;
    printf("%s %s\n", ok ? "PASS" : "FAIL", what.UTF8String);
    fflush(stdout);
    if (!ok) sg_failures++;
}

static void after(double seconds, dispatch_block_t block) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(seconds * NSEC_PER_SEC)), dispatch_get_main_queue(), block);
}

static void collect(UIView *root, Class cls, NSMutableArray *into) {
    if ([root isKindOfClass:cls]) [into addObject:root];
    for (UIView *view in root.subviews) collect(view, cls, into);
}

static NSArray *find(UIView *root, Class cls) {
    NSMutableArray *found = [NSMutableArray array];
    collect(root, cls, found);
    return found;
}

// The row Adjust style, the page's first: tapped as a finger's tap reaches it, and the look it names.
static void openSliders(UIViewController *page) {
    UITableView *table = ((UITableViewController *)page).tableView;
    [table.delegate tableView:table didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
}

static BOOL adjustSays(UIViewController *page, NSString *look) {
    UITableView *table = ((UITableViewController *)page).tableView;
    [table layoutIfNeeded];
    UITableViewCell *cell = [table cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
    NSMutableSet<NSString *> *texts = [NSMutableSet set];
    for (UILabel *label in find(cell, UILabel.class)) if (label.text) [texts addObject:label.text];
    return [texts containsObject:@"Adjust style"] && [texts containsObject:look];
}

static NSArray<UIButton *> *chipsOf(UIViewController *page) {
    return [page valueForKey:@"chips"];
}

static BOOL lit(UIButton *chip) {
    return (chip.accessibilityTraits & UIAccessibilityTraitSelected) != 0;
}

static void runChecks(UIViewController *page) {
    SGRKaraokeView *preview = [page valueForKey:@"preview"];
    NSArray<UIButton *> *chips = chipsOf(page);
    expect(chips.count == SGRLyricsLookPresetNames().count && lit(chips[0]), @"with nothing stored Apple Music is lit");
    expect([preview valueForKey:@"tops"] != nil && !preview.hidden, @"the preview plays its lines");
    UIView *header = ((UITableViewController *)page).tableView.tableHeaderView;
    expect(CGRectGetMaxY([chips[0] convertRect:chips[0].bounds toView:header]) <= header.bounds.size.height,
           [NSString stringWithFormat:@"the header holds the preview and the presets (%.0f pt tall)", header.bounds.size.height]);

    [chips[1] sendActionsForControlEvents:UIControlEventPrimaryActionTriggered];
    expect(lit(chips[1]) && !lit(chips[0]) && [[preview valueForKey:@"fontSize"] doubleValue] == 36,
           @"a tap on Large lights it and sets the preview's lines at 36 pt");

    // The fifth preset, past the edge of the strip on a phone, is scrolled into sight when it is picked.
    [chips.lastObject sendActionsForControlEvents:UIControlEventPrimaryActionTriggered];
    [page.view layoutIfNeeded];
    UIScrollView *strip = [page valueForKey:@"strip"];
    after(0.6, ^{
        CGRect shown = [strip convertRect:chips.lastObject.bounds fromView:chips.lastObject];
        expect(CGRectContainsRect(strip.bounds, shown), @"a preset picked past the edge of the strip is scrolled into sight");
    });
    openSliders(page);
    after(1.2, ^{
        UINavigationController *nav = (UINavigationController *)page.presentedViewController;
        UITableViewController *sheet = (UITableViewController *)nav.topViewController;
        expect([nav isKindOfClass:UINavigationController.class] && [NSStringFromClass(sheet.class) isEqualToString:@"SGRLyricsStyleSheet"],
               @"Adjust style opens the sheet");
        NSArray<UISlider *> *sliders = find(sheet.tableView, UISlider.class);
        expect(sliders.count == 5, [NSString stringWithFormat:@"the sheet has five sliders (%lu)", (unsigned long)sliders.count]);
        // Each slider's mark is where Apple Music's preset has it.
        SGRLyricsLook theirs = SGRLyricsLookPreset(0);
        NSArray<NSNumber *> *marks = @[@(theirs.size), @(theirs.spacing), @(theirs.blur), @(theirs.glow), @(theirs.wave)];
        NSMutableArray *marked = [NSMutableArray array];
        for (NSInteger i = 0; i < (NSInteger)marks.count; i++) {
            UITableViewCell *cell = [sheet.tableView cellForRowAtIndexPath:[NSIndexPath indexPathForRow:i inSection:0]];
            [marked addObject:[[cell valueForKey:@"row"] valueForKey:@"neutral"] ?: NSNull.null];
        }
        expect([marked isEqualToArray:marks], [NSString stringWithFormat:@"the marks are Apple Music's (%@)", [marked componentsJoinedByString:@", "]]);
        UISlider *spacing = nil;
        for (UISlider *slider in sliders) {
            if (slider.maximumValue == 40 && slider.minimumValue == 12) spacing = slider;
        }
        spacing.value = 34;
        [spacing sendActionsForControlEvents:UIControlEventValueChanged];
        expect([[preview valueForKey:@"lineGap"] doubleValue] == 34 && !lit(chips.lastObject),
               [NSString stringWithFormat:@"a slider moves the preview's lines apart (%@ pt) and lights no preset", [preview valueForKey:@"lineGap"]]);
        [chips[0] sendActionsForControlEvents:UIControlEventPrimaryActionTriggered];
        [sheet.tableView layoutIfNeeded];
        UISlider *again = nil;
        for (UISlider *slider in find(sheet.tableView, UISlider.class)) {
            if (slider.maximumValue == 40 && slider.minimumValue == 12) again = slider;
        }
        expect(again.value == 25 && lit(chips[0]), [NSString stringWithFormat:@"Apple Music picked over the sheet puts its slider back to 25 (%.0f)", again.value]);
        again.value = 34;
        [again sendActionsForControlEvents:UIControlEventValueChanged];
        [sheet dismissViewControllerAnimated:YES completion:nil];
        after(1.2, ^{
            expect(!page.presentedViewController && adjustSays(page, @"Custom"), @"the sheet closed after a slider, the row Adjust style says Custom");
            // The lines scrolled by hand, then larger: the room under them follows.
            UIScrollView *scroll = [preview valueForKey:@"scroll"];
            [preview setValue:@YES forKey:@"browsing"];
            CGFloat before = scroll.contentInset.top + scroll.contentInset.bottom;
            [chips[1] sendActionsForControlEvents:UIControlEventPrimaryActionTriggered];
            after(1, ^{
                CGFloat room = scroll.contentInset.top + scroll.contentInset.bottom, last = [[[preview valueForKey:@"tops"] lastObject] doubleValue];
                expect(room >= last && fabs(room - before) > 1,
                       [NSString stringWithFormat:@"scrolled by hand, larger lines can still be scrolled to the last (room %.0f, was %.0f, the last line at %.0f)", room, before, last]);
                printf("%d failed\n", sg_failures);
                fflush(stdout);
                exit(sg_failures);
            });
        });
    });
}

static UISegmentedControl *sampleSelector(UIViewController *page) {
    for (UISegmentedControl *v in find(page.view, UISegmentedControl.class)) if ([v.accessibilityIdentifier isEqualToString:@"lyrics-preview-context"]) return v;
    return nil;
}
static void chooseSample(UIViewController *page, NSInteger mode) {
    UISegmentedControl *selector=sampleSelector(page);selector.selectedSegmentIndex=mode;[selector sendActionsForControlEvents:UIControlEventValueChanged];
}
static void runContextChecks(SGModPage *page) {
    UISegmentedControl *selector=sampleSelector(page);
    expect(selector.numberOfSegments==4 && selector.selectedSegmentIndex==0, @"word preview is initial context");
    SGRKaraokeView *initial=[page valueForKey:@"preview"];
    NSArray<SGKaraokeLine *> *original=[initial valueForKey:@"sample"];
    expect(original.firstObject.timing==SGKaraokeTimingWords, @"word sample has real timed word geometry");
    chooseSample(page,1);
    SGRKaraokeView *line=[page valueForKey:@"preview"];
    NSArray<SGKaraokeLine *> *lines=[line valueForKey:@"sample"];
    expect(line!=initial && lines.firstObject.timing==SGKaraokeTimingLine && original.firstObject.timing==SGKaraokeTimingWords, @"line sample uses distinct copies, not altered word sample");
    SGModRow *simulate=page.settingsSections[2].rows[0]; SGSetEnabled(SGKeyLyricsSimulateWords,YES); simulate.changed(YES);
    line=[page valueForKey:@"preview"];
    expect(selector.selectedSegmentIndex==1 && [[line valueForKey:@"sweepsEstimates"] boolValue], @"word estimate switch focuses line preview");
    SGSetEnabled(SGKeyLyricsSimulateWords,NO); simulate.changed(NO);
    chooseSample(page,2);
    SGRKaraokeView *translated=[page valueForKey:@"preview"];
    NSArray<SGKaraokeLine *> *translation=[translated valueForKey:@"sample"];
    expect(translation.firstObject.translation.length>0 && [[translated valueForKey:@"sampleTranslation"] boolValue], @"translation is local illustrative text without global switch");
    expect(!SGFlag(@"spotifyglass.redesign.lyricsTranslation",NO), @"preview did not write real translation preference");
    SGModRow *delay=page.settingsSections[3].rows[0]; delay.setNumber(250);
    SGRKaraokeView *timed=[page valueForKey:@"preview"];
    expect(selector.selectedSegmentIndex==3 && [[timed valueForKey:@"sampleDelay"] integerValue]==250, @"delay slider callback sets sample delay and focuses Timing");
    delay.setNumber(750);
    expect([page valueForKey:@"preview"]==timed && [[timed valueForKey:@"sampleDelay"] integerValue]==750, @"drag updates existing sample without rebuilding");
    delay.setNumber(0); chooseSample(page,0);
    expect([[page valueForKey:@"preview"] valueForKey:@"sampleDelay"] != nil, @"word sample returns");
    printf("%d checks, %d failed\n",sg_checks,sg_failures);fflush(stdout);exit(sg_failures);
}

@interface SGHarnessDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

@implementation SGHarnessDelegate
- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)options {
    NSUserDefaults *args = NSUserDefaults.standardUserDefaults;
    [args removeObjectForKey:SGRKeyLyricsLook];   // each launch starts from its own arguments
    if ([args objectForKey:@"preset"]) SGRSetLyricsLook(SGRLyricsLookPreset((NSUInteger)[args integerForKey:@"preset"]), nil);
    SGModSection *stand = SGSection(@"Sources", @[SGSwitchRow(@"Lyrics for every track", @"Even where Spotify has none", @"harness.everyTrack")]);
    NSArray *sections=@[stand, SGSection(@"Display", @[SGOptionRow(@"Simulate word timing",nil,SGKeyLyricsSimulateWords)]),
        SGSection(@"Timing", @[SGSliderRow(@"General delay",nil,0,1000,25,^double{return SGInt(SGKeyLyricsDelay,0);},^(double v){SGSetInt(SGKeyLyricsDelay,lround(v));},^NSString *(double v){return [NSString stringWithFormat:@"%.0f ms",v];})])];
    UIViewController *page = SGRLyricsSettingsPage(@"Lyrics", sections);
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:page];
    nav.navigationBar.prefersLargeTitles = NO;
    nav.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.rootViewController = nav;
    [self.window makeKeyAndVisible];
    if ([args objectForKey:@"sheet"]) {
        after([args doubleForKey:@"sheet"], ^{
            openSliders(page);
        });
    }
    if ([args boolForKey:@"contextCheck"]) after(2.5, ^{ runContextChecks((SGModPage *)page); });
    if ([args boolForKey:@"demo"]) {
        after(2, ^{ chooseSample(page,1); });
        after(4, ^{ chooseSample(page,2); });
        after(6, ^{ SGModPage *p=(SGModPage *)page; p.settingsSections[3].rows[0].setNumber(500); });
        after(8, ^{ chooseSample(page,0); });
    }
    if ([args boolForKey:@"check"]) after(2.5, ^{ runChecks(page); });   // the preview measures its lines off the main thread
    return YES;
}
@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(SGHarnessDelegate.class));
    }
}
