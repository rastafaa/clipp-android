#include "SigningIdentity.h"

// The profile the app was signed with. App Store and simulator builds have none.
static NSDictionary* CopyProvisioningProfile() {
    NSURL* bundle = NSBundle.mainBundle.bundleURL;
    NSMutableArray<NSURL*>* bundles = [NSMutableArray arrayWithObject:bundle];
    if ([bundle.pathExtension isEqualToString:@"appex"]) {
        // Some signing tools only put a profile in the app: Clipp.app/PlugIns/X.appex.
        [bundles addObject:bundle.URLByDeletingLastPathComponent.URLByDeletingLastPathComponent];
    }
    for (NSURL* candidate in bundles) {
        NSData* file = [NSData dataWithContentsOfURL:[candidate URLByAppendingPathComponent:@"embedded.mobileprovision"]];
        if (file == nil) {
            continue;
        }
        // A signed envelope around a plain XML property list.
        const NSRange start = [file rangeOfData:[@"<?xml" dataUsingEncoding:NSUTF8StringEncoding]
                                        options:0
                                          range:NSMakeRange(0, file.length)];
        const NSRange end = [file rangeOfData:[@"</plist>" dataUsingEncoding:NSUTF8StringEncoding]
                                      options:NSDataSearchBackwards
                                        range:NSMakeRange(0, file.length)];
        if (start.location == NSNotFound || end.location == NSNotFound || end.location < start.location) {
            continue;
        }
        NSData* xml = [file subdataWithRange:NSMakeRange(start.location, NSMaxRange(end) - start.location)];
        id profile = [NSPropertyListSerialization propertyListWithData:xml options:0 format:nil error:nil];
        if ([profile isKindOfClass:NSDictionary.class]) {
            return profile;
        }
    }
    return nil;
}

static NSDictionary* ProvisioningProfile() {
    static NSDictionary* profile;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ profile = CopyProvisioningProfile(); });
    return profile;
}

static NSArray<NSString*>* Strings(id value) {
    if (![value isKindOfClass:NSArray.class]) {
        return @[];
    }
    return [value filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(id item, NSDictionary*) {
        return [item isKindOfClass:NSString.class] && [item length] > 0;
    }]];
}

NSString* ClippAppGroupIdentifier(void) {
    static NSString* identifier;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSBundle* bundle = NSBundle.mainBundle;
        // AltStore and SideStore record the group they renamed ours to.
        NSMutableArray<NSString*>* candidates =
            [Strings([bundle objectForInfoDictionaryKey:@"ALTAppGroups"]) mutableCopy];
        // The one from ios/Config/Identity.xcconfig.
        NSString* own = [bundle objectForInfoDictionaryKey:@"ClippAppGroup"];
        if (![own isKindOfClass:NSString.class] || own.length == 0) {
            own = @"group.net.clipp.ios";
        }
        [candidates addObject:own];
        // A certificate that isn't ours has groups of its own. Sorted, so that the app
        // and its extensions settle on the same one.
        id entitlements = ProvisioningProfile()[@"Entitlements"];
        if ([entitlements isKindOfClass:NSDictionary.class]) {
            NSArray* groups = Strings(entitlements[@"com.apple.security.application-groups"]);
            [candidates addObjectsFromArray:[groups sortedArrayUsingSelector:@selector(compare:)]];
        }

        identifier = own;
        for (NSString* candidate in candidates) {
            // nil for groups this app isn't signed for.
            if ([NSFileManager.defaultManager containerURLForSecurityApplicationGroupIdentifier:candidate] != nil) {
                identifier = candidate;
                break;
            }
        }
    });
    return identifier;
}

NSString* ClippAppIdentifierPrefix(void) {
    static NSString* prefix;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        // The profile comes first: re-signing leaves the build's prefix in Info.plist.
        NSString* team = Strings(ProvisioningProfile()[@"ApplicationIdentifierPrefix"]).firstObject;
        NSString* built = [NSBundle.mainBundle objectForInfoDictionaryKey:@"AppIdentifierPrefix"];
        if (team != nil) {
            prefix = [team stringByAppendingString:@"."];
        } else if ([built isKindOfClass:NSString.class] && built.length > 0 && ![built containsString:@"$("]) {
            prefix = built;
        } else {
            prefix = @"2262A4CP8N.";
        }
    });
    return prefix;
}
