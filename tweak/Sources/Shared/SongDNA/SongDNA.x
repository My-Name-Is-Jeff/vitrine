// SongDNA eligibility gates for Spotify 9.2.2.
//
// Runtime and IDA confirm these concrete Spotify 9.2.2 surfaces:
//   SPTSongDNA_FeaturePropertiesImplProperties
//     native initializer sub_107D7092C writes isSongDnaEnabled from remote config.
//     Swift calls that implementation directly, bypassing the Objective-C
//     initWithConfigurationProvider: method hook, so hook the native entry.
//   SPTHome_CNContextMenuImplProperties
//     -initWithConfigurationProvider: owns isSongDnaContextMenuEnabled.
//   ContextMenuItemProviderImpl owns songDNAEnabled and
//     -registerItemsInRegistry: (void, self + registry).
//
// Swift's Objective-C runtime exposes these ivars without a useful type
// encoding. Their exact names and BOOL meaning were checked in the Spotify
// 9.2.2 IDA audit; every write below is restricted to one of those known BOOLs.

#import "Core/SGCore.h"
#import "Shared/AdBlock/AdBlock.h"
#import "Shared/SongDNA/SongDNA.h"
#import "Shared/SongDNA/SongDNACompatibility.h"
#import "Core/SGRebind.h"
#import <mach-o/dyld.h>
#import <objc/runtime.h>
#import <string.h>

static BOOL sg_writeKnownSongDNABool(id obj, const char *name) {
    if (!obj || !name) return NO;
    Ivar iv = class_getInstanceVariable(object_getClass(obj), name);
    if (!iv) {
        SGLog(@"SongDNA: confirmed BOOL ivar %s not present on %@",
              name, object_getClass(obj));
        return NO;
    }

    const char *encoding = ivar_getTypeEncoding(iv);
    if (encoding && encoding[0] && encoding[0] != 'c' && encoding[0] != 'B') {
        SGLog(@"SongDNA: ivar %s encoding '%s' is not BOOL; skipped",
              name, encoding);
        return NO;
    }

    ptrdiff_t offset = ivar_getOffset(iv);
    size_t instanceSize = class_getInstanceSize(object_getClass(obj));
    if (offset < 0 || (size_t)offset >= instanceSize) {
        SGLog(@"SongDNA: ivar %s offset %td outside %@ (%zu bytes); skipped",
              name, offset, object_getClass(obj), instanceSize);
        return NO;
    }

    uint8_t *field = (uint8_t *)((__bridge void *)obj) + offset;
    *field = 1; // Swift Bool is one byte; this ivar's encoding is empty on 9.2.2.
    return YES;
}

static BOOL sg_spotifyImageSlide(intptr_t *outSlide) {
    NSString *executable = NSBundle.mainBundle.executablePath;
    if (!executable.length || !outSlide) return NO;
    for (uint32_t i = 0; i < _dyld_image_count(); i++) {
        const char *path = _dyld_get_image_name(i);
        if (path && executable.fileSystemRepresentation &&
            strcmp(path, executable.fileSystemRepresentation) == 0) {
            *outSlide = _dyld_get_image_vmaddr_slide(i);
            return YES;
        }
    }
    return NO;
}

// Spotify 9.2.2 IDA: sub_1053E8D08 parses the eligibility protobuf, then
// allocates SongDNAEligibility and unconditionally writes result[16] = 0.
// This is the actual gate that sends every track to the unavailable sheet.
// Keep Spotify's parser and error handling; turn on only its successful result.
static void *(*sg_songDNAEligibilityParserOrig)(void *, uintptr_t);

static void *sg_songDNAEligibilityParser(void *data, uintptr_t options) {
    void *result = sg_songDNAEligibilityParserOrig
        ? sg_songDNAEligibilityParserOrig(data, options) : nil;
    if (result && sg_writeKnownSongDNABool((__bridge id)result, "isEligible"))
        SGLog(@"SongDNA: enabled parsed per-track eligibility result");
    return result;
}

