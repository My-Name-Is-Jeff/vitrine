// Shared/Navigation/StockTabs.m against string tables in the shape of Spotify's: build.sh's stand-ins, or a real
// Spotify's when it is given one.
#import <Foundation/Foundation.h>
#import "Shared/Navigation/BarTabs.h"
#import "Shared/Navigation/StockTabs.h"

void SGLog(NSString *format, ...) {
    va_list list;
    va_start(list, format);
    printf("     %s\n", [[NSString alloc] initWithFormat:format arguments:list].UTF8String);
    va_end(list);
}

static int failures;
static void expect(BOOL ok, NSString *what) {
    if (!ok) failures++;
    printf("%s %s\n", ok ? "ok  " : "FAIL", what.UTF8String);
}

int main(void) {
    @autoreleasepool {
        [NSUserDefaults.standardUserDefaults removeObjectForKey:@"spotifyglass.tabNames"];
        NSString *own = NSUUID.UUID.UUIDString;
        // A bar composed in English, Search hidden and a tab of the mod's own added, as it was stored by name.
        NSArray *layout = @[@{@"id": @"Search", @"title": @"Search", @"hidden": @YES}, @{@"id": own, @"title": @"Home", @"uri": @"spotify:x"},
                            @{@"id": @"Home", @"title": @"Home"}, @{@"id": @"No tab of Spotify's", @"title": @"?"}];
        NSArray *now = SGStockTabsByID(layout);
        expect([[now valueForKey:@"id"] isEqual:@[@"tab:search", own, @"tab:home", @"No tab of Spotify's"]], @"a stored layout is moved over to identities, in its order");
        expect([now[0][@"hidden"] boolValue] && [now[1] isEqual:layout[1]], @"what the entries say besides stays");
        expect([SGStockTabsByID(now) isEqual:now], @"and moving it over again changes nothing");
        expect([(SGStockTabsByID(@[@"Search", own])) isEqual:(@[@"tab:search", own])], @"so is a list of ids alone");
        // Spotify in German: the same tabs, and the names of now.
        expect([SGStockTabOnBar(@"Start") isEqual:@"tab:home"] && [SGStockTabOnBar(@"Suche") isEqual:@"tab:search"], @"the bar in another language has the same tabs");
        expect([SGStockTabTitle(@"tab:home") isEqual:@"Start"], @"and the settings show its names");
        expect([SGStockTabID(@"Premium") isEqual:@"tab:upsell"] && [SGStockTabID(@"Your Library") isEqual:@"tab:collection"] && [SGStockTabID(@"Create") isEqual:@"tab:create"], @"the other tabs are known too");
        // The bar's items by identity: known while they are on it, under the name they last had, and gone with it.
        NSView *row = [NSView new], *item = [NSView new];
        [row addSubview:item];
        SGBarTabPlaced(@"SomeItemView", item);   // Spotify's item before its label is in
        SGBarTabPlaced(@"tab:search", item);
        expect(SGBarTab(@"tab:search") == item && [SGBarTabID(item) isEqual:@"tab:search"], @"a tab is found by its identity once its label is in");
        [item removeFromSuperview];
        expect(!SGBarTab(@"tab:search") && !SGBarTab(own), @"a tab taken off the bar is not, nor one that never was on it");
        NSArray *pages = SGBarTabsWithPage(@[@{@"id": @"tab:home"}, @{@"id": @"tab:create"}, @{@"id": own, @"uri": @"spotify:collection:tracks"},
                                             @{@"id": @"q", @"uri": @"spotify:now-playing:queue"}]);
        expect([[pages valueForKey:@"id"] isEqual:@[@"tab:home", own]], @"Spotify can start on tabs with a page, not on Create or the queue");
        [NSUserDefaults.standardUserDefaults removeObjectForKey:@"spotifyglass.tabNames"];
        printf(failures ? "%d failed\n" : "all hold\n", failures);
        return failures != 0;
    }
}
