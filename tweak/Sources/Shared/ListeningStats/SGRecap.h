#import <UIKit/UIKit.h>
#import "SGTimes.h"

// A local, shareable summary of the shown stats, or nil if no plays. Main thread only.
UIImage *SGRecapImage(SGStats *stats, SGTimes *times, NSString *period);
