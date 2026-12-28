#import "DeviceProfile.h"
#import <sys/sysctl.h>
#import <stdlib.h>

static NSString *hardwareIdentifier(void) {
    size_t size = 0;
    if (sysctlbyname("hw.machine", NULL, &size, NULL, 0) != 0 || size < 2 || size > 128) return @"unknown";
    char *machine = calloc(size, sizeof(char));
    if (!machine) return @"unknown";
    int result = sysctlbyname("hw.machine", machine, &size, NULL, 0);
    NSString *identifier = result == 0 ? [NSString stringWithUTF8String:machine] : nil;
    free(machine);
    return identifier.length ? identifier : @"unknown";
}

NSString *SGDeviceHardwareIdentifier(void) {
    static NSString *identifier;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ identifier = hardwareIdentifier(); });
    return identifier;
}

NSString *SGDeviceModelName(void) {
    static NSString *name;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *machine = SGDeviceHardwareIdentifier();
        NSDictionary<NSString *, NSString *> *known = @{
            @"iPhone10,3": @"iPhone X", @"iPhone10,6": @"iPhone X",
            @"iPhone11,2": @"iPhone XS", @"iPhone11,4": @"iPhone XS Max", @"iPhone11,6": @"iPhone XS Max",
            @"iPhone11,8": @"iPhone XR",
            @"iPhone12,1": @"iPhone 11", @"iPhone12,3": @"iPhone 11 Pro", @"iPhone12,5": @"iPhone 11 Pro Max",
            @"iPhone12,8": @"iPhone SE (2nd generation)",
            @"iPhone13,1": @"iPhone 12 mini", @"iPhone13,2": @"iPhone 12", @"iPhone13,3": @"iPhone 12 Pro", @"iPhone13,4": @"iPhone 12 Pro Max",
            @"iPhone14,4": @"iPhone 13 mini", @"iPhone14,5": @"iPhone 13", @"iPhone14,2": @"iPhone 13 Pro", @"iPhone14,3": @"iPhone 13 Pro Max",
            @"iPhone14,6": @"iPhone SE (3rd generation)",
            @"iPhone14,7": @"iPhone 14", @"iPhone14,8": @"iPhone 14 Plus", @"iPhone15,2": @"iPhone 14 Pro", @"iPhone15,3": @"iPhone 14 Pro Max",
            @"iPhone15,4": @"iPhone 15", @"iPhone15,5": @"iPhone 15 Plus", @"iPhone16,1": @"iPhone 15 Pro", @"iPhone16,2": @"iPhone 15 Pro Max",
            @"iPhone17,3": @"iPhone 16", @"iPhone17,4": @"iPhone 16 Plus", @"iPhone17,1": @"iPhone 16 Pro", @"iPhone17,2": @"iPhone 16 Pro Max",
            @"iPhone17,5": @"iPhone 16e"
        };
        name = known[machine] ?: [NSString stringWithFormat:@"%@ (%@)", UIDevice.currentDevice.model ?: @"iPhone", machine];
    });
    return name;
}

BOOL SGDeviceHasNotch(void) {
    NSString *machine = SGDeviceHardwareIdentifier();
    if (![machine hasPrefix:@"iPhone"]) return NO;
    return ![@[@"iPhone12,8", @"iPhone14,6"] containsObject:machine];
}

CGFloat SGDeviceLayoutScale(void) {
    CGFloat width = MIN(UIScreen.mainScreen.bounds.size.width, UIScreen.mainScreen.bounds.size.height);
    if (width <= 0) return 1.0;
    return MIN(1.16, MAX(0.88, width / 375.0));
}
