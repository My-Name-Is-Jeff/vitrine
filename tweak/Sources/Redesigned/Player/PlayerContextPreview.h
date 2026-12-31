#import <UIKit/UIKit.h>
#import "Shared/Player/SGPlayerControlsPreview.h"

// The stored redesign controls used by the representative preview, independently of any playing song.
SGPlayerPreviewState SGRPlayerControlsPreviewState(void);

@interface SGRPlayerContextPreview : UIView
- (instancetype)initWithBackground:(UIView *)background provider:(SGPlayerPreviewStateProvider)provider;
@property (nonatomic, readonly) SGPlayerControlsPreview *controls;
@property (nonatomic, readonly) NSInteger mode;   // 0 background, 1 controls
@property (nonatomic, copy) void (^backgroundShown)(void);
- (void)selectMode:(NSInteger)mode;
// Keep the selected context for unrelated changes; follow a real changed controls/background preference.
- (void)refreshAfterSettingsChangePreferBackground:(BOOL)backgroundChanged;
@end
