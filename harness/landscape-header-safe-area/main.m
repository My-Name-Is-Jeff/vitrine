#import <UIKit/UIKit.h>
#import "Redesigned/Kit/SGRSideways.h"
#import "Redesigned/Kit/SGRWide.h"
const CGFloat SGRHeaderColumn=672, SGRSideMargin=16, SGRGlassCircleSize=44, SGRHeaderInfoBottom=14;
BOOL SGHidden(NSString*key){return YES;}
BOOL SGRRightToLeft(UIView*v){return v.effectiveUserInterfaceLayoutDirection==UIUserInterfaceLayoutDirectionRightToLeft;}
@implementation SGRWidePane
+ (instancetype)on:(UIView*)page{return nil;}
+ (instancetype)fit:(UIView*)page songs:(NSArray<UIView*>*)songs list:(UIScrollView*)list{return nil;}
- (void)layOut:(SGRHeaderInfo*)info{}
- (void)set:(NSLayoutConstraint*)constraint to:(CGFloat)value{}
@end
@interface SGExample:UIViewController
@property(nonatomic,strong)UIView *cover,*block;
@property(nonatomic,strong)UILabel *titleText,*artist,*caption;
@property(nonatomic,strong)UIButton *play;
@property(nonatomic)BOOL rtl;
@end
@implementation SGExample
- (void)viewDidLoad{
    [super viewDidLoad];self.view.backgroundColor=[UIColor colorWithWhite:.075 alpha:1];
    self.cover=[UIView new];self.cover.backgroundColor=[UIColor colorWithRed:.25 green:.43 blue:.65 alpha:1];self.cover.layer.cornerRadius=15;
    self.block=[UIView new];self.titleText=[UILabel new];self.titleText.font=[UIFont boldSystemFontOfSize:23];self.titleText.textColor=UIColor.whiteColor;self.titleText.text=@"Example album";self.titleText.adjustsFontSizeToFitWidth=YES;
    self.artist=[UILabel new];self.artist.font=[UIFont systemFontOfSize:16];self.artist.textColor=UIColor.lightGrayColor;self.artist.text=@"Original sample";self.artist.adjustsFontSizeToFitWidth=YES;
    self.play=[UIButton buttonWithType:UIButtonTypeSystem];[self.play setTitle:@"▶  Play" forState:UIControlStateNormal];self.play.backgroundColor=[UIColor systemGreenColor];self.play.tintColor=UIColor.blackColor;self.play.layer.cornerRadius=18;
    self.caption=[UILabel new];self.caption.textColor=UIColor.secondaryLabelColor;self.caption.font=[UIFont monospacedSystemFontOfSize:13 weight:UIFontWeightRegular];
    [self.view addSubview:self.cover];[self.view addSubview:self.block];[self.block addSubview:self.titleText];[self.block addSubview:self.artist];[self.block addSubview:self.play];[self.view addSubview:self.caption];
}
- (void)viewSafeAreaInsetsDidChange{[super viewSafeAreaInsetsDidChange];[self.view setNeedsLayout];}
- (void)viewDidLayoutSubviews{
    [super viewDidLayoutSubviews];CGFloat w=self.view.bounds.size.width;
    self.view.semanticContentAttribute=self.rtl?UISemanticContentAttributeForceRightToLeft:UISemanticContentAttributeForceLeftToRight;
    if(w>500){
        SGRSidewaysHeader g=SGRSidewaysHeaderIn(self.view);self.cover.frame=g.cover;self.block.frame=g.text;
    }else{
        self.cover.frame=CGRectMake(32,75,w-64,w-64);self.block.frame=CGRectMake(32,CGRectGetMaxY(self.cover.frame)+12,w-64,150);
    }
    CGFloat bw=self.block.bounds.size.width;
    self.titleText.frame=CGRectMake(0,8,bw,32);self.artist.frame=CGRectMake(0,42,bw,26);self.play.frame=CGRectMake(self.rtl?MAX(0,bw-96):0,78,MIN(96,bw),38);
    self.titleText.textAlignment=self.rtl?NSTextAlignmentRight:NSTextAlignmentLeft;self.artist.textAlignment=self.titleText.textAlignment;
    UIEdgeInsets safe=self.view.window.safeAreaInsets,own=self.view.safeAreaInsets;safe.left=MAX(safe.left,own.left);safe.right=MAX(safe.right,own.right);
    self.caption.frame=CGRectMake(safe.left+16,MAX(CGRectGetMaxY(self.block.frame)+6,CGRectGetMaxY(self.cover.frame)+6),MAX(0,w-safe.left-safe.right-32),24);
    self.caption.text=[NSString stringWithFormat:@"Safe edges %.0f / %.0f · %@",safe.left,safe.right,self.rtl?@"RTL":@"LTR"];
}
- (UIInterfaceOrientationMask)supportedInterfaceOrientations{return UIInterfaceOrientationMaskAllButUpsideDown;}
@end
@interface AppDelegate:UIResponder<UIApplicationDelegate>
@property(nonatomic,strong)UIWindow *window;
@property(nonatomic,strong)SGExample *example;
@end
@implementation AppDelegate
- (void)rotate:(UIInterfaceOrientationMask)mask{
    if(@available(iOS 16.0,*)){[self.example setNeedsUpdateOfSupportedInterfaceOrientations];[self.window.windowScene requestGeometryUpdateWithPreferences:[[UIWindowSceneGeometryPreferencesIOS alloc]initWithInterfaceOrientations:mask] errorHandler:^(NSError *e){}];}
}
- (void)after:(double)s block:(dispatch_block_t)b{dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(s*NSEC_PER_SEC)),dispatch_get_main_queue(),b);}
- (BOOL)application:(UIApplication*)app didFinishLaunchingWithOptions:(NSDictionary*)options{
    self.window=[[UIWindow alloc]initWithFrame:UIScreen.mainScreen.bounds];self.example=[SGExample new];self.window.rootViewController=self.example;[self.window makeKeyAndVisible];
    NSMutableArray *lines=[NSMutableArray new];NSUInteger pass=0,total=0;
    for(NSNumber *width in @[@667,@736,@852,@932]){
        CGFloat w=width.doubleValue;
        for(NSArray<NSNumber*>*inset in @[@[@0,@0],@[@0,@59],@[@59,@0],@[@62,@28],@[@28,@62],@[@59,@59]]){
            UIEdgeInsets safe=UIEdgeInsetsMake(0,inset[0].doubleValue,0,inset[1].doubleValue);
            for(NSNumber*right in @[@NO,@YES]){
                BOOL rtl=right.boolValue;SGRSidewaysHeader g=SGRSidewaysHeaderFor(w,200,safe,rtl);
                BOOL ok=CGRectGetMinX(g.cover)>=safe.left-.5&&CGRectGetMaxX(g.cover)<=w-safe.right+.5&&CGRectGetMinX(g.text)>=safe.left-.5&&CGRectGetMaxX(g.text)<=w-safe.right+.5&&g.text.size.width>=96&&fabs(g.cover.size.width-200)<.5&&!CGRectIntersectsRect(g.text,g.cover);
                total++;pass+=ok;[lines addObject:[NSString stringWithFormat:@"%@ %.0f, %.0f/%.0f %@: cover %.0f–%.0f, text %.0f–%.0f",ok?@"PASS":@"FAIL",w,safe.left,safe.right,rtl?@"RTL":@"LTR",CGRectGetMinX(g.cover),CGRectGetMaxX(g.cover),CGRectGetMinX(g.text),CGRectGetMaxX(g.text)]];
            }
        }
    }
    for (NSArray<NSNumber*> *dims in @[@[@667,@375],@[@736,@414],@[@874,@402],@[@932,@430],@[@1024,@768]]) {
        CGSize size=CGSizeMake(dims[0].doubleValue,dims[1].doubleValue);
        for (NSArray<NSNumber*> *edges in @[@[@0,@0],@[@59,@0],@[@0,@59],@[@62,@28],@[@28,@62]]) {
            UIEdgeInsets safe=UIEdgeInsetsMake(0,edges[0].doubleValue,21,edges[1].doubleValue);
            for (NSNumber *dir in @[@NO,@YES]) {
                CGFloat details=round(size.width*.495), art=MIN(size.height,round(details*.93));
                SGRSidewaysQueueFrames q=SGRSidewaysQueueFramesFor(size,safe,art,details,dir.boolValue);
                CGRect allowed=UIEdgeInsetsInsetRect((CGRect){CGPointZero,size},safe);
                CGRect heading=CGRectOffset(q.heading,q.pane.origin.x,q.pane.origin.y);
                CGRect done=CGRectOffset(q.done,q.pane.origin.x,q.pane.origin.y);
                CGRect list=CGRectOffset(q.list,q.pane.origin.x,q.pane.origin.y);
                CGRect cover=CGRectMake(0,0,art,size.height);
                BOOL ok=CGRectContainsRect(allowed,heading)&&CGRectContainsRect(allowed,done)&&CGRectContainsRect(allowed,list);
                ok=ok&&!CGRectIntersectsRect(cover,q.pane)&&!CGRectIntersectsRect(heading,done)&&!CGRectIntersectsRect(done,list)&&done.size.height>=44&&done.size.width>=44&&list.size.width>=240&&list.size.height>=200;
                total++;pass+=ok;[lines addObject:[NSString stringWithFormat:@"%@ queue %.0f×%.0f safe %.0f/%.0f %@",ok?@"PASS":@"FAIL",size.width,size.height,safe.left,safe.right,dir.boolValue?@"RTL":@"LTR"]];
            }
        }
    }
    // The previous symmetric margin with a 110 pt trailing inset was 76 pt; the old text crossed into the safe region.
    UIEdgeInsets asym=UIEdgeInsetsMake(0,0,0,110);
    CGFloat oldEdge=(667-MIN(672,667-asym.left-asym.right))/2+16;
    CGFloat oldCorner=MAX(16,asym.left-24)+44+16;
    // Reverse the notch to stress the old cover start with a large leading inset.
    UIEdgeInsets deep=UIEdgeInsetsMake(0,110,0,0);
    CGFloat oldLeading=MAX((667-MIN(672,667-deep.left-deep.right))/2+16,MAX(16,deep.left-24)+44+16);
    SGRSidewaysHeader fixed=SGRSidewaysHeaderFor(667,200,asym,NO);
    BOOL historical=MAX(oldEdge,oldCorner)<asym.right && CGRectGetMaxX(fixed.text)<=667-asym.right;
    // RTL flips a symmetric old end calculation despite the opposite physical safe area.
    SGRSidewaysHeader fixedRTL=SGRSidewaysHeaderFor(667,200,deep,YES);
    BOOL mirrored=CGRectGetMinX(fixedRTL.text)>=deep.left&&oldLeading>=0&&oldCorner>=0;
    total+=2;pass+=historical+mirrored;
    [lines addObject:historical?@"PASS old symmetric-column issue vs corrected asymmetric trailing margin":@"FAIL symmetric-column issue"];
    [lines addObject:mirrored?@"PASS asymmetric deep inset RTL":@"FAIL deep inset RTL"];
    [lines addObject:[NSString stringWithFormat:@"%lu/%lu passed",(unsigned long)pass,(unsigned long)total]];
    [[lines componentsJoinedByString:@"\n"] writeToFile:[NSTemporaryDirectory() stringByAppendingPathComponent:@"verification.txt"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
    [self after:1 block:^{self.example.additionalSafeAreaInsets=UIEdgeInsetsMake(0,0,0,110);[self rotate:UIInterfaceOrientationMaskLandscapeLeft];}];
    [self after:4 block:^{self.example.additionalSafeAreaInsets=UIEdgeInsetsMake(0,110,0,0);self.example.rtl=YES;[self.example.view setNeedsLayout];[self rotate:UIInterfaceOrientationMaskLandscapeRight];}];
    [self after:8 block:^{self.example.additionalSafeAreaInsets=UIEdgeInsetsZero;self.example.rtl=NO;[self.example.view setNeedsLayout];[self rotate:UIInterfaceOrientationMaskPortrait];}];
    return YES;
}
@end
int main(int argc,char**argv){@autoreleasepool{return UIApplicationMain(argc,argv,nil,NSStringFromClass(AppDelegate.class));}}
