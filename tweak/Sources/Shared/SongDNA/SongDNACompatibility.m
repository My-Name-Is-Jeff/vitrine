// Runtime compatibility probes — read-only, no state modification.
#import "SongDNACompatibility.h"
#import "Core/SGCore.h"
#import <stdlib.h>
#import <string.h>

Class SGSongDNAFindClass(NSString *mangled) {
    Class cls = NSClassFromString(mangled);
    if (!cls) SGLog(@"SongDNA: class absent: %@", mangled);
    else      SGLog(@"SongDNA: class present: %@", mangled);
    return cls;
}

BOOL SGSongDNAHasOwnMethod(Class cls, SEL sel) {
    if (!cls || !sel) return NO;
    unsigned int count = 0;
    Method *list = class_copyMethodList(cls, &count);
    BOOL found = NO;
    for (unsigned int i = 0; i < count; i++) {
        if (method_getName(list[i]) == sel) { found = YES; break; }
    }
    free(list);
    SGLog(@"SongDNA: %@ -%@ %@", NSStringFromClass(cls),
          NSStringFromSelector(sel), found ? @"own" : @"inherited or absent");
    return found;
}

BOOL SGSongDNAHasIvar(Class cls, const char *name) {
    if (!cls || !name) return NO;
    Ivar iv = class_getInstanceVariable(cls, name);
    if (!iv) {
        SGLog(@"SongDNA: ivar %s not found on %@", name, NSStringFromClass(cls));
        return NO;
    }
    SGLog(@"SongDNA: ivar %s on %@ type=%s", name, NSStringFromClass(cls),
          ivar_getTypeEncoding(iv) ?: "?");
    return YES;
}

BOOL SGSongDNAValidateMethod(
    Class cls,
    SEL sel,
    const char *returnType,
    unsigned int argumentCount,
    BOOL requireOwn
) {
    if (!cls || !sel || !returnType) return NO;

    if (requireOwn && !SGSongDNAHasOwnMethod(cls, sel)) return NO;

    Method method = class_getInstanceMethod(cls, sel);
    if (!method) return NO;

    if (method_getNumberOfArguments(method) != argumentCount) {
        SGLog(@"SongDNA: %@ -%@ argument count mismatch (expected %u, got %u)",
              NSStringFromClass(cls), NSStringFromSelector(sel),
              argumentCount, method_getNumberOfArguments(method));
        return NO;
    }

    char *actual = method_copyReturnType(method);
    BOOL valid = actual && strcmp(actual, returnType) == 0;
    free(actual);

    SGLog(@"SongDNA: %@ -%@ signature %@",
          NSStringFromClass(cls), NSStringFromSelector(sel),
          valid ? @"valid" : @"invalid");
    return valid;
}
