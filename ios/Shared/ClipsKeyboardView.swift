//
//  ClipsKeyboardView.swift
//  Clipp
//
//  The keyboard's look, shared so debug builds of the app can show it for screenshots.
//

#if DEBUG || CLIPP_KEYBOARD
import SwiftUI
import UIKit

@available(iOS 17.0, *)
struct ClipsKeyboardView: View {
    enum Key {
        case nextKeyboard, space, delete, enter
    }

    // What came of tapping a clip, shown on it for a moment.
    struct Feedback: Equatable {
        let clipID: String
        let text: String
        let symbolName: String

        static func copied(_ id: String) -> Self { .init(clipID: id, text: "Copied, now paste", symbolName: "checkmark") }
        static func missing(_ id: String) -> Self { .init(clipID: id, text: "Open Clipp to copy", symbolName: "arrow.up.forward.app") }
    }

    let clips: [WidgetClip]
    var hasFullAccess = true
    // iPhones without a Home button draw their own next-keyboard key.
    var showsNextKeyboard = false
    var feedback: Feedback?
    let onClip: (WidgetClip) -> Void
    let onKey: (Key) -> Void

    var body: some View {
        VStack(spacing: 8) {
            Group {
                if !hasFullAccess {
                    Notice(
                        symbolName: "lock.open",
                        title: "Allow Full Access to see your clips",
                        detail: "Settings › Apps › Clipp › Keyboards"
                    )
                } else if clips.isEmpty {
                    Notice(symbolName: "tray", title: "No recent clips", detail: "Copy something on any of your devices")
                } else {
                    grid
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            keys
        }
        .padding(.top, 8)
        .padding(.bottom, 4)
    }

    private var grid: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 8)], spacing: 8) {
                ForEach(clips) { clip in
                    Button { onClip(clip) } label: {
                        ClipCard(clip: clip, feedback: feedback?.clipID == clip.id ? feedback : nil)
                    }
                    .buttonStyle(PressableStyle())
                    .accessibilityHint(clip.kind == .image ? "Copies this image" : "Types this text")
                }
            }
            .padding(.horizontal, 8)
        }
        .clipShape(Rectangle())
    }

    private var keys: some View {
        HStack(spacing: 6) {
            if showsNextKeyboard {
                key(.nextKeyboard, "globe", "Next keyboard").frame(width: 52)
            }
            key(.space, "space", "Space")
            key(.delete, "delete.left", "Delete")
                .buttonRepeatBehavior(.enabled)
                .frame(width: 64)
            key(.enter, "return", "Return").frame(width: 64)
        }
        .frame(height: 44)
        .padding(.horizontal, 8)
    }

    private func key(_ key: Key, _ symbolName: String, _ label: LocalizedStringKey) -> some View {
        Button { onKey(key) } label: {
            Image(systemName: symbolName)
                .font(.body)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(label)
    }
}

@available(iOS 17.0, *)
private struct ClipCard: View {
    let clip: WidgetClip
    let feedback: ClipsKeyboardView.Feedback?

    private static let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)

    // The scheme would take up a line of its own.
    private var preview: String {
        clip.kind == .link ? clip.preview.replacing(#/^https?://(www\.)?/#, with: "") : clip.preview
    }

    var body: some View {
        Group {
            if let feedback {
                Label(feedback.text, systemImage: feedback.symbolName)
                    .font(.footnote.weight(.semibold))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if clip.kind == .image {
                Color.clear.overlay {
                    if let image = clip.thumbnailImage {
                        Image(uiImage: image).resizable().scaledToFill()
                    } else {
                        Image(systemName: clip.symbolName).foregroundStyle(.secondary)
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text(preview)
                        .font(.footnote)
                        .lineLimit(2, reservesSpace: true)
                        .multilineTextAlignment(.leading)
                    Label(clip.device, systemImage: clip.symbolName)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .padding(10)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .frame(height: 72)
        .background(.background.secondary, in: Self.shape)
        .clipShape(Self.shape)
        .contentShape(Self.shape)
        .animation(.snappy(duration: 0.2), value: feedback)
    }
}

@available(iOS 17.0, *)
private struct Notice: View {
    let symbolName: String
    let title: LocalizedStringKey
    let detail: LocalizedStringKey

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: symbolName)
                .font(.title2)
                .foregroundStyle(.secondary)
            Text(title)
                .font(.subheadline.weight(.semibold))
            Text(detail)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 24)
    }
}

private struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(Color.primary)
            .opacity(configuration.isPressed ? 0.5 : 1)
    }
}
#endif
