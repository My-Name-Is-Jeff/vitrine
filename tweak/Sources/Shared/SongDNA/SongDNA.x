// SongDNA eligibility spoof under Spoof Premium.
//
// What nm(1) and IDA V3 confirm on Spotify_9.2.2_decrypted:
//
//   _TtC36MData_SongDNAEligibilityExtensionKit18SongDNAEligibility
//     OBJC_CLASS symbol (d) — class is @objc-visible.
//     OBJC_IVAR  isEligible — 1-byte BOOL ('c'/'B') confirmed in nm.
//     ObjC 't' method entries: none. -init not in symbol table (best-effort).
//
//   _TtC29SongDNA_FeaturePropertiesImpl35SongDNAFeaturePropertiesServiceImpl
//     OBJC_CLASS symbol confirmed (IDA V3, 0x10c67a590).
//     IDA V3 strings confirm four BOOL ivars on the Properties object it owns:
//       isSongDnaEnabled          (0x10c872280) — main page gate
//       isSongDnaChipEnabled      (0x10c872220) — NPV chip
//       isSongDnaContextMenuEnabled (0x10c872240) — context menu entry
//       isSongDnaCreditsEnabled   (0x10c872260) — lyrics credits chip
//     The Properties object is _TtC29SongDNA_FeaturePropertiesImpl42SPTSongDNA_FeaturePropertiesImplProperties
//     (0x10c67a600). Its ivar on the ServiceImpl is confirmed as
//     _songDNAFeaturePropertiesService (0x10c7aa760 / 0x10c0577f0).
//     ObjC -init for ServiceImpl confirmed at IDA V3 (class present, DI pattern
//     consistent with other ServiceImpl classes in Vitrine).
//
//   _TtC23SongDNA_ContextMenuImpl22ContextMenuServiceImpl
//     t -[... _injectDependenciesWithProvider:]  0x107d701fc ← nm-confirmed
//     OBJC_IVAR _songDNAFeaturePropertiesService             ← nm-confirmed
//
//   _TtC22Home_CNContextMenuImpl35SPTHome_CNContextMenuImplProperties
//     OBJC_CLASS confirmed. OBJC_IVAR isSongDnaContextMenuEnabled confirmed.
//     ObjC -init not in symbol table (best-effort).
//
//   _TtC22Home_CNContextMenuImpl24CNContextMenuServiceImpl
//     t -[... _injectDependenciesWithProvider:] nm-confirmed.
//
// Hook strategy (four groups):
//
//   FeaturePropGate — primary gate. Hooks -init on
//     SongDNAFeaturePropertiesServiceImpl and writes all four BOOL flags on
//     the Properties object it owns. This is the earliest and most complete
//     unlock: sets the NPV chip, the main page, the context menu and lyrics
//     credits in one place. All four ivar names confirmed by IDA V3.
//
//   SongDNAEligibility — per-track eligibility object. Best-effort ivar-write
//     in -init (not nm-confirmed; logged at runtime). Needed because the
//     feature gate alone may not be sufficient if Spotify also checks the
//     per-track SongDNAEligibility model.
//
//   HomeCardGate — context-menu eligibility path. Hooks nm-confirmed
//     _injectDependenciesWithProvider: on ContextMenuServiceImpl and writes
//     isEligible on the feature-properties service or one level into its
//     object-typed ivars. Covers the same path as FeaturePropGate for the
//     context-menu component specifically.
//
//   HomePropGate — Home context-menu properties. Hooks nm-confirmed
//     _injectDependenciesWithProvider: on CNContextMenuServiceImpl, finds a
//     SPTHome_CNContextMenuImplProperties instance by isKindOfClass: and
//     writes isSongDnaContextMenuEnabled.
//
// All writes go through sg_writeBoolIvar: type encoding validated before every
// write. All groups are conditionally %init'd after class presence and (where
// applicable) signature validation.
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
// Validates type encoding ('c' or 'B') before writing. Rejects unexpected
// types and logs the mismatch. Returns YES on success.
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
// FeaturePropGate — primary gate: SongDNAFeaturePropertiesServiceImpl -init
// ---------------------------------------------------------------------------
// SongDNAFeaturePropertiesServiceImpl owns a Properties object via the
// confirmed ivar _songDNAFeaturePropertiesService. That Properties object
// carries four BOOL flags confirmed by IDA V3:
//   isSongDnaEnabled, isSongDnaChipEnabled,
//   isSongDnaContextMenuEnabled, isSongDnaCreditsEnabled.
// Writing all four after -init covers the NPV chip, the main SongDNA page,
// the context menu entry and lyrics credits in one hook.

