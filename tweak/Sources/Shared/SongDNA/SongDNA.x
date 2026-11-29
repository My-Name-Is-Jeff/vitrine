// SongDNA runtime observations under Spoof Premium.
//
// What nm(1) confirms on Spotify_9.2.2_decrypted:
//
//   _TtC36MData_SongDNAEligibilityExtensionKit18SongDNAEligibility
//     OBJC_CLASS symbol (d)   — class is @objc-visible.
//     OBJC_IVAR  isEligible   — 1-byte BOOL ('c' or 'B') confirmed in nm.
//     ObjC 't' method entries: none. -init is NOT in the symbol table.
//       Runtime behavior not yet verified.
//
//   _TtC23SongDNA_ContextMenuImpl22ContextMenuServiceImpl
//     t -[... init]                              0x107d6ca10  ← confirmed
//     t -[... _injectDependenciesWithProvider:]  0x107d701fc  ← confirmed
//     OBJC_IVAR _songDNAFeaturePropertiesService              ← confirmed
//       Ivar availability after injection requires verification.
//
//   _TtC22Home_CNContextMenuImpl35SPTHome_CNContextMenuImplProperties
//     OBJC_CLASS symbol (s) — class is @objc-visible.
//     OBJC_IVAR isSongDnaContextMenuEnabled — confirmed ('c'/'B').
//     ObjC 't' method entries: none. -init is NOT in the symbol table.
//       Runtime behavior not yet verified.
//
//   _TtC22Home_CNContextMenuImpl24CNContextMenuServiceImpl
//     t -[... _injectDependenciesWithProvider:] — confirmed.
//
// Experimental runtime observations (no state modification):
//
//   SongDNAContextDiagnostics: hook the nm-confirmed
//     _injectDependenciesWithProvider: on ContextMenuServiceImpl and log
//     that injection occurred. No ivar is read or written.
//
//   HomeContextMenu: hook the nm-confirmed _injectDependenciesWithProvider:
//     on CNContextMenuServiceImpl and log that injection occurred.
//     Connection to NPV not yet established; renamed from HomeCardGate.
//
//   Both hooks are SG_DRIVER-only: they gather runtime evidence to inform
//   a future implementation; they are absent from release builds.
//
// Runtime metadata inspection only. No Spotify state is modified.
// Build: internal generator (Vitrine Makefile), no Substrate dependency.
// Sources/ globbed automatically; no Makefile edit required.
#import "Core/SGCore.h"
#import "Shared/SongDNA/SongDNA.h"
#import "Shared/SongDNA/SongDNACompatibility.h"
#import <objc/runtime.h>

// ---------------------------------------------------------------------------
// sg_inspectBoolIvar — metadata probe, no ivar read or write
// ---------------------------------------------------------------------------
// Confirms that cls has an ivar of the given name with BOOL encoding ('c' or
// 'B'). Does not access or modify the ivar's value on any instance.
static BOOL sg_inspectBoolIvar(Class cls, const char *name) {
    if (!cls || !name) return NO;
    Ivar iv = class_getInstanceVariable(cls, name);
    if (!iv) return NO;
    const char *enc = ivar_getTypeEncoding(iv);
    BOOL valid = enc && (strcmp(enc, "c") == 0 || strcmp(enc, "B") == 0);
    SGLog(@"SongDNA: %@ ivar=%s type=%s valid=%d",
          NSStringFromClass(cls), name, enc ?: "unknown", valid);
    return valid;
}

// ---------------------------------------------------------------------------
// SongDNAContextDiagnostics — nm-confirmed _injectDependenciesWithProvider:
//                             on ContextMenuServiceImpl (SG_DRIVER only)
// ---------------------------------------------------------------------------
// Logs that the confirmed selector fires. No ivar is read or written.
// Connection between _songDNAFeaturePropertiesService and isEligible requires
// further verification before any write can be attempted.

#if SG_DRIVER

%group SongDNAContextDiagnostics

