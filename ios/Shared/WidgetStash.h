#pragma once

#import <Foundation/Foundation.h>

#include "../../src/ClipboardPersistence.h"
#include "../../src/KeyManager.h"
#include "../../src/platform/ios/SigningIdentity.h"

#include <sodium.h>

#include <algorithm>
#include <memory>
#include <string>

// Full payloads behind the snapshot's clips: <app group>/WidgetStash/<fp8>/<guid>.bin,
// one sealed file per item. Whoever learns of a clip first writes it: the widget and the
// keyboard as they fetch, the app as it publishes. The keyboard inserts from here, and
// the app copies from here when a tapped widget row isn't in its own history yet.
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

inline NSString* Path(NSString* directory, NSString* guid) {
    return [directory stringByAppendingPathComponent:[guid stringByAppendingString:@".bin"]];
}

inline std::shared_ptr<const ClipboardPayload> Load(NSString* guid) {
    NSString* directory = Directory();
    ClipboardPersistence::SealKey key{};
    if (directory == nil || !SealKey(key)) {
        return nullptr;
    }
    auto payload = std::make_shared<ClipboardPayload>();
    const auto result = ClipboardPersistence::LoadInboxItemFile(Path(directory, guid).UTF8String, key, *payload);
    sodium_memzero(key.data(), key.size());
    return result == ClipboardPersistence::LoadResult::Loaded ? payload : nullptr;
}

// Writes one batch of items; does nothing when unpaired or without an app group.
class Writer {
public:
    Writer() {
        if (!SealKey(key_)) {
            return;
        }
        NSString* directory = Directory();
        if (directory != nil && [NSFileManager.defaultManager createDirectoryAtPath:directory
                                                        withIntermediateDirectories:YES
                                                                         attributes:nil
                                                                              error:nil]) {
            directory_ = directory;
        }
    }
    ~Writer() { sodium_memzero(key_.data(), key_.size()); }
    Writer(const Writer&) = delete;
    Writer& operator=(const Writer&) = delete;

    // An item's content never changes, so an existing file is left alone.
    bool Needs(NSString* guid) const {
        return directory_ != nil && ![NSFileManager.defaultManager fileExistsAtPath:Path(directory_, guid)];
    }

    void Save(const ClipboardPayload& payload, NSString* guid) const {
        if (Needs(guid)) {
            ClipboardPersistence::SaveInboxItemFile(Path(directory_, guid).UTF8String, payload, key_);
        }
    }

private:
    ClipboardPersistence::SealKey key_{};
    NSString* directory_ = nil;
};

inline void Prune(NSSet<NSString*>* keeping) {
    NSString* directory = Directory();
    if (directory == nil) {
        return;
    }
    NSFileManager* files = NSFileManager.defaultManager;
    for (NSString* name in [files contentsOfDirectoryAtPath:directory error:nil]) {
        if (![keeping containsObject:name.stringByDeletingPathExtension]) {
            [files removeItemAtPath:[directory stringByAppendingPathComponent:name] error:nil];
        }
    }
}

}  // namespace WidgetStash
