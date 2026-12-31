#import <Foundation/Foundation.h>
#import "Settings/SGModPage.h"
// Host services are unused: only ordinary local visibility settings are exercised.
NSString *const SGMotionChangedNotification = @"harness-motion-change";
NSArray<SGModSection *> *SGKnownFlags(NSArray<SGModSection *> *sections) { return sections; }