%hook _TtC23SongDNA_ContextMenuImpl22ContextMenuServiceImpl

- (void)_injectDependenciesWithProvider:(id)provider {
    %orig;
    SGLog(@"SongDNA: ContextMenuServiceImpl dependencies injected");
    // Log that the confirmed ivar is accessible after injection.
    Ivar svcIvar = class_getInstanceVariable(
        object_getClass(self), "_songDNAFeaturePropertiesService");
    SGLog(@"SongDNA: _songDNAFeaturePropertiesService ivar %@",
          svcIvar ? @"present" : @"absent");
}

%end

%end // group SongDNAContextDiagnostics

// ---------------------------------------------------------------------------
// HomeContextMenu — nm-confirmed _injectDependenciesWithProvider: on
//                   CNContextMenuServiceImpl (SG_DRIVER only)
// ---------------------------------------------------------------------------
// Renamed from HomeCardGate: connection to NPV not yet established.
// Logs that injection fires; no ivar walk or write.

%group HomeContextMenu

%hook _TtC22Home_CNContextMenuImpl24CNContextMenuServiceImpl

- (void)_injectDependenciesWithProvider:(id)provider {
    %orig;
    SGLog(@"SongDNA: CNContextMenuServiceImpl dependencies injected");
    // Log whether SPTHome_CNContextMenuImplProperties class is visible.
    Class propsCls = NSClassFromString(
        @"_TtC22Home_CNContextMenuImpl35SPTHome_CNContextMenuImplProperties");
    SGLog(@"SongDNA: SPTHome_CNContextMenuImplProperties %@",
          propsCls ? @"visible" : @"not found");
}

%end

%end // group HomeContextMenu

#endif // SG_DRIVER

// ---------------------------------------------------------------------------

%ctor {
    if (!SGHidden(SGKeyFakePremium)) return;

    // Confirm classes and log metadata before any group is initialised.
    // sg_inspectBoolIvar probes metadata only — no instance is touched.
    Class eligCls  = NSClassFromString(
        @"_TtC36MData_SongDNAEligibilityExtensionKit18SongDNAEligibility");
    Class ctxCls   = NSClassFromString(
        @"_TtC23SongDNA_ContextMenuImpl22ContextMenuServiceImpl");
    Class homeCls  = NSClassFromString(
        @"_TtC22Home_CNContextMenuImpl24CNContextMenuServiceImpl");

    if (!eligCls)
        SGLog(@"SongDNA: SongDNAEligibility class absent");
    if (!ctxCls)
        SGLog(@"SongDNA: ContextMenuServiceImpl class absent");
    if (!homeCls)
        SGLog(@"SongDNA: CNContextMenuServiceImpl class absent");

    // Inspect ivar metadata without reading or writing any instance.
    if (eligCls) sg_inspectBoolIvar(eligCls, "isEligible");
    if (ctxCls)  SGSongDNAHasIvar(ctxCls, "_songDNAFeaturePropertiesService");

    // Validate nm-confirmed method signatures before any hook is installed.
    // _injectDependenciesWithProvider: returns void ('v'), self + _cmd + 1
    // argument = argumentCount 3.
    if (ctxCls)
        SGSongDNAValidateMethod(ctxCls,
            NSSelectorFromString(@"_injectDependenciesWithProvider:"),
            "v", 3, YES);
    if (homeCls)
        SGSongDNAValidateMethod(homeCls,
            NSSelectorFromString(@"_injectDependenciesWithProvider:"),
            "v", 3, YES);

#if SG_DRIVER
    if (ctxCls)  %init(SongDNAContextDiagnostics);
    if (homeCls) %init(HomeContextMenu);
#endif

    SGRequireClasses(@[
        @"_TtC36MData_SongDNAEligibilityExtensionKit18SongDNAEligibility",
        @"_TtC23SongDNA_ContextMenuImpl22ContextMenuServiceImpl",
        @"_TtC22Home_CNContextMenuImpl24CNContextMenuServiceImpl",
    ]);
}
