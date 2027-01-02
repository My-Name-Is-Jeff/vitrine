#import <UIKit/UIGestureRecognizerSubclass.h>
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Settings/SGPageStyle.h"
#import "Shared/AlbumQueue/AlbumQueue.h"
#import "Shared/Haptics/Haptics.h"
#import "Shared/Navigation/Links.h"
#import "Shared/Player/Autoplay.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/Player/PlayerVoice.h"
#import "Shared/Player/SGLastTrack.h"
#import "Shared/Player/SGQueueEdit.h"
#import "Shared/SpotifyMetadata/SGShowCover.h"
#import "Shared/SpotifyMetadata/SGSongCovers.h"
#import "Shared/SpotifyMetadata/SpotifyMetadata.h"
#import "Shared/VitrineDJ/SGDJMessages.h"
#import "Player.h"
#import "PlayerQueue.h"

static const CGFloat kCover = SGSongCoverSide, kRowPadding = 4, kFade = 16;
static const CGFloat kQueueSnapThreshold = 200, kQueuePosEps = 0.5, kQueueVelEps = 1e-3, kHistoryFeather = 8;
static NSString *const kHistoryRowClipMaskName = @"sgr_historyRowClipMask";
static const NSUInteger kAskedAtOnce = 50;

typedef struct {
    CGFloat boundaryY, viewportH, historyAnchor, snapThreshold;
} SGRQueueHistoryMetrics;

static inline BOOL SGRQueuePosEqual(CGFloat a, CGFloat b) { return fabs(a - b) <= kQueuePosEps; }
static inline BOOL SGRQueuePosGreaterOrEqual(CGFloat a, CGFloat b) { return a >= b - kQueuePosEps; }
static inline BOOL SGRQueuePosLessOrEqual(CGFloat a, CGFloat b) { return a <= b + kQueuePosEps; }

static inline SGRQueueHistoryMetrics SGRMakeHistoryMetrics(CGFloat boundaryY, CGFloat viewportH) {
    CGFloat anchor = MAX(0.0, boundaryY - MIN(viewportH, boundaryY));
    CGFloat threshold = (boundaryY - anchor > 0.0) ? MIN(kQueueSnapThreshold, (boundaryY - anchor) * 0.5) : kQueueSnapThreshold;
    return (SGRQueueHistoryMetrics){boundaryY, viewportH, anchor, threshold};
}

@interface SPTPlayerQueueImplementation : NSObject <NSCopying>
@property (nonatomic, readonly) SPTPlayerTrack *track;
@property (nonatomic, copy) NSArray<SPTPlayerTrack *> *prevTracks, *nextTracks;
@end
@interface SPTPlayerTrack (SGRQueue)
+ (instancetype)trackWithURI:(NSURL *)uri andUID:(NSString *)uid;
@end
@interface SPTask : NSObject
- (id)addCallback:(void (^)(id value))callback;
- (id)addErrorCallback:(void (^)(NSError *error))callback;
@end
@protocol SGRQueuePlayer <SPTPlayer>
- (void)getQueueWithCallback:(void (^)(SPTPlayerQueueImplementation *queue))callback;
- (SPTask *)setQueue:(SPTPlayerQueueImplementation *)queue;
- (SPTask *)addToQueue:(SPTPlayerTrack *)track;
- (void)addPlayerQueueObserver:(id)observer;
- (void)removePlayerQueueObserver:(id)observer;
- (id)skipToPreviousTrackWithOptions:(id)options track:(SPTPlayerTrack *)track;
@end

NSString *SGRPlayerQueueTaken(void) {
    SPTPlayerState *state = SGPlayerState();
    NSString *context = SGURIString(state.contextURI), *jam = state.options.modes[@"jam"];
    if (SGPlayerVoice() || [context hasPrefix:@"spotify:internal:"] || [context isEqualToString:SGDJPlaylistURI]) return @"the DJ plays";
    // Spotify's DJ under another address, as DJQueueState.inc's isDJSession tells it.
    if ([context hasPrefix:@"spotify:playlist:"] && state.track.metadata[@"segment"]) return @"the DJ plays";
    return jam && ![jam isEqualToString:@"off"] ? @"in a Jam" : nil;
}

BOOL SGRPlayerQueueFits(void) {
    if (!SGEnabled(SGRKeyPlayerQueue) || !SGPlayerState().track || SGRPlayerQueueTaken()) return NO;
    static BOOL has;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        Class queue = NSClassFromString(@"SPTPlayerQueueImplementation"), task = NSClassFromString(@"SPTask");
        id player = SGPlayer();
        has = [queue instancesRespondToSelector:@selector(copyWithZone:)] && [queue instancesRespondToSelector:@selector(prevTracks)]
           && [queue instancesRespondToSelector:@selector(setNextTracks:)] && [task instancesRespondToSelector:@selector(addCallback:)]
           && [task instancesRespondToSelector:@selector(addErrorCallback:)]
           && [NSClassFromString(@"SPTPlayerTrack") respondsToSelector:@selector(trackWithURI:andUID:)];
        for (NSString *selector in @[@"getQueueWithCallback:", @"setQueue:", @"addToQueue:", @"addPlayerQueueObserver:", @"removePlayerQueueObserver:",
                                     @"skipToNextTrackWithOptions:track:", @"skipToPreviousTrackWithOptions:track:"])
            has = has && [player respondsToSelector:NSSelectorFromString(selector)];
        if (!has) SGLog(@"redesign queue: this Spotify lacks what the list needs, its own page opens");
    });
    return has;
}

#pragma mark - what Spotify's queue leaves out

// Songs far down the queue come as an address alone.
@interface SGRQueueSong : NSObject
@property (nonatomic, copy) NSString *title, *artist;             // the artist of an episode is its show
@property (nonatomic, copy) NSString *albumURI, *artistURI, *showURI;
@property (nonatomic) NSURL *cover;
@end
@implementation SGRQueueSong
@end

// spotify.metadata.Track, .Artist and .Album.
enum { kTrackName = 2, kTrackAlbum = 3, kTrackArtist = 4, kID = 1, kArtistName = 2 };

static SGRQueueSong *songIn(NSArray<SGPBField *> *track) {
    SGRQueueSong *song = [SGRQueueSong new];
    song.title = SGPBText(SGPBFirst(track, kTrackName));
    NSMutableArray<NSString *> *artists = [NSMutableArray array];
    for (SGPBField *field in track) {
        NSString *name = field.number == kTrackArtist ? SGPBText(SGPBFirst(SGPBParse(field.payload), kArtistName)) : nil;
        if (name.length) [artists addObject:name];
    }
    song.artist = [artists componentsJoinedByString:@", "];
    song.artistURI = SGMetadataURI(@"artist", SGPBFirst(SGPBParse(SGPBFirst(track, kTrackArtist).payload), kID).payload);
    song.albumURI = SGMetadataURI(@"album", SGPBFirst(SGPBParse(SGPBFirst(track, kTrackAlbum).payload), kID).payload);
    NSString *cover = SGTrackCoverIn(track);
    if (cover) song.cover = SGSongCoverURL(cover);
    return song;
}

// spotify.metadata.Episode and .Show.
enum { kEpisodeName = 2, kEpisodeShow = 71, kShowName = 2 };

static SGRQueueSong *episodeIn(NSArray<SGPBField *> *episode) {
    SGRQueueSong *song = [SGRQueueSong new];
    NSArray<SGPBField *> *show = SGPBParse(SGPBFirst(episode, kEpisodeShow).payload);
    song.title = SGPBText(SGPBFirst(episode, kEpisodeName));
    song.artist = SGPBText(SGPBFirst(show, kShowName));
    song.showURI = SGMetadataURI(@"show", SGPBFirst(show, kID).payload);
    NSString *cover = SGEpisodeCoverIn(episode);
    if (cover) song.cover = SGSongCoverURL(cover);
    return song;
}

static BOOL isEpisode(NSString *address) {
    return [address hasPrefix:@"spotify:episode:"];
}

// An episode has its show where a song has its album.
static NSString *showOf(SPTPlayerTrack *episode) {
    NSString *show = SGURIString(episode.metadata[@"album_uri"]);
    return [show hasPrefix:@"spotify:show:"] ? show : nil;
}

#pragma mark - the list

// What played has no part of its own: it is not in Spotify's list of what comes.
static const NSInteger kPlayed = -1;

static void clearHistoryClip(UICollectionViewCell *cell) {
    cell.contentView.alpha = 1.0;
    if ([cell.contentView.layer.mask.name isEqualToString:kHistoryRowClipMaskName]) cell.contentView.layer.mask = nil;
}

@interface SGRQueueCell : UICollectionViewListCell
@property (nonatomic, copy) NSString *identifier;
// Made when VoiceOver asks: what a row offers changes with its place, and a move fills no row anew.
@property (nonatomic, copy) NSArray<UIAccessibilityCustomAction *> *(^actions)(void);
@end
@implementation SGRQueueCell
- (void)prepareForReuse {
    [super prepareForReuse];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    clearHistoryClip(self);
    [CATransaction commit];
}
- (NSArray<UIAccessibilityCustomAction *> *)accessibilityCustomActions { return self.actions(); }
@end

