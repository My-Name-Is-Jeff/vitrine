// SongDNA eligibility spoof under Spoof Premium.
//
// What nm(1) confirms on Spotify_9.2.2_decrypted:
//
//   _TtC36MData_SongDNAEligibilityExtensionKit18SongDNAEligibility
//     OBJC_CLASS symbol (d)   — class is @objc-visible.
//     OBJC_IVAR  isEligible   — 1-byte BOOL ('c' or 'B') confirmed in nm.
//     ObjC 't' method entries: none. -init is NOT in the symbol table.
//       The hook below fires only if Swift routes construction through ObjC
//       -init for this class. SGLog at the call site makes outcome observable;
//       if the hook never fires the spoof is a no-op for this path, not a crash.
//
//   _TtC23SongDNA_ContextMenuImpl22ContextMenuServiceImpl
//     t -[... init]                              0x107d6ca10  ← confirmed
//     t -[... _injectDependenciesWithProvider:]  0x107d701fc  ← confirmed
//     OBJC_IVAR _songDNAFeaturePropertiesService              ← confirmed
//
//   _TtC22Home_CNContextMenuImpl35SPTHome_CNContextMenuImplProperties
//     OBJC_CLASS symbol (s) — class is @objc-visible.
//     OBJC_IVAR isSongDnaContextMenuEnabled — confirmed ('c'/'B').
//     ObjC 't' method entries: none. -init is NOT in the symbol table.
//       Same best-effort caveat as SongDNAEligibility.
//
//   _TtC22Home_CNContextMenuImpl24CNContextMenuServiceImpl
//     t -[... _injectDependenciesWithProvider:] — confirmed.
//
// Hook strategy:
//
//   SongDNAEligibility: ivar-write in -init (not nm-confirmed; best-effort).
//     SGLog reports whether the hook fires at runtime.
//
//   HomeCardGate: hook the nm-confirmed _injectDependenciesWithProvider: on
//     ContextMenuServiceImpl (0x107d701fc). After injection, read the confirmed
//     ivar _songDNAFeaturePropertiesService; write isEligible on that object
//     or one level into its own object-typed ivars. Type encoding validated
//     before every write; no lazy-storage pointer is chased.
//
//   HomePropGate: hook the nm-confirmed _injectDependenciesWithProvider: on
//     CNContextMenuServiceImpl. Walk self's object-typed ivars for a
//     SPTHome_CNContextMenuImplProperties instance by isKindOfClass: (confirmed
//     OBJC_CLASS), then write isSongDnaContextMenuEnabled. Type encoding
//     validated before write.
//
// All writes are guarded: wrong or absent ivar → SGLog + no-op.
// Build: internal generator (Vitrine Makefile), no Substrate dependency.
// Sources/ globbed automatically; no Makefile edit required.
#import "Core/SGCore.h"
#import "Shared/AdBlock/AdBlock.h"
#import "Shared/SongDNA/SongDNA.h"
#import "Shared/SongDNA/SongDNACompatibility.h"
#import <objc/runtime.h>

// ---------------------------------------------------------------------------
// sg_writeBoolIvar — validated BOOL ivar write
// ---------------------------------------------------------------------------
// Validates type encoding before writing. BOOL on arm64 is 'c' (signed char)
// or 'B' (_Bool). Rejects any other encoding and logs the mismatch.
// Returns YES on success, NO on any failure.
static BOOL sg_writeBoolIvar(id obj, const char *name) {
    if (!obj || !name) return NO;
    Ivar iv = class_getInstanceVariable(object_getClass(obj), name);
    if (!iv) return NO;
    const char *enc = ivar_getTypeEncoding(iv);
    if (!enc || (enc[0] != 'c' && enc[0] != 'B')) {
        SGLog(@"SongDNA: ivar %s encoding '%s' not BOOL — skipping write",
              name, enc ?: "null");
        return NO;
    }
    BOOL *ptr = (BOOL *)((uint8_t *)(__bridge void *)obj + ivar_getOffset(iv));
    *ptr = YES;
    return YES;
}

// ---------------------------------------------------------------------------
// SongDNAEligibility — best-effort ivar-write in -init
// ---------------------------------------------------------------------------
// -init is not confirmed in nm for this class. SGLog reports whether the hook
// fires at runtime; if it never fires the tweak is silent, not a crash.

%group SongDNAEligibility

%hook _TtC36MData_SongDNAEligibilityExtensionKit18SongDNAEligibility

- (id)init {
    id obj = %orig;
    if (!obj) return obj;
    if (sg_writeBoolIvar(obj, "isEligible"))
        SGLog(@"SongDNA: forced isEligible YES on %@", object_getClass(obj));
    else
        SGLog(@"SongDNA: isEligible ivar not found or wrong type on %@",
              object_getClass(obj));
    return obj;
}

%end

%end // group SongDNAEligibility

// ---------------------------------------------------------------------------
// HomeCardGate — nm-confirmed _injectDependenciesWithProvider: (0x107d701fc)
// ---------------------------------------------------------------------------
// Reads _songDNAFeaturePropertiesService (confirmed ivar) after injection.
// Tries to write isEligible directly on that object; if not found, walks one
// level of its own object-typed ivars. No lazy-storage pointer is chased;
// no unconfirmed selector is sent.

%group HomeCardGate

%hook _TtC23SongDNA_ContextMenuImpl22ContextMenuServiceImpl

