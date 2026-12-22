//
//  WidgetPublisher.swift
//  Clipp
//
//  Hands the newest clips to the widget and the keyboard while the app is running. With
//  the app closed, they fetch from nearby devices themselves.
//

import Foundation
import WidgetKit

@MainActor
final class WidgetPublisher {
    private var pending: Task<Void, Never>?

    // A sync delivers items in bursts, so wait for them to settle.
    func publish(_ items: [ClipboardActivityItem], from source: WidgetSnapshot.Source) {
        pending?.cancel()
        let newest = items.compactMap(Draft.init).prefix(WidgetSnapshot.limit)
        pending = Task.detached(priority: .utility) {
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard !Task.isCancelled else { return }
            Self.write(Array(newest), from: source)
        }
    }

    nonisolated private static func write(_ drafts: [Draft], from source: WidgetSnapshot.Source) {
        var snapshot = WidgetSnapshot.load()
        let before = snapshot.clips
        let thumbnails = Dictionary(before.map { ($0.id, $0.thumbnail) }, uniquingKeysWith: { first, _ in first })

        snapshot.merge(drafts.map { draft in
            var clip = draft.clip
            clip.thumbnail = (thumbnails[clip.id] ?? nil) ?? draft.imageData.flatMap {
                ImageThumbnail.jpeg(from: $0, maxPixelSize: WidgetClip.thumbnailPixels)
            }
            return clip
        }, from: source)

        let now = Date()
        let wasStale = now.timeIntervalSince(snapshot.synced ?? .distantPast) > 60
        if source == .complete {
            snapshot.synced = now
            snapshot.checked = now
        }
        snapshot.save()
        ClipboardActivityBridge.stash(eventGuids: snapshot.clips.map(\.id))
        if snapshot.clips != before || (source == .complete && wasStale) {
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    // What the background work needs from an item, minus the thumbnail.
    nonisolated private struct Draft: Sendable {
        let clip: WidgetClip
        let imageData: Data?

        init?(_ item: ClipboardActivityItem) {
            let kind: WidgetClip.Kind
            switch item.kind {
            case .text: kind = .text
            case .privateText: kind = .privateText
            case .link: kind = .link
            case .image: kind = .image
            default: return nil
            }
            clip = WidgetClip(
                id: item.eventGuid,
                kind: kind,
                device: item.deviceName,
                date: item.timestamp,
                preview: String(item.previewText.prefix(WidgetClip.previewLimit)),
                fromThisDevice: item.isOutgoing
            )
            imageData = item.imageData
        }
    }
}
