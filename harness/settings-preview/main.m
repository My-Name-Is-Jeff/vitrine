// Standalone UIKit harness. No Spotify installation or audio is needed.
#import <UIKit/UIKit.h>
#import "Settings/SGModPage.h"
#import "Settings/SGPictureCell.h"
#import "Core/SGCore.h"

static NSMutableArray<NSString *> *results;
static NSUInteger failures;
static void check(BOOL condition, NSString *message) {
    if (!condition) failures++;
    [results addObject:[NSString stringWithFormat:@"%@ %@", condition ? @"PASS" : @"FAIL", message]];
    NSLog(@"%@", results.lastObject);
}
static NSArray<UIView *> *descendants(UIView *view) {
    NSMutableArray *all = [NSMutableArray arrayWithObject:view];
    for (UIView *child in view.subviews) [all addObjectsFromArray:descendants(child)];
    return all;
}

@interface DemoPreview : UIView
@property (nonatomic) NSInteger choice;
@property (nonatomic) BOOL running;
@property (nonatomic) NSUInteger ticks;
@property (nonatomic, strong) UIView *art;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *stateLabel;
@property (nonatomic, strong) NSTimer *timer;
@end

@implementation DemoPreview
- (instancetype)init {
    if (!(self = [super init])) return nil;
    self.backgroundColor = UIColor.secondarySystemBackgroundColor;
    self.layer.cornerRadius = 24;
    self.clipsToBounds = YES;
    _art = [UIView new];
    _art.layer.cornerRadius = 16;
    _art.backgroundColor = UIColor.systemTealColor;
    [self addSubview:_art];
    _titleLabel = [UILabel new];
    _titleLabel.text = @"Live preview";
    _titleLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleTitle2];
    _titleLabel.adjustsFontForContentSizeCategory = YES;
    _titleLabel.adjustsFontSizeToFitWidth = YES;
    [self addSubview:_titleLabel];
    _stateLabel = [UILabel new];
    _stateLabel.text = @"Idle";
    _stateLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
    _stateLabel.textColor = UIColor.secondaryLabelColor;
    _stateLabel.numberOfLines = 2;
    [self addSubview:_stateLabel];
    self.accessibilityIdentifier = @"demo-preview";
    return self;
}
- (CGSize)sizeThatFits:(CGSize)size { return CGSizeMake(size.width, 176); }
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = self.bounds.size.width;
    _art.frame = CGRectMake(16, 16, 116, 144);
    _titleLabel.frame = CGRectMake(144, 30, MAX(1, width - 160), 40);
    _stateLabel.frame = CGRectMake(144, 80, MAX(1, width - 160), 58);
}
- (void)setChoice:(NSInteger)choice {
    _choice = choice;
    _art.backgroundColor = [UIColor colorWithHue:(CGFloat)choice / 24 saturation:0.72 brightness:0.9 alpha:1];
}
- (void)setRunning:(BOOL)running {
    if (_running == running) return;
    _running = running;
    [_timer invalidate];
    _timer = nil;
    _stateLabel.text = running ? @"Preview active" : @"Preview paused";
    if (!running) return;
    __weak DemoPreview *weak = self;
    _timer = [NSTimer scheduledTimerWithTimeInterval:0.1 repeats:YES block:^(NSTimer *timer) {
        DemoPreview *preview = weak;
        preview.ticks++;
        preview.stateLabel.text = [NSString stringWithFormat:@"Preview active\n%lu updates", (unsigned long)preview.ticks];
    }];
}
@end

@interface DemoPage : SGModPage
@property (nonatomic, strong) DemoPreview *demo;
@property (nonatomic, strong) SGModRow *colors;
@property (nonatomic) NSInteger selected;
@property (nonatomic) NSUInteger draws;
@property (nonatomic) NSUInteger visibilityChanges;
@property (nonatomic) BOOL pinnedDemo;
@property (nonatomic) NSUInteger attempts;
@property (nonatomic, strong) NSString *state;
- (void)runChecks;
@end

