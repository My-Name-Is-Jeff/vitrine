#import <UIKit/UIKit.h>
#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Shared/Player/PlayerSettings.h"
#import "Shared/AnimatedArtwork/AnimatedArtwork.h"
#import "Shared/LockScreenLyrics/LockScreenLyrics.h"
#import "Shared/LiveActivity/LiveActivity.h"
#import "Shared/LiveActivity/SGLiveActivityPreview.h"

static NSUInteger passed, failed;
static NSMutableString *logText;
static void check(BOOL condition, NSString *name) {
    [logText appendFormat:@"%@ %@\n", condition ? @"PASS" : @"FAIL", name];
    if (condition) passed++; else failed++;
}
static UIView *find(UIView *root, NSString *ident) {
    return SGFirstView(root, ^BOOL(UIView *v) { return [v.accessibilityIdentifier isEqualToString:ident]; });
}
static SGModRow *row(SGModPage *page, NSString *key, NSString *title) {
    for (SGModSection *section in page.settingsSections) for (SGModRow *r in section.rows)
        if ((key && [r.key isEqualToString:key]) || (title && [r.title isEqualToString:title])) return r;
    return nil;
}
static void toggle(SGModRow *r, BOOL on) {
    SGSetEnabled(r.key, on != r.inverted); if(r.changed) r.changed(on);
}
static void pick(SGModRow *r, NSInteger index) {
    if(r.menuKey) SGSetInt(r.menuKey,index);
    if(r.setSegmentIndex) r.setSegmentIndex(index);
    if(r.chosen) r.chosen(index);
}
@interface AppDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@property (nonatomic, strong) UINavigationController *nav;
@end
@implementation AppDelegate
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    for(NSString *key in @[SGKeyLockScreenLyrics,SGKeyLockScreenArtistInTitle,SGKeyLockScreenTranslation,SGKeyLockScreenArtwork,SGKeyLockScreenLyricsStyle,SGKeyLockScreenLyricsTranslation,SGKeyHideLockScreenVideoLabel,SGKeyLockScreenStar,SGKeyLiveActivityView,SGKeyLiveActivityArtwork,SGKeyLiveActivityTranslation,SGKeyLiveActivityWithoutLyrics]) [NSUserDefaults.standardUserDefaults removeObjectForKey:key];
    self.nav = [[UINavigationController alloc] initWithRootViewController:SGLockScreenWidgetPage()];
    self.window.rootViewController = self.nav; [self.window makeKeyAndVisible];
    BOOL demo = [NSProcessInfo.processInfo.arguments containsObject:@"demo"];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((demo?2.5:1)*NSEC_PER_SEC)), dispatch_get_main_queue(), ^{[self exercise:demo];});
    return YES;
}
- (void)exercise:(BOOL)demo {
    logText = [NSMutableString string]; SGModPage *p = (SGModPage *)self.nav.topViewController;
    UISegmentedControl *s = (id)find(p.view, @"contextual-screen-selector");
    check(s.numberOfSegments == 2, @"lock contexts");
    toggle(row(p,SGKeyLockScreenLyrics,nil),YES);
    check([((UILabel*)find(p.view,SGKeyLockScreenLyrics)).text isEqualToString:@"Across the quiet water"],@"lyrics row sample");
    toggle(row(p,SGKeyLockScreenArtistInTitle,nil),YES);
    check([((UILabel*)find(p.view,SGKeyLockScreenArtistInTitle)).text containsString:@"The Weeknd"],@"artist title");
    toggle(row(p,SGKeyLockScreenTranslation,nil),YES);
    check([((UILabel*)find(p.view,SGKeyLockScreenLyrics)).text isEqualToString:@"Sobre el agua tranquila"],@"translation");
    toggle(row(p,SGKeyHideLockScreenVideoLabel,nil),NO);
    check(!find(p.view,SGKeyHideLockScreenVideoLabel),@"video label hidden");
    SGModRow *artwork=row(p,nil,@"Full-screen artwork");
    SGSetInt(SGKeyLockScreenArtwork,SGLockArtworkLyrics); pick(artwork,SGLockArtworkLyrics);
    check(s.selectedSegmentIndex == 1, @"artwork follows control");
    check([find(p.view,SGKeyLockScreenLyricsStyle) isKindOfClass:UIImageView.class],@"actual lyrics clip style picture");
    SGModRow *style=row(p,nil,@"Lyrics style");
    check(style!=nil && style.visible(),@"lyrics styles available");
    pick(style,3); check(SGInt(SGKeyLockScreenLyricsStyle,0)==3,@"record style stored");
    toggle(row(p,SGKeyLockScreenLyricsTranslation,nil),YES);
    toggle(row(p,SGKeyLockScreenStar,nil),YES);
    check(find(p.view,SGKeyLockScreenStar)!=nil,@"star pictured");
    void (^next)(void)= ^{
        SGModPage *la=(SGModPage*)SGLiveActivitySettingsPage();
        [self.nav pushViewController:la animated:demo]; [la.view layoutIfNeeded];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.5*NSEC_PER_SEC)),dispatch_get_main_queue(), ^{
            SGLiveActivityPreview *v=(id)SGFirstView(la.view,^BOOL(UIView *e){return [e isKindOfClass:SGLiveActivityPreview.class];});
            check(v!=nil,@"live preview exists"); v.running=NO;
            UISegmentedControl *select=(id)find(v,@"live-preview-scene"); check(select.numberOfSegments==2,@"live contexts");
            SGSetInt(SGKeyLiveActivityView,SGLiveActivityLyrics);[v showSetting:SGKeyLiveActivityWithoutLyrics];
            check([v.accessibilityValue containsString:@"no synced lyrics"],@"focus no lyrics");
            [v showSetting:SGKeyLiveActivityTranslation];check([v.accessibilityValue containsString:@"line 1"],@"focus line");
            void (^island)(void)= ^{
            select.selectedSegmentIndex=1;[select sendActionsForControlEvents:UIControlEventValueChanged];
            check([v partFor:SGKeyLiveActivityArtwork]!=nil,@"island artwork");
            SGSetEnabled(SGKeyLiveActivityArtwork,NO);[v showSetting:SGKeyLiveActivityArtwork];
            check(![v partFor:SGKeyLiveActivityArtwork],@"island artwork off");
            check(select.selectedSegmentIndex==1,@"artwork change stays in island");
            SGSetEnabled(SGKeyLiveActivityArtwork,YES);[v showSetting:SGKeyLiveActivityArtwork];
            check([v partFor:SGKeyLiveActivityArtwork]!=nil,@"artwork restored");
            check(![v accessibilityActivate],@"island no step");
            [logText appendFormat:@"%lu/%lu passed\n",(unsigned long)passed,(unsigned long)(passed+failed)];
            [logText writeToFile:[NSTemporaryDirectory() stringByAppendingPathComponent:@"verification.txt"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
            NSLog(@"%@",logText);
            };
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)((demo?2.3:0.1)*NSEC_PER_SEC)),dispatch_get_main_queue(),island);
        });
    };
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)((demo?2.4:0.1)*NSEC_PER_SEC)),dispatch_get_main_queue(),next);
}
@end
int main(int argc,char **argv){@autoreleasepool{return UIApplicationMain(argc,argv,nil,NSStringFromClass(AppDelegate.class));}}
