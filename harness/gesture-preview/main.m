#import <UIKit/UIKit.h>
#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Shared/Gestures/Gestures.h"
#import "Shared/HeadGestures/HeadGestures.h"
#import "Shared/Haptics/Haptics.h"
@interface UIView (GestureFixture)
- (SGGestureAction)tryPoint:(CGPoint)p;
- (void)reload;
@end
static UIView *part(UIView *root,NSString *idn) {
    if([root.accessibilityIdentifier isEqualToString:idn])return root;
    for(UIView *v in root.subviews){UIView *p=part(v,idn);if(p)return p;}
    return nil;
}
@interface App : UIResponder <UIApplicationDelegate>
@property(nonatomic,strong) UIWindow *window;
@property(nonatomic,strong) UINavigationController *nav;
@property(nonatomic,strong) NSMutableArray<NSString *> *results;
@property(nonatomic) NSUInteger failures;
@end
@implementation App
- (void)check:(BOOL)ok text:(NSString *)message { if(!ok)self.failures++;[self.results addObject:[NSString stringWithFormat:@"%@ %@",ok?@"PASS":@"FAIL",message]]; }
- (void)open:(UIViewController *)page { [self.nav setViewControllers:@[page] animated:NO];[page.view layoutIfNeeded]; }
- (void)choose:(UIView *)view ident:(NSString *)ident index:(NSInteger)index {
    UISegmentedControl *s=(UISegmentedControl *)part(view,ident);s.selectedSegmentIndex=index;[s sendActionsForControlEvents:UIControlEventValueChanged];[view layoutIfNeeded];
}
- (void)gestureChecks:(SGModPage *)page {
    UIView *grid=[page valueForKey:@"grid"];
    [self choose:grid ident:@"gesture-preview-mode" index:1];
    [self check:((UISegmentedControl *)part(grid,@"gesture-preview-mode")).selectedSegmentIndex==1 text:@"inert test selectable even when feature disabled"];
    SGSetEnabled(SGKeyGestures,NO); // own preferences only
    for(NSInteger split=0;split<3;split++){
        SGSetInt(SGKeyGestureSplit,split);[grid reload];[grid layoutIfNeeded];
        NSInteger columns,rows;SGGestureGrid(&columns,&rows);
        UIView *zoneFrame=grid.subviews.firstObject;
        BOOL ok=YES;
        for(NSInteger i=0;i<columns*rows;i++){
            SGGestureAction action=(SGGestureAction)(i%9);
            SGSetGestureZone(i,action);[grid reload];
            CGPoint p=CGPointMake((i%columns+.5)*zoneFrame.bounds.size.width/columns,(i/columns+.5)*zoneFrame.bounds.size.height/rows);
            ok &= [grid tryPoint:p]==action;
        }
        [self check:ok && zoneFrame.accessibilityCustomActions.count==(NSUInteger)(columns*rows) text:[NSString stringWithFormat:@"all %ld cells resolve through actual gesture geometry with accessible actions",(long)(columns*rows)]];
    }
    [self check:!SGHidden(SGKeyGestures) text:@"trying a mapping did not activate gestures"];
    [self choose:grid ident:@"gesture-preview-mode" index:0];
    [self check:[grid tryPoint:CGPointMake(4,4)]==SGGestureNothing text:@"edit mode does not dispatch demo"];
}
- (void)headChecks:(UIViewController *)page {
    SGSetHeadGestureAction(SGHeadGestureDoubleNod,SGHeadActionLike);
    SGSetHeadGestureAction(SGHeadGestureShake,SGHeadActionNext);
    UIButton *nod=(UIButton *)part(page.view,@"head-preview-nod"), *shake=(UIButton *)part(page.view,@"head-preview-shake");
    [nod sendActionsForControlEvents:UIControlEventTouchUpInside]; UILabel *label=(UILabel *)part(page.view,@"head-preview-result");
    [self check:[label.text containsString:@"Like"] text:@"simulated nod shows configured action without sensor"];
    [shake sendActionsForControlEvents:UIControlEventTouchUpInside];
    [self check:[label.text containsString:@"Next track"] text:@"simulated shake shows configured action"];
    [self check:!SGHidden(SGKeyHeadGestures) text:@"manual mapping demo did not enable head gestures"];
}
- (void)hapticChecks:(UIViewController *)page {
    UIView *preview=[page valueForKey:@"preview"];
    SGSetEnabled(SGKeyControlHaptics,YES); SGSetEnabled(SGKeyMusicHaptics,YES);
    [self choose:preview ident:@"vibrations-preview-mode" index:1];
    [self check:[preview.accessibilityHint containsString:@"Controls"] text:@"Controls preview selected independently"];
    [self choose:preview ident:@"vibrations-preview-mode" index:2];
    [self check:[preview.accessibilityHint containsString:@"Music Haptics"] text:@"Music Haptics can be selected when Controls is on"];
    [preview accessibilityActivate];
    SGSetEnabled(SGKeyMusicHaptics,NO);[preview reload];
    [self check:[preview.accessibilityHint containsString:@"Turn on"] && !SGMusicHapticsOn() text:@"disabled mode does not turn on the feature"];
    [self choose:preview ident:@"vibrations-preview-mode" index:0];
    [self check:SGEnabled(SGKeyControlHaptics) && [preview.accessibilityHint containsString:@"Controls"] text:@"automatic still prefers the enabled existing feature"];
}
- (void)finish {
    NSString *report=[NSString stringWithFormat:@"%lu checks, %lu failures\n%@\n",(unsigned long)self.results.count,(unsigned long)self.failures,[self.results componentsJoinedByString:@"\n"]];
    [report writeToFile:[NSTemporaryDirectory() stringByAppendingPathComponent:@"verification.txt"] atomically:YES encoding:NSUTF8StringEncoding error:nil];NSLog(@"%@",report);
}
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.results=[NSMutableArray array];
    for(NSString *key in [NSUserDefaults.standardUserDefaults.dictionaryRepresentation.allKeys copy]) if([key hasPrefix:@"spotifyglass."]) [NSUserDefaults.standardUserDefaults removeObjectForKey:key];SGPrefsChanged();
    self.window=[[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];self.window.overrideUserInterfaceStyle=UIUserInterfaceStyleDark;
    SGModPage *gesture=(SGModPage *)SGGesturesSettingsPage();self.nav=[[UINavigationController alloc] initWithRootViewController:gesture];self.window.rootViewController=self.nav;[self.window makeKeyAndVisible];
    BOOL demo=[NSProcessInfo.processInfo.arguments containsObject:@"demo"];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,1500*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
        if(demo) {
            UIView *grid=[gesture valueForKey:@"grid"]; [self choose:grid ident:@"gesture-preview-mode" index:1]; UIView *frame=grid.subviews.firstObject;
            [grid tryPoint:CGPointMake(frame.bounds.size.width*.2,frame.bounds.size.height*.5)];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,2*NSEC_PER_SEC),dispatch_get_main_queue(),^{UIViewController *head=SGHeadGesturesSettingsPage();[self open:head];[(UIButton *)part(head.view,@"head-preview-nod") sendActionsForControlEvents:UIControlEventTouchUpInside];});
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,4*NSEC_PER_SEC),dispatch_get_main_queue(),^{[(UIButton *)part(self.nav.topViewController.view,@"head-preview-shake") sendActionsForControlEvents:UIControlEventTouchUpInside];});
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,6*NSEC_PER_SEC),dispatch_get_main_queue(),^{UIViewController *h=SGVibrationsSettingsPage();[self open:h];UIView *p=[h valueForKey:@"preview"];[self choose:p ident:@"vibrations-preview-mode" index:1];[p accessibilityActivate];});
        } else {
            [self gestureChecks:gesture];UIViewController *head=SGHeadGesturesSettingsPage();[self open:head];[self headChecks:head];UIViewController *h=SGVibrationsSettingsPage();[self open:h];[self hapticChecks:h];[self finish];
        }
    });
    return YES;
}
@end
int main(int argc,char **argv){@autoreleasepool{return UIApplicationMain(argc,argv,nil,NSStringFromClass(App.class));}}
