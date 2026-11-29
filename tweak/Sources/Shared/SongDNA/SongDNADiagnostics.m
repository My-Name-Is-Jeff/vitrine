// SongDNA runtime diagnostics — SG_DRIVER builds only.
// Logs class / method / ivar presence and UIKit controller visibility at load
// time without touching Spotify state.
// In release builds this entire file compiles to nothing (SG_DRIVER defaults to 0).
#if SG_DRIVER
#import "Core/SGCore.h"
#import "Shared/SongDNA/SongDNACompatibility.h"
#import <UIKit/UIKit.h>
#import <objc/runtime.h>

// Logs whether a view controller is currently visible. Does not modify state.
static void SGSongDNAInspectController(UIViewController *controller) {
    if (!controller) return;
    SGLog(@"SongDNA: controller=%@ visible=%d",
          NSStringFromClass(controller.class),
          controller.isViewLoaded && controller.view.window != nil);
}

__attribute__((constructor))
static void SGSongDNADiagnosticsRun(void) {
    NSString *ver = [NSBundle.mainBundle
        objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
    SGLog(@"SongDNA diag: start (Spotify %@)", ver);

    // 1. Class availability
    Class eligCls  = SGSongDNAFindClass(
        @"_TtC36MData_SongDNAEligibilityExtensionKit18SongDNAEligibility");
    Class ctxCls   = SGSongDNAFindClass(
        @"_TtC23SongDNA_ContextMenuImpl22ContextMenuServiceImpl");
    Class homeCls  = SGSongDNAFindClass(
        @"_TtC22Home_CNContextMenuImpl24CNContextMenuServiceImpl");
    Class propsCls = SGSongDNAFindClass(
        @"_TtC22Home_CNContextMenuImpl35SPTHome_CNContextMenuImplProperties");
    SGSongDNAFindClass(
        @"_TtC29SongDNA_FeaturePropertiesImpl35SongDNAFeaturePropertiesServiceImpl");

    // 2. Method declarations (own vs inherited/absent)
    if (eligCls) {
        // -init not in nm for this class; result determines whether hooking is viable.
        SGSongDNAHasOwnMethod(eligCls, @selector(init));
        SGSongDNAHasIvar(eligCls, "isEligible");
    }
    if (ctxCls) {
        // -init confirmed at 0x107d6ca10
        SGSongDNAHasOwnMethod(ctxCls, @selector(init));
        // _injectDependenciesWithProvider: confirmed at 0x107d701fc
        SGSongDNAHasOwnMethod(ctxCls,
            NSSelectorFromString(@"_injectDependenciesWithProvider:"));
        SGSongDNAValidateMethod(ctxCls,
            NSSelectorFromString(@"_injectDependenciesWithProvider:"),
            "v", 3, YES);
    }
    if (homeCls) {
        SGLog(@"SongDNA: Home context service found");
        SGSongDNAHasOwnMethod(homeCls,
            NSSelectorFromString(@"_injectDependenciesWithProvider:"));
        SGSongDNAValidateMethod(homeCls,
            NSSelectorFromString(@"_injectDependenciesWithProvider:"),
            "v", 3, YES);
    }

    // 3. Ivar presence and type encoding
    if (ctxCls)   SGSongDNAHasIvar(ctxCls,   "_songDNAFeaturePropertiesService");
    if (propsCls) SGSongDNAHasIvar(propsCls, "isSongDnaContextMenuEnabled");

    // 4. UIKit controller visibility (call from main thread only).
    // SGSongDNAInspectController is available for use by SG_DRIVER phone commands.
    // Example — call from scripts/phone.py once the SongDNA page is open:
    //   UIViewController *top = ...; // resolved via tree server
    //   SGSongDNAInspectController(top);
    (void)SGSongDNAInspectController; // suppress unused-function warning

    SGLog(@"SongDNA diag: end");
}
#endif // SG_DRIVER
