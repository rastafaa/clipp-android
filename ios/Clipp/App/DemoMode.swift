//
//  DemoMode.swift
//  Clipp
//
//  Debug builds launched with -ClippDemo show sample items instead of the setup
//  screen, with -ClippDemoImage an open image as well (-ClippDemoSideways turns the
//  phone too), and with -ClippDemoWidget or -ClippDemoKeyboard the extensions' layouts. CI takes its screenshots this way.
//

#if DEBUG
import SwiftUI
import WidgetKit

enum DemoMode {
    static let isOn = has("-ClippDemo") || opensImage
    static let opensImage = has("-ClippDemoImage") || isSideways
    static let isSideways = has("-ClippDemoSideways")
    static let showsWidget = has("-ClippDemoWidget")
    static let showsKeyboard = has("-ClippDemoKeyboard")

    private static func has(_ argument: String) -> Bool {
        ProcessInfo.processInfo.arguments.contains(argument)
    }

    static func follow(_ show: (WidgetSnapshot) -> Void) async {
        let start = Date()
        ClipboardActivityBridge.addDemoItems()
        WidgetPublisher().publish(
            ClipboardActivityBridge.recentItems().sorted { $0.timestamp > $1.timestamp },
            from: .complete
        )
        // Earlier launches left a snapshot behind; wait for this one's.
        var snapshot = WidgetSnapshot()
        while !Task.isCancelled, (snapshot.synced ?? .distantPast) < start {
            try? await Task.sleep(nanoseconds: 250_000_000)
            snapshot = WidgetSnapshot.load()
        }
        show(snapshot)
    }
}

@available(iOS 17.0, *)
struct DemoWidgetGallery: View {
    @State private var snapshot = WidgetSnapshot()

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                widget(.systemSmall, width: 170, height: 170)
                widget(.systemMedium, width: 364, height: 170)
                widget(.systemLarge, width: 364, height: 382)
            }
            .padding(.vertical, 24)
            .frame(maxWidth: .infinity)
        }
        .background(Color(.systemGray3))
        .task { await DemoMode.follow { snapshot = $0 } }
    }

    private func widget(_ family: WidgetFamily, width: CGFloat, height: CGFloat) -> some View {
        ClipsWidgetView(snapshot: snapshot, family: family) {
            Image(systemName: "arrow.clockwise")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(width: 24, height: 24)
        }
        .padding(16)
        .frame(width: width, height: height)
        .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}

@available(iOS 17.0, *)
struct DemoKeyboardGallery: View {
    @State private var snapshot = WidgetSnapshot()

    var body: some View {
        VStack(spacing: 0) {
            Spacer()
            ClipsKeyboardView(clips: snapshot.clips, onClip: { _ in }, onKey: { _ in })
                .frame(height: 290)
                .background(Color(.systemGray5))
        }
        .task { await DemoMode.follow { snapshot = $0 } }
    }
}
#endif