// The player's own pan, which pulls it down, takes a sideways drag as well, before a row's swipe can. A swipe also waits for
// it, so making it wait stops both: it is off while a finger is on the list, as it is for the volume (PlayerVolume.m).
@interface SGRQueueHold : UIGestureRecognizer
@end
@implementation SGRQueueHold {
    NSMutableArray<UIGestureRecognizer *> *_off;
    NSUInteger _fingers;
}
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    _fingers += touches.count;
    if (_off) return;
    _off = [NSMutableArray array];
    for (UIView *view = self.view.superview; view; view = view.superview)
        for (UIGestureRecognizer *recognizer in view.gestureRecognizers) {
            if (!recognizer.enabled || ![recognizer isKindOfClass:UIPanGestureRecognizer.class]) continue;
            recognizer.enabled = NO;
            [_off addObject:recognizer];
        }
}
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    _fingers -= MIN(_fingers, touches.count);
    if (!_fingers) self.state = UIGestureRecognizerStateFailed;
}
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { self.state = UIGestureRecognizerStateFailed; }
// Another recognizer, a scroll or a swipe, does not stop this one.
- (BOOL)canBePreventedByGestureRecognizer:(UIGestureRecognizer *)other { return NO; }
- (void)reset {
    [super reset];
    _fingers = 0;
    for (UIGestureRecognizer *recognizer in _off) recognizer.enabled = YES;
    _off = nil;
}
- (void)dealloc {
    for (UIGestureRecognizer *recognizer in _off) recognizer.enabled = YES;
}
@end

@interface UICollectionView (SGRQueue)
- (id)_contextMenuInteraction:(UIContextMenuInteraction *)interaction styleForMenuWithConfiguration:(UIContextMenuConfiguration *)configuration;
@end
@interface SGRQueueList : UICollectionView
@end
@implementation SGRQueueList
- (id)_contextMenuInteraction:(UIContextMenuInteraction *)interaction styleForMenuWithConfiguration:(UIContextMenuConfiguration *)configuration {
    id style = [UICollectionView instancesRespondToSelector:_cmd] ? [super _contextMenuInteraction:interaction styleForMenuWithConfiguration:configuration] : nil;
    return SGRMenuStyle(style, self);
}
@end

// The switch at the end of the Autoplay heading. The whole of this is the switch to a finger.
@interface SGRQueueSwitch : UIView
@property (nonatomic, readonly) UISwitch *control;
@end
@implementation SGRQueueSwitch
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _control = [UISwitch new];
    _control.onTintColor = SGRPlayerLitColor();
    _control.accessibilityLabel = SGL(@"Autoplay");
    [self addSubview:_control];
    return self;
}
- (CGSize)sizeThatFits:(CGSize)size { return CGSizeMake(_control.bounds.size.width, 44); }
// On the title's line, whose margins are 12 and 6.
- (void)layoutSubviews {
    [super layoutSubviews];
    _control.center = CGPointMake(CGRectGetMidX(self.bounds), CGRectGetMidY(self.bounds) + 3);
}
// A touch beside the switch is given to the part of it that takes touches, which is not the UISwitch itself.
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    return [self pointInside:point withEvent:event] ? [_control hitTest:CGPointMake(CGRectGetMidX(_control.bounds), CGRectGetMidY(_control.bounds)) withEvent:event] : nil;
}
@end

@interface SGRQueueView () <SGQueueEditPlayer, SGPlayerStateObserver, SGAutoplayObserver, UICollectionViewDelegate>
@end

@implementation SGRQueueView {
    UICollectionView *_list;
    CAGradientLayer *_fade;
    UILabel *_empty;
    UICollectionViewDiffableDataSource<NSNumber *, NSString *> *_source;
    SGQueueEditor *_editor;
    NSArray<SPTPlayerTrack *> *_played;                       // the last one last
    NSDictionary<NSString *, SPTPlayerTrack *> *_tracks;      // by the list's identifier: the editor's key, or "<" and a place
    NSMutableDictionary<NSString *, SGRQueueSong *> *_songs;  // by address, those Spotify's queue left out
    NSMutableSet<NSString *> *_asked;
    __weak id<SGRQueuePlayer> _observed;
    SGRQueueView *_held;                                      // itself, off screen, until the edits on their way are written
    BOOL _asking, _scrolled;
    BOOL _placing;                                            // the list moves by this view's hand
    SGAutoplay _autoplay;                                     // Spotify's setting as it is shown, unavailable for an episode
    BOOL _autoplayWasOff;                                     // since the list opened: its heading stays under the finger
    __weak UISwitch *_switch;
    CGFloat _height;                                          // of all rows, as it was measured last
    CGFloat _next;                                            // where what comes begins, down the list
    UICollectionViewListCell *_historyHeader;
    CGPoint _initialDraggingOffset;
    BOOL _shouldPlayHapticFeedback;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _songs = [NSMutableDictionary dictionary];
    _asked = [NSMutableSet set];
    _played = @[];
    __weak SGRQueueView *weakSelf = self;
    _editor = [[SGQueueEditor alloc] initWithPlayer:self changed:^{ [weakSelf changed]; }];

    UICollectionViewCompositionalLayout *layout = [[UICollectionViewCompositionalLayout alloc]
        initWithSectionProvider:^(NSInteger index, id<NSCollectionLayoutEnvironment> environment) { return [weakSelf section:index in:environment]; }];
    _list = [[SGRQueueList alloc] initWithFrame:self.bounds collectionViewLayout:layout];
    _list.backgroundColor = UIColor.clearColor;
    _list.showsVerticalScrollIndicator = NO;
    _list.alwaysBounceVertical = YES;
    _list.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    _list.prefetchingEnabled = NO;   // a row made ahead is not among the visible ones that a late cover or name is put in
    _list.delegate = self;
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;   // its menu's too, on a phone in light mode
    self.clipsToBounds = YES;
    SGRHideTopEdge(_list);
    [_list addGestureRecognizer:[SGRQueueHold new]];
    [self addSubview:_list];
    _historyHeader = [UICollectionViewListCell new];
    _historyHeader.hidden = YES;
    _historyHeader.accessibilityElementsHidden = YES;
    _historyHeader.layer.zPosition = 20;
    [_list addSubview:_historyHeader];
    // Songs go out of sight under the title and over the progress bar without a line. On this view, not on the list, whose
    // layer moves as it scrolls.
    _fade = [CAGradientLayer layer];
    _fade.colors = @[(id)UIColor.clearColor.CGColor, (id)UIColor.blackColor.CGColor, (id)UIColor.blackColor.CGColor, (id)UIColor.clearColor.CGColor];
    self.layer.mask = _fade;

    _empty = [UILabel new];
    _empty.text = SGL(@"Nothing plays after this");
    _empty.textColor = SGRSecondary();
    _empty.textAlignment = NSTextAlignmentCenter;
    _empty.numberOfLines = 0;
    _empty.hidden = YES;
    [self addSubview:_empty];
    [self configurePlayedHeader:_historyHeader];
    [self makeSource];
    return self;
}

- (void)makeSource {
    __weak SGRQueueView *weakSelf = self;
    UICollectionViewCellRegistration *rows = [UICollectionViewCellRegistration registrationWithCellClass:SGRQueueCell.class
        configurationHandler:^(SGRQueueCell *cell, NSIndexPath *path, NSString *identifier) { [weakSelf fill:cell with:identifier]; }];
    UICollectionViewSupplementaryRegistration *headers = [UICollectionViewSupplementaryRegistration
        registrationWithSupplementaryClass:UICollectionViewListCell.class elementKind:UICollectionElementKindSectionHeader
        configurationHandler:^(UICollectionViewListCell *header, NSString *kind, NSIndexPath *path) { [weakSelf fillHeader:header at:path.section]; }];
    _source = [[UICollectionViewDiffableDataSource alloc] initWithCollectionView:_list cellProvider:^(UICollectionView *list, NSIndexPath *path, id identifier) {
        return [list dequeueConfiguredReusableCellWithRegistration:rows forIndexPath:path item:identifier];
    }];
    _source.supplementaryViewProvider = ^(UICollectionView *list, NSString *kind, NSIndexPath *path) {
        return [list dequeueConfiguredReusableSupplementaryViewWithRegistration:headers forIndexPath:path];
    };
    _source.reorderingHandlers.canReorderItemHandler = ^BOOL(NSString *identifier) { return ![identifier hasPrefix:@"<"]; };
    _source.reorderingHandlers.didReorderHandler = ^(NSDiffableDataSourceTransaction *transaction) { [weakSelf dropped:transaction]; };
}

