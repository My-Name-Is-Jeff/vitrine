#import <CommonCrypto/CommonDigest.h>
#import "Core/SGCore.h"
#import "Shared/VitrineDJ/SGDJMessages.h"
#import "SGPinOrder.h"
#import "PinOrder.h"

#pragma mark - the order

// Guarded by `lock()`: Spotify asks and answers on its own queues.
static NSString *sAccount;
static NSMutableDictionary<NSString *, NSArray<NSString *> *> *sOrders;   // SGKeyPinOrder
static NSArray<NSString *> *sWhole;   // the pins of the last whole list, as they were shown
static NSHashTable *sLists;           // the lists Spotify listens to now

static id lock(void) {
    static NSObject *lock;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ lock = [NSObject new]; });
    return lock;
}

static dispatch_queue_t queue(void) {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ queue = dispatch_queue_create("vitrine.pin-order", dispatch_queue_attr_make_with_qos_class(NULL, QOS_CLASS_USER_INITIATED, 0)); });
    return queue;
}

static NSArray<NSString *> *stored(void) { return sAccount ? sOrders[sAccount] : nil; }

static void store(NSArray<NSString *> *order) {
    if (!sAccount || [order isEqualToArray:stored() ?: @[]]) return;
    sOrders[sAccount] = order;
    NSDictionary *all = [sOrders copy];
    // Not under the lock: a write calls every observer of the defaults before it returns.
    dispatch_async(queue(), ^{ SGPrefsWriteUnmemoized(^{ [NSUserDefaults.standardUserDefaults setObject:all forKey:SGKeyPinOrder]; }); });
}

// One list Spotify listens to. It lives as long as Spotify keeps the block the answers go to.
@interface SGPinnedList : NSObject
@end

@implementation SGPinnedList {
@public
    SGPinList _kind;
    NSData *_answer;             // Spotify's last, as it came
    NSArray<SGPin *> *_pins;     // as they were last shown
    BOOL (^_next)(NSData *);
}

- (BOOL)take:(NSData *)answer {
    @synchronized (self) {   // one answer at a time, whether Spotify's or a drag's
        NSData *changed = nil;
        @synchronized (lock()) {
            NSArray<SGPin *> *pins = @[];
            BOOL whole = NO;
            // Not one of an account that signed out.
            if ([sLists containsObject:self]) changed = SGPinOrderAnswer(answer, stored(), &pins, &whole);
            _answer = answer;
            _pins = pins;
            // An empty list is not taken for the last pin gone: it can be one that Spotify has yet to load.
            if (_kind == SGPinListWhole && whole && pins.count) {
                sWhole = [pins valueForKey:@"uri"];
                if (stored()) store(sWhole);
            }
        }
        return _next(changed ?: answer);
    }
}

- (void)showAgain {
    @synchronized (self) { if (_answer) [self take:_answer]; }
}
@end

static void showAll(void) {
    NSArray<SGPinnedList *> *lists;
    @synchronized (lock()) { lists = sLists.allObjects; }
    dispatch_async(queue(), ^{ for (SGPinnedList *list in lists) [list showAgain]; });
}

static void move(NSArray<NSString *> *shown, NSString *uri) {
    @synchronized (lock()) { store(SGPinOrderMoved(stored() ?: sWhole ?: @[], shown, uri)); }
    showAll();
}

%hook SPTEsperantoCosmosTransport
- (id)callStream:(NSString *)service method:(NSString *)method payload:(NSData *)payload onResponse:(BOOL (^)(NSData *))next {
    if (![method isEqualToString:@"StreamAll"] || ![service isEqualToString:@"spotify.your_library_esperanto.proto.YourLibraryService"]) return %orig;
    SGPinList kind = SGPinListOf(payload);
    if (kind == SGPinListOther) return %orig;
    SGPinnedList *list = [SGPinnedList new];
    list->_kind = kind;
    list->_next = [next copy];
    @synchronized (lock()) { [sLists addObject:list]; }
    return %orig(service, method, payload, ^BOOL(NSData *answer) {
        return [answer isKindOfClass:NSData.class] ? [list take:answer] : list->_next(answer);
    });
}
%end

#pragma mark - whose

