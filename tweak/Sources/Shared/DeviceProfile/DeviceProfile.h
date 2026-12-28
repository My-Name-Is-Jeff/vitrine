// Local display and hardware profile. Nothing in this module sends identifiers or device names off-device.
#import <UIKit/UIKit.h>

NSString *SGDeviceHardwareIdentifier(void);
NSString *SGDeviceModelName(void);
BOOL SGDeviceHasNotch(void);
CGFloat SGDeviceLayoutScale(void);
