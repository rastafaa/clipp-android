#pragma once

#import <Foundation/Foundation.h>

#include "../../src/ClipboardPersistence.h"
#include "../../src/KeyManager.h"
#include "../../src/platform/ios/SigningIdentity.h"

#include <algorithm>
#include <string>

// Full payloads behind the widget's rows: <app group>/WidgetStash/<fp8>/<guid>.bin, one
// sealed file per item. The widget extension writes them as it fetches; the app reads
// one when its row is tapped and the item isn't in its own history yet.
//
// The app never bulk-imports these. An item deleted on another device would come back
// from the dead; the normal mesh sync is what fills the app's history.
namespace WidgetStash {

inline NSString* Directory() {
    NSURL* container = [NSFileManager.defaultManager
        containerURLForSecurityApplicationGroupIdentifier:ClippAppGroupIdentifier()];
    const std::wstring fingerprint = g_keyManager.GetNetworkFingerprintHash();
    if (container == nil || fingerprint.size() < 8) {
        return nil;
    }
    const std::string tag(fingerprint.begin(), fingerprint.begin() + 8);
    return [[container.path stringByAppendingPathComponent:@"WidgetStash"]
        stringByAppendingPathComponent:[NSString stringWithUTF8String:tag.c_str()]];
}

inline NSString* GuidHex(const uint8_t (&guid)[16]) {
    NSMutableString* hex = [NSMutableString stringWithCapacity:32];
    for (const uint8_t byte : guid) {
        [hex appendFormat:@"%02x", byte];
    }
    return hex;
}

// Same key role as the share inbox: sealed drops crossing the extension/app boundary.
inline bool SealKey(ClipboardPersistence::SealKey& out) {
    KeyManager::NetworkKey subkey{};
    if (!g_keyManager.GetKey(KeyManager::KeyRole::ShareInbox, subkey)) {
        return false;
    }
    std::copy(subkey.begin(), subkey.end(), out.begin());
    sodium_memzero(subkey.data(), subkey.size());
    return true;
}

}  // namespace WidgetStash