// Kept as a part of the name's hash, never the name.
static void signedIn(NSString *name) {
    NSString *account;
    if (name.length) {
        NSData *data = [name dataUsingEncoding:NSUTF8StringEncoding];
        unsigned char digest[CC_SHA256_DIGEST_LENGTH];
        CC_SHA256(data.bytes, (CC_LONG)data.length, digest);
        NSMutableString *hash = [NSMutableString string];
        for (int i = 0; i < 8; i++) [hash appendFormat:@"%02x", digest[i]];
        account = hash;
    }
    @synchronized (lock()) {
        if (sAccount == account || [sAccount isEqualToString:account]) return;
        if (sAccount) [sLists removeAllObjects];
        sAccount = account;
        sWhole = nil;
        if (!stored()) return;
    }
    showAll();   // a list can be answered before its account is known
}

%hook SPTAuthSessionImplementation
- (void)setDelegate:(id)delegate on:(id)scheduler {
    %orig;
    signedIn([(id)self valueForKey:@"canonicalUsername"]);
}
- (void)productStateUpdated:(id)state {
    %orig;
    signedIn([(id)self valueForKey:@"canonicalUsername"]);
}
- (void)logoutWithReason:(NSInteger)reason {
    %orig;
    signedIn(nil);
}
%end

#pragma mark - the drag

static BOOL shows(UIView *view, NSString *name) {
    if (name.length && [view.accessibilityLabel hasPrefix:name]) return YES;
    for (UIView *child in view.subviews) if (shows(child, name)) return YES;
    return NO;
}

// Spotify names these itself, in its own words on screen.
static BOOL namedOnScreen(SGPin *pin) {
    if (!pin.name.length || [pin.uri isEqualToString:SGDJPlaylistURI]) return YES;
    for (NSString *kind in @[@"spotify:playlist:", @"spotify:album:", @"spotify:artist:", @"spotify:show:"]) if ([pin.uri hasPrefix:kind]) return NO;
    return YES;
}

// A row carries the pin's icon, hidden when the item is not pinned; a tile and a card carry none.
static UIView *pinIcon(UIView *cell) {
    static char kIconKey;
    return SGFindIdentifier(cell, @"Components.UI.PinIcon", &kIconKey);
}
static BOOL showsPin(UIView *cell) {
    UIView *icon = pinIcon(cell);
    return icon && SGShownUnder(icon, cell);
}

// The pins this list shows as its first items, checked against its cells: nil when what is on screen is not one of the
// lists Spotify was answered with, so an item is never taken for another.
static NSArray<SGPin *> *pinsOf(UICollectionView *view) {
    if (![view.accessibilityIdentifier isEqualToString:@"YourLibraryContent.collectionView"] || !view.numberOfSections) return nil;
    NSMutableArray<NSArray<SGPin *> *> *shown = [NSMutableArray array];
    @synchronized (lock()) { for (SGPinnedList *list in sLists) if (list->_pins.count > 1) [shown addObject:list->_pins]; }
    NSInteger items = [view numberOfItemsInSection:0];
    NSArray<SGPin *> *found = nil;
    for (NSArray<SGPin *> *pins in shown) {
        if ((NSInteger)pins.count > items || pins.count <= found.count) continue;
        BOOL seen = NO, same = YES;
        for (NSIndexPath *path in view.indexPathsForVisibleItems) {
            if (path.section || path.item >= (NSInteger)pins.count) continue;
            SGPin *pin = pins[path.item];
            UIView *cell = [view cellForItemAtIndexPath:path];
            if ((pinIcon(cell) && !showsPin(cell)) || (!shows(cell, pin.name) && !namedOnScreen(pin))) { same = NO; break; }
            if (shows(cell, pin.name) || showsPin(cell)) seen = YES;
        }
        if (seen && same) found = pins;
    }
    return found;
}

@interface SGPinDrag : NSObject
@property (nonatomic) NSArray<SGPin *> *pins;
@property (nonatomic) NSInteger from;
@end
@implementation SGPinDrag
@end

static SGPinDrag *dragIn(id<UIDropSession> session) {
    id drag = session.localDragSession.items.firstObject.localObject;
    return [drag isKindOfClass:SGPinDrag.class] ? drag : nil;
}

static void moveTo(NSArray<SGPin *> *pins, NSInteger from, NSInteger to) {
    if (from == to) return;
    NSMutableArray<NSString *> *shown = [[pins valueForKey:@"uri"] mutableCopy];
    NSString *uri = shown[from];
    [shown removeObjectAtIndex:from];
    [shown insertObject:uri atIndex:to];
    move(shown, uri);
}

