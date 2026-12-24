// Which Spotify account is signed in, for what the mod keeps apart for each. Main thread.
#import <Foundation/Foundation.h>

// A part of the account name's hash, never the name; nil until Spotify has said it, and after a logout.
NSString *SGAccount(void);
// Posted on the main thread when another account, or none, has taken the place of one.
extern NSNotificationName const SGAccountChanged;
