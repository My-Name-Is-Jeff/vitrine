#import <UIKit/UIKit.h>
#import "Shared/LocalFiles/LocalFiles.h"
NSString *SGL(NSString *english){return english;}
void SGPresentDark(UIViewController *controller){controller.overrideUserInterfaceStyle=UIUserInterfaceStyleDark;}
void SGShowNotice(UIViewController *owner,NSString *title,NSString *message){}
@interface SGLocalFileEditor:UITableViewController
- (void)useOriginalName:(NSUInteger)index;
- (void)changed;
- (void)save;
@end
@interface AppDelegate:UIResponder<UIApplicationDelegate>
@property(nonatomic,strong)UIWindow *window;
@property(nonatomic,strong)UIViewController *host;
@property(nonatomic,strong)NSMutableArray<NSString *> *checks;
@end
@implementation AppDelegate
- (SGLocalFileEditor*)editor{return (SGLocalFileEditor*)[(UINavigationController*)self.host.presentedViewController topViewController];}
- (NSArray<UITextField*>*)fields{return [self.editor valueForKey:@"_fields"];}
- (NSArray<UIButton*>*)buttons{return [self.editor valueForKey:@"_tagButtons"];}
- (void)after:(double)s block:(dispatch_block_t)b{dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(s*NSEC_PER_SEC)),dispatch_get_main_queue(),b);}
- (void)check:(BOOL)ok text:(NSString*)text{[self.checks addObject:[NSString stringWithFormat:@"%@ %@",ok?@"PASS":@"FAIL",text]];}
- (BOOL)application:(UIApplication*)app didFinishLaunchingWithOptions:(NSDictionary*)options{
    self.checks=[NSMutableArray new];
    self.window=[[UIWindow alloc]initWithFrame:UIScreen.mainScreen.bounds];
    self.host=[UIViewController new];self.host.view.backgroundColor=UIColor.blackColor;self.window.rootViewController=self.host;[self.window makeKeyAndVisible];
    NSString *uri=@"spotify:local:Sample+Artist:Sample+Album:Original+Title:120";
    NSString *missing=@"spotify:local::Sample+Album:Original+Title:120";
    SGLocalFileSaveEdit(uri,@{@"title":@"My title",@"artist":@"My artist",@"album":@"My album"},nil,YES);
    SGLocalFileSaveEdit(missing,@{@"artist":@"My artist"},nil,YES);
    [self after:.6 block:^{SGLocalFilePresentEditor(self.host,uri);}];
    if([NSProcessInfo.processInfo.arguments containsObject:@"demo"]){
        [self after:3 block:^{[self.editor useOriginalName:0];}];
        [self after:6 block:^{[self.editor useOriginalName:2];}];
    }else{
        [self after:2 block:^{
            NSArray *fields=self.fields;NSArray *buttons=self.buttons;
            [self check:fields.count==3&&buttons.count==3 text:@"actual three field editor"];
            [self check:self.buttons[0].enabled&&self.buttons[1].enabled&&self.buttons[2].enabled text:@"three original tag menus"];
            [self check:[self.buttons[0].menu.children.firstObject.title isEqualToString:@"Original Title"]&&self.buttons[0].showsMenuAsPrimaryAction text:@"native menu visible existing tag"];
            [self check:[self.buttons[1].accessibilityValue isEqualToString:@"Sample Artist"] text:@"accessible original metadata"];
            [self.editor useOriginalName:0];
            [self check:[self.fields[0].text isEqualToString:@"Original Title"]&&[self.fields[1].text isEqualToString:@"My artist"]&&[self.fields[2].text isEqualToString:@"My album"] text:@"single field restore only"];
            [self check:!self.buttons[0].enabled&&self.buttons[1].enabled text:@"restored field disabled, others stay"];
            [self check:[SGLocalFileInfo(uri)[@"title"] isEqualToString:@"My title"]&&self.editor.navigationItem.rightBarButtonItem.enabled text:@"store untouched before Save"];
            [self.editor useOriginalName:8];[self check:[self.fields[0].text isEqualToString:@"Original Title"] text:@"invalid field ignored"];
            [self.editor save];
        }];
        [self after:4 block:^{
            NSDictionary *now=SGLocalFileInfo(uri);
            [self check:[now[@"title"] isEqualToString:@"Original Title"]&&[now[@"artist"] isEqualToString:@"My artist"] text:@"actual local edit saves only restored field"];
            SGLocalFilePresentEditor(self.host,missing);
        }];
        [self after:6 block:^{
            [self check:self.buttons[1].hidden&&!self.buttons[1].enabled&&self.buttons[1].menu==nil text:@"missing original tag not invented"];
            [self.editor useOriginalName:1];
            [self check:[self.fields[1].text isEqualToString:@"My artist"] text:@"missing original cannot erase draft"];
            NSUInteger pass=0;for(NSString*s in self.checks)if([s hasPrefix:@"PASS"])pass++;
            [self.checks addObject:[NSString stringWithFormat:@"%lu/%lu passed",(unsigned long)pass,(unsigned long)self.checks.count]];
            [[self.checks componentsJoinedByString:@"\n"] writeToFile:[NSTemporaryDirectory() stringByAppendingPathComponent:@"verification.txt"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
        }];
    }
    return YES;
}
@end
int main(int argc,char **argv){@autoreleasepool{return UIApplicationMain(argc,argv,nil,NSStringFromClass(AppDelegate.class));}}
