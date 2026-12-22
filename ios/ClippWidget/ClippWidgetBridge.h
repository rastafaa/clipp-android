#import <Foundation/Foundation.h>

#import "../../src/platform/ios/SigningIdentity.h"

NS_ASSUME_NONNULL_BEGIN

NS_SWIFT_NAME(PeerClipKind)
typedef NS_ENUM(NSInteger, CLPPeerClipKind) {
    CLPPeerClipKindText,
    CLPPeerClipKindPrivateText,
    CLPPeerClipKindLink,
    CLPPeerClipKindImage,
};

NS_SWIFT_NAME(PeerClip)
@interface CLPPeerClip : NSObject

@property(nonatomic, copy, readonly) NSString* eventGuid;
@property(nonatomic, copy, readonly) NSString* deviceName;
@property(nonatomic, copy, readonly) NSDate* timestamp;
@property(nonatomic, assign, readonly) CLPPeerClipKind kind;
@property(nonatomic, assign, readonly) BOOL fromThisDevice;
// Already masked for private text.
@property(nonatomic, copy, readonly) NSString* previewText;
// Encoded PNG/JPEG for images. Large: drop it as soon as a thumbnail is made.
@property(nonatomic, copy, nullable, readonly) NSData* imageData;

- (instancetype)init NS_UNAVAILABLE;

@end

NS_SWIFT_NAME(PeerFetchResult)
typedef NS_ENUM(NSInteger, CLPPeerFetchResult) {
    CLPPeerFetchResultUnpaired,
    CLPPeerFetchResultUnreachable,
    // Only older peers answered, with at most their newest text item.
    CLPPeerFetchResultNewest,
    // A peer served its newest items.
    CLPPeerFetchResultBatch,
};

NS_SWIFT_NAME(PeerClipFetcher)
@interface CLPPeerClipFetcher : NSObject

// Blocks on the local network for up to a few seconds: never call on the main thread.
// `onClip` runs on the calling thread, one item at a time.
+ (CLPPeerFetchResult)fetchWithLimit:(NSInteger)limit
                              onClip:(void (NS_NOESCAPE ^)(CLPPeerClip* clip))onClip NS_SWIFT_NAME(fetch(limit:onClip:));

// Deletes stashed payloads for clips the widget no longer shows.
+ (void)pruneStashKeeping:(NSSet<NSString*>*)eventGuids NS_SWIFT_NAME(pruneStash(keeping:));

// The user's history age limit, which the widget honors too. 0 = no limit.
+ (NSTimeInterval)historyMaxAge;

@end

NS_ASSUME_NONNULL_END
