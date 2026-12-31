#import <UIKit/UIKit.h>
#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Native/Artist/Artist.h"
#import "Redesigned/Artist/Artist.h"

static UIView *part(UIView *root, NSString *identifier) {
    if ([root.accessibilityIdentifier isEqualToString:identifier]) return root;
    for (UIView *child in root.subviews) { UIView *v = part(child, identifier); if (v) return v; }
    return nil;
}
static NSArray<UIView *> *allViews(UIView *root) {
    if (!root) return @[];
    NSMutableArray *result = [NSMutableArray arrayWithObject:root];
    for (UIView *child in root.subviews) [result addObjectsFromArray:allViews(child)];
    return result;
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
    [self.results addObject:[NSString stringWithFormat:@"%@ %@", ok ? @"PASS" : @"FAIL", message]];
}
- (BOOL)toggle:(SGModRow *)row section:(NSUInteger)section index:(NSUInteger)index on:(BOOL)on {
    NSIndexPath *path = [NSIndexPath indexPathForRow:index inSection:section];
    UITableView *table = self.page.tableView;
    [table scrollToRowAtIndexPath:path atScrollPosition:UITableViewScrollPositionMiddle animated:NO]; [table layoutIfNeeded];
    for (UIView *v in allViews([table cellForRowAtIndexPath:path])) if ([v isKindOfClass:UISwitch.class]) {
        UISwitch *control = (UISwitch *)v; [control setOn:on animated:NO]; [control sendActionsForControlEvents:UIControlEventValueChanged];
        [self.page.view layoutIfNeeded]; return YES;
    }
    return NO;
}
- (void)finish {
    NSString *report = [NSString stringWithFormat:@"%lu checks, %lu failures\n%@\n", (unsigned long)self.results.count,
        (unsigned long)self.failures, [self.results componentsJoinedByString:@"\n"]];
    [report writeToFile:[NSTemporaryDirectory() stringByAppendingPathComponent:@"verification.txt"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
    NSLog(@"%@", report);
}
- (void)verify:(BOOL)native {
    UIView *preview = part(self.page.view, @"artist-preview");
    UIView *banner = part(preview, @"artist-banner"), *actions = part(banner, @"artist-banner-actions");
    [self check:banner.window && actions.superview==banner text:@"real Artist factory leads with one live artist header"];
    [self check:!part(preview,@"contextual-screen-selector") && !part(preview,@"contextual-screen-status")
        && !part(preview,@"contextual-screen-card") text:@"no segmented selector, status caption or nested card"];
    CGFloat h = self.page.tableView.tableHeaderView.bounds.size.height;
    CGFloat origin = [preview convertRect:preview.bounds toView:self.window].origin.y;
    CGFloat ratio = banner.bounds.size.width / MAX(1,banner.bounds.size.height);
    [self check:ratio>1.47 && ratio<1.57 text:@"artist banner matches the reference proportions"];
    [self check:self.page.previewStays text:@"preview fits pinned layout on phone"];
    if (!native) {
        [self check:banner.bounds.size.width > 2 * actions.bounds.size.width && banner.bounds.size.height > 150
            text:@"artist preview uses a wide banner and compact centered controls"];
        CGRect controls = [actions convertRect:actions.bounds toView:banner];
        [self check:fabs(CGRectGetMidX(controls) - CGRectGetMidX(banner.bounds)) < 1
            text:@"artist action cluster is centered"];
        UIView *play = part(actions,@"artist-play");
        [self check:actions.subviews.count==3 && play.bounds.size.width>actions.subviews.firstObject.bounds.size.width
            && fabs(CGRectGetMidX(play.frame)-CGRectGetMidX(actions.bounds))<1 text:@"round white play is centered between two smaller controls"];
    }
    for (NSUInteger i = 0; i < self.page.settingsSections.count; i++) {
        NSArray<SGModRow *> *rows = self.page.settingsSections[i].rows;
        for (NSUInteger j=0;j<rows.count;j++) {
            SGModRow *row=rows[j]; if(row.flag || !row.key) continue;
            BOOL before = SGFlag(row.key,row.defaultOn)!=row.inverted;
            BOOL ok = [self toggle:row section:i index:j on:!before];
            BOOL actual = SGFlag(row.key,row.defaultOn)!=row.inverted;
            [self check:ok && actual!=before text:[NSString stringWithFormat:@"%@: persisted real setting",row.title]];
            if ([row.key isEqualToString:SGRKeyArtistLogo]) {
                UILabel *name=(UILabel *)part(banner,row.key);
                [self check:[name.text isEqualToString:actual ? @"dua lipa" : @"Dua Lipa"] text:@"logo switch changes title treatment"];
            } else if ([(@[SGHideArtistListeners,SGHideArtistVerified,SGHideArtistFollow,SGHideArtistMore,SGHideArtistShuffle,SGHideArtistExplore]) containsObject:row.key]) {
                UIView *view=part(banner,row.key);
                [self check:(view!=nil && !view.hidden)==actual text:[NSString stringWithFormat:@"%@: header reflects preference",row.title]];
            }
            [self check:banner==part(preview,@"artist-banner") && banner.window text:@"same banner remains while options change"];
            BOOL restored=[self toggle:row section:i index:j on:before];
            [self check:restored && (SGFlag(row.key,row.defaultOn)!=row.inverted)==before text:[NSString stringWithFormat:@"%@: restored",row.title]];
        }
    }
    [self check:fabs(self.page.tableView.tableHeaderView.bounds.size.height-h)<1 text:@"all changes preserve header height"];
    [self check:fabs([preview convertRect:preview.bounds toView:self.window].origin.y-origin)<1 text:@"preview stays pinned while scrolling across all sections"];
    [self.page.tableView setContentOffset:CGPointMake(0,-self.page.tableView.adjustedContentInset.top) animated:NO];
    [self.page.view layoutIfNeeded]; [self finish];
}
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    BOOL native = [NSProcessInfo.processInfo.arguments containsObject:@"native"];
    self.results = [NSMutableArray array];
    // This is the harness's own preferences domain, not the host application's.
    for (NSString *key in [NSUserDefaults.standardUserDefaults.dictionaryRepresentation.allKeys copy])
        if ([key hasPrefix:@"spotifyglass."]) [NSUserDefaults.standardUserDefaults removeObjectForKey:key];
    SGPrefsChanged();
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.page = (SGModPage *)(native ? SGArtistSettingsPage() : SGRArtistSettingsPage());
    self.window.rootViewController = [[UINavigationController alloc] initWithRootViewController:self.page];
    [self.window makeKeyAndVisible];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 1500 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        if ([NSProcessInfo.processInfo.arguments containsObject:@"demo"]) {
            SGModRow *logo = self.page.settingsSections[0].rows[0];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ [self toggle:logo section:0 index:0 on:NO]; });
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 4 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ [self toggle:logo section:0 index:0 on:YES]; });
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 6 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
                SGModRow *video = self.page.settingsSections[1].rows[0];
                [self toggle:video section:1 index:0 on:YES];
            });
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 8 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
                SGModRow *tabs = self.page.settingsSections[1].rows[1];
                [self toggle:tabs section:1 index:1 on:YES];
            });
        } else if ([NSProcessInfo.processInfo.arguments containsObject:@"verify"]) [self verify:native];
    });
    return YES;
}
@end
int main(int argc, char **argv) {
    @autoreleasepool { return UIApplicationMain(argc, argv, nil, NSStringFromClass(App.class)); }
}
