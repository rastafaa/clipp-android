import AppIntents
import SwiftUI
import WidgetKit

@main
struct ClippWidgetBundle: WidgetBundle {
    var body: some Widget {
        ClipsWidget()
    }
}

struct ClipsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "RecentClips", provider: ClipsProvider()) { entry in
            ClipsEntryView(entry: entry)
                .containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("Recent Clips")
        .description("Your latest clipboard items. Tap one to copy it.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular])
    }
}

private struct ClipsEntryView: View {
    let entry: ClipsEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        ClipsWidgetView(snapshot: entry.snapshot, family: family) {
            Button(intent: RefreshClipsIntent()) {
                Image(systemName: "arrow.clockwise")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Refresh")
        }
    }
}

struct ClipsEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
}

struct ClipsProvider: TimelineProvider {
    // iOS grants a widget roughly 40-70 refreshes a day, so in practice this is a
    // floor: expect every 15-60 minutes, more often for widgets that get looked at.
    private static let refreshInterval: TimeInterval = 15 * 60

    func placeholder(in context: Context) -> ClipsEntry {
        ClipsEntry(date: Date(), snapshot: .sample)
    }

    func getSnapshot(in context: Context, completion: @escaping (ClipsEntry) -> Void) {
        let stored = WidgetSnapshot.load()
        completion(ClipsEntry(date: Date(), snapshot: context.isPreview && stored.clips.isEmpty ? .sample : stored))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ClipsEntry>) -> Void) {
        ClipRefresher.refresh(force: false) { snapshot in
            let now = Date()
            completion(Timeline(
                entries: [ClipsEntry(date: now, snapshot: snapshot)],
                policy: .after(now.addingTimeInterval(Self.refreshInterval))
            ))
        }
    }
}

// Taps on this don't count against the refresh budget. WidgetKit reloads the timeline
// when perform() returns, which then reuses the snapshot just fetched.
struct RefreshClipsIntent: AppIntent {
    static let title: LocalizedStringResource = "Refresh Clips"
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        await withCheckedContinuation { continuation in
            ClipRefresher.refresh(force: true) { _ in continuation.resume() }
        }
        return .result()
    }
}

enum ClipRefresher {
    private static let queue = DispatchQueue(label: "clipp.widget.refresh", qos: .userInitiated)
    private static let reuseWithin: TimeInterval = 60

    // Pulls from nearby devices, unless the app or another widget just did.
    static func refresh(force: Bool, completion: @escaping @Sendable (WidgetSnapshot) -> Void) {
        queue.async {
            let stored = WidgetSnapshot.load()
            if !force, let checked = stored.checked, abs(checked.timeIntervalSinceNow) < reuseWithin {
                completion(stored)
                return
            }
            completion(fetch())
        }
    }

    private static func fetch() -> WidgetSnapshot {
        var incoming: [String: WidgetClip] = [:]
        let result = PeerClipFetcher.fetch(limit: WidgetSnapshot.limit) { clip in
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

private extension WidgetSnapshot {
    static let sample: WidgetSnapshot = {
        let now = Date()
        func clip(_ id: Int, _ kind: WidgetClip.Kind, _ preview: String) -> WidgetClip {
            WidgetClip(id: "\(id)", kind: kind, device: "MacBook", date: now.addingTimeInterval(-300 * Double(id)),
                       preview: preview, fromThisDevice: false, thumbnail: nil)
        }
        return WidgetSnapshot(clips: [
            clip(1, .text, "Meeting moved to 3:30, room 4B"),
            clip(2, .link, "https://example.com/tickets"),
            clip(3, .privateText, "••••••••"),
            clip(4, .text, "14 Orchard Lane, Springfield"),
        ], synced: now, checked: now)
    }()
}
