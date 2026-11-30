// SongDNA UI compatibility: use named configuration keys and runtime methods.
// Track eligibility is evaluated by Spotify; do not hook its private Swift
// parser or assume its calling convention or address is stable across builds.
#import "Core/SGCore.h"
#import "Shared/AdBlock/AdBlock.h"
#import "Shared/SongDNA/SongDNA.h"
#import "Shared/SongDNA/SongDNACompatibility.h"
#import <objc/runtime.h>
#import <stdlib.h>
#import <stdint.h>
#import <stddef.h>

// The four properties previously set in the native initializers. Register
// through the same provider infrastructure as the other feature flags.
// An explicit All flags override takes precedence, as with AdBlock flags.
static id songDNAFlagValue(NSString *key) {
    if ([key isEqualToString:@"ios-songdna-featureproperties.is_song_dna_enabled"] ||
        [key isEqualToString:@"ios-home-cncontextmenu.is_song_dna_context_menu_enabled"] ||
        [key isEqualToString:@"ios-lyrics-credits.songdna_chip_enabled"] ||
        [key isEqualToString:@"ios-lyrics-credits.songdna_credits_enabled"]) return @YES;
    return nil;
}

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
    *field = 1; // Swift Bool is one byte; offset is obtained from the runtime.
    return YES;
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
// Observe Spotify's unmodified result, including UnavailablePage.
#if SG_DRIVER
%group SongDNAActionExecutionDiagnostics

%hook _TtC23SongDNA_ContextMenuImpl24SongDNAContextMenuAction

- (id)execute:(id)context {
    id result = %orig;
    SGLog(@"SongDNA: execute result class=%@",
          result ? NSStringFromClass(object_getClass(result)) : @"nil");
    return result;
}

%end

%end // SongDNAActionExecutionDiagnostics
#endif

// Check the explicit object argument as well as the return type and argument
// count, so changed method signatures fail closed instead of being hooked.
static BOOL songDNAObjectMethod(Class cls, SEL selector, const char *result) {
    if (!SGSongDNAValidateMethod(cls, selector, result, 3, YES)) return NO;
    Method method = class_getInstanceMethod(cls, selector);
    char *argument = method_copyArgumentType(method, 2);
    BOOL valid = argument && argument[0] == '@' && argument[1] != '?';
    free(argument);
    if (!valid) SGLog(@"SongDNA: %@ -%@ object argument did not validate",
                      NSStringFromClass(cls), NSStringFromSelector(selector));
    return valid;
}

%ctor {
    if (!SGHidden(SGKeyFakePremium)) return;

    SGRegisterFlagForcer(NO, ^id(NSString *key) {
        return songDNAFlagValue(key);
    }, nil);
    SGLog(@"SongDNA: named UI flags registered; Spotify retains per-track eligibility");

    Class itemProviderCls = NSClassFromString(
        @"_TtC23SongDNA_ContextMenuImpl27ContextMenuItemProviderImpl");
    if (itemProviderCls && songDNAObjectMethod(itemProviderCls,
            NSSelectorFromString(@"registerItemsInRegistry:"), "v")) {
        %init(SongDNAItemProviderGate);
    } else {
        SGLog(@"SongDNA: item provider registration did not validate; gate not installed");
    }

#if SG_DRIVER
    Class actionCls = NSClassFromString(
        @"_TtC23SongDNA_ContextMenuImpl24SongDNAContextMenuAction");
    if (actionCls && songDNAObjectMethod(actionCls,
            NSSelectorFromString(@"execute:"), "@")) {
        %init(SongDNAActionExecutionDiagnostics);
    }
#endif
}
