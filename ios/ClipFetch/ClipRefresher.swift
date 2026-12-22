//
//  ClipRefresher.swift
//  Clipp
//
//  Brings the shared snapshot up to date from an extension, without the app running.
//

import Foundation

enum ClipRefresher {
    private static let queue = DispatchQueue(label: "clipp.refresh", qos: .userInitiated)

    // Pulls the newest `limit` clips from nearby devices, unless the app or another
    // extension did within the last `reuseWithin` seconds.
    static func refresh(limit: Int, reuseWithin: TimeInterval = 0, completion: @escaping @Sendable (WidgetSnapshot) -> Void) {
        queue.async {
            let stored = WidgetSnapshot.load()
            if let checked = stored.checked, abs(checked.timeIntervalSinceNow) < reuseWithin {
                completion(stored)
                return
            }
            completion(fetch(limit: limit))
        }
    }

    static func refresh(limit: Int) async -> WidgetSnapshot {
        await withCheckedContinuation { continuation in
            refresh(limit: limit) { continuation.resume(returning: $0) }
        }
    }

    private static func fetch(limit: Int) -> WidgetSnapshot {
        var incoming: [String: WidgetClip] = [:]
        let result = PeerClipFetcher.fetch(limit: limit) { clip in
            incoming[clip.eventGuid] = WidgetClip(clip)
        }
        if result == .unpaired {
            // The clips belonged to a group this phone has left.
            let empty = WidgetSnapshot()
            empty.save()
            return empty
        }

        // Reload: the app may have published while the network was busy.
        var snapshot = WidgetSnapshot.load()
        let now = Date()
        snapshot.checked = now
        if result == .batch || result == .newest {
            snapshot.synced = now
        }
        snapshot.merge(
            Array(incoming.values),
            from: result == .batch ? .peerBatch : .partial,
            maxAge: PeerClipFetcher.historyMaxAge(),
            now: now
        )
        snapshot.save()
        PeerClipFetcher.pruneStash(keeping: Set(snapshot.clips.map(\.id)))
        return snapshot
    }
}

private extension WidgetClip {
    init(_ clip: PeerClip) {
        let kind: Kind = switch clip.kind {
        case .privateText: .privateText
        case .link: .link
        case .image: .image
        default: .text
        }
        self.init(
            id: clip.eventGuid,
            kind: kind,
            device: clip.deviceName,
            date: clip.timestamp,
            preview: String(clip.previewText.prefix(Self.previewLimit)),
            fromThisDevice: clip.fromThisDevice,
            thumbnail: clip.imageData.flatMap { ImageThumbnail.jpeg(from: $0, maxPixelSize: Self.thumbnailPixels) }
        )
    }
}