- (void)_injectDependenciesWithProvider:(id)provider {
    %orig;
    Ivar svcIvar = class_getInstanceVariable(
        object_getClass(self), "_songDNAFeaturePropertiesService");
    if (!svcIvar) {
        SGLog(@"SongDNA: _songDNAFeaturePropertiesService ivar not found");
        return;
    }
    id svc = object_getIvar(self, svcIvar);
    if (!svc) {
        SGLog(@"SongDNA: _songDNAFeaturePropertiesService is nil after injection");
        return;
    }
    // Try the service object directly.
    if (sg_writeBoolIvar(svc, "isEligible")) {
        SGLog(@"SongDNA: forced isEligible YES on %@", object_getClass(svc));
        return;
    }
    // Walk one level: svc's own object-typed ivars.
    unsigned int count = 0;
    Ivar *ivars = class_copyIvarList(object_getClass(svc), &count);
    for (unsigned int i = 0; i < count; i++) {
        const char *enc = ivar_getTypeEncoding(ivars[i]);
        if (!enc || enc[0] != '@') continue;
        id inner = object_getIvar(svc, ivars[i]);
        if (!inner) continue;
        if (sg_writeBoolIvar(inner, "isEligible")) {
            SGLog(@"SongDNA: forced isEligible YES on %@ via ivar %s",
                  object_getClass(inner), ivar_getName(ivars[i]));
            free(ivars);
            return;
        }
    }
    free(ivars);
    SGLog(@"SongDNA: isEligible not found under _songDNAFeaturePropertiesService (%@)",
          object_getClass(svc));
}

%end

%end // group HomeCardGate

// ---------------------------------------------------------------------------
// HomePropGate — nm-confirmed _injectDependenciesWithProvider: on
//                CNContextMenuServiceImpl
// ---------------------------------------------------------------------------
// Walks self's object-typed ivars for a SPTHome_CNContextMenuImplProperties
// instance (confirmed OBJC_CLASS symbol); writes isSongDnaContextMenuEnabled.
// Type encoding validated before write. No unconfirmed selector is sent.

%group HomePropGate

%hook _TtC22Home_CNContextMenuImpl24CNContextMenuServiceImpl

- (void)_injectDependenciesWithProvider:(id)provider {
    %orig;
    Class propsCls = NSClassFromString(
        @"_TtC22Home_CNContextMenuImpl35SPTHome_CNContextMenuImplProperties");
    if (!propsCls) {
        SGLog(@"SongDNA: SPTHome_CNContextMenuImplProperties class not found");
        return;
    }
    unsigned int count = 0;
    Ivar *ivars = class_copyIvarList(object_getClass(self), &count);
    for (unsigned int i = 0; i < count; i++) {
        const char *enc = ivar_getTypeEncoding(ivars[i]);
        if (!enc || enc[0] != '@') continue;
        id val = object_getIvar(self, ivars[i]);
        if (!val || ![val isKindOfClass:propsCls]) continue;
        if (sg_writeBoolIvar(val, "isSongDnaContextMenuEnabled")) {
            SGLog(@"SongDNA: forced isSongDnaContextMenuEnabled YES via ivar %s",
                  ivar_getName(ivars[i]));
            free(ivars);
            return;
        }
    }
    free(ivars);
    SGLog(@"SongDNA: isSongDnaContextMenuEnabled not found in CNContextMenuServiceImpl ivars");
}

%end

%end // group HomePropGate

// ---------------------------------------------------------------------------

%ctor {
    if (!SGHidden(SGKeyFakePremium)) return;

    Class eligCls  = NSClassFromString(
        @"_TtC36MData_SongDNAEligibilityExtensionKit18SongDNAEligibility");
    Class ctxCls   = NSClassFromString(
        @"_TtC23SongDNA_ContextMenuImpl22ContextMenuServiceImpl");
    Class homeCls  = NSClassFromString(
        @"_TtC22Home_CNContextMenuImpl24CNContextMenuServiceImpl");

    if (!eligCls) SGLog(@"SongDNA: SongDNAEligibility class absent — group not initialised");
    if (!ctxCls)  SGLog(@"SongDNA: ContextMenuServiceImpl class absent — group not initialised");
    if (!homeCls) SGLog(@"SongDNA: CNContextMenuServiceImpl class absent — group not initialised");

    // Validate nm-confirmed DI selectors before installing hooks.
    // _injectDependenciesWithProvider: returns void ('v'), argumentCount 3
    // (self + _cmd + provider).
    BOOL ctxOk  = ctxCls  && SGSongDNAValidateMethod(ctxCls,
        NSSelectorFromString(@"_injectDependenciesWithProvider:"), "v", 3, YES);
    BOOL homeOk = homeCls && SGSongDNAValidateMethod(homeCls,
        NSSelectorFromString(@"_injectDependenciesWithProvider:"), "v", 3, YES);

    if (eligCls)          %init(SongDNAEligibility);
    if (ctxCls  && ctxOk) %init(HomeCardGate);
    if (homeCls && homeOk) %init(HomePropGate);

    SGRequireClasses(@[
        @"_TtC36MData_SongDNAEligibilityExtensionKit18SongDNAEligibility",
        @"_TtC23SongDNA_ContextMenuImpl22ContextMenuServiceImpl",
        @"_TtC22Home_CNContextMenuImpl24CNContextMenuServiceImpl",
    ]);
}