%group FeaturePropGate

%hook _TtC29SongDNA_FeaturePropertiesImpl35SongDNAFeaturePropertiesServiceImpl

- (id)init {
    id obj = %orig;
    if (!obj) return obj;

    // Locate the Properties object through the confirmed ivar.
    Ivar svcIvar = class_getInstanceVariable(
        object_getClass(obj), "_songDNAFeaturePropertiesService");
    id props = svcIvar ? object_getIvar(obj, svcIvar) : nil;

    // If the Properties object isn't set yet (lazy init), try the object itself.
    id target = props ?: obj;

    BOOL wroteEnabled   = sg_writeBoolIvar(target, "isSongDnaEnabled");
    BOOL wroteChip      = sg_writeBoolIvar(target, "isSongDnaChipEnabled");
    BOOL wroteCtx       = sg_writeBoolIvar(target, "isSongDnaContextMenuEnabled");
    BOOL wroteCredits   = sg_writeBoolIvar(target, "isSongDnaCreditsEnabled");

    if (wroteEnabled || wroteChip || wroteCtx || wroteCredits)
        SGLog(@"SongDNA: FeaturePropGate wrote on %@: enabled=%d chip=%d ctx=%d credits=%d",
              object_getClass(target), wroteEnabled, wroteChip, wroteCtx, wroteCredits);
    else
        SGLog(@"SongDNA: FeaturePropGate: no BOOL ivars found on %@ or its _songDNAFeaturePropertiesService",
              object_getClass(obj));

    return obj;
}

%end

%end // group FeaturePropGate

// ---------------------------------------------------------------------------
// SongDNAEligibility — per-track eligibility object, best-effort -init hook
// ---------------------------------------------------------------------------
// -init not confirmed in nm for this class; fires only if Swift routes
// construction through ObjC -init. SGLog makes outcome observable.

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
// Reads confirmed ivar _songDNAFeaturePropertiesService after injection;
// writes isEligible on the service object or one level into its ivars.

%group HomeCardGate

%hook _TtC23SongDNA_ContextMenuImpl22ContextMenuServiceImpl

- (void)_injectDependenciesWithProvider:(id)provider {
    %orig;
    Ivar svcIvar = class_getInstanceVariable(
        object_getClass(self), "_songDNAFeaturePropertiesService");
    if (!svcIvar) {
        SGLog(@"SongDNA: HomeCardGate: _songDNAFeaturePropertiesService ivar not found");
        return;
    }
    id svc = object_getIvar(self, svcIvar);
    if (!svc) {
        SGLog(@"SongDNA: HomeCardGate: _songDNAFeaturePropertiesService is nil after injection");
        return;
    }
    if (sg_writeBoolIvar(svc, "isEligible")) {
        SGLog(@"SongDNA: HomeCardGate: forced isEligible YES on %@", object_getClass(svc));
        return;
    }
    // Walk one level into svc's object-typed ivars.
    unsigned int count = 0;
    Ivar *ivars = class_copyIvarList(object_getClass(svc), &count);
    for (unsigned int i = 0; i < count; i++) {
        const char *enc = ivar_getTypeEncoding(ivars[i]);
        if (!enc || enc[0] != '@') continue;
        id inner = object_getIvar(svc, ivars[i]);
        if (!inner) continue;
        if (sg_writeBoolIvar(inner, "isEligible")) {
            SGLog(@"SongDNA: HomeCardGate: forced isEligible YES on %@ via ivar %s",
                  object_getClass(inner), ivar_getName(ivars[i]));
            free(ivars);
            return;
        }
    }
    free(ivars);
    SGLog(@"SongDNA: HomeCardGate: isEligible not found under _songDNAFeaturePropertiesService (%@)",
          object_getClass(svc));
}

