#import "ClippWidgetBridge.h"

#include "../../src/ClipboardActivityStore.h"
#include "../../src/ClipboardPersistence.h"
#include "../../src/CryptoChannel.h"
#include "../../src/KeyManager.h"
#include "../../src/LocalPeerName.h"
#include "../../src/OneShotPeer.h"
#include "../../src/Settings.h"
#include "../Shared/WidgetStash.h"

#include <sodium.h>

#include <signal.h>
#include <chrono>
#include <memory>
#include <string>
#include <utility>

// Item classification (link / private / image, and masking) comes from the same code
// the app's own list uses.
#include "../../src/ClipboardActivityStore.cpp"
#include "../../src/ClipboardActivityDisplay.cpp"

extern Settings g_settings;
extern KeyManager g_keyManager;

namespace {

// Widget extensions are killed at ~30 MB. Receiving, sealing and thumbnailing an item
// takes several times its size.
constexpr uint32_t kMaxItemBytes = 2u * 1024u * 1024u;
constexpr auto kBrowseFor = std::chrono::milliseconds(2500);
constexpr auto kIoIdle = std::chrono::seconds(5);

NSString* ToNSString(const std::wstring& value) {
    return [[NSString alloc] initWithBytes:value.data()
                                    length:value.size() * sizeof(wchar_t)
                                  encoding:NSUTF32LittleEndianStringEncoding] ?: @"";
}

bool KindOf(ClipboardActivityPayloadKind kind, CLPPeerClipKind& out) {
    switch (kind) {
    case ClipboardActivityPayloadKind::Text:        out = CLPPeerClipKindText; return true;
    case ClipboardActivityPayloadKind::PrivateText: out = CLPPeerClipKindPrivateText; return true;
    case ClipboardActivityPayloadKind::Link:        out = CLPPeerClipKindLink; return true;
    case ClipboardActivityPayloadKind::Image:       out = CLPPeerClipKindImage; return true;
    default:                                        return false;  // nothing to copy
    }
}

void Stash(const ClipboardPayload& payload, NSString* directory, NSString* guid,
           const ClipboardPersistence::SealKey& key) {
    NSString* path = [directory stringByAppendingPathComponent:[guid stringByAppendingString:@".bin"]];
    if (![NSFileManager.defaultManager fileExistsAtPath:path]) {
        ClipboardPersistence::SaveInboxItemFile(path.UTF8String, payload, key);
    }
}

}  // namespace

@interface CLPPeerClip ()

@property(nonatomic, copy, readwrite) NSString* eventGuid;
@property(nonatomic, copy, readwrite) NSString* deviceName;
@property(nonatomic, copy, readwrite) NSDate* timestamp;
@property(nonatomic, assign, readwrite) CLPPeerClipKind kind;
@property(nonatomic, assign, readwrite) BOOL fromThisDevice;
@property(nonatomic, copy, readwrite) NSString* previewText;
@property(nonatomic, copy, nullable, readwrite) NSData* imageData;

- (instancetype)initEmpty NS_DESIGNATED_INITIALIZER;

@end

@implementation CLPPeerClip

- (instancetype)initEmpty {
    return [super init];
}

@end

@implementation CLPPeerClipFetcher

+ (CLPPeerFetchResult)fetchWithLimit:(NSInteger)limit
                              onClip:(void (NS_NOESCAPE ^)(CLPPeerClip*))onClip {
    HostId localHostId;
    if (sodium_init() < 0 || !g_keyManager.HaveNetworkKey() || !g_settings.ensureHostID(localHostId)) {
        return CLPPeerFetchResultUnpaired;
    }
    signal(SIGPIPE, SIG_IGN);

    ClipboardPersistence::SealKey key{};
    NSString* stash = WidgetStash::SealKey(key) ? WidgetStash::Directory() : nil;
    if (stash != nil
        && ![NSFileManager.defaultManager createDirectoryAtPath:stash
                                    withIntermediateDirectories:YES
                                                     attributes:nil
                                                          error:nil]) {
        stash = nil;
    }

    const std::string localName = clipp::GetLocalPeerDisplayName("iPhone", CryptoChannel::HOSTNAME_MAX_BYTES);
    const RecentBatch::Request request{ static_cast<uint8_t>(limit), kMaxItemBytes };
    const auto result = OneShot::FetchRecent(request, localHostId, localName, kBrowseFor, kIoIdle,
        [&](ClipboardPayload&& received) {
            @autoreleasepool {
                auto payload = std::make_shared<const ClipboardPayload>(std::move(received));
                ClipboardActivityStore store;
                const auto display = store.DisplayItem(store.Add(payload));
                CLPPeerClipKind kind;
                if (!display || !KindOf(display->kind, kind)) {
                    return;
                }
                CLPPeerClip* clip = [[CLPPeerClip alloc] initEmpty];
                clip.eventGuid = WidgetStash::GuidHex(payload->meta.eventGuid);
                clip.deviceName = ToNSString(display->deviceName);
                clip.timestamp = [NSDate dateWithTimeIntervalSince1970:payload->meta.timestamp / 1000.0];
                clip.kind = kind;
                clip.fromThisDevice = display->direction == ClipboardActivityDirection::Outgoing;
                clip.previewText = ToNSString(display->previewText);
                if (display->imageData) {
                    // No copy: onClip is synchronous and `payload` outlives it.
                    clip.imageData = [NSData dataWithBytesNoCopy:const_cast<unsigned char*>(display->imageData->data())
                                                          length:display->imageData->size()
                                                    freeWhenDone:NO];
                }
                onClip(clip);
                clip.imageData = nil;
                if (stash != nil) {
                    Stash(*payload, stash, clip.eventGuid, key);
                }
            }
        });
    sodium_memzero(key.data(), key.size());

    switch (result) {
    case OneShot::RecentFetch::Batch:       return CLPPeerFetchResultBatch;
    case OneShot::RecentFetch::Newest:      return CLPPeerFetchResultNewest;
    case OneShot::RecentFetch::Unreachable: return CLPPeerFetchResultUnreachable;
    }
    return CLPPeerFetchResultUnreachable;
}

+ (void)pruneStashKeeping:(NSSet<NSString*>*)eventGuids {
    NSString* stash = WidgetStash::Directory();
    if (stash == nil) {
        return;
    }
    NSFileManager* files = NSFileManager.defaultManager;
    for (NSString* name in [files contentsOfDirectoryAtPath:stash error:nil]) {
        if (![eventGuids containsObject:name.stringByDeletingPathExtension]) {
            [files removeItemAtPath:[stash stringByAppendingPathComponent:name] error:nil];
        }
    }
}

+ (NSTimeInterval)historyMaxAge {
    return static_cast<NSTimeInterval>(g_settings.clipboardHistoryMaxAgeSeconds());
}

@end
