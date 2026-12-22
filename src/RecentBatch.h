#pragma once

#include "ClipboardPayload.h"

#include <algorithm>
#include <array>
#include <cstddef>
#include <cstdint>
#include <memory>
#include <optional>
#include <vector>

// The "RCNB" request: a one-shot client (the iOS widget) asking a peer for its
// newest few clipboard items, images included. It exists next to RCNT/SYNC
// because neither fits: RCNT is one text item, and SYNC is only served on
// connections the PEER dialed, with no per-item size bound. A widget extension
// has ~30 MB of memory in total, so the requester states what it can hold.
//
// Request body:  u8 maxItems | u32 maxItemBytes (big-endian)
// Response:      0..maxItems CLIP frames, oldest first, flagged SYNC_REPLAY
//                (history, not a live copy), then EOSY.
//
// Gated by CryptoChannel::CAP0_SERVES_RECENT_BATCH.
namespace RecentBatch {

inline constexpr size_t kRequestBytes = 5;
// Server-side ceiling, whatever the client asks for.
inline constexpr uint8_t kMaxItems = 32;

struct Request {
    uint8_t maxItems = 0;
    uint32_t maxItemBytes = 0;
};

inline std::array<unsigned char, kRequestBytes> Encode(const Request& request) {
    return {
        request.maxItems,
        static_cast<unsigned char>(request.maxItemBytes >> 24),
        static_cast<unsigned char>(request.maxItemBytes >> 16),
        static_cast<unsigned char>(request.maxItemBytes >> 8),
        static_cast<unsigned char>(request.maxItemBytes),
    };
}

inline std::optional<Request> TryDecode(const unsigned char* body, size_t size) {
    if (body == nullptr || size != kRequestBytes) {
        return std::nullopt;
    }
    Request request;
    request.maxItems = (std::min)(body[0], kMaxItems);
    request.maxItemBytes = (static_cast<uint32_t>(body[1]) << 24) | (static_cast<uint32_t>(body[2]) << 16)
        | (static_cast<uint32_t>(body[3]) << 8) | static_cast<uint32_t>(body[4]);
    return request;
}

// Picks the newest items that fit. `chronological` is oldest-first, the order
// ClipboardActivityStore::ItemsSince returns; so is the result. An oversized
// item is skipped rather than ending the scan, so one big image can't hide the
// text behind it.
inline std::vector<std::shared_ptr<const ClipboardPayload>> Select(
    const std::vector<std::shared_ptr<const ClipboardPayload>>& chronological, const Request& request) {
    std::vector<std::shared_ptr<const ClipboardPayload>> picked;
    for (auto it = chronological.rbegin(); it != chronological.rend() && picked.size() < request.maxItems; ++it) {
        if (*it && (*it)->EncodedBytes().size() <= request.maxItemBytes) {
            picked.push_back(*it);
        }
    }
    std::reverse(picked.begin(), picked.end());
    return picked;
}

}  // namespace RecentBatch
