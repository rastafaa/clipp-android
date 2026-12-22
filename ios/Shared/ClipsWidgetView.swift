//
//  ClipsWidgetView.swift
//  Clipp
//
//  The widget's look, shared so debug builds of the app can show it for screenshots.
//

#if DEBUG || CLIPP_WIDGET
import SwiftUI
import UIKit
import WidgetKit

@available(iOS 17.0, *)
struct ClipsWidgetView<RefreshButton: View>: View {
    let snapshot: WidgetSnapshot
    let family: WidgetFamily
    @ViewBuilder let refreshButton: RefreshButton

    var body: some View {
        if let newest = snapshot.clips.first {
            switch family {
            case .accessoryRectangular:
                AccessoryClip(clip: newest).widgetURL(newest.copyURL)
            case .systemSmall:
                SmallClip(clip: newest) { refreshButton }.widgetURL(newest.copyURL)
            case .systemMedium:
                ClipList(snapshot: snapshot, rows: 3) { refreshButton }
            default:
                ClipList(snapshot: snapshot, rows: 7) { refreshButton }
            }
        } else {
            EmptyClips(isAccessory: family == .accessoryRectangular) { refreshButton }
        }
    }
}

@available(iOS 17.0, *)
private struct ClipList<RefreshButton: View>: View {
    let snapshot: WidgetSnapshot
    let rows: Int
    @ViewBuilder let refreshButton: RefreshButton

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Text("Clipboard")
                    .font(.footnote.weight(.semibold))
                Spacer()
                if let synced = snapshot.synced {
                    Text(synced, style: .time)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel(Text("Updated \(synced, style: .time)"))
                }
                refreshButton
            }

            ForEach(0..<rows, id: \.self) { index in
                Group {
                    if index < snapshot.clips.count {
                        ClipRow(clip: snapshot.clips[index])
                    } else {
                        Color.clear
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}

@available(iOS 17.0, *)
private struct ClipRow: View {
    let clip: WidgetClip

    var body: some View {
        Link(destination: clip.copyURL) {
            HStack(spacing: 10) {
                ClipIcon(clip: clip)
                    .frame(width: 26, height: 26)
                Text(clip.title)
                    .font(.subheadline)
                    .lineLimit(1)
                    .privacySensitive()
                Spacer(minLength: 8)
                Text(clip.date, style: .time)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .foregroundStyle(Color.primary)
            .contentShape(Rectangle())
        }
        .accessibilityHint("Copies this item")
    }
}

@available(iOS 17.0, *)
private struct SmallClip<RefreshButton: View>: View {
    let clip: WidgetClip
    @ViewBuilder let refreshButton: RefreshButton

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: clip.symbolName)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                refreshButton
            }

            if let image = clip.thumbnailImage {
                Color.clear
                    .overlay { Image(uiImage: image).resizable().scaledToFill() }
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .privacySensitive()
            } else {
                Text(clip.title)
                    .font(.subheadline)
                    .privacySensitive()
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }

            Text(clip.device)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .accessibilityHint("Copies this item")
    }
}

@available(iOS 17.0, *)
private struct AccessoryClip: View {
    let clip: WidgetClip

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Label(clip.device, systemImage: clip.symbolName)
                .font(.caption2.weight(.semibold))
                .lineLimit(1)
            Text(clip.title)
                .font(.caption)
                .lineLimit(2)
                .privacySensitive()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

@available(iOS 17.0, *)
private struct EmptyClips<RefreshButton: View>: View {
    let isAccessory: Bool
    @ViewBuilder let refreshButton: RefreshButton

    var body: some View {
        if isAccessory {
            Label("No recent clips", systemImage: "tray")
                .font(.caption)
        } else {
            VStack(spacing: 8) {
                Image(systemName: "tray")
                    .font(.title2)
                    .foregroundStyle(.secondary)
                Text("No recent clips")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                refreshButton
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

private struct ClipIcon: View {
    let clip: WidgetClip

    var body: some View {
        RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(.quaternary)
            .overlay {
                if let image = clip.thumbnailImage {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    Image(systemName: clip.symbolName)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
}

private extension WidgetClip {
    var title: String { kind == .image ? "Image" : preview }

    var symbolName: String {
        switch kind {
        case .text: "text.alignleft"
        case .privateText: "lock.fill"
        case .link: "link"
        case .image: "photo"
        }
    }

    var thumbnailImage: UIImage? { thumbnail.flatMap(UIImage.init(data:)) }
}
#endif
