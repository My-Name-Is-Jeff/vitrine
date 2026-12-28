// Local display and hardware profile. Device identifiers and the user-assigned name stay on-device.
#import <UIKit/UIKit.h>

NSString *SGDeviceHardwareIdentifier(void);
NSString *SGDeviceModelName(void);
NSString *SGDeviceSummary(void);
BOOL SGDeviceHasNotch(void);
BOOL SGDeviceHasDynamicIsland(void);
CGFloat SGDeviceLayoutScale(void);