// What a pin lies on while it is dragged, so that the text under it does not mix with its own.
static UIColor *plate(void) { return [UIColor colorWithRed:0x1C / 255.0 green:0x1C / 255.0 blue:0x1E / 255.0 alpha:1]; }
static UIView *rowIn(UICollectionViewCell *cell) {
    static char kRowKey;
    return SGFindRemembered(cell.contentView, &kRowKey, ^BOOL(UIView *view) { return [view.accessibilityIdentifier hasSuffix:@".Row.Library"] && ![view.accessibilityIdentifier hasPrefix:@"Artwork."]; });
}

// UIKit closes the gap it made at once, and Spotify's rows come in the new order a moment later. The list is shown as
// it stood at the drop until both are done.
static void holdStill(UICollectionView *view) {
    UIView *picture = [view snapshotViewAfterScreenUpdates:NO];
    if (!picture) return;
    UIControl *still = [[UIControl alloc] initWithFrame:view.bounds];   // a control keeps a tap from the rows moving under it
    still.accessibilityElementsHidden = YES;
    still.layer.zPosition = CGFLOAT_MAX;
    [still addSubview:picture];
    [view addSubview:still];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [UIView animateWithDuration:0.12 animations:^{ still.alpha = 0; } completion:^(BOOL done) { [still removeFromSuperview]; }];
    });
}

%hook _TtC28YourLibrary_YourLibraryXImpl28YourLibraryContentViewBinder
- (NSArray<UIDragItem *> *)collectionView:(UICollectionView *)view itemsForBeginningDragSession:(id<UIDragSession>)session atIndexPath:(NSIndexPath *)path {
    NSArray<SGPin *> *pins = path.section ? nil : pinsOf(view);
    // Spotify's own drag would move the pin on the account.
    if (path.item >= (NSInteger)pins.count) return showsPin([view cellForItemAtIndexPath:path]) ? @[] : %orig;
    SGPinDrag *drag = [SGPinDrag new];
    drag.pins = pins;
    drag.from = path.item;
    UIDragItem *item = [[UIDragItem alloc] initWithItemProvider:[NSItemProvider new]];
    item.localObject = drag;
    return @[item];
}
- (UIDragPreviewParameters *)collectionView:(UICollectionView *)view dragPreviewParametersForItemAtIndexPath:(NSIndexPath *)path {
    UICollectionViewCell *cell = [view cellForItemAtIndexPath:path];
    if (path.section || path.item >= (NSInteger)pinsOf(view).count || !cell) return %orig;
    UIDragPreviewParameters *look = [UIDragPreviewParameters new];
    look.backgroundColor = plate();
    look.visiblePath = [UIBezierPath bezierPathWithRoundedRect:rowIn(cell) ? CGRectInset(cell.bounds, 8, 2) : CGRectInset(cell.bounds, -6, -6) cornerRadius:12];
    return look;
}
- (BOOL)collectionView:(UICollectionView *)view canHandleDropSession:(id<UIDropSession>)session {
    return dragIn(session) || %orig;
}
- (UICollectionViewDropProposal *)collectionView:(UICollectionView *)view dropSessionDidUpdate:(id<UIDropSession>)session withDestinationIndexPath:(NSIndexPath *)path {
    SGPinDrag *drag = dragIn(session);
    if (!drag) return %orig;
    if (!path || path.section || path.item >= (NSInteger)drag.pins.count) return [[UICollectionViewDropProposal alloc] initWithDropOperation:UIDropOperationMove intent:UICollectionViewDropIntentUnspecified];
    return [[UICollectionViewDropProposal alloc] initWithDropOperation:UIDropOperationMove intent:UICollectionViewDropIntentInsertAtDestinationIndexPath];
}
- (void)collectionView:(UICollectionView *)view performDropWithCoordinator:(id<UICollectionViewDropCoordinator>)coordinator {
    SGPinDrag *drag = dragIn(coordinator.session);
    if (!drag) { %orig; return; }
    NSIndexPath *path = coordinator.destinationIndexPath;
    if (!path || path.section || path.item >= (NSInteger)drag.pins.count) return;
    holdStill(view);
    [coordinator dropItem:coordinator.items.firstObject.dragItem toItemAtIndexPath:path];
    moveTo(drag.pins, drag.from, path.item);
}
%end

