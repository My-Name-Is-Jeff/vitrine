#import "Core/SGCore.h"
#import "PlayerState.h"
#import "SGAccount.h"
#import "SGAlbumPlaces.h"
static SGPlace *saved;
static NSString *mine(id o) { return [NSString stringWithFormat:@"%@", o]; }
static NSMutableArray *calls;
static NSData *last;
NSDictionary *SGPlaceProbe(NSDictionary *p) {
    NSString *arg = p[@"arg"];
    SPTPlayerState *s = SGPlayerState();
    if ([arg isEqualToString:@"save"]) saved = [SGPlace placeIn:s];
    if ([arg isEqualToString:@"set"]) saved = [SGPlace placeInContext:p[@"context"] track:p[@"track"] title:@"x" seconds:[p[@"seconds"] doubleValue]];
    BOOL went = NO;
    if ([arg isEqualToString:@"go"]) went = SGPlayPlace(saved);
    NSArray *c = [calls copy]; [calls removeAllObjects];
    return @{@"ctx": mine(s.contextURI), @"url": mine([(id)s valueForKey:@"contextURL"]), @"track": mine(s.track.URI), @"uid": mine([(id)s.track valueForKey:@"UID"]), @"provider": mine(s.track.provider), @"pos": @(s.position), @"dur": @(s.duration),
        @"playing": @(s.isPlaying), @"paused": @(s.isPaused), @"options": mine([(id)s.options description]), @"shuffle": @(s.options.shufflingContext), @"origin": mine([(id)s valueForKey:@"playOrigin"]),
        @"next": mine([(SPTPlayerTrack *)s.future.firstObject URI]), @"saved": saved ? @{@"c": mine(saved.context), @"t": mine(saved.track), @"s": @(saved.seconds), @"sh": @(saved.shuffled)} : @{}, @"went": @(went),
        @"account": @(SGAccount() != nil), @"names": last ? [NSString stringWithFormat:@"uri %d uid %d", [last rangeOfData:[mine(s.track.URI) dataUsingEncoding:4] options:0 range:NSMakeRange(0, last.length)].location != NSNotFound, [last rangeOfData:[mine([(id)s.track valueForKey:@"UID"]) dataUsingEncoding:4] options:0 range:NSMakeRange(0, last.length)].location != NSNotFound] : @"", @"feature": mine(s.playOrigin.featureIdentifier), @"kept": @([NSUserDefaults.standardUserDefaults dictionaryForKey:SGKeyAlbumPlaces].count), @"calls": c, @"offer": @(SGOffersGoBack())};
}
static void note(NSString *n, id a, id b, id c) { NSString *t = [NSString stringWithFormat:@"%@ | %@ | %@ | %@", n, a, b, c]; dispatch_async(dispatch_get_main_queue(), ^{ [calls addObject:t]; }); }
%hook SPTEsperantoPlayer
- (id)executePlayCommand:(id)context options:(id)options loggingParams:(id)params origin:(id)origin { note(@"executePlay", [context valueForKey:@"URI"], options, origin); return %orig; }
- (id)preparePlaybackOfContext:(id)c options:(id)o { note(@"prepare", c, o, nil); return %orig; }
%end
%hook ESPContextPlayerClientImpl
- (id)play:(id)r onResponse:(id)b { note(@"ESP play", nil, nil, nil); return %orig; }
- (id)playPrepared:(id)r onResponse:(id)b { note(@"ESP playPrepared", nil, nil, nil); return %orig; }
%end
%hook SPTEsperantoCosmosTransport
- (id)callSingle:(NSString *)service method:(NSString *)method payload:(NSData *)payload onResponse:(id)b {
    if ([method hasPrefix:@"Play"] || [method hasPrefix:@"Prepare"]) { note([NSString stringWithFormat:@"PLAY %@ %@ %lu main %d", service, method, (unsigned long)payload.length, NSThread.isMainThread], nil, nil, nil); last = payload; }
    return %orig;
}
%end
%ctor { calls = [NSMutableArray new]; %init; }
