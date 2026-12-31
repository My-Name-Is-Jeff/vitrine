#import <Foundation/Foundation.h>
#import "Settings/SGModPage.h"
// Host services are unused: only ordinary local visibility settings are exercised.
NSString *const SGMotionChangedNotification = @"harness-motion-change";
NSArray<SGModSection *> *SGKnownFlags(NSArray<SGModSection *> *sections) { return sections; }

#import "Shared/Player/SGLastTrack.h"
#import "Shared/Player/PlayerState.h"
@interface SGShownTrack ()
@property (nonatomic, copy, readwrite) NSString *uri,*title,*artist;
@property (nonatomic, readwrite) NSURL *artworkURL;
@property (nonatomic, readwrite) BOOL current;
@end
@implementation SGShownTrack
@end
@interface SGPreviewFixtureState : NSObject
@property(nonatomic) double position,duration;
@property(nonatomic) BOOL isPlaying,isPaused;
@property(nonatomic,copy) NSDictionary *contextMetadata;
@end
@implementation SGPreviewFixtureState
- (id)options { return nil; }
@end
static SGShownTrack *fixtureTrack;
static SGPreviewFixtureState *fixtureState;
static UIImage *fixtureArtwork;
static NSHashTable *fixtureObservers;
SGShownTrack *SGShownTrackNow(void) { return fixtureTrack; }
SPTPlayerState *SGPlayerState(void) { return (SPTPlayerState *)fixtureState; }
void SGAddPlayerStateObserver(id<SGPlayerStateObserver> observer) {
    if (!fixtureObservers) fixtureObservers=[NSHashTable weakObjectsHashTable];
    [fixtureObservers addObject:observer];
}
UIImage *SGPlaceholderArtwork(UIColor *tint) {
    return [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(24,24)] imageWithActions:^(UIGraphicsImageRendererContext *c){ [tint setFill]; UIRectFill(CGRectMake(0,0,24,24)); }];
}
void SGShownTrackArtwork(SGShownTrack *track, void (^done)(UIImage *image)) { done(fixtureArtwork); }
void SGFixtureShowTrack(NSString *title, NSString *artist, UIColor *color, BOOL playing, double elapsed) {
    fixtureTrack=[SGShownTrack new]; fixtureTrack.title=title; fixtureTrack.artist=artist;
    fixtureTrack.uri=[@"fixture:" stringByAppendingString:title]; fixtureTrack.current=YES;
    fixtureTrack.artworkURL=[NSURL URLWithString:@"https://fixture.invalid/artwork"];
    fixtureArtwork=color?SGPlaceholderArtwork(color):nil;
    fixtureState=[SGPreviewFixtureState new]; fixtureState.position=elapsed; fixtureState.duration=180;
    fixtureState.isPlaying=playing; fixtureState.isPaused=!playing; fixtureState.contextMetadata=@{@"context_description":@"Local fixture"};
    for (id<SGPlayerStateObserver> observer in fixtureObservers) [observer playerStateDidChange:(SPTPlayerState *)fixtureState];
}
