#pragma once

#import <Foundation/Foundation.h>

// Names the app and its extensions share data under. They depend on who signed the
// app, and sideloading re-signs it after the build, so they are looked up at run time.

NS_ASSUME_NONNULL_BEGIN

#ifdef __cplusplus
extern "C" {
#endif

// The app group all bundles can reach.
NSString* ClippAppGroupIdentifier(void);

// The keychain access group prefix, with its trailing dot.
NSString* ClippAppIdentifierPrefix(void);

#ifdef __cplusplus
}
#endif

NS_ASSUME_NONNULL_END
