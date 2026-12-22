#include <doctest/doctest.h>

#include "RecentBatch.h"

#include <memory>
#include <vector>

namespace {

std::shared_ptr<const ClipboardPayload> MakePayload(uint8_t id, size_t bytes) {
    auto payload = std::make_shared<ClipboardPayload>();
    payload->meta.formatId = CLIPP_FORMAT_PNG;
    payload->meta.eventGuid[0] = id;
    payload->SetEncodedBytes(std::vector<unsigned char>(bytes, 0xAB));
    return payload;
}

std::vector<int> Ids(const std::vector<std::shared_ptr<const ClipboardPayload>>& items) {
    std::vector<int> ids;
    for (const auto& item : items) {
        ids.push_back(item->meta.eventGuid[0]);
    }
    return ids;
}

}  // namespace

TEST_CASE("recent batch request round-trips and is bounded") {
    const auto body = RecentBatch::Encode({ 8, 0x01020304u });
    const auto decoded = RecentBatch::TryDecode(body.data(), body.size());
    REQUIRE(decoded);
    CHECK(decoded->maxItems == 8);
    CHECK(decoded->maxItemBytes == 0x01020304u);

    const auto greedy = RecentBatch::Encode({ 255, 1 });
    CHECK(RecentBatch::TryDecode(greedy.data(), greedy.size())->maxItems == RecentBatch::kMaxItems);

    CHECK_FALSE(RecentBatch::TryDecode(body.data(), body.size() - 1));
    CHECK_FALSE(RecentBatch::TryDecode(nullptr, 0));
}

TEST_CASE("recent batch keeps the newest items that fit, oldest first") {
    const std::vector<std::shared_ptr<const ClipboardPayload>> items = {
        MakePayload(1, 10), MakePayload(2, 10), nullptr, MakePayload(3, 5000), MakePayload(4, 10),
    };
    // 3 is too big; it must not hide the older 2 behind it.
    CHECK(Ids(RecentBatch::Select(items, { 2, 100 })) == std::vector<int>{ 2, 4 });
    CHECK(Ids(RecentBatch::Select(items, { 10, 5000 })) == std::vector<int>{ 1, 2, 3, 4 });
    CHECK(RecentBatch::Select(items, { 0, 5000 }).empty());
    CHECK(RecentBatch::Select({}, { 5, 5000 }).empty());
}