- (NSInteger)partAt:(NSInteger)section {
    return [_source sectionIdentifierForIndex:section].integerValue;
}

- (NSCollectionLayoutSection *)section:(NSInteger)index in:(id<NSCollectionLayoutEnvironment>)environment {
    UICollectionLayoutListConfiguration *list = [[UICollectionLayoutListConfiguration alloc] initWithAppearance:UICollectionLayoutListAppearancePlain];
    list.backgroundColor = UIColor.clearColor;
    list.showsSeparators = NO;
    list.headerMode = UICollectionLayoutListHeaderModeSupplementary;
    list.headerTopPadding = 0;
    if ([self partAt:index] != kPlayed) {
        __weak SGRQueueView *weakSelf = self;
        list.trailingSwipeActionsConfigurationProvider = ^UISwipeActionsConfiguration *(NSIndexPath *path) { return [weakSelf swipeAt:path]; };
    }
    NSCollectionLayoutSection *section = [NSCollectionLayoutSection sectionWithListConfiguration:list layoutEnvironment:environment];
    // They have no ground of their own, so rows would show through one that stayed.
    for (NSCollectionLayoutBoundarySupplementaryItem *header in section.boundarySupplementaryItems) header.pinToVisibleBounds = NO;
    section.contentInsets = NSDirectionalEdgeInsetsMake(0, 0, 12, 0);
    return section;
}

#pragma mark rows

- (NSURL *)coverOf:(SPTPlayerTrack *)track {
    return SGTrackPicture(track.metadata, YES) ?: _songs[SGURIString(track.URI) ?: @""].cover;
}

- (void)fill:(SGRQueueCell *)cell with:(NSString *)identifier {
    cell.identifier = identifier;
    SPTPlayerTrack *track = _tracks[identifier];
    SGRQueueSong *song = _songs[SGURIString(track.URI) ?: @""];
    NSString *by = track.artistName.length ? track.artistName : isEpisode(SGURIString(track.URI)) ? track.metadata[@"album_title"] : nil;
    BOOL played = [identifier hasPrefix:@"<"];
    BOOL large = UIContentSizeCategoryIsAccessibilityCategory(self.traitCollection.preferredContentSizeCategory);
    UIListContentConfiguration *content = UIListContentConfiguration.subtitleCellConfiguration;
    content.text = track.trackTitle.length ? track.trackTitle : song.title ?: @" ";   // a row keeps its height until the name is there
    content.secondaryText = by.length ? by : song.artist ?: @" ";
    content.textProperties.font = SGRFont(UIFontTextStyleBody, UIFontWeightRegular, UIContentSizeCategoryAccessibilityExtraLarge);
    content.textProperties.color = played ? SGRSecondary() : SGRPrimary();
    content.textProperties.numberOfLines = large ? 3 : 1;
    content.secondaryTextProperties.font = SGRFont(UIFontTextStyleSubheadline, UIFontWeightRegular, UIContentSizeCategoryAccessibilityExtraLarge);
    content.secondaryTextProperties.color = SGRSecondary();
    content.secondaryTextProperties.numberOfLines = large ? 2 : 1;
    content.textToSecondaryTextVerticalPadding = 1;
    content.imageToTextPadding = 12;
    content.imageProperties.maximumSize = content.imageProperties.reservedLayoutSize = CGSizeMake(kCover, kCover);
    content.imageProperties.cornerRadius = SGRRadiusThumb;
    content.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(kRowPadding, _margin, kRowPadding, 8);
    // Text that large has the row to itself.
    content.image = large ? nil : SGNoSongCover();
    NSURL *address = large ? nil : [self coverOf:track];
    __block BOOL now = YES;
    __weak SGRQueueView *weakSelf = self;
    if (address) SGSongCover(address, ^(UIImage *cover) {
        if (now) content.image = cover;
        else [weakSelf again:address];
    });
    now = NO;
    cell.contentConfiguration = content;
    cell.configurationUpdateHandler = ^(UICollectionViewCell *shown, UICellConfigurationState *state) {
        UIBackgroundConfiguration *ground = UIBackgroundConfiguration.clearConfiguration;
        if (state.isHighlighted || state.cellDragState != UICellConfigurationDragStateNone || state.isSwiped) ground.backgroundColor = [UIColor colorWithWhite:1 alpha:0.1];
        shown.backgroundConfiguration = ground;
    };
    cell.accessibilityTraits |= UIAccessibilityTraitButton;
    cell.actions = ^{ return [weakSelf spokenFor:identifier] ?: @[]; };
    if (played) {
        cell.accessories = @[];
        return;
    }
    UICellAccessoryReorder *handle = [UICellAccessoryReorder new];
    handle.displayedState = UICellAccessoryDisplayedAlways;
    handle.showsVerticalSeparator = NO;
    handle.tintColor = SGRTertiary();
    cell.accessories = @[handle];
}

// The menu's actions, and the handle's two.
- (NSArray<UIAccessibilityCustomAction *> *)spokenFor:(NSString *)identifier {
    __weak SGRQueueView *weakSelf = self;
    NSMutableArray<UIAccessibilityCustomAction *> *spoken = [NSMutableArray array];
    NSString *(^now)(void) = [self keyLater:identifier];
    if (![identifier hasPrefix:@"<"]) [spoken addObjectsFromArray:@[
        [[UIAccessibilityCustomAction alloc] initWithName:SGL(@"Move up") actionHandler:^BOOL(UIAccessibilityCustomAction *action) { return [weakSelf step:now() by:-1]; }],
        [[UIAccessibilityCustomAction alloc] initWithName:SGL(@"Move down") actionHandler:^BOOL(UIAccessibilityCustomAction *action) { return [weakSelf step:now() by:1]; }],
    ]];
    for (NSArray<UIAction *> *group in [self menuFor:identifier]) for (UIAction *item in group)
        [spoken addObject:[[UIAccessibilityCustomAction alloc] initWithName:item.title image:item.image actionHandler:^BOOL(UIAccessibilityCustomAction *action) {
            [item performWithSender:nil target:nil];
            return YES;
        }]];
    return spoken;
}

// Fills the rows on screen that show the picture at `cover`, or all of them once songs are named. Not through the source,
// where a new snapshot would drop a row that is under the finger.
- (void)again:(NSURL *)cover {
    for (SGRQueueCell *cell in _list.visibleCells) {
        SPTPlayerTrack *track = _tracks[cell.identifier ?: @""];
        if (track && (!cover || [[self coverOf:track] isEqual:cover])) [self fill:cell with:cell.identifier];
    }
}

- (NSString *)titleOf:(NSInteger)part {
    if (part == kPlayed) return SGL(@"Recently played");
    if (part == SGQueuePartQueued) return SGL(@"Queued");
    return part == SGQueuePartAutoplay ? SGL(@"Autoplay") : SGL(@"Continue playing");
}

- (void)configurePlayedHeader:(UICollectionViewListCell *)header {
    BOOL large = UIContentSizeCategoryIsAccessibilityCategory(self.traitCollection.preferredContentSizeCategory);
    UIListContentConfiguration *content = UIListContentConfiguration.plainHeaderConfiguration;
    content.text = SGL(@"Recently played");
    content.textProperties.font = SGRFont(UIFontTextStyleTitle3, UIFontWeightSemibold, UIContentSizeCategoryAccessibilityLarge);
    content.textProperties.color = SGRPrimary();
    content.textProperties.numberOfLines = large ? 2 : 1;
    content.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(12, _margin, 6, _margin);
    header.contentConfiguration = content;
    header.backgroundConfiguration = UIBackgroundConfiguration.clearConfiguration;
    header.accessibilityTraits = UIAccessibilityTraitHeader;
}

