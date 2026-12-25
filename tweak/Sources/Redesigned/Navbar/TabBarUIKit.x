// Apple's tab bar on every iPhone (the Tab bar page's System tab bar, off unless set, read at launch): Spotify 9.2.10 has a
// tab bar container that is a UITabBarController, which it makes on an iPhone Duo with iOS 27 only. Here it is told to make
// it on any iPhone. TabBarSystem.x then puts the tabs of the page into it, and UIKit minimizes the bar.
//
// Read in 9.2.10's binary (sha256 f60fda16): the maker of the container (0x106066bf0) takes NativeTabBarContainer when its
// byte at 0x98 is set and iOS 27 is there. The byte is the answer of MusicApp_InfoKit's CurrentDevice.isNativeDuo, asked
// once as the maker itself is made (0x10606cbb0). Spotify asks the same in 19 other places (the player, the folded poses,
// the bar at the side), which all go on getting the true answer: only the call that stands right after the text
// "NavigationUI_TabBarImpl" in Spotify's code is told yes. Nothing of it reaches Spotify's server.
//
// UIKit also places the mini player: the controller's bottomAccessory is an empty view of the mod's, and Spotify's own bar,
// with the mod's card on it, takes that view's place. It follows from the view's layout pass, which UIKit runs inside its own
// animation, so the card moves with the bar and nothing here watches a scroll. TabBar.x's functions for the minimized bar
// (Navbar.h) hand over to the ones below.
// Threading: the %ctor and main.
#import <dlfcn.h>
#import <mach-o/getsect.h>
#import <mach-o/loader.h>
#import "Core/SGCore.h"
#import "Core/SGRebind.h"
#import "CallerText.h"
#import "Navbar.h"
#import "Redesigned/NowPlayingBar/NowPlayingBar.h"
#import "Redesigned/Theme/AppLook.h"

#define kIsNativeDuo "$s16MusicApp_InfoKit22CurrentDeviceProvidingPAAE11isNativeDuoSbvg"

typedef __attribute__((swiftcall)) bool (*IsNativeDuo)(const void *type, const void *witness, __attribute__((swift_context)) const void *device);
static IsNativeDuo sg_isNativeDuo;

static BOOL askedByTabBar(const void *returnAddress) {
    Dl_info image;
    unsigned long size = 0;
    if (!dladdr(returnAddress, &image)) return NO;
    const uint8_t *text = getsegmentdata(image.dli_fbase, "__TEXT", &size);
    return text && SGRCallerNames(returnAddress, text, size, "NavigationUI_TabBarImpl");
}

static __attribute__((swiftcall)) bool isNativeDuo(const void *type, const void *witness, __attribute__((swift_context)) const void *device) {
    if (askedByTabBar(__builtin_return_address(0))) {
        SGLog(@"system tab bar: Spotify makes its UIKit container");
        return true;
    }
    return sg_isNativeDuo(type, witness, device);
}

BOOL SGRSystemTabBarAvailable(void) {
    // An app look draws the mod's own bar as something else, which it cannot do with UIKit's.
    if (@available(iOS 27.0, *)) return !SGRLookNow() && UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPhone
        && NSClassFromString(@"_TtC23NavigationUI_TabBarImpl21NativeTabBarContainer") != nil;
    return NO;
}

BOOL SGRUIKitTabBarOn(void) {
    static BOOL on;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ on = SGRedesignedUI() && SGHidden(SGRKeySystemTabBar) && SGRSystemTabBarAvailable(); });
    return on;
}

#pragma mark - the mini player's place

API_AVAILABLE(ios(26.0))
@interface SGRAccessoryPlace : UIView
@end

static __weak UIView *sg_place;
static __weak UITabBarController *sg_uikitContainer;

@implementation SGRAccessoryPlace

- (void)layoutSubviews {
    [super layoutSubviews];
    SGRNowPlayingBarFollowTabBar();
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (self.window) SGRNowPlayingBarFollowTabBar();
}

// The card is not in here: its touches are its own, wherever it stands.
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    return NO;
}

@end

BOOL SGRUIKitTabBarMinimized(void) {
    if (@available(iOS 26.0, *)) return sg_place.window && sg_place.traitCollection.tabAccessoryEnvironment == UITabAccessoryEnvironmentInline;
    return NO;
}

CGRect SGRUIKitAccessoryFrame(UIView *host) {
    UIView *place = sg_place;
    return host && place.window && place.window == host.window && place.bounds.size.width > 0 ? [host convertRect:place.bounds fromView:place] : CGRectNull;
}

void SGRUIKitTabBarMinimizeChanged(void) {
    if (@available(iOS 26.0, *)) sg_uikitContainer.tabBarMinimizeBehavior = SGEnabled(SGRKeyNavbarMinimize) ? UITabBarMinimizeBehaviorOnScrollDown : UITabBarMinimizeBehaviorNever;
}

void SGRUIKitTabBarLoaded(UITabBarController *container) {
    if (@available(iOS 26.0, *)) {
        if (!SGRUIKitTabBarOn()) return;
        SGRAccessoryPlace *place = [SGRAccessoryPlace new];
        sg_place = place;
        [place registerForTraitChanges:@[UITraitTabAccessoryEnvironment.class] withHandler:^(__unused id<UITraitEnvironment> view, __unused UITraitCollection *before) {
            SGRNowPlayingBarFollowTabBar();
        }];
        sg_uikitContainer = container;
        SGRUIKitTabBarMinimizeChanged();
        container.bottomAccessory = [[UITabAccessory alloc] initWithContentView:place];
    }
}

%ctor {
    if (!SGRedesignedUI()) return;
    if (!SGRUIKitTabBarOn()) return;
    if (!SGRebindStrippedImport(kIsNativeDuo, (void *)isNativeDuo, (void **)&sg_isNativeDuo)) SGLog(@"system tab bar: Spotify does not ask for the Duo, its bar stays");
}
