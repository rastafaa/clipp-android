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
    // As many as the largest widget shows, and one to spare.
    static let clipCount = 8

    func placeholder(in context: Context) -> ClipsEntry {
        ClipsEntry(date: Date(), snapshot: .sample)
    }

    func getSnapshot(in context: Context, completion: @escaping (ClipsEntry) -> Void) {
        let stored = WidgetSnapshot.load()
        completion(ClipsEntry(date: Date(), snapshot: context.isPreview && stored.clips.isEmpty ? .sample : stored))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ClipsEntry>) -> Void) {
        ClipRefresher.refresh(limit: Self.clipCount, reuseWithin: 60) { snapshot in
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
        _ = await ClipRefresher.refresh(limit: ClipsProvider.clipCount)
        return .result()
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
