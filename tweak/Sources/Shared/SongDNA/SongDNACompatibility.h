// Runtime compatibility probes for SongDNA hooks.
// No Spotify state is modified from this file.
#import <Foundation/Foundation.h>
#import <objc/runtime.h>

// Returns YES when cls declares the selector in its own method list (not inherited).
// Logs the result. Use to confirm hook targets before %init.
BOOL SGSongDNAHasOwnMethod(Class cls, SEL sel);

// Returns YES and logs encoding when cls has an ivar of the given name.
// Does not read or write the ivar's value.
BOOL SGSongDNAHasIvar(Class cls, const char *name);

// Finds class by mangled Swift name; logs and returns Nil when absent.
Class SGSongDNAFindClass(NSString *mangled);

// Validates that cls's selector has the expected return type encoding and
// argument count. When requireOwn is YES the selector must be declared
// directly on cls (not inherited). argumentCount includes the implicit self
// and _cmd arguments (e.g. plain -init has argumentCount 2, a one-parameter
// method has 3). Logs and returns NO on any mismatch.
// Note: does not inspect individual argument types; for methods with
// parameters, verify argument types separately via method_copyArgumentType.
BOOL SGSongDNAValidateMethod(
    Class cls,
    SEL sel,
    const char *returnType,
    unsigned int argumentCount,
    BOOL requireOwn
);
