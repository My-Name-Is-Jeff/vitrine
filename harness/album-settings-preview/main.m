#import <UIKit/UIKit.h>
#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Native/Album/Album.h"
#import "Redesigned/Album/Album.h"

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
- (UISegmentedControl *)selector { return (UISegmentedControl *)part(self.page.view, @"album-preview-context"); }
- (UIView *)card { return part(self.page.view, @"album-preview-card"); }
- (void)choose:(NSInteger)index {
    [self selector].selectedSegmentIndex = index; [[self selector] sendActionsForControlEvents:UIControlEventValueChanged]; [self.page.view layoutIfNeeded];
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
    UIView *preview = part(self.page.view, @"album-preview");
    [self check:preview.window && [self selector].numberOfSegments == (native ? 2 : 3) text:@"real Album settings factory has the expected contexts"];
    CGFloat h = self.page.tableView.tableHeaderView.bounds.size.height;
    CGFloat origin = [preview convertRect:preview.bounds toView:self.window].origin.y;
    [self check:self.page.previewStays text:@"preview fits pinned layout on phone"];
    for (NSUInteger i = 0; i < self.page.settingsSections.count; i++) {
        NSArray<SGModRow *> *rows = self.page.settingsSections[i].rows;
        for (NSUInteger j = 0; j < rows.count; j++) {
            SGModRow *row = rows[j];
            BOOL before = SGFlag(row.key, row.defaultOn) != row.inverted;
            BOOL ok = [self toggle:row section:i index:j on:!before];
            BOOL actual = SGFlag(row.key, row.defaultOn) != row.inverted;
            NSInteger index = i; // the corresponding section and context share an index.
            UILabel *status = (UILabel *)part([self card], @"album-preview-status");
            BOOL value = [status.text containsString:row.title] && [status.text hasSuffix:actual ? @"On" : @"Off"];
            [self check:ok && actual != before && [self selector].selectedSegmentIndex == index && value text:[NSString stringWithFormat:@"%@: real row updates saved value, context and status", row.title]];
            if (i == self.page.settingsSections.count - 1 || [row.title isEqualToString:@"Album notes"]) {
                [self check:(part([self card], row.key) != nil) == actual text:[NSString stringWithFormat:@"%@: sample appears/disappears", row.title]];
            }
            if (native && i == 0 && j > 0) [self check:(part([self card], row.key) != nil) == actual text:[NSString stringWithFormat:@"%@: header icon appears/disappears", row.title]];
            if (!native && i == 1) {
                BOOL number = NO, artist = NO, count = NO;
                NSString *sampleCount = [NSNumberFormatter localizedStringFromNumber:@1248 numberStyle:NSNumberFormatterDecimalStyle];
                for (UIView *v in allViews([self card])) if ([v isKindOfClass:UILabel.class]) {
                    NSString *label = ((UILabel *)v).text;
                    number |= [label isEqualToString:@"1"];
                    artist |= [label isEqualToString:@"The Weeknd"] || [label hasPrefix:@"The Weeknd  ·"];
                    count |= [label containsString:sampleCount];
                }
                BOOL correct = j == 0 ? number == actual : j == 1 ? count == actual : artist == actual;
                [self check:correct text:[NSString stringWithFormat:@"%@: actual row drawing responds", row.title]];
            }
            BOOL restored = [self toggle:row section:i index:j on:before];
            [self check:restored && (SGFlag(row.key, row.defaultOn) != row.inverted) == before text:[NSString stringWithFormat:@"%@: original preference restored", row.title]];
        }
    }
    [self check:fabs(self.page.tableView.tableHeaderView.bounds.size.height - h) < 1 text:@"all changes preserve header height"];
    [self check:fabs([preview convertRect:preview.bounds toView:self.window].origin.y - origin) < 1 text:@"preview stays pinned while scrolling across all sections"];
    CGFloat offset = self.page.tableView.contentOffset.y;
    [self choose:0]; [self check:fabs(self.page.tableView.contentOffset.y - offset) < 1 text:@"manual context selection does not jump the table"];
    if (!native) {
        [self choose:1];
        UIView *card = [self card]; BOOL number = NO, artist = NO;
        for (UIView *v in allViews(card)) if ([v isKindOfClass:UILabel.class]) {
            NSString *t = ((UILabel *)v).text; number |= [t isEqualToString:@"1"]; artist |= [t isEqualToString:@"The Weeknd, Daft Punk"];
        }
        [self check:number && artist text:@"numbers and guest credit remain in actual track sample"];
    }
    [self.page.tableView setContentOffset:CGPointMake(0, -self.page.tableView.adjustedContentInset.top) animated:NO];
    [self choose:0]; [self.page.view layoutIfNeeded];
    UIView *plate = part([self card], @"album-preview-play-capsule");
    UIView *group = part([self card], @"album-preview-play-group");
    [self check:plate && group && [plate.backgroundColor isEqual:UIColor.whiteColor]
        && fabs(CGRectGetMidX(group.frame) - CGRectGetMidX(plate.bounds)) < 1
        && fabs(CGRectGetMidY(group.frame) - CGRectGetMidY(plate.bounds)) < 1
        text:@"Play capsule is white and glyph/label group centered"];
    BOOL title=NO, artist=NO, metadata=NO;
    for(UIView *v in allViews([self card])) if([v isKindOfClass:UILabel.class]) {
        NSString *t=((UILabel *)v).text;
        title|=[t isEqualToString:@"Starboy"]; artist|=[t isEqualToString:@"The Weeknd"];
        metadata|=[t isEqualToString:@"R&B/Soul · Album · 2016"];
    }
    [self check:title && artist && metadata text:@"Starboy sample metadata"];
    [self finish];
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
    self.page = (SGModPage *)(native ? SGAlbumSettingsPage() : SGRAlbumSettingsPage());
    self.window.rootViewController = [[UINavigationController alloc] initWithRootViewController:self.page];
    [self.window makeKeyAndVisible];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 1500 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        if ([NSProcessInfo.processInfo.arguments containsObject:@"verify"]) [self verify:native];
        else if ([NSProcessInfo.processInfo.arguments containsObject:@"tracks"]) [self choose:1];
        else if ([NSProcessInfo.processInfo.arguments containsObject:@"related"]) [self choose:native ? 1 : 2];
    });
    return YES;
}
@end
int main(int argc, char **argv) {
    @autoreleasepool { return UIApplicationMain(argc, argv, nil, NSStringFromClass(App.class)); }
}
