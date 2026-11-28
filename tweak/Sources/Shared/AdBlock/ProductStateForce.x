// ProductStateForce.x — local product-state layer for Spoof Premium.
//
// The network hooks in AdNetwork.x + Premium.m rewrite nebula/v1/configuration/attributes
// and remote-config-resolver/v3/configuration before the core ingests them. That is enough
// on 9.1.x. On 9.2+ the core can reload the product state from its own disk cache about one
// second into the session, after the patched network response has already been processed,
// reverting every entitlement key back to Free and leaving the UI unresponsive to the spoof.
//
// EeveeSpotify solves this with a hook on SPTCoreProductState (EeveePremiumForce.x.swift /
// CoreProductStateHook). That module is absent from vitrine-922. This file ports the same
// approach using Logos: every setter and getter on the ObjC product-state object is intercepted
// and the entitlement keys are forced to Premium values regardless of what the network or the
// disk cache supplied.
//
// Keys and values mirror forcedAttributes() in Premium.m; the stripped-key set mirrors
// strippedAttributes[] there. Both are kept in sync manually.
#import "Core/SGCore.h"
#import "AdBlock.h"

// String value that should be forced for `key`, or nil if the key is not controlled here.
// NSNumber @YES/@NO values from forcedAttributes() are expressed as the string the ObjC
// getter surface expects ("1" / "0").
static NSString *sg_forcedStringForKey(NSString *key) {
    if ([key isEqualToString:@"type"])                                 return @"premium";
    if ([key isEqualToString:@"catalogue"])                            return @"premium";
    if ([key isEqualToString:@"product"])                              return @"premium";
    if ([key isEqualToString:@"name"])                                 return @"Spotify Premium";
    if ([key isEqualToString:@"player-license"])                       return @"premium";
    if ([key isEqualToString:@"player-license-v2"])                    return @"premium";
    if ([key isEqualToString:@"financial-product"])                    return @"pr:premium,tc:0";
    if ([key isEqualToString:@"ads"])                                  return @"0";
    if ([key isEqualToString:@"ab-ad-player-targeting"])               return @"0";
    if ([key isEqualToString:@"allow-advertising-id-transmission"])    return @"0";
    if ([key isEqualToString:@"restrict-advertising-id-transmission"]) return @"1";
    if ([key isEqualToString:@"audio-ad-frequency"])                   return @"0";
    if ([key isEqualToString:@"video-ad-frequency"])                   return @"0";
    if ([key isEqualToString:@"ad-formats"])                           return @"";
    if ([key isEqualToString:@"on-demand"])                            return @"1";
    if ([key isEqualToString:@"unrestricted"])                         return @"1";
    if ([key isEqualToString:@"shuffle-eligible"])                     return @"1";
    if ([key isEqualToString:@"high-bitrate"])                         return @"1";
    if ([key isEqualToString:@"streaming-rules"])                      return @"";
    if ([key isEqualToString:@"previous-streaming-rules"])             return @"";
    if ([key isEqualToString:@"shuffle"])                              return @"0";
    if ([key isEqualToString:@"shuffle-mode"])                         return @"0";
    if ([key isEqualToString:@"pick-and-shuffle"])                     return @"0";
    if ([key isEqualToString:@"forced_logout"])                        return @"";
    if ([key isEqualToString:@"forced_logout_abroad_since"])           return @"";
    if ([key isEqualToString:@"force_logout"])                         return @"";
    if ([key isEqualToString:@"logout_required"])                      return @"0";
    if ([key isEqualToString:@"session_invalidated"])                  return @"0";
    return nil;
}

// Keys whose presence causes the client to validate state against the server or offer a trial.
static BOOL sg_isStrippedKey(NSString *key) {
    if ([key isEqualToString:@"payment-state"])                return YES;
    if ([key isEqualToString:@"last-premium-activation-date"]) return YES;
    if ([key isEqualToString:@"on-demand-trial"])              return YES;
    if ([key isEqualToString:@"on-demand-trial-in-progress"])  return YES;
    if ([key isEqualToString:@"smart-shuffle"])                return YES;
    if ([key hasPrefix:@"is-premium-eligible"])                return YES;
    return NO;
}

// Core seed set — must exist in the dict even if the server did not supply them.
static NSArray<NSString *> *sg_seedKeys(void) {
    return @[@"type", @"catalogue", @"product",
             @"ads", @"on-demand", @"unrestricted", @"shuffle-eligible",
             @"player-license", @"player-license-v2"];
}

static NSDictionary *sg_rewriteProductStateDict(NSDictionary *dict) {
    if (!dict) return dict;
    NSMutableDictionary *out = [NSMutableDictionary dictionaryWithDictionary:dict];
    for (NSString *key in dict) {
        if (sg_isStrippedKey(key)) { [out removeObjectForKey:key]; continue; }
        NSString *forced = sg_forcedStringForKey(key);
        if (forced && ![out[key] isEqual:forced]) out[key] = forced;
    }
    for (NSString *key in sg_seedKeys()) {
        if (!out[key]) out[key] = sg_forcedStringForKey(key);
    }
    return [out copy];
}

%group SGProductStateForce

%hook SPTCoreProductState

- (void)setOriginalValues:(NSDictionary *)dict {
    %orig(sg_rewriteProductStateDict(dict));
}

- (void)setOverrides:(NSDictionary *)dict {
    %orig(sg_rewriteProductStateDict(dict));
}

- (NSString *)stringForKey:(NSString *)key {
    NSString *forced = sg_forcedStringForKey(key);
    return forced ?: %orig;
}

- (id)objectForKeyedSubscript:(NSString *)key {
    NSString *forced = sg_forcedStringForKey(key);
    return forced ?: %orig;
}

- (NSDictionary *)values {
    return sg_rewriteProductStateDict(%orig);
}

- (NSDictionary *)originalValues {
    return sg_rewriteProductStateDict(%orig);
}

%end

%end

void SGActivateProductStateForce(void) {
    if (!%c(SPTCoreProductState)) {
        SGLog(@"productState: SPTCoreProductState not found, skipping hook");
        return;
    }
    %init(SGProductStateForce);
    SGLog(@"productState: SGProductStateForce active");
}
