#import "Core/SGCore.h"
#import "Shared/AlbumQueue/AlbumQueue.h"
#import "Shared/Lyrics/Lyrics.h"
#import "SGPlayCounts.h"
#import "SpotifyMetadata.h"

static NSInteger statusOf(NSURLResponse *response) {
    return [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
}

void SGSpotifyMetadata(NSData *body, void (^done)(NSData *data, NSInteger status, NSError *error)) {
    SGSpclientHeaders(^(NSDictionary<NSString *, NSString *> *headers) {
        NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:@"https://spclient.wg.spotify.com/extended-metadata/v0/extended-metadata"]];
        request.HTTPMethod = @"POST";
        [headers enumerateKeysAndObjectsUsingBlock:^(NSString *name, NSString *value, BOOL *stop) {
            [request setValue:value forHTTPHeaderField:name];
        }];
        [request setValue:@"application/x-protobuf" forHTTPHeaderField:@"Content-Type"];
        [request setValue:@"application/x-protobuf" forHTTPHeaderField:@"Accept"];
        request.HTTPBody = body;
        [[NSURLSession.sharedSession dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
            done(data, statusOf(response), error);
        }] resume];
    });
}

void SGSpotifyAlbumTracks(NSString *albumURI, void (^done)(NSArray<NSString *> *uris, NSString *error)) {
    SGSpclientHeaders(^(NSDictionary<NSString *, NSString *> *headers) {
        NSString *address = [@"https://spclient.wg.spotify.com/context-resolve/v1/" stringByAppendingString:albumURI];
        NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:address]];
        request.timeoutInterval = 15;
        request.allHTTPHeaderFields = headers;
        [request setValue:@"application/json" forHTTPHeaderField:@"Accept"];
        [[NSURLSession.sharedSession dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
            NSInteger status = statusOf(response);
            id context = status == 200 && data.length > 0 && data.length <= 2 * 1024 * 1024 ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
            NSString *reason;
            NSArray *uris = SGAlbumQueueTrackURIs(context, albumURI, &reason);
            if (error || status != 200) {
                SGLog(@"spotify metadata: context-resolve status %ld, %@", (long)status, error);
                reason = @"Spotify could not load the album. Try again.";
            }
            dispatch_async(dispatch_get_main_queue(), ^{ done(uris, uris ? nil : reason); });
        }] resume];
    });
}

void SGSpotifyPlayCounts(NSString *albumURI, void (^done)(NSDictionary<NSString *, NSNumber *> *counts)) {
    static NSCache<NSString *, NSDictionary *> *kept;
    if (!kept) {
        kept = [NSCache new];
        kept.countLimit = 100;
    }
    NSDictionary *known = [kept objectForKey:albumURI];
    if (known) {
        done(known);
        return;
    }
    SGSpotifyAlbumTracks(albumURI, ^(NSArray<NSString *> *uris, NSString *error) {
        if (!uris) {
            done(nil);
            return;
        }
        SGSpotifyMetadata(SGMetadataRequest(uris, @[@(SGMetadataTrack), @(SGMetadataReputation)]), ^(NSData *data, NSInteger status, NSError *failure) {
            NSDictionary *counts = status == 200 ? SGPlayCountsIn(data) : nil;
            SGLog(@"spotify metadata: play counts for %lu of %lu tracks, status %ld", (unsigned long)counts.count, (unsigned long)uris.count, (long)status);
            dispatch_async(dispatch_get_main_queue(), ^{
                if (counts) [kept setObject:counts forKey:albumURI];
                done(counts);
            });
        });
    });
}