@implementation DemoPage
- (instancetype)init {
    if (!(self = [super initWithTitle:@"Preview foundation" intro:nil sections:@[] footer:nil])) return nil;
    _state = @"first";
    NSMutableArray *names = [NSMutableArray array];
    for (NSInteger i = 0; i < 24; i++) [names addObject:[NSString stringWithFormat:@"Color %ld", (long)i + 1]];
    __weak DemoPage *weak = self;
    _colors = SGPictureRow(@"Appearance choices", names, ^NSInteger { return weak.selected; }, ^(NSInteger index) {
        DemoPage *page = weak;
        page.selected = index;
        page.demo.choice = index;
        [page ringInPreview:^UIView *{ return weak.demo.art; }];
    }, ^UIImage *(NSInteger index, CGSize size) {
        weak.draws++;
        return [[[UIGraphicsImageRenderer alloc] initWithSize:size] imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
            [[UIColor colorWithHue:(CGFloat)index / 24 saturation:0.72 brightness:0.9 alpha:1] setFill];
            CGContextFillRect(ctx.CGContext, CGRectMake(0, 0, size.width, size.height));
        }];
    });
    _colors.pictureSize = CGSizeMake(76, 80);
    _colors.pictureState = ^NSString *{ return weak.state; };
    NSMutableArray<SGModRow *> *more = [NSMutableArray array];
    for (NSInteger i = 0; i < 30; i++) [more addObject:SGStatRow([NSString stringWithFormat:@"Example setting %ld", (long)i + 1], ^NSString *{ return @"Demo"; })];
    [self replaceSettingsSections:@[SGSection(@"Visual options", @[_colors]), SGSection(@"More options", more)]];
    return self;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.demo = [DemoPreview new];
    [self leadWithPreview:self.demo below:nil];
    __weak DemoPage *weak = self;
    [self observePreviewVisibility:^(BOOL visible) {
        weak.visibilityChanges++;
        weak.demo.running = visible;
    }];
}
- (BOOL)previewStays { return self.pinnedDemo && [super previewStays]; }
- (CGFloat)layOutHeaderForWidth:(CGFloat)width {
    UIEdgeInsets margins = self.tableView.layoutMargins;
    self.demo.frame = CGRectMake(margins.left, 0, MAX(1, width - margins.left - margins.right), 176);
    return CGRectGetMaxY(self.demo.frame);
}
- (BOOL)hasFocusRing {
    for (UIView *view in descendants(self.tableView.tableHeaderView)) if (view.layer.borderWidth == 2 && view.accessibilityElementsHidden) return YES;
    return NO;
}
- (UIScrollView *)strip {
    UITableViewCell *cell = [self.tableView cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
    for (UIView *view in descendants(cell)) if ([view isKindOfClass:UIScrollView.class]) return (UIScrollView *)view;
    return nil;
}
- (void)runChecks {
    // CoreSimulator can report launch before the app is active on a loaded Mac. Wait for the first actual
    // preview tick (with a finite timeout), instead of treating process launch as an appeared scene.
    if ((!self.demo.running || self.demo.ticks == 0) && self.attempts++ < 80) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 250 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ [self runChecks]; });
        return;
    }
    results = [NSMutableArray array];
    [self.view layoutIfNeeded];
    UIScrollView *strip = [self strip];
    check(self.demo.running && self.demo.ticks > 0, @"visible preview is active");
    check(strip != nil && self.draws > 0 && self.draws < 24, @"initial viewport draws fewer than 24 alternatives");
    NSUInteger initial = self.draws;
    [strip setContentOffset:CGPointMake(MAX(0, strip.contentSize.width - strip.bounds.size.width), 0) animated:NO];
    check(self.draws > initial && self.draws < 24, @"scroll draws new visible thumbnails, not the whole catalogue");
    NSUInteger atEnd = self.draws;
    [strip setContentOffset:CGPointZero animated:NO];
    check(self.draws == atEnd, @"return to cached thumbnails does not regenerate them");
    CGFloat offset = self.tableView.contentOffset.y;
    UIControl *choice = nil;
    for (UIView *view in strip.subviews) if ([view isKindOfClass:UIControl.class] && view.tag == 1) { choice = (UIControl *)view; break; }
    [choice sendActionsForControlEvents:UIControlEventTouchUpInside];
    check(self.selected == 1 && self.demo.choice == 1, @"selection updates real preview and chosen state");
    check(fabs(self.tableView.contentOffset.y - offset) < 1, @"choice does not jump the settings page");
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 520 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        check([self hasFocusRing], @"selected preview area receives a transient focus outline");
        [self.tableView setContentOffset:CGPointMake(0, 900) animated:NO];
        [self.view layoutIfNeeded];
        check(![self hasFocusRing], @"focus outline is removed when the preview leaves the viewport");
        check(!self.demo.running, @"scrolling preview out of view stops work");
        NSUInteger paused = self.demo.ticks;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 300 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        check(self.demo.ticks == paused, @"no timer work while preview is offscreen");
        [self.tableView setContentOffset:CGPointMake(0, -self.tableView.adjustedContentInset.top) animated:NO];
        [self.view layoutIfNeeded];
        check(self.demo.running, @"return to preview restarts work");
        NSUInteger count = self.draws;
        self.colors.pictureSize = CGSizeMake(76, 96);
        UITableViewCell *cell = [self.tableView cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
        [cell setNeedsLayout]; [cell layoutIfNeeded];
        check(self.draws > count, @"height-only change invalidates thumbnail cache");
        count = self.draws;
        self.state = @"second";
        [(SGPictureCell *)cell readSegment];
        check(self.draws > count && self.draws - count < 24, @"state change redraws visible cards only");
        [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationWillResignActiveNotification object:nil];
        check(!self.demo.running, @"app resignation stops preview");
        [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
        check(self.demo.running, @"app activation restores visible preview");
        [self.navigationController pushViewController:[UIViewController new] animated:NO];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 300 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
            check(self.navigationController.topViewController != self && !self.demo.running, @"covered preview stops work");
            [self.navigationController popViewControllerAnimated:NO];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 300 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
                check(self.navigationController.topViewController == self && self.demo.running, @"return from child restores preview");
                DemoPage *pinned = [DemoPage new];
                pinned.pinnedDemo = YES;
                [self.navigationController pushViewController:pinned animated:NO];
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 350 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
                    [pinned.tableView setContentOffset:CGPointMake(0, 900) animated:NO];
                    [pinned.view layoutIfNeeded];
                    check(pinned.demo.running && [pinned previewStays], @"a pinned preview remains active while rows scroll");
                    [self.navigationController popViewControllerAnimated:NO];
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 350 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
                        check(!pinned.demo.running && self.demo.running, @"leaving a pinned preview stops it and restores the original");
                        NSString *summary = [NSString stringWithFormat:@"%lu checks, %lu failures, initial %lu draws /24, after scrolling %lu\n%@\n", (unsigned long)results.count, (unsigned long)failures, (unsigned long)initial, (unsigned long)atEnd, [results componentsJoinedByString:@"\n"]];
                        NSString *documents = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
                        [summary writeToFile:[documents stringByAppendingPathComponent:@"verification.txt"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
                        NSLog(@"%@", summary);
                    });
                });
            });
        });
        });
    });
}
@end

@interface App : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end
@implementation App
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    DemoPage *page = [DemoPage new];
    self.window.rootViewController = [[UINavigationController alloc] initWithRootViewController:page];
    [self.window makeKeyAndVisible];
    if ([NSProcessInfo.processInfo.arguments containsObject:@"-verify"]) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ [page runChecks]; });
    }
    return YES;
}
@end

int main(int argc, char **argv) {
    @autoreleasepool { return UIApplicationMain(argc, argv, nil, NSStringFromClass(App.class)); }
}
