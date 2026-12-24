// The saved composition of the bar, as NSUserDefaults property lists.
#import "Core/SGPrefs.h"
#import "Navbar.h"
#import "Shared/Navigation/StockTabs.h"

NSString *const SGNavbarID = @"id";
NSString *const SGNavbarTitle = @"title";
NSString *const SGNavbarURI = @"uri";
NSString *const SGNavbarIcon = @"icon";
NSString *const SGNavbarIconSet = @"iconSet";
NSString *const SGNavbarHidden = @"hidden";

static NSString *const kNavbarLayout = @"spotifyglass.navbar.layout";
static NSString *const kNavbarStock = @"spotifyglass.navbar.stock";
static NSString *const kNavbarSplit = @"spotifyglass.navbar.split";

// A list with anything of another kind in it, from a settings file made by hand, counts as unset.
static NSArray *listOfKind(NSString *key, Class kind) {
    NSArray *list = SGArray(key);
    for (id item in list) {
        if (![item isKindOfClass:kind]) return @[];
        if (kind != NSDictionary.class) continue;
        for (NSString *field in item) {
            Class wanted = [field isEqualToString:SGNavbarHidden] ? NSNumber.class : NSString.class;
            if (![item[field] isKindOfClass:wanted]) return @[];
        }
    }
    return list ?: @[];
}

NSArray<NSDictionary *> *SGNavbarLayout(void) {
    return listOfKind(kNavbarLayout, NSDictionary.class);
}

void SGSetNavbarLayout(NSArray<NSDictionary *> *layout) {
    [NSUserDefaults.standardUserDefaults setObject:layout ?: @[] forKey:kNavbarLayout];
    SGPrefsChanged();
}

NSArray<NSString *> *SGNavbarSplit(void) {
    return listOfKind(kNavbarSplit, NSString.class);
}

void SGSetNavbarSplit(NSArray<NSString *> *split) {
    [NSUserDefaults.standardUserDefaults setObject:split ?: @[] forKey:kNavbarSplit];
    SGPrefsChanged();
}

void SGMigrateNavbarNames(void) {
    NSArray *layout = SGStockTabsByID(SGNavbarLayout()), *split = SGStockTabsByID(SGNavbarSplit());
    if (![layout isEqualToArray:SGNavbarLayout()]) SGSetNavbarLayout(layout);
    if (![split isEqualToArray:SGNavbarSplit()]) SGSetNavbarSplit(split);
}

NSArray<NSString *> *SGNavbarStock(void) {
    return listOfKind(kNavbarStock, NSString.class);
}

void SGSetNavbarStock(NSArray<NSString *> *stock) {
    [NSUserDefaults.standardUserDefaults setObject:stock ?: @[] forKey:kNavbarStock];
    SGPrefsChanged();
}