- (void)fillHeader:(UICollectionViewListCell *)header at:(NSInteger)section {
    NSInteger part = [self partAt:section];
    if (part == kPlayed) {
        [self configurePlayedHeader:header];
        header.accessories = @[];
        // The popped-down _historyHeader stands in for this section so rows feather cleanly behind it.
        header.alpha = 0.0;
        header.accessibilityElementsHidden = YES;
        header.userInteractionEnabled = NO;
        return;
    }
    header.alpha = 1.0;
    header.accessibilityElementsHidden = NO;
    header.userInteractionEnabled = YES;
    BOOL large = UIContentSizeCategoryIsAccessibilityCategory(self.traitCollection.preferredContentSizeCategory);
    UIListContentConfiguration *content = UIListContentConfiguration.plainHeaderConfiguration;
    content.text = [self titleOf:part];
    content.textProperties.font = SGRFont(UIFontTextStyleTitle3, UIFontWeightSemibold, UIContentSizeCategoryAccessibilityLarge);
    content.textProperties.color = SGRPrimary();
    content.textProperties.numberOfLines = large ? 2 : 1;
    id name = part == SGQueuePartComing ? SGPlayerState().contextMetadata[@"context_description"] : nil;
    if ([name isKindOfClass:NSString.class] && [name length]) content.secondaryText = [NSString stringWithFormat:SGL(@"From %@"), name];
    content.secondaryTextProperties.font = SGRFont(UIFontTextStyleSubheadline, UIFontWeightRegular, UIContentSizeCategoryAccessibilityLarge);
    content.secondaryTextProperties.color = SGRSecondary();
    content.secondaryTextProperties.numberOfLines = large ? 2 : 1;
    content.textToSecondaryTextVerticalPadding = 1;
    content.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(12, _margin, 6, _margin);
    header.contentConfiguration = content;
    header.backgroundConfiguration = UIBackgroundConfiguration.clearConfiguration;
    header.accessibilityTraits = UIAccessibilityTraitHeader;
    __weak SGRQueueView *weakSelf = self;
    if (part == SGQueuePartAutoplay && _autoplay != SGAutoplayUnavailable) {
        SGRQueueSwitch *end = [SGRQueueSwitch new];
        end.control.on = _autoplay == SGAutoplayOn;
        [end.control addAction:[UIAction actionWithHandler:^(UIAction *action) { [weakSelf setAutoplay:((UISwitch *)action.sender).on]; }]
              forControlEvents:UIControlEventValueChanged];
        [end sizeToFit];
        _switch = end.control;
        UICellAccessoryCustomView *trailing = [[UICellAccessoryCustomView alloc] initWithCustomView:end placement:UICellAccessoryPlacementTrailing];
        trailing.maintainsFixedSize = YES;
        trailing.reservedLayoutWidth = end.bounds.size.width;   // without it UIKit centers the switch where a glyph would stand
        header.accessories = @[trailing];
        return;
    }
    if (part != SGQueuePartQueued) { header.accessories = @[]; return; }
    UIButtonConfiguration *look = UIButtonConfiguration.plainButtonConfiguration;
    look.attributedTitle = [[NSAttributedString alloc] initWithString:SGL(@"Clear queue") attributes:@{
        NSFontAttributeName: SGRFont(UIFontTextStyleSubheadline, UIFontWeightRegular, UIContentSizeCategoryAccessibilityLarge)}];
    look.baseForegroundColor = SGRSecondary();
    look.contentInsets = NSDirectionalEdgeInsetsMake(15, 12, 9, 0);   // on the title's line, whose margins are 12 and 6
    UIButton *clear = [UIButton buttonWithConfiguration:look primaryAction:[UIAction actionWithHandler:^(UIAction *action) { [weakSelf clear]; }]];
    UICellAccessoryCustomView *trailing = [[UICellAccessoryCustomView alloc] initWithCustomView:clear placement:UICellAccessoryPlacementTrailing];
    header.accessories = @[trailing];
}

// The header that names the album or playlist, which can change while its section stays.
- (void)nameContext { [self fillHeaderOf:SGQueuePartComing]; }

- (void)fillHeaderOf:(NSInteger)part {
    for (NSIndexPath *path in [_list indexPathsForVisibleSupplementaryElementsOfKind:UICollectionElementKindSectionHeader]) {
        if ([self partAt:path.section] != part) continue;
        [self fillHeader:(UICollectionViewListCell *)[_list supplementaryViewForElementKind:UICollectionElementKindSectionHeader atIndexPath:path] at:path.section];
    }
}

- (void)playerStateDidChange:(SPTPlayerState *)state {
    if (!self.window) return;
    [self nameContext];
    [self followAutoplay];
}

#pragma mark Autoplay

// Spotify's own page, another device or the switch changed it, or the account's other values did.
- (void)productState:(id)state stateDidChange:(id)change {
    [self followAutoplay];
}

// It is a setting for music.
- (SGAutoplay)autoplayHere {
    return isEpisode(SGURIString(SGPlayerState().track.URI)) ? SGAutoplayUnavailable : SGAutoplayNow();
}

- (void)followAutoplay {
    // Before Spotify's queue has been read there is nothing to show.
    if (self.window && _tracks && [self autoplayHere] != _autoplay) [self show];
}

- (void)showAutoplayAfter:(SGAutoplay)shown {
    if (_autoplay == shown) return;
    SGLog(@"redesign queue: autoplay is %@", _autoplay == SGAutoplayOn ? @"on" : _autoplay == SGAutoplayOff ? @"off" : @"not the listener's to change here");
    // The one switch moves; a header made anew would cut that short, and lose VoiceOver's place.
    if (_autoplay == SGAutoplayUnavailable || shown == SGAutoplayUnavailable) [self fillHeaderOf:SGQueuePartAutoplay];
    else [_switch setOn:_autoplay == SGAutoplayOn animated:YES];
}

- (void)setAutoplay:(BOOL)on {
    __weak SGRQueueView *weakSelf = self;
    SGSetAutoplay(on, ^(SGAutoplayChange change) {
        if (change == SGAutoplaySaved) return;
        SGRQueueView *view = weakSelf;
        if (view) [view->_switch setOn:SGAutoplayNow() == SGAutoplayOn animated:YES];
        BOOL refused = change == SGAutoplayRefused;
        [SGAlbumQueueNotice showIn:nil title:refused ? SGL(@"Could not change Autoplay") : SGL(@"Autoplay was not saved")
                            detail:refused ? nil : SGL(@"It can change back later.") symbol:@"exclamationmark.circle"];
    });
}

#pragma mark what is shown

- (void)changed {
    if (self.window) [self show];
    else if (!_editor.busy) [self unobserve];
}

- (void)show {
    NSMutableDictionary<NSString *, SPTPlayerTrack *> *tracks = [NSMutableDictionary dictionary];
    NSDiffableDataSourceSnapshot<NSNumber *, NSString *> *snapshot = [NSDiffableDataSourceSnapshot new];
    NSMutableArray<NSString *> *played = [NSMutableArray array];
    for (SPTPlayerTrack *track in _played) {
        if ([SGURIString(track.URI) hasPrefix:@"spotify:ad:"]) continue;
        // Counted from the first, so a song that ends adds a row and renames none.
        NSString *identifier = [NSString stringWithFormat:@"<%lu %@", (unsigned long)played.count, track.UID.length ? track.UID : SGURIString(track.URI)];
        tracks[identifier] = track;
        [played addObject:identifier];
    }
    if (played.count) {
        [snapshot appendSectionsWithIdentifiers:@[@(kPlayed)]];
        [snapshot appendItemsWithIdentifiers:played];
    }
    SGAutoplay shown = _autoplay;
    _autoplay = [self autoplayHere];
    if (_autoplay == SGAutoplayOff) _autoplayWasOff = YES;
    BOOL comes = NO;
    for (NSInteger part = SGQueuePartQueued; part < SGQueuePartHidden; part++) {
        NSMutableArray<NSString *> *keys = [NSMutableArray array];
        for (SGQueueEntry *entry in _editor.entries) {
            if (entry.part != part) continue;
            tracks[entry.key] = entry.track;
            [keys addObject:entry.key];
        }
        if (keys.count) comes = YES;
        // Without its switch there would be no way back from off.
        else if (part != SGQueuePartAutoplay || !_autoplayWasOff || _autoplay == SGAutoplayUnavailable) continue;
        [snapshot appendSectionsWithIdentifiers:@[@(part)]];
        [snapshot appendItemsWithIdentifiers:keys];
    }
    NSDictionary<NSString *, SPTPlayerTrack *> *old = _tracks;
    _tracks = tracks;
    _empty.hidden = comes;
    NSDiffableDataSourceSnapshot<NSNumber *, NSString *> *before = _source.snapshot;
    BOOL same = [before.sectionIdentifiers isEqualToArray:snapshot.sectionIdentifiers];
    for (NSNumber *section in same ? snapshot.sectionIdentifiers : @[])
        same = same && [[before itemIdentifiersInSectionWithIdentifier:section] isEqualToArray:[snapshot itemIdentifiersInSectionWithIdentifier:section]];
    if (same) {
        [self nameContext];
        [self showAutoplayAfter:shown];
        return;
    }
    _placing = YES;
    // A row under the finger would be dropped into a list that is no longer there.
    [_list cancelInteractiveMovement];
    // Another song plays: the rows on screen stay where they are, so only an edit is animated.
    BOOL edit = before.numberOfItems && [before indexOfSectionIdentifier:@(kPlayed)] == [snapshot indexOfSectionIdentifier:@(kPlayed)]
             && (!played.count || [[before itemIdentifiersInSectionWithIdentifier:@(kPlayed)] isEqualToArray:played]);
    CGFloat from = _next, y = 0;
    NSString *kept = _scrolled && !edit ? [self rowKeptIn:snapshot of:old at:&y] : nil;
    [_source applySnapshot:snapshot animatingDifferences:edit && self.window && !SGRReduceMotion()];
    [self settle];
    _placing = YES;
    if (kept) _list.contentOffset = CGPointMake(0, MAX(0, CGRectGetMinY([_list layoutAttributesForItemAtIndexPath:[_source indexPathForItemIdentifier:kept]].frame) - y));
    else if (_scrolled && !edit && before.numberOfItems) _list.contentOffset = CGPointMake(0, MAX(0, _list.contentOffset.y + _next - from));
    _placing = NO;
    [self updateHistoryHeaderAndClipping];
    [self nameContext];
    [self showAutoplayAfter:shown];
}