#pragma mark - VoiceOver

// The pins the cell's list shows, and where the cell is among them. Nil for any other cell.
static NSArray<SGPin *> *pinsAround(UICollectionViewCell *cell, NSInteger *at) {
    UIView *view = cell.superview;
    while (view && ![view isKindOfClass:UICollectionView.class]) view = view.superview;
    NSIndexPath *path = [(UICollectionView *)view indexPathForCell:cell];
    NSArray<SGPin *> *pins = path && !path.section ? pinsOf((UICollectionView *)view) : nil;
    *at = path.item;
    return *at < (NSInteger)pins.count ? pins : nil;
}

// Both on every pin: a row can change places without a layout. At an end, the one past it does nothing.
static NSArray<UIAccessibilityCustomAction *> *movesOf(UICollectionViewCell *cell) {
    NSInteger at;
    if (!pinsAround(cell, &at)) return @[];
    __weak UICollectionViewCell *weakCell = cell;
    UIAccessibilityCustomAction *(^action)(NSString *, NSInteger) = ^(NSString *name, NSInteger by) {
        return [[UIAccessibilityCustomAction alloc] initWithName:name actionHandler:^BOOL(UIAccessibilityCustomAction *custom) {
            NSInteger from;
            NSArray<SGPin *> *now = pinsAround(weakCell, &from);
            if (from + by < 0 || from + by >= (NSInteger)now.count) return NO;
            moveTo(now, from, from + by);
            return YES;
        }];
    };
    return @[action(SGL(@"Move earlier"), -1), action(SGL(@"Move later"), 1)];
}

// An item is one element, a row, a tile or a card, whose actions Spotify sets as it fills it: ours are added after its
// layout. The redesign's row of covers reads its tile's (Redesigned/Library/LibraryPinnedRow.x).
static void offerMoves(UICollectionViewCell *cell) {
    static char kOursKey;
    UIView *item = SGFirstView(cell.contentView, ^BOOL(UIView *view) {
        NSString *name = view.accessibilityIdentifier;
        return view.accessibilityLabel.length && ([name hasSuffix:@".Row.Library"] || [name isEqualToString:@"Shortcut.Card.Home"] || [name isEqualToString:@"Components.UI.CardLibrary"]);
    });
    if (!item) return;
    NSArray *before = objc_getAssociatedObject(item, &kOursKey) ?: @[], *ours = movesOf(cell);
    if (!before.count && !ours.count) return;
    NSMutableArray *all = [item.accessibilityCustomActions mutableCopy] ?: [NSMutableArray array];
    [all removeObjectsInArray:before];
    [all addObjectsFromArray:ours];
    item.accessibilityCustomActions = all;
    objc_setAssociatedObject(item, &kOursKey, ours, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

%hook _TtC21YourLibrary_CommonKit47YourLibrarySwipeableCollectionViewCellContainer
// A row paints itself black over the plate.
- (void)dragStateDidChange:(UICollectionViewCellDragState)state {
    %orig;
    static char kPaintKey;
    UIView *row = rowIn((UICollectionViewCell *)self);
    UIColor *own = objc_getAssociatedObject(row, &kPaintKey);
    if (state != UICollectionViewCellDragStateNone && row && !own && showsPin(row)) {
        objc_setAssociatedObject(row, &kPaintKey, row.backgroundColor ?: UIColor.clearColor, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        row.backgroundColor = plate();
    } else if (state == UICollectionViewCellDragStateNone && own) {
        row.backgroundColor = own;
        objc_setAssociatedObject(row, &kPaintKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}
- (void)layoutSubviews {
    %orig;
    if (UIAccessibilityIsVoiceOverRunning() || UIAccessibilityIsSwitchControlRunning()) offerMoves((UICollectionViewCell *)self);
}
%end

%ctor {
    sLists = [NSHashTable weakObjectsHashTable];
    sOrders = [[NSUserDefaults.standardUserDefaults dictionaryForKey:SGKeyPinOrder] mutableCopy] ?: [NSMutableDictionary dictionary];
    %init;
    SGRequireClasses(@[@"_TtC28YourLibrary_YourLibraryXImpl28YourLibraryContentViewBinder", @"SPTAuthSessionImplementation"]);
}