static BOOL sg_installEligibilityParserHook(void) {
    NSString *version = [NSBundle.mainBundle
        objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
    if (![version isEqualToString:@"9.2.2"]) {
        SGLog(@"SongDNA: eligibility parser address is only verified for Spotify 9.2.2 (found %@)",
              version ?: @"unknown");
        return NO;
    }

    NSString *executable = NSBundle.mainBundle.executablePath;
    if (!executable.length) return NO;

    intptr_t slide = 0;
    BOOL foundImage = NO;
    for (uint32_t i = 0; i < _dyld_image_count(); i++) {
        const char *path = _dyld_get_image_name(i);
        if (path && executable.fileSystemRepresentation &&
            strcmp(path, executable.fileSystemRepresentation) == 0) {
            slide = _dyld_get_image_vmaddr_slide(i);
            foundImage = YES;
            break;
        }
    }
    if (!foundImage) {
        SGLog(@"SongDNA: Spotify image not found for eligibility parser hook");
        return NO;
    }

    // IDA image base is 0x100000000 for Spotify 9.2.2 arm64.
    uintptr_t target = (uintptr_t)0x1053E8D08 + (uintptr_t)slide;
    BOOL installed = SGHookFunctionInline((void *)target,
                                          (void *)sg_songDNAEligibilityParser,
                                          (void **)&sg_songDNAEligibilityParserOrig);
    SGLog(@"SongDNA: eligibility parser hook %@ at %p",
          installed ? @"installed" : @"unavailable", (void *)target);
    return installed;
}

// Swift's direct call enters this native initializer instead of dispatching
// through the ObjC method-list thunk. It writes isSongDnaEnabled from the
// remote flag before returning the Properties instance. Force only that
// confirmed BOOL after Spotify has completed its initializer.
static void *(*sg_songDNAPropertiesInitializerOrig)(void *, void *);

static void *sg_songDNAPropertiesInitializer(void *self, void *provider) {
    void *result = sg_songDNAPropertiesInitializerOrig
        ? sg_songDNAPropertiesInitializerOrig(self, provider) : self;
    if (result && sg_writeKnownSongDNABool(
            (__bridge id)result, "isSongDnaEnabled"))
        SGLog(@"SongDNA: enabled primary feature gate after native initializer");
    return result;
}

static BOOL sg_installSongDNAPropertiesInitializerHook(void) {
    NSString *version = [NSBundle.mainBundle
        objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
    if (![version isEqualToString:@"9.2.2"]) {
        SGLog(@"SongDNA: native Properties initializer is only verified for Spotify 9.2.2 (found %@)",
              version ?: @"unknown");
        return NO;
    }

    if (!NSClassFromString(
            @"_TtC29SongDNA_FeaturePropertiesImpl42SPTSongDNA_FeaturePropertiesImplProperties")) {
        SGLog(@"SongDNA: primary Properties class absent; native initializer hook skipped");
        return NO;
    }

    NSString *executable = NSBundle.mainBundle.executablePath;
    if (!executable.length) return NO;

    intptr_t slide = 0;
    BOOL foundImage = NO;
    for (uint32_t i = 0; i < _dyld_image_count(); i++) {
        const char *path = _dyld_get_image_name(i);
        if (path && executable.fileSystemRepresentation &&
            strcmp(path, executable.fileSystemRepresentation) == 0) {
            slide = _dyld_get_image_vmaddr_slide(i);
            foundImage = YES;
            break;
        }
    }
    if (!foundImage) {
        SGLog(@"SongDNA: Spotify image not found for primary Properties initializer hook");
        return NO;
    }

    // IDA image base is 0x100000000 for Spotify 9.2.2 arm64.
    uintptr_t target = (uintptr_t)0x107D7092C + (uintptr_t)slide;
    BOOL installed = SGHookFunctionInline((void *)target,
                                          (void *)sg_songDNAPropertiesInitializer,
                                          (void **)&sg_songDNAPropertiesInitializerOrig);
    SGLog(@"SongDNA: native Properties initializer hook %@ at %p",
          installed ? @"installed" : @"unavailable", (void *)target);
    return installed;
}

// Home allocates these properties and calls the Swift initializer directly
// from sub_104080AF8, bypassing the Objective-C init... method-list thunk.
// Hook the native 9.2.2 initializer so the value is true before the lazy
// ContextMenuPropertyManagerImpl caches its capability mask.
static void *(*sg_homePropertiesInitializerOrig)(void *, void *);

static void *sg_homePropertiesInitializer(void *self, void *provider) {
    void *result = sg_homePropertiesInitializerOrig
        ? sg_homePropertiesInitializerOrig(self, provider) : self;
    if (result && sg_writeKnownSongDNABool(
            (__bridge id)result, "isSongDnaContextMenuEnabled"))
        SGLog(@"SongDNA: enabled Home context-menu gate before capability caching");
    return result;
}

static BOOL sg_installHomePropertiesInitializerHook(void) {
    NSString *version = [NSBundle.mainBundle
        objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
    if (![version isEqualToString:@"9.2.2"]) {
        SGLog(@"SongDNA: Home initializer address is only verified for Spotify 9.2.2 (found %@)",
              version ?: @"unknown");
        return NO;
    }
    if (!NSClassFromString(
            @"_TtC22Home_CNContextMenuImpl35SPTHome_CNContextMenuImplProperties")) {
        SGLog(@"SongDNA: Home Properties class absent; native initializer hook skipped");
        return NO;
    }
    intptr_t slide = 0;
    if (!sg_spotifyImageSlide(&slide)) {
        SGLog(@"SongDNA: Spotify image not found for Home initializer hook");
        return NO;
    }
    uintptr_t target = (uintptr_t)0x1040958C8 + (uintptr_t)slide;
    BOOL installed = SGHookFunctionInline((void *)target,
                                          (void *)sg_homePropertiesInitializer,
                                          (void **)&sg_homePropertiesInitializerOrig);
    SGLog(@"SongDNA: Home native initializer hook %@ at %p",
          installed ? @"installed" : @"unavailable", (void *)target);
    return installed;
}

// Lyrics has its own remote gates. The initializer copies these two values
// into TestManagerImplementation before the fullscreen chip factory checks
// isSongDnaChipEnabled. Force only those confirmed BOOL fields.
static void *(*sg_lyricsTestManagerInitializerOrig)(void *, void *);

static void *sg_lyricsTestManagerInitializer(void *self, void *provider) {
    void *result = sg_lyricsTestManagerInitializerOrig
        ? sg_lyricsTestManagerInitializerOrig(self, provider) : self;
    if (!result) return result;
    BOOL chip = sg_writeKnownSongDNABool(
        (__bridge id)result, "isSongDnaChipEnabled");
    BOOL credits = sg_writeKnownSongDNABool(
        (__bridge id)result, "isSongDnaCreditsEnabled");
    if (chip || credits)
        SGLog(@"SongDNA: enabled Lyrics chip=%d credits=%d", chip, credits);
    return result;
}

static BOOL sg_installLyricsTestManagerInitializerHook(void) {
    NSString *version = [NSBundle.mainBundle
        objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
    if (![version isEqualToString:@"9.2.2"]) {
        SGLog(@"SongDNA: Lyrics initializer address is only verified for Spotify 9.2.2 (found %@)",
              version ?: @"unknown");
        return NO;
    }
    if (!NSClassFromString(
            @"_TtC24Lyrics_ConfigurationImpl25TestManagerImplementation")) {
        SGLog(@"SongDNA: Lyrics TestManager class absent; initializer hook skipped");
        return NO;
    }
    intptr_t slide = 0;
    if (!sg_spotifyImageSlide(&slide)) {
        SGLog(@"SongDNA: Spotify image not found for Lyrics initializer hook");
        return NO;
    }
    uintptr_t target = (uintptr_t)0x1051C7584 + (uintptr_t)slide;
    BOOL installed = SGHookFunctionInline((void *)target,
                                          (void *)sg_lyricsTestManagerInitializer,
                                          (void **)&sg_lyricsTestManagerInitializerOrig);
    SGLog(@"SongDNA: Lyrics native initializer hook %@ at %p",
          installed ? @"installed" : @"unavailable", (void *)target);
    return installed;
}

// The track context-menu provider has its own confirmed gate. Set it at the
// last point before the provider registers its items.
%group SongDNAItemProviderGate

%hook _TtC23SongDNA_ContextMenuImpl27ContextMenuItemProviderImpl

- (void)registerItemsInRegistry:(id)registry {
    if (sg_writeKnownSongDNABool(self, "songDNAEnabled"))
        SGLog(@"SongDNA: enabled track context-menu item provider");
    %orig;
}

%end

%end // SongDNAItemProviderGate

// Temporary runtime visibility for the second stage of the menu action.
// Spotify 9.2.2 can pass the eligibility parser and still resolve this action
// to UnavailablePage; record the actual result while diagnosing that route.
#if SG_DRIVER
%group SongDNAActionExecutionDiagnostics

%hook _TtC23SongDNA_ContextMenuImpl24SongDNAContextMenuAction

- (id)execute:(id)context {
    id result = %orig;
    SGLog(@"SongDNA: execute result class=%@ value=%@",
          result ? NSStringFromClass(object_getClass(result)) : @"nil",
          result ? [result description] : @"nil");
    return result;
}

%end

%end // SongDNAActionExecutionDiagnostics
#endif

// The eligibility carrier is a tiny Objective-C-visible Swift object with a
// single confirmed Bool ivar at offset 16. Swift reads this field directly,
// so an accessor hook would not affect the context-menu action. Its `init` is
// inherited; install an override on this subclass and set only this field.
%ctor {
    if (!SGHidden(SGKeyFakePremium)) return;

    Class itemProviderCls = NSClassFromString(
        @"_TtC23SongDNA_ContextMenuImpl27ContextMenuItemProviderImpl");
    BOOL itemProviderOK = itemProviderCls && SGSongDNAValidateMethod(
        itemProviderCls, NSSelectorFromString(@"registerItemsInRegistry:"),
        "v", 3, YES);

    sg_installSongDNAPropertiesInitializerHook();
    sg_installHomePropertiesInitializerHook();
    sg_installLyricsTestManagerInitializerHook();

    if (itemProviderOK) %init(SongDNAItemProviderGate);
    else SGLog(@"SongDNA: item provider registration did not validate; gate not installed");

#if SG_DRIVER
    Class actionCls = NSClassFromString(
        @"_TtC23SongDNA_ContextMenuImpl24SongDNAContextMenuAction");
    if (actionCls && SGSongDNAValidateMethod(
            actionCls, NSSelectorFromString(@"execute:"), "@", 3, YES))
        %init(SongDNAActionExecutionDiagnostics);
#endif

    sg_installEligibilityParserHook();

    SGRequireClasses(@[
        @"_TtC29SongDNA_FeaturePropertiesImpl42SPTSongDNA_FeaturePropertiesImplProperties",
        @"_TtC22Home_CNContextMenuImpl35SPTHome_CNContextMenuImplProperties",
        @"_TtC24Lyrics_ConfigurationImpl25TestManagerImplementation",
        @"_TtC23SongDNA_ContextMenuImpl27ContextMenuItemProviderImpl",
    ]);
}