// The first row on screen that `snapshot` has too, and how far under the list's top it is. A played song is known by its UID:
// where Spotify drops the oldest one, the others are counted anew.
- (NSString *)rowKeptIn:(NSDiffableDataSourceSnapshot<NSNumber *, NSString *> *)snapshot of:(NSDictionary<NSString *, SPTPlayerTrack *> *)old at:(CGFloat *)y {
    for (NSIndexPath *path in [_list.indexPathsForVisibleItems sortedArrayUsingSelector:@selector(compare:)]) {
        NSString *row = [_source itemIdentifierForIndexPath:path], *kept = nil;
        if (![row hasPrefix:@"<"]) kept = [snapshot indexOfItemIdentifier:row ?: @""] == NSNotFound ? nil : row;
        else if (old[row].UID.length && [snapshot indexOfSectionIdentifier:@(kPlayed)] != NSNotFound)
            for (NSString *played in [snapshot itemIdentifiersInSectionWithIdentifier:@(kPlayed)])
                if ([_tracks[played].UID isEqualToString:old[row].UID]) kept = played;
        if (!kept) continue;
        *y = CGRectGetMinY([_list layoutAttributesForItemAtIndexPath:path].frame) - _list.contentOffset.y;
        return kept;
    }
    return nil;
}

- (BOOL)hasPlayedSection {
    return _source.snapshot.sectionIdentifiers.firstObject.integerValue == kPlayed;
}

- (CGFloat)playedHeaderHeight {
    if ([self hasPlayedSection] && _list.numberOfSections > 0) {
        UICollectionViewLayoutAttributes *attrs = [_list layoutAttributesForSupplementaryElementOfKind:UICollectionElementKindSectionHeader
                                                                                         atIndexPath:[NSIndexPath indexPathForItem:0 inSection:0]];
        if (attrs && attrs.frame.size.height > 1.0) return attrs.frame.size.height;
    }
    CGFloat width = _list.bounds.size.width > 1.0 ? _list.bounds.size.width : self.bounds.size.width;
    if (width < 1.0) return 44.0;
    CGSize size = [_historyHeader systemLayoutSizeFittingSize:CGSizeMake(width, UILayoutFittingCompressedSize.height)
                                withHorizontalFittingPriority:UILayoutPriorityRequired
                                      verticalFittingPriority:UILayoutPriorityFittingSizeLevel];
    return MAX(1.0, size.height);
}

// Keep "Recently played" popping down from the top edge over history rows with a feathered top mask.
- (void)updateHistoryHeaderAndClipping {
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    BOOL hasHistory = [self hasPlayedSection] && _next > kQueuePosEps;
    CGFloat scrollY = _list.contentOffset.y;
    if (!hasHistory || scrollY >= _next - kQueuePosEps) {
        _historyHeader.hidden = YES;
        _historyHeader.accessibilityElementsHidden = YES;
        for (UICollectionViewCell *cell in _list.visibleCells) clearHistoryClip(cell);
        [CATransaction commit];
        return;
    }

    CGFloat w = _list.bounds.size.width;
    CGFloat headerH = [self playedHeaderHeight];
    CGFloat headerDocY = MIN(MAX(0.0, scrollY), MAX(0.0, _next - headerH));
    CGRect headerFrame = CGRectMake(0.0, headerDocY, w, headerH);
    if (!CGRectEqualToRect(_historyHeader.frame, headerFrame)) _historyHeader.frame = headerFrame;
    _historyHeader.hidden = NO;
    _historyHeader.accessibilityElementsHidden = NO;
    if (!_list.hasInteractiveMovement) [_list bringSubviewToFront:_historyHeader];

    CGFloat headerBottomDocY = headerDocY + headerH;
    CGFloat fadeH = MIN(kHistoryFeather, headerH * 0.5);
    CGFloat clipTopDocY = headerBottomDocY - fadeH;

    for (UICollectionViewCell *cell in _list.visibleCells) {
        if (![cell isKindOfClass:SGRQueueCell.class]) continue;
        SGRQueueCell *queueCell = (SGRQueueCell *)cell;
        if (![queueCell.identifier hasPrefix:@"<"]) {
            clearHistoryClip(queueCell);
            continue;
        }
        CGFloat cellMinY = CGRectGetMinY(queueCell.frame) + queueCell.contentView.frame.origin.y;
        CGFloat cellH = queueCell.contentView.bounds.size.height;
        CGFloat cellMaxY = cellMinY + cellH;
        if (cellMaxY <= clipTopDocY + 0.1 || cellH <= 0.1) {
            queueCell.contentView.alpha = 0.0;
            if ([queueCell.contentView.layer.mask.name isEqualToString:kHistoryRowClipMaskName]) queueCell.contentView.layer.mask = nil;
        } else if (cellMinY >= headerBottomDocY - 0.1) {
            clearHistoryClip(queueCell);
        } else {
            queueCell.contentView.alpha = 1.0;
            CAGradientLayer *mask = [queueCell.contentView.layer.mask isKindOfClass:CAGradientLayer.class] &&
                                    [queueCell.contentView.layer.mask.name isEqualToString:kHistoryRowClipMaskName]
                ? (CAGradientLayer *)queueCell.contentView.layer.mask
                : nil;
            if (!mask) {
                mask = [CAGradientLayer layer];
                mask.name = kHistoryRowClipMaskName;
                mask.actions = @{@"bounds": NSNull.null, @"position": NSNull.null, @"locations": NSNull.null, @"colors": NSNull.null};
                mask.colors = @[
                    (id)[UIColor colorWithWhite:1.0 alpha:0.0].CGColor,
                    (id)[UIColor colorWithWhite:1.0 alpha:0.22].CGColor,
                    (id)[UIColor colorWithWhite:1.0 alpha:0.62].CGColor,
                    (id)[UIColor colorWithWhite:1.0 alpha:1.0].CGColor,
                    (id)[UIColor colorWithWhite:1.0 alpha:1.0].CGColor,
                ];
                mask.startPoint = CGPointMake(0.5, 0.0);
                mask.endPoint = CGPointMake(0.5, 1.0);
                queueCell.contentView.layer.mask = mask;
            }
            CGRect maskBounds = queueCell.contentView.bounds;
            if (!CGRectEqualToRect(mask.bounds, maskBounds)) mask.bounds = maskBounds;
            CGPoint maskPos = CGPointMake(CGRectGetMidX(maskBounds), CGRectGetMidY(maskBounds));
            if (!CGPointEqualToPoint(mask.position, maskPos)) mask.position = maskPos;
            CGFloat relClipTop = MAX(0.0, MIN(1.0, (clipTopDocY - cellMinY) / cellH));
            CGFloat relClipBot = MAX(relClipTop, MIN(1.0, (headerBottomDocY - cellMinY) / cellH));
            CGFloat span = MAX(0.0, relClipBot - relClipTop);
            mask.locations = @[@(relClipTop), @(relClipTop + span * 0.35), @(relClipTop + span * 0.72), @(relClipBot), @1.0];
        }
    }
    [CATransaction commit];
}

// What comes is at the top until the listener scrolls, with what played above it, out of sight.
- (void)settle {
    _placing = YES;
    [_list layoutIfNeeded];
    // Rows that come on screen are measured only then, which moves what is under them.
    for (int pass = 0; pass < 3; pass++) {
        NSArray<NSNumber *> *sections = _source.snapshot.sectionIdentifiers;
        NSInteger first = [sections.firstObject integerValue] == kPlayed ? 1 : 0;
        CGFloat all = _list.contentSize.height;
        _next = first == 0 ? 0 : all;
        if (first && first < (NSInteger)sections.count && first < _list.numberOfSections) {
            UICollectionViewLayoutAttributes *attrs = [_list layoutAttributesForSupplementaryElementOfKind:UICollectionElementKindSectionHeader
                                                                                             atIndexPath:[NSIndexPath indexPathForItem:0 inSection:first]];
            if (attrs) _next = CGRectGetMinY(attrs.frame);
        }
        CGFloat foot = MAX(kFade, _list.bounds.size.height - (all - _next));
        if (fabs(_list.contentInset.bottom - foot) > 0.5) _list.contentInset = UIEdgeInsetsMake(0, 0, foot, 0);
        if (!_scrolled && fabs(_list.contentOffset.y - _next) > 0.5) _list.contentOffset = CGPointMake(0, _next);
        [_list layoutIfNeeded];
        _height = _list.contentSize.height;
        if (fabs(_height - all) < 0.5) break;
    }
    _placing = NO;
    [self updateHistoryHeaderAndClipping];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect bounds = self.bounds;
    CGFloat height = bounds.size.height;
    if (height < 1) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _fade.frame = bounds;
    _fade.locations = @[@0, @(kFade / 2 / height), @(1 - kFade / height), @1];
    [CATransaction commit];
    _placing = YES;
    if (!CGRectEqualToRect(_list.frame, bounds)) _list.frame = bounds;
    _empty.font = SGRFont(UIFontTextStyleBody, UIFontWeightRegular, UIContentSizeCategoryAccessibilityExtraLarge);
    _empty.frame = CGRectInset(bounds, _margin, 0);
    [self settle];
}

- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    [self configurePlayedHeader:_historyHeader];
    [self updateHistoryHeaderAndClipping];
}

- (void)setMargin:(CGFloat)margin {
    if (_margin == margin) return;
    _margin = margin;
    [self configurePlayedHeader:_historyHeader];
    [_list reloadData];
    [self updateHistoryHeaderAndClipping];
}

// Listens to Spotify only while on screen, or until the edits made there are in its queue.
- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (!self.window) {
        if (_editor.busy) _held = self;
        else [self unobserve];
        return;
    }
    _held = nil;
    if (!_observed) {
        id<SGRQueuePlayer> player = SGPlayer();
        _observed = player;
        [player addPlayerQueueObserver:self];
        SGAddPlayerStateObserver(self);
        SGAddAutoplayObserver(self);
    }
    [_editor reload];
}

- (void)unobserve {
    [_observed removePlayerQueueObserver:self];
    _observed = nil;
    SGRemoveAutoplayObserver(self);
    // Not in the middle of the editor's own work.
    if (_held) dispatch_async(dispatch_get_main_queue(), ^{ if (!self.window) self->_held = nil; });
}

- (void)dealloc {
    [_observed removePlayerQueueObserver:self];
}

#pragma mark Spotify

- (void)player:(id)player queueDidChange:(SPTPlayerQueueImplementation *)queue {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!self->_observed || ![queue respondsToSelector:@selector(nextTracks)]) return;
        self->_played = queue.prevTracks ?: @[];
        [self->_editor queueIs:queue.nextTracks ?: @[]];
    });
}

- (void)readQueue:(void (^)(id, NSArray<SPTPlayerTrack *> *))done {
    [(id<SGRQueuePlayer>)SGPlayer() getQueueWithCallback:^(SPTPlayerQueueImplementation *queue) {
        dispatch_async(dispatch_get_main_queue(), ^{
            self->_played = queue.prevTracks ?: @[];
            // One of an earlier song is shown and not written to: Spotify's next report is on its way. Nor is a Jam's or
            // the DJ's that began since.
            NSString *playing = SGPlayerState().track.UID;
            done(playing && [queue.track.UID isEqualToString:playing] && SGRPlayerQueueFits() ? queue : nil, queue.nextTracks ?: @[]);
        });
    }];
}

- (void)write:(NSArray<SPTPlayerTrack *> *)next in:(SPTPlayerQueueImplementation *)queue done:(void (^)(BOOL))done {
    SPTPlayerQueueImplementation *edited = [queue copy];
    edited.nextTracks = next;
    SGLog(@"redesign queue: from %lu to %lu songs", (unsigned long)queue.nextTracks.count, (unsigned long)next.count);
    SPTask *task = [(id<SGRQueuePlayer>)SGPlayer() setQueue:edited];
    [task addCallback:^(id value) { dispatch_async(dispatch_get_main_queue(), ^{ done(YES); }); }];
    [task addErrorCallback:^(NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            SGLog(@"redesign queue: Spotify refused the change: %@", SGErrorCode(error));
            done(NO);
        });
    }];
}

- (void)add:(SPTPlayerTrack *)track done:(void (^)(BOOL))done {
    SPTask *task = [(id<SGRQueuePlayer>)SGPlayer() addToQueue:track];
    [task addCallback:^(id value) { dispatch_async(dispatch_get_main_queue(), ^{ done(YES); }); }];
    [task addErrorCallback:^(NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            SGLog(@"redesign queue: Spotify did not add a song: %@", SGErrorCode(error));
            done(NO);
        });
    }];
}

- (void)after:(double)seconds do:(dispatch_block_t)block {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(seconds * NSEC_PER_SEC)), dispatch_get_main_queue(), block);
}

// Whether the server knows more of a song or an episode than the queue has: Spotify gives those far down it as an address alone.
static BOOL lacks(SPTPlayerTrack *track) {
    NSString *address = SGURIString(track.URI);
    return !track.trackTitle.length && ([address hasPrefix:@"spotify:track:"] || isEpisode(address));
}

// The songs and episodes without a name from `path` on, together, each asked for once while the list is open.
- (void)nameFrom:(NSIndexPath *)path {
    _asking = NO;
    NSMutableArray<NSString *> *addresses = [NSMutableArray array];
    NSArray<NSString *> *all = _source.snapshot.itemIdentifiers;
    NSUInteger from = [all indexOfObject:[_source itemIdentifierForIndexPath:path] ?: @""];
    for (NSUInteger i = from; i < all.count && addresses.count < kAskedAtOnce; i++) {
        NSString *address = SGURIString(_tracks[all[i]].URI);
        if (!lacks(_tracks[all[i]]) || [_asked containsObject:address]) continue;
        [_asked addObject:address];
        [addresses addObject:address];
    }
    NSIndexSet *episodes = [addresses indexesOfObjectsPassingTest:^BOOL(NSString *address, NSUInteger i, BOOL *stop) { return isEpisode(address); }];
    [self name:[addresses objectsAtIndexes:episodes] as:SGMetadataEpisode];
    [addresses removeObjectsAtIndexes:episodes];
    [self name:addresses as:SGMetadataTrack];
}

- (void)name:(NSArray<NSString *> *)addresses as:(uint64_t)wanted {
    if (!addresses.count) return;
    __weak SGRQueueView *weakSelf = self;
    SGSpotifyMetadata(SGMetadataRequest(addresses, @[@(wanted)]), ^(NSData *data, NSInteger status, NSError *error) {
        NSMutableDictionary<NSString *, SGRQueueSong *> *songs = [NSMutableDictionary dictionary];
        SGMetadataEach(data, ^(NSString *uri, uint64_t kind, NSArray<SGPBField *> *message) {
            if (kind == wanted) songs[uri] = kind == SGMetadataEpisode ? episodeIn(message) : songIn(message);
        });
        dispatch_async(dispatch_get_main_queue(), ^{
            SGRQueueView *view = weakSelf;
            if (!view) return;
            if (!songs.count) SGLog(@"redesign queue: %lu songs not named, status %ld", (unsigned long)addresses.count, (long)status);
            [view->_songs addEntriesFromDictionary:songs];
            [view again:nil];
        });
    });
}

#pragma mark the listener

- (void)collectionView:(UICollectionView *)list willDisplayCell:(UICollectionViewCell *)cell forItemAtIndexPath:(NSIndexPath *)path {
    [self updateHistoryHeaderAndClipping];
    NSString *identifier = [_source itemIdentifierForIndexPath:path], *address = SGURIString(_tracks[identifier ?: @""].URI);
    if (_asking || !lacks(_tracks[identifier ?: @""]) || [_asked containsObject:address]) return;
    _asking = YES;   // the rows that come up with this one are asked for with it
    dispatch_async(dispatch_get_main_queue(), ^{ [self nameFrom:path]; });
}

- (void)collectionView:(UICollectionView *)list didEndDisplayingCell:(UICollectionViewCell *)cell forItemAtIndexPath:(NSIndexPath *)path {
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    clearHistoryClip(cell);
    [CATransaction commit];
}

- (void)collectionView:(UICollectionView *)list willDisplaySupplementaryView:(UICollectionReusableView *)view forElementKind:(NSString *)kind atIndexPath:(NSIndexPath *)path {
    if (![kind isEqualToString:UICollectionElementKindSectionHeader]) return;
    NSArray<NSNumber *> *sections = _source.snapshot.sectionIdentifiers;
    BOOL played = path.section >= 0 && path.section < (NSInteger)sections.count && sections[path.section].integerValue == kPlayed;
    view.alpha = played ? 0.0 : 1.0;
    view.accessibilityElementsHidden = played;
    view.userInteractionEnabled = !played;
}

- (BOOL)scrollViewShouldScrollToTop:(UIScrollView *)scroll {
    scroll.decelerationRate = UIScrollViewDecelerationRateNormal;
    CGFloat targetY = ([self hasPlayedSection] && scroll.contentOffset.y >= _next - kQueuePosEps) ? _next : 0.0;
    if (fabs(scroll.contentOffset.y - targetY) > kQueuePosEps) {
        [scroll setContentOffset:CGPointMake(0.0, targetY) animated:YES];
    } else {
        [self finishScrollDecelerationForScrollView:scroll];
    }
    return NO;
}

