#pragma once

#import <Foundation/Foundation.h>

namespace clipp {

// The app group shared by the app and its extensions. Each bundle's Info.plist carries
// it as ClippAppGroup, filled in from ios/Config/Identity.xcconfig. Sideloading tools
// re-sign under a renamed group and record that name as ALTAppGroups, so it wins.
// Keep in step with AppGroup in ios/Shared/WidgetSnapshot.swift.
inline NSString* AppGroupIdentifier() {
    NSArray* resigned = [NSBundle.mainBundle objectForInfoDictionaryKey:@"ALTAppGroups"];
    if ([resigned isKindOfClass:NSArray.class] && [resigned.firstObject isKindOfClass:NSString.class]) {
        return resigned.firstObject;
    }
    NSString* group = [NSBundle.mainBundle objectForInfoDictionaryKey:@"ClippAppGroup"];
    return [group isKindOfClass:NSString.class] && group.length > 0 ? group : @"group.net.clipp.ios";
}

}  // namespace clipp
