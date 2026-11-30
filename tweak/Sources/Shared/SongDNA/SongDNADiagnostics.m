// SongDNA runtime diagnostics — SG_DRIVER builds only.
// Logs class / method / ivar presence at load time without touching Spotify state.
// In release builds this entire file compiles to nothing (SG_DRIVER defaults to 0).
#if SG_DRIVER
#import "Core/SGCore.h"
#import "Shared/SongDNA/SongDNACompatibility.h"
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <stdlib.h>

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
    // Feature properties service.
    Class featCls  = SGSongDNAFindClass(
        @"_TtC29SongDNA_FeaturePropertiesImpl35SongDNAFeaturePropertiesServiceImpl");
    // Properties object.
    Class propImplCls = SGSongDNAFindClass(
        @"_TtC29SongDNA_FeaturePropertiesImpl42SPTSongDNA_FeaturePropertiesImplProperties");
    // Per-track eligibility (nm-confirmed OBJC_CLASS 'd')
    Class eligCls  = SGSongDNAFindClass(
        @"_TtC36MData_SongDNAEligibilityExtensionKit18SongDNAEligibility");
    // Metadata plugin: enumerate only Objective-C-visible methods; absence
    // is not proof that the corresponding native Swift method is missing.
    Class pluginCls = SGSongDNAFindClass(
        @"_TtC50MData_SongDNAEligibilityExtendedMetadataPluginImpl40SongDNAEligibilityExtendedMetadataPlugin");
    if (pluginCls) {
        unsigned int count = 0;
        Method *methods = class_copyMethodList(pluginCls, &count);
        SGLog(@"SongDNA: metadata plugin own ObjC method count=%u", count);
        for (unsigned int i = 0; i < count; ++i) {
            Method method = methods[i];
            SGLog(@"SongDNA: metadata plugin -%@ encoding=%s",
                  NSStringFromSelector(method_getName(method)),
                  method_getTypeEncoding(method) ?: "?");
        }
        free(methods);
    }
    // Context menu DI target (nm-confirmed)
    Class ctxCls   = SGSongDNAFindClass(
        @"_TtC23SongDNA_ContextMenuImpl22ContextMenuServiceImpl");
    // Home context menu DI target (nm-confirmed)
    Class homeCls  = SGSongDNAFindClass(
        @"_TtC22Home_CNContextMenuImpl24CNContextMenuServiceImpl");
    // IDA V3 confirms this provider's `songDNAEnabled` ivar and registration
    // method. Probe the exact runtime surface before choosing it as a hook.
    Class itemProviderCls = SGSongDNAFindClass(
        @"_TtC23SongDNA_ContextMenuImpl27ContextMenuItemProviderImpl");
    // Home context menu properties (nm-confirmed OBJC_CLASS)
    SGSongDNAFindClass(
        @"_TtC22Home_CNContextMenuImpl35SPTHome_CNContextMenuImplProperties");

    // 2. Method declarations (own vs inherited/absent)
    if (eligCls) {
        // -init not in nm for this class; result determines whether hooking is viable.
        SGSongDNAHasOwnMethod(eligCls, @selector(init));
        SGSongDNAHasIvar(eligCls, "isEligible");
        Ivar eligibility = class_getInstanceVariable(eligCls, "isEligible");
        if (eligibility) {
            SGLog(@"SongDNA: eligibility ivar offset=%td instanceSize=%zu",
                  ivar_getOffset(eligibility), class_getInstanceSize(eligCls));
        }
        unsigned int methodCount = 0;
        Method *methods = class_copyMethodList(eligCls, &methodCount);
        for (unsigned int i = 0; i < methodCount; i++) {
            Method method = methods[i];
            SEL selector = method_getName(method);
            char *returnType = method_copyReturnType(method);
            SGLog(@"SongDNA: eligibility method -%@ args=%u return=%s",
                  NSStringFromSelector(selector),
                  method_getNumberOfArguments(method), returnType ?: "?");
            free(returnType);
        }
        free(methods);
    }
    if (ctxCls) {
        SGSongDNAHasOwnMethod(ctxCls, @selector(init));
        SGSongDNAHasOwnMethod(ctxCls,
            NSSelectorFromString(@"_injectDependenciesWithProvider:"));
        // Validate return type and argument count before hook install.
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
    if (itemProviderCls) {
        SGSongDNAHasOwnMethod(itemProviderCls,
            NSSelectorFromString(@"registerItemsInRegistry:"));
        SGSongDNAValidateMethod(itemProviderCls,
            NSSelectorFromString(@"registerItemsInRegistry:"), "v", 3, YES);
        SGSongDNAHasIvar(itemProviderCls, "songDNAEnabled");
    }

    // 3. Ivar presence and type encoding
    // FeaturePropGate: four BOOL flags confirmed by IDA V3 strings.
    if (featCls)     SGSongDNAHasIvar(featCls,    "_songDNAFeaturePropertiesService");
    if (propImplCls) {
        SGSongDNAHasIvar(propImplCls, "isSongDnaEnabled");
        SGSongDNAHasIvar(propImplCls, "isSongDnaChipEnabled");
        SGSongDNAHasIvar(propImplCls, "isSongDnaContextMenuEnabled");
        SGSongDNAHasIvar(propImplCls, "isSongDnaCreditsEnabled");
    }
    if (ctxCls)      SGSongDNAHasIvar(ctxCls,     "_songDNAFeaturePropertiesService");

    // The IDA audit identifies a lazy `properties` field on this service,
    // whereas it does not identify `_songDNAFeaturePropertiesService` here.
    if (featCls) {
        SGSongDNAHasIvar(featCls, "$__lazy_storage_$_properties");
        SGSongDNAHasIvar(featCls, "_remoteConfigurationService");
        SGSongDNAHasOwnMethod(featCls, NSSelectorFromString(@"properties"));
    }
    if (propImplCls) {
        SGSongDNAValidateMethod(propImplCls,
            NSSelectorFromString(@"initWithConfigurationProvider:"), "@", 3, YES);
        SGSongDNAHasOwnMethod(propImplCls, NSSelectorFromString(@"isSongDnaEnabled"));
        SGSongDNAHasOwnMethod(propImplCls, NSSelectorFromString(@"isSongDnaChipEnabled"));
        SGSongDNAHasOwnMethod(propImplCls, NSSelectorFromString(@"isSongDnaContextMenuEnabled"));
        SGSongDNAHasOwnMethod(propImplCls, NSSelectorFromString(@"isSongDnaCreditsEnabled"));
    }
    Class homePropsCls = NSClassFromString(
        @"_TtC22Home_CNContextMenuImpl35SPTHome_CNContextMenuImplProperties");
    if (homePropsCls) {
        SGSongDNAValidateMethod(homePropsCls,
            NSSelectorFromString(@"initWithConfigurationProvider:"), "@", 3, YES);
        SGSongDNAHasIvar(homePropsCls, "isSongDnaContextMenuEnabled");
    }

    // 4. UIKit controller visibility (call from main thread via phone commands).
    // Example: SGSongDNAInspectController(topViewController);
    (void)SGSongDNAInspectController; // suppress unused-function warning

    SGLog(@"SongDNA diag: end");
}
#endif // SG_DRIVER