- (void)scrollViewWillBeginDragging:(UIScrollView *)scroll {
    scroll.decelerationRate = UIScrollViewDecelerationRateNormal;
    _initialDraggingOffset = scroll.contentOffset;
    if ([self hasPlayedSection] && _next > kQueuePosEps && !_list.hasInteractiveMovement) {
        SGRQueueHistoryMetrics metrics = SGRMakeHistoryMetrics(_next, self.bounds.size.height);
        CGFloat initialDelta = SGRQueuePosGreaterOrEqual(_initialDraggingOffset.y, metrics.boundaryY)
            ? (metrics.boundaryY - _initialDraggingOffset.y)
            : (_initialDraggingOffset.y - metrics.historyAnchor);
        _shouldPlayHapticFeedback = (initialDelta < metrics.snapThreshold);
        SGPrepareFeedback(SGFeedbackRelease);
    } else {
        _shouldPlayHapticFeedback = NO;
    }
}

// By a finger, VoiceOver, or a row held at the edge. UIKit moves the list as well, when a row or a heading turns out
// taller than it had guessed.
- (void)scrollViewDidScroll:(UIScrollView *)scroll {
    [self updateHistoryHeaderAndClipping];
    if (_placing) return;
    if ([self hasPlayedSection] && _next > kQueuePosEps && !_list.hasInteractiveMovement && (scroll.isDragging || scroll.isDecelerating)) {
        SGRQueueHistoryMetrics metrics = SGRMakeHistoryMetrics(_next, self.bounds.size.height);
        CGFloat delta = SGRQueuePosGreaterOrEqual(_initialDraggingOffset.y, metrics.boundaryY)
            ? (metrics.boundaryY - scroll.contentOffset.y)
            : (scroll.contentOffset.y - metrics.historyAnchor);
        if (delta >= metrics.snapThreshold) {
            if (_shouldPlayHapticFeedback) {
                SGPlayFeedback(SGFeedbackRelease);
                _shouldPlayHapticFeedback = NO;
            }
        } else if (!_shouldPlayHapticFeedback) {
            _shouldPlayHapticFeedback = YES;
        }
    }
    if (scroll.isTracking || scroll.isDecelerating || fabs(scroll.contentSize.height - _height) < 0.5) { _scrolled = YES; return; }
    _height = scroll.contentSize.height;
    [self setNeedsLayout];
}

- (void)finishScrollDecelerationForScrollView:(UIScrollView *)scroll {
    scroll.decelerationRate = UIScrollViewDecelerationRateNormal;
    _shouldPlayHapticFeedback = NO;
    if (!_placing) _scrolled = !SGRQueuePosEqual(scroll.contentOffset.y, _next);
}

- (void)scrollViewDidEndDecelerating:(UIScrollView *)scroll {
    [self finishScrollDecelerationForScrollView:scroll];
}

- (void)scrollViewDidEndScrollingAnimation:(UIScrollView *)scroll {
    [self finishScrollDecelerationForScrollView:scroll];
}

- (void)scrollViewDidEndDragging:(UIScrollView *)scroll willDecelerate:(BOOL)decelerate {
    if (!decelerate) [self finishScrollDecelerationForScrollView:scroll];
}

- (void)scrollViewWillEndDragging:(UIScrollView *)scroll withVelocity:(CGPoint)velocity targetContentOffset:(inout CGPoint *)targetContentOffset {
    BOOL hasHistory = [self hasPlayedSection] && _next > kQueuePosEps;
    if (!hasHistory || _placing || _list.hasInteractiveMovement) {
        scroll.decelerationRate = UIScrollViewDecelerationRateNormal;
        return;
    }
    const CGPoint originalTarget = *targetContentOffset;
    const SGRQueueHistoryMetrics metrics = SGRMakeHistoryMetrics(_next, self.bounds.size.height);
    const CGFloat boundaryY = metrics.boundaryY;
    const CGFloat historyAnchor = metrics.historyAnchor;
    const CGFloat snapThreshold = metrics.snapThreshold;
    const CGFloat viewportH = metrics.viewportH;
    const CGFloat initY = _initialDraggingOffset.y;
    const CGFloat currY = scroll.contentOffset.y;
    const CGFloat velY = velocity.y;
    const CGFloat proposedY = targetContentOffset->y;
    const CGFloat headerH = [self playedHeaderHeight];

    // 1. Started at or below Up Next boundary, swiping down toward History
    if (SGRQueuePosGreaterOrEqual(initY, boundaryY) && velY < -kQueueVelEps) {
        if (SGRQueuePosLessOrEqual(currY, boundaryY)) {
            if (SGRQueuePosGreaterOrEqual(currY, historyAnchor) || historyAnchor <= kQueuePosEps) {
                targetContentOffset->y = historyAnchor;
            }
        } else if (!SGRQueuePosEqual(proposedY, boundaryY) && proposedY < boundaryY) {
            targetContentOffset->y = boundaryY;
        }
    }
    // 2. Started clearly inside History, swiping up toward Up Next
    else if (!SGRQueuePosEqual(initY, boundaryY) && initY <= boundaryY - headerH && velY > kQueueVelEps) {
        if (SGRQueuePosLessOrEqual(currY, boundaryY) && SGRQueuePosGreaterOrEqual(proposedY + viewportH, boundaryY)) {
            targetContentOffset->y = boundaryY;
        }
    }
    // 3. Slow release inside History transition zone (historyAnchor < currY < boundaryY)
    else if (!SGRQueuePosEqual(currY, boundaryY) && currY < boundaryY &&
             !SGRQueuePosEqual(currY, historyAnchor) && currY > historyAnchor) {
        if (SGRQueuePosGreaterOrEqual(initY, boundaryY)) {
            targetContentOffset->y = SGRQueuePosGreaterOrEqual(boundaryY - proposedY, snapThreshold) ? historyAnchor : boundaryY;
        } else {
            BOOL reversedMidSnap = (!SGRQueuePosEqual(initY, historyAnchor) && initY > historyAnchor &&
                                    (proposedY > initY + 20.0 || currY > initY + 20.0));
            targetContentOffset->y = (reversedMidSnap || SGRQueuePosGreaterOrEqual(currY - historyAnchor, snapThreshold))
                ? boundaryY
                : historyAnchor;
        }
    }

    if (!SGRQueuePosEqual(targetContentOffset->x, originalTarget.x) ||
        !SGRQueuePosEqual(targetContentOffset->y, originalTarget.y)) {
        scroll.decelerationRate = UIScrollViewDecelerationRateFast;
    } else {
        scroll.decelerationRate = UIScrollViewDecelerationRateNormal;
    }
}

- (void)collectionView:(UICollectionView *)list didSelectItemAtIndexPath:(NSIndexPath *)path {
    [list deselectItemAtIndexPath:path animated:YES];
    NSString *identifier = [_source itemIdentifierForIndexPath:path];
    SPTPlayerTrack *track = _tracks[identifier ?: @""];
    if (!track) return;
    SGPlayFeedback(SGFeedbackSkip);
    _scrolled = NO;
    id<SGRQueuePlayer> player = SGPlayer();
    if ([identifier hasPrefix:@"<"]) [player skipToPreviousTrackWithOptions:nil track:track];
    else [player skipToNextTrackWithOptions:nil track:track];
}

// A song stays in its own part (SGQueueEdit.h).
- (NSIndexPath *)collectionView:(UICollectionView *)list targetIndexPathForMoveOfItemFromOriginalIndexPath:(NSIndexPath *)from
             atCurrentIndexPath:(NSIndexPath *)current toProposedIndexPath:(NSIndexPath *)proposed {
    if (proposed.section == from.section) return proposed;
    return [NSIndexPath indexPathForItem:proposed.section < from.section ? 0 : [list numberOfItemsInSection:from.section] - 1 inSection:from.section];
}

- (void)dropped:(NSDiffableDataSourceTransaction *)transaction {
    // Of two neighbors that changed places it can name either, which comes to the same order.
    NSOrderedCollectionChange<NSString *> *moved = transaction.difference.insertions.firstObject;
    NSString *key = moved.object;
    NSDiffableDataSourceSnapshot<NSNumber *, NSString *> *after = transaction.finalSnapshot;
    if (!key) return;
    NSArray<NSString *> *part = [after itemIdentifiersInSectionWithIdentifier:[after sectionIdentifierForSectionContainingItemIdentifier:key]];
    NSUInteger place = [part indexOfObject:key];
    SGPlayFeedback(SGFeedbackRelease);
    // Not in the middle of UIKit's own change of the list.
    dispatch_async(dispatch_get_main_queue(), ^{
        if (![self->_editor move:key after:place ? part[place - 1] : nil]) [self show];
    });
}

// The rows of the part `key` is in, nil once it is gone.
- (NSArray<NSString *> *)partOf:(NSString *)key {
    if (!key) return nil;
    NSDiffableDataSourceSnapshot<NSNumber *, NSString *> *now = _source.snapshot;
    if ([now indexOfItemIdentifier:key] == NSNotFound) return nil;
    return [now itemIdentifiersInSectionWithIdentifier:[now sectionIdentifierForSectionContainingItemIdentifier:key]];
}

