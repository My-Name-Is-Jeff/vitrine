// The redesign's accent color as a row of color circles on the Appearance page: the presets, a few more
// colors that read on black, and a rainbow circle that opens the color picker.
#import "Settings/SGModPage.h"

SGModRow *SGRAccentRow(void);

// SGModPage has no row that takes a view of its own, so this page draws SGRAccentRow's cell and leaves every other
// row to SGModPage. That row sits above any row its section may hide.
@interface SGRAccentPage : SGModPage
@end
