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