%end

%end // group HomeCardGate

// ---------------------------------------------------------------------------
// HomePropGate — nm-confirmed _injectDependenciesWithProvider: on
//                CNContextMenuServiceImpl
// ---------------------------------------------------------------------------
// Walks self's object-typed ivars for a SPTHome_CNContextMenuImplProperties
// instance; writes isSongDnaContextMenuEnabled.

%group HomePropGate

%hook _TtC22Home_CNContextMenuImpl24CNContextMenuServiceImpl

- (void)_injectDependenciesWithProvider:(id)provider {
    %orig;
    Class propsCls = NSClassFromString(
        @"_TtC22Home_CNContextMenuImpl35SPTHome_CNContextMenuImplProperties");
    if (!propsCls) {
        SGLog(@"SongDNA: HomePropGate: SPTHome_CNContextMenuImplProperties class not found");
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
            SGLog(@"SongDNA: HomePropGate: forced isSongDnaContextMenuEnabled YES via ivar %s",
                  ivar_getName(ivars[i]));
            free(ivars);
            return;
        }
    }
    free(ivars);
    SGLog(@"SongDNA: HomePropGate: isSongDnaContextMenuEnabled not found in CNContextMenuServiceImpl ivars");
}

%end

%end // group HomePropGate

// ---------------------------------------------------------------------------

%ctor {
    if (!SGHidden(SGKeyFakePremium)) return;

    // FeaturePropGate: class confirmed by IDA V3 (0x10c67a590).
    Class featCls = NSClassFromString(
        @"_TtC29SongDNA_FeaturePropertiesImpl35SongDNAFeaturePropertiesServiceImpl");
    // SongDNAEligibility: class confirmed by nm (OBJC_CLASS 'd').
    Class eligCls = NSClassFromString(
        @"_TtC36MData_SongDNAEligibilityExtensionKit18SongDNAEligibility");
    // HomeCardGate: nm-confirmed selector; validate before %init.
    Class ctxCls  = NSClassFromString(
        @"_TtC23SongDNA_ContextMenuImpl22ContextMenuServiceImpl");
    // HomePropGate: nm-confirmed selector; validate before %init.
    Class homeCls = NSClassFromString(
        @"_TtC22Home_CNContextMenuImpl24CNContextMenuServiceImpl");

    if (!featCls) SGLog(@"SongDNA: SongDNAFeaturePropertiesServiceImpl absent — FeaturePropGate not installed");
    if (!eligCls) SGLog(@"SongDNA: SongDNAEligibility absent — group not installed");
    if (!ctxCls)  SGLog(@"SongDNA: ContextMenuServiceImpl absent — HomeCardGate not installed");
    if (!homeCls) SGLog(@"SongDNA: CNContextMenuServiceImpl absent — HomePropGate not installed");

    // Validate nm-confirmed DI selectors before installing hooks.
    // _injectDependenciesWithProvider: returns void ('v'), argumentCount 3.
    BOOL ctxOk  = ctxCls  && SGSongDNAValidateMethod(ctxCls,
        NSSelectorFromString(@"_injectDependenciesWithProvider:"), "v", 3, YES);
    BOOL homeOk = homeCls && SGSongDNAValidateMethod(homeCls,
        NSSelectorFromString(@"_injectDependenciesWithProvider:"), "v", 3, YES);

    if (featCls)           %init(FeaturePropGate);
    if (eligCls)           %init(SongDNAEligibility);
    if (ctxCls  && ctxOk)  %init(HomeCardGate);
    if (homeCls && homeOk) %init(HomePropGate);

    SGRequireClasses(@[
        @"_TtC29SongDNA_FeaturePropertiesImpl35SongDNAFeaturePropertiesServiceImpl",
        @"_TtC36MData_SongDNAEligibilityExtensionKit18SongDNAEligibility",
        @"_TtC23SongDNA_ContextMenuImpl22ContextMenuServiceImpl",
        @"_TtC22Home_CNContextMenuImpl24CNContextMenuServiceImpl",
    ]);
}
