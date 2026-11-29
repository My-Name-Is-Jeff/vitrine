// SongDNA runtime diagnostics — SG_DRIVER builds only.
// Logs class / method / ivar presence at load time without touching Spotify state.
// In release builds this entire file compiles to nothing (SG_DRIVER defaults to 0).
#if SG_DRIVER
#import "Core/SGCore.h"
#import "Shared/SongDNA/SongDNACompatibility.h"
#import <objc/runtime.h>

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

    // 2. Method declarations (own vs inherited)
    if (ctxCls) {
        // -init confirmed at 0x107d6ca10
        SGSongDNAHasOwnMethod(ctxCls, @selector(init));
        // _injectDependenciesWithProvider: confirmed at 0x107d701fc
        SGSongDNAHasOwnMethod(ctxCls,
            NSSelectorFromString(@"_injectDependenciesWithProvider:"));
    }
    if (homeCls) {
        SGSongDNAHasOwnMethod(homeCls,
            NSSelectorFromString(@"_injectDependenciesWithProvider:"));
    }

    // 3. Ivar presence and type encoding
    if (eligCls)  SGSongDNAHasIvar(eligCls,  "isEligible");
    if (ctxCls)   SGSongDNAHasIvar(ctxCls,   "_songDNAFeaturePropertiesService");
    if (propsCls) SGSongDNAHasIvar(propsCls, "isSongDnaContextMenuEnabled");

    SGLog(@"SongDNA diag: end");
}
#endif // SG_DRIVER