- (BOOL)step:(NSString *)key by:(NSInteger)by {
    NSArray<NSString *> *part = [self partOf:key];
    if (!part) return NO;
    NSInteger place = [part indexOfObject:key], to = place + by;
    if (to < 0 || to >= (NSInteger)part.count) return NO;
    NSInteger before = by > 0 ? to : to - 1;
    return [_editor move:key after:before < 0 ? nil : part[before]];
}

- (UISwipeActionsConfiguration *)swipeAt:(NSIndexPath *)path {
    NSString *key = [_source itemIdentifierForIndexPath:path];
    if (!key) return nil;
    __weak SGRQueueView *weakSelf = self;
    UIContextualAction *remove = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleDestructive title:SGL(@"Remove")
                                                                       handler:^(UIContextualAction *action, UIView *view, void (^done)(BOOL)) {
        [weakSelf remove:key];
        done(YES);
    }];
    return [UISwipeActionsConfiguration configurationWithActions:@[remove]];
}

#pragma mark a row's menu

static UIAction *item(NSString *title, NSString *symbol, dispatch_block_t then) {
    return [UIAction actionWithTitle:title image:[UIImage systemImageNamed:symbol] identifier:nil handler:^(UIAction *action) { then(); }];
}

// The key by the time a choice is made of the song that has `key` now.
- (NSString *(^)(void))keyLater:(NSString *)key {
    NSArray<SGQueueEntry *> *then = _editor.entries;
    __weak SGRQueueView *weakSelf = self;
    return ^NSString *{
        SGRQueueView *view = weakSelf;
        return view ? SGQueueKeyNow(then, key, view->_editor.entries) : nil;
    };
}

// What a row offers, in the menu's groups. Each acts on the song itself, wherever it is by then: the queue can change while the
// menu is up.
// A file on the phone has no page and no link.
- (NSArray<NSArray<UIAction *> *> *)menuFor:(NSString *)identifier {
    SPTPlayerTrack *track = _tracks[identifier];
    if (!track) return @[];
    NSString *address = SGURIString(track.URI);
    SGRQueueSong *found = _songs[address ?: @""];
    BOOL played = [identifier hasPrefix:@"<"], song = [address hasPrefix:@"spotify:track:"], episode = isEpisode(address);
    __weak SGRQueueView *weakSelf = self;
    NSString *(^now)(void) = [self keyLater:identifier];
    NSMutableArray<UIAction *> *order = [NSMutableArray array], *places = [NSMutableArray array];
    if (played && (song || episode)) [order addObject:item(SGL(@"Add to Queue"), @"text.line.last.and.arrowtriangle.forward", ^{ [weakSelf add:address]; })];
    if (!played && ![[self partOf:identifier].firstObject isEqualToString:identifier])
        [order addObject:item(SGL(@"Move to Top"), @"arrow.up.to.line", ^{ [weakSelf moveToTop:now()]; })];
    NSString *album = SGURIString(track.metadata[@"album_uri"]) ?: found.albumURI, *artist = SGURIString(track.metadata[@"artist_uri"]) ?: found.artistURI;
    if (song && [album hasPrefix:@"spotify:album:"])
        [places addObject:item(SGL(@"Go to Album"), @"square.stack", ^{ SGOpenSpotifyURI([NSURL URLWithString:album]); })];
    if (song && [artist hasPrefix:@"spotify:artist:"])
        [places addObject:item(SGL(@"Go to Artist"), @"music.mic", ^{ SGOpenSpotifyURI([NSURL URLWithString:artist]); })];
    NSString *show = episode ? showOf(track) ?: found.showURI : nil;
    if (show) [places addObject:item(SGL(@"Go to Show"), @"square.stack", ^{ SGOpenSpotifyURI([NSURL URLWithString:show]); })];
    if (song || episode) [places addObject:item(SGL(@"Share"), @"square.and.arrow.up", ^{
        SGShareFile([NSURL URLWithString:[NSString stringWithFormat:@"https://open.spotify.com/%@/%@", song ? @"track" : @"episode", [address componentsSeparatedByString:@":"].lastObject]], nil);
    })];
    NSMutableArray<NSArray<UIAction *> *> *groups = [NSMutableArray array];
    if (order.count) [groups addObject:order];
    if (places.count) [groups addObject:places];
    if (!played) {
        UIAction *remove = item(SGL(@"Remove"), @"trash", ^{
            NSString *key = now();
            if (key) [weakSelf remove:key];
        });
        remove.attributes = UIMenuElementAttributesDestructive;
        [groups addObject:@[remove]];
    }
    return groups;
}

- (UIContextMenuConfiguration *)collectionView:(UICollectionView *)list contextMenuConfigurationForItemsAtIndexPaths:(NSArray<NSIndexPath *> *)paths point:(CGPoint)point {
    NSString *identifier = paths.count == 1 ? [_source itemIdentifierForIndexPath:paths[0]] : nil;
    NSMutableArray<UIMenu *> *groups = [NSMutableArray array];
    for (NSArray<UIAction *> *group in identifier ? [self menuFor:identifier] : @[])
        [groups addObject:[UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:group]];
    if (!groups.count) return nil;
    return [UIContextMenuConfiguration configurationWithIdentifier:identifier previewProvider:nil
                                                    actionProvider:^UIMenu *(NSArray<UIMenuElement *> *suggested) { return [UIMenu menuWithChildren:groups]; }];
}

// The row alone lifts: without this UIKit shrinks the whole width of the screen, and the cover leaves the others' edge.
- (UITargetedPreview *)lifted:(UIContextMenuConfiguration *)configuration {
    NSIndexPath *path = [_source indexPathForItemIdentifier:(NSString *)configuration.identifier];
    UICollectionViewCell *cell = path ? [_list cellForItemAtIndexPath:path] : nil;
    if (!cell.window) return nil;
    BOOL rightToLeft = cell.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    CGFloat lead = _margin - 8, trail = 12;
    UIPreviewParameters *look = [UIPreviewParameters new];
    look.visiblePath = [UIBezierPath bezierPathWithRoundedRect:UIEdgeInsetsInsetRect(cell.bounds, UIEdgeInsetsMake(0, rightToLeft ? trail : lead, 0, rightToLeft ? lead : trail)) cornerRadius:12];
    look.backgroundColor = UIColor.clearColor;
    return [[UITargetedPreview alloc] initWithView:cell parameters:look];
}

- (UITargetedPreview *)collectionView:(UICollectionView *)list contextMenuConfiguration:(UIContextMenuConfiguration *)configuration highlightPreviewForItemAtIndexPath:(NSIndexPath *)path {
    return [self lifted:configuration];
}

- (UITargetedPreview *)collectionView:(UICollectionView *)list contextMenuConfiguration:(UIContextMenuConfiguration *)configuration dismissalPreviewForItemAtIndexPath:(NSIndexPath *)path {
    return [self lifted:configuration];
}

// The menu takes the finger from the row, which UIKit can leave highlighted.
- (void)collectionView:(UICollectionView *)list willEndContextMenuInteractionWithConfiguration:(UIContextMenuConfiguration *)configuration animator:(id<UIContextMenuInteractionAnimating>)animator {
    for (UICollectionViewCell *cell in list.visibleCells) cell.highlighted = NO;
}

- (void)moveToTop:(NSString *)key {
    if (key && [_editor move:key after:nil]) SGPlayFeedback(SGFeedbackRelease);
}

- (void)add:(NSString *)address {
    SPTPlayerTrack *track = [NSClassFromString(@"SPTPlayerTrack") trackWithURI:[NSURL URLWithString:address] andUID:nil];
    [_editor add:track done:^(BOOL added) {
        if (added) SGPlayFeedback(SGFeedbackAdd);
        // The queue it went to can be out of sight, under the songs that played.
        [SGAlbumQueueNotice showIn:nil title:added ? SGL(@"Added to Queue") : SGL(@"Could not add to the queue") detail:nil
                            symbol:added ? @"text.line.last.and.arrowtriangle.forward" : @"exclamationmark.circle"];
    }];
}

- (void)remove:(NSString *)key {
    [_editor remove:[NSSet setWithObject:key]];
}

- (void)clear {
    NSMutableSet<NSString *> *keys = [NSMutableSet set];
    for (SGQueueEntry *entry in _editor.entries) if (entry.part == SGQueuePartQueued) [keys addObject:entry.key];
    __weak SGRQueueView *weakSelf = self;
    // Those counted now: a song queued while the question is up stays.
    SGAskToErase(SGL(@"Clear Queue?"), SGL(@"The songs you queued are removed. The album or playlist plays on."), SGL(@"Clear Queue"), ^{
        SGRQueueView *view = weakSelf;
        if (view) [view->_editor remove:keys];
    });
}

@end
