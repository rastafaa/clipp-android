//
//  ContentView.swift
//  Clipp
//
//  Created by Marton Anka on 5/23/26.
//

import SwiftUI
import Combine
import UIKit

enum MainTab: Hashable {
    case clipboard
    case registers
}

struct ContentView: View {
    var body: some View {
        GeometryReader { proxy in
            MainView(isUpright: proxy.size.height > proxy.size.width)
        }
        // Otherwise typing a register name would make an upright screen look sideways.
        .ignoresSafeArea(.keyboard)
    }
}

private struct MainView: View {
    let isUpright: Bool

    @StateObject private var clipboardStream = ClipboardStreamViewModel()
    @StateObject private var registersModel = RegistersViewModel()
    @StateObject private var imageSaver = ImageSaver()
    @State private var widgetPublisher = WidgetPublisher()

    @State private var selectedTab: MainTab = .clipboard
    @State private var activePanel: AppPanel?
    // The open item, by id, so it stays open across folding, renames and re-shares.
    @State private var inspectedClipID: String?
    @State private var inspectedRegisterName: String?
    @State private var didCheckInitialNetworkKey = false
    @AppStorage("clipp.didCompleteWelcome") private var didCompleteWelcome = false
    @State private var showWelcome = false
    @State private var networkIndicatorMode: NetworkIndicatorMode = .ok
    @State private var networkTrafficState = NetworkTrafficState()

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    // Regular width is an unfolded iPhone Duo, an iPad, or a large iPhone on its side.
    private var isWide: Bool { horizontalSizeClass == .regular }

    // Sideways, open items get their own pane. Upright, two panes would both be too
    // narrow, so clips fill the width as a grid and open in a sheet.
    private var showsPane: Bool { isWide && !isUpright }
    private var showsGrid: Bool { isWide && isUpright }
    // showsPane for a closing sheet: its binding still holds the layout it opened in.
    @State private var paneIsShown = false

    var body: some View {
        layout
            .sheet(item: $activePanel) { panel in
                AppPanelSheet(panel: panel) { destination in
                    activePanel = destination
                }
            }
            .sheet(item: sheetClip) { item in
                clipInspector(item, isSheet: true)
            }
            .sheet(item: sheetRegister) { item in
                registerInspector(item, isSheet: true)
            }
            .fullScreenCover(isPresented: $showWelcome, onDismiss: {
                if didCompleteWelcome {
                    activePanel = .network
                }
            }) {
                WelcomeView {
                    didCompleteWelcome = true
                    showWelcome = false
                }
            }
            .alert("Unable to Copy", isPresented: clipboardStream.copyErrorIsPresented) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(clipboardStream.copyErrorMessage ?? "The clipboard item could not be copied.")
            }
            .alert("Unable to Send", isPresented: clipboardStream.sendErrorIsPresented) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(clipboardStream.sendErrorMessage ?? "The clipboard could not be sent.")
            }
            .imageSaverAlert(imageSaver)
            .overlay(alignment: .top) {
                WidgetCopyToast(state: clipboardStream.widgetCopy)
                    .animation(.easeOut(duration: 0.2), value: clipboardStream.widgetCopy)
            }
            .onOpenURL { url in
                guard let guid = WidgetClip.eventGuid(fromCopyURL: url) else { return }
                copyFromWidget(guid)
            }
            .task {
                await showNetworkSetupIfNeeded()
            }
            .task {
                await pollNetworkIndicator()
            }
            .task {
                await pollNetworkTraffic()
            }
            .task {
                await observeClipboardActivity()
            }
            .task {
                await observeRegisters()
            }
            .onChange(of: showsPane) { paneIsShown = $0 }
            .onChange(of: selectedTab) { tab in
                if tab == .registers {
                    registersModel.refresh()
                }
            }
            .onChange(of: networkIndicatorMode) { _ in
                publishToWidget()
            }
    }

    // MARK: Layout

    // Not a NavigationSplitView: iOS 27 floats its list over the open item in portrait.
    // The main column is the same view in every shape, so folding and turning keep its state.
    private var layout: some View {
        HStack(spacing: 0) {
            NavigationStack {
                mainColumn
            }
            .frame(maxWidth: showsPane ? 380 : .infinity)

            if showsPane {
                Divider()
                    .ignoresSafeArea()
                NavigationStack {
                    detailPane
                }
            }
        }
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
    }

    private var mainColumn: some View {
        ZStack(alignment: .bottom) {
            if selectedTab == .clipboard {
                clipboardList

                Button {
                    clipboardStream.send()
                } label: {
                    SendBottomButton(state: clipboardStream.sendState)
                }
                .disabled(clipboardStream.sendState == .sending)
                .padding(.bottom, 18)
                .accessibilityLabel("Send Clipboard")
            } else {
                RegistersView(model: registersModel,
                              inspectedName: $inspectedRegisterName,
                              highlightedName: showsPane ? paneRegister?.name : nil)

                if let undoName = registersModel.undoName {
                    UndoRegisterBar(name: undoName) {
                        registersModel.undo()
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 18)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
        }
        .animation(.easeInOut(duration: 0.2), value: registersModel.undoName)
        .background(Color(.systemGroupedBackground))
        .navigationTitle(CLP_UI_APP_NAME)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                // Registers on the LEFT, matching the desktop popup's column
                // order (registers column left of the clipboard stream).
                Picker("View", selection: $selectedTab) {
                    Text("Registers").tag(MainTab.registers)
                    Text("Clipboard").tag(MainTab.clipboard)
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 240)
            }
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    activePanel = .network
                } label: {
                    NetworkToolbarIndicator(
                        mode: networkIndicatorMode,
                        sendingUntil: networkTrafficState.sendingUntil,
                        receivingUntil: networkTrafficState.receivingUntil
                    )
                }
                .foregroundStyle(.secondary)
                .accessibilityLabel(CLP_UI_NETWORK)
            }

            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    ForEach(AppPanel.allCases) { panel in
                        Button {
                            activePanel = panel
                        } label: {
                            Label(panel.title, systemImage: panel.symbolName)
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .frame(width: 28, height: 28)
                }
                .accessibilityLabel("Menu")
            }
        }
    }

    private var clipboardList: some View {
        ScrollViewReader { scrollProxy in
            ScrollView {
                LazyVStack(spacing: 18) {
                    if !clipboardStream.items.isEmpty {
                        Text(clipboardStream.items.first?.dayTitle ?? "Recent")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.top, 10)

                        if showsGrid {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 280), spacing: 12)], spacing: 12) {
                                ForEach(clipboardStream.items) { item in
                                    ClipboardTile(item: item, actions: actions(for: item))
                                }
                            }
                        } else {
                            ForEach(clipboardStream.items) { item in
                                ClipboardGroupView(
                                    item: item,
                                    isSelected: showsPane && paneClip?.id == item.id,
                                    actions: actions(for: item)
                                )
                            }
                        }
                    } else {
                        EmptyClipboardActivityView()
                            .padding(.top, 64)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 96)
            }
            // Copy re-shares relocate the item to the top; follow it
            // with a quick animated scroll instead of letting it
            // vanish from under the user's finger.
            .onChange(of: clipboardStream.revealItemID) { target in
                guard let target else { return }
                withAnimation(.easeOut(duration: 0.3)) {
                    scrollProxy.scrollTo(target, anchor: .top)
                }
                clipboardStream.revealItemID = nil
            }
        }
    }

    private func actions(for item: ClipboardStreamItem) -> ClipActions {
        ClipActions(
            isCopied: clipboardStream.copiedItemID == item.id,
            isSaved: imageSaver.savedID == item.id,
            onInspect: { inspectedClipID = item.id },
            onCopy: { clipboardStream.copy(item) },
            onSaveImage: { data in imageSaver.save(data, id: item.id) }
        )
    }

    // MARK: Open item

    private var inspectedClip: ClipboardStreamItem? {
        inspectedClipID.flatMap { id in clipboardStream.items.first { $0.id == id } }
    }

    private var inspectedRegister: RegisterRowItem? {
        inspectedRegisterName.flatMap { name in registersModel.registers.first { $0.name == name } }
    }

    // The pane shows the newest item until something is picked.
    private var paneClip: ClipboardStreamItem? {
        inspectedClip ?? clipboardStream.items.first { !$0.isPrivatePlaceholder }
    }

    private var paneRegister: RegisterRowItem? {
        inspectedRegister ?? registersModel.registers.first
    }

    private var sheetClip: Binding<ClipboardStreamItem?> {
        Binding(
            get: { showsPane || selectedTab != .clipboard ? nil : inspectedClip },
            // Gaining the pane also closes the sheet; the item then moves there.
            set: { if $0 == nil && !paneIsShown { inspectedClipID = nil } }
        )
    }

    private var sheetRegister: Binding<RegisterRowItem?> {
        Binding(
            get: { showsPane || selectedTab != .registers ? nil : inspectedRegister },
            set: { if $0 == nil && !paneIsShown { inspectedRegisterName = nil } }
        )
    }

    @ViewBuilder
    private var detailPane: some View {
        if selectedTab == .clipboard, let item = paneClip {
            clipInspector(item, isSheet: false)
                .id(item.id)
        } else if selectedTab == .registers, let item = paneRegister {
            registerInspector(item, isSheet: false)
                .id(item.name)
        } else {
            Image(systemName: selectedTab == .clipboard ? "doc.on.clipboard" : "tray.full")
                .font(.system(size: 44))
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(.systemGroupedBackground))
                .accessibilityHidden(true)
        }
    }

    private func clipInspector(_ item: ClipboardStreamItem, isSheet: Bool) -> some View {
        ClipboardInspector(
            item: item,
            isSheet: isSheet,
            isCopied: clipboardStream.copiedItemID == item.id,
            onCopy: { clipboardStream.copy(item) },
            onSaveToRegister: item.canSaveToRegister
                ? { name in
                    if let sourceID = item.activitySourceItem?.activityItemID {
                        registersModel.save(activityItemID: sourceID,
                                             name: name,
                                             markPrivate: item.carriesPrivate)
                    }
                }
                : nil
        )
    }

    private func registerInspector(_ item: RegisterRowItem, isSheet: Bool) -> some View {
        RegisterInspector(item: item, isSheet: isSheet, model: registersModel) { newName in
            if !isSheet {
                inspectedRegisterName = newName
            }
        }
    }

    // MARK: Widget

    private func copyFromWidget(_ guid: String) {
        activePanel = nil
        inspectedClipID = nil
        selectedTab = .clipboard
        Task {
            // Usually a cold launch: bring up storage and networking first.
            try? NetworkRuntimeBridge.start()
            await clipboardStream.copyFromWidget(eventGuid: guid)
        }
    }

    private func publishToWidget() {
        // Unpaired: the clips belong to a group this phone has left.
        guard networkIndicatorMode != .needsSetup else {
            widgetPublisher.publish([], from: .complete)
            return
        }
        widgetPublisher.publish(
            clipboardStream.items.compactMap(\.activitySourceItem),
            from: NetworkRuntimeBridge.hasPeerConnections() ? .complete : .partial
        )
    }

    private func showNetworkSetupIfNeeded() async {
        guard !didCheckInitialNetworkKey else {
            return
        }

        didCheckInitialNetworkKey = true

#if DEBUG
        if DemoMode.isOn {
            ClipboardActivityBridge.addDemoItems()
            if DemoMode.isSideways, let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene {
                scene.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight))
            }
            if DemoMode.opensImage {
                clipboardStream.refreshActivity()
                inspectedClipID = clipboardStream.items.first { $0.activitySourceItem?.kind == .image }?.id
            }
            return
        }
#endif

        do {
            try NetworkRuntimeBridge.start()
        } catch {
            print("Clipp network runtime failed to start: \(error.localizedDescription)")
        }

        do {
            let status = try await Task.detached(priority: .userInitiated) {
                try NetworkKeyBridge.loadStatus()
            }.value

            if !status.hasNetworkKey && activePanel == nil && !showWelcome {
                presentInitialSetup()
            }
        } catch {
            if activePanel == nil && !showWelcome {
                presentInitialSetup()
            }
        }

        await refreshNetworkIndicator()
    }

    // First launch with no key: show the explainer, then hand off to the pairing
    // panel once it's dismissed. After the user has seen it once, go straight to
    // the panel. Splitting the hand-off into onDismiss avoids presenting the sheet
    // while the cover is still animating out.
    private func presentInitialSetup() {
        if didCompleteWelcome {
            activePanel = .network
        } else {
            showWelcome = true
        }
    }

    private func pollNetworkIndicator() async {
        while !Task.isCancelled {
            await refreshNetworkIndicator()
            try? await Task.sleep(nanoseconds: 2_000_000_000)
        }
    }

    private func refreshNetworkIndicator() async {
        let mode = await Task.detached(priority: .utility) {
            guard NetworkRuntimeBridge.isRunning() else {
                return NetworkIndicatorMode.ok
            }

            let hasNetworkKey = (try? NetworkKeyBridge.loadStatus().hasNetworkKey) ?? false
            guard hasNetworkKey else {
                return NetworkIndicatorMode.needsSetup
            }

            return NetworkRuntimeBridge.hasPeerConnections() ? .ok : .searching
        }.value

        networkIndicatorMode = mode
    }

    private func pollNetworkTraffic() async {
        while !Task.isCancelled {
            refreshNetworkTraffic()
            try? await Task.sleep(nanoseconds: 450_000_000)
        }
    }

    private func refreshNetworkTraffic() {
        let snapshot = NetworkRuntimeBridge.trafficSnapshot()
        networkTrafficState.observe(
            bytesSent: snapshot.bytesSent,
            bytesReceived: snapshot.bytesReceived,
            now: Date()
        )
    }

    private func observeClipboardActivity() async {
        clipboardStream.refreshActivity()

        let name = Notification.Name(ClipboardActivityBridge.didChangeNotificationName())
        for await _ in NotificationCenter.default.notifications(named: name) {
            clipboardStream.refreshActivity()
            publishToWidget()
        }
    }

    private func observeRegisters() async {
        registersModel.refresh()

        let name = Notification.Name(RegisterBridge.didChangeNotificationName())
        for await _ in NotificationCenter.default.notifications(named: name) {
            registersModel.refresh()
        }
    }
}

private enum OutgoingSendState: Sendable {
    case idle
    case sending
    case sent
}

@MainActor
private final class ClipboardStreamViewModel: ObservableObject {
    @Published var items: [ClipboardStreamItem] = []
    @Published var copiedItemID: String?
    // Set after a Copy re-share relocates the item to the top: the view scrolls
    // to it with a quick animation instead of letting it vanish from under the
    // user's finger. Cleared by the scroll handler.
    @Published var revealItemID: String?
    @Published var copyErrorMessage: String?
    @Published var sendState: OutgoingSendState = .idle
    @Published var sendErrorMessage: String?
    // Progress of a copy started by tapping the widget.
    @Published var widgetCopy: WidgetCopyState?

    var copyErrorIsPresented: Binding<Bool> {
        Binding(
            get: { self.copyErrorMessage != nil },
            set: { isPresented in
                if !isPresented {
                    self.copyErrorMessage = nil
                }
            }
        )
    }

    var sendErrorIsPresented: Binding<Bool> {
        Binding(
            get: { self.sendErrorMessage != nil },
            set: { isPresented in
                if !isPresented {
                    self.sendErrorMessage = nil
                }
            }
        )
    }

    func refreshActivity() {
        items = ClipboardActivityBridge.recentItems()
            .compactMap(ClipboardStreamItem.init(activityItem:))
            .sorted { lhs, rhs in
                lhs.timestamp > rhs.timestamp
            }
    }

    func copy(_ item: ClipboardStreamItem) {
        guard let sourceItem = item.activitySourceItem else {
            return
        }

        do {
            try ClipboardActivityBridge.copy(sourceItem)
            showCopied(item.id)
        } catch {
            copyErrorMessage = error.localizedDescription
        }
    }

    // The item is normally at hand already. Large images aren't: they arrive with the
    // sync that starts when the app opens, so give that a few seconds.
    func copyFromWidget(eventGuid: String) async {
        for attempt in 0..<16 {
            if let id = try? ClipboardActivityBridge.copy(eventGuid: eventGuid) {
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                widgetCopy = .copied
                showCopied(id)
                try? await Task.sleep(nanoseconds: 1_400_000_000)
                widgetCopy = nil
                return
            }
            if attempt == 0 {
                widgetCopy = .fetching
            }
            try? await Task.sleep(nanoseconds: 500_000_000)
        }
        widgetCopy = nil
        copyErrorMessage = "That item isn't on this iPhone yet, and none of your devices sent it. Check that one of them is on the same network."
    }

    private func showCopied(_ id: String) {
        copiedItemID = id
        // The re-share relocated the item in the store synchronously —
        // refresh now so the reorder and the follow-scroll happen in the
        // same render pass (the notification-driven refresh that follows
        // is a no-op).
        refreshActivity()
        revealItemID = id

        Task {
            try? await Task.sleep(nanoseconds: 1_400_000_000)
            if self.copiedItemID == id {
                self.copiedItemID = nil
            }
        }
    }

    func send() {
        guard sendState != .sending else {
            return
        }

        sendState = .sending
        do {
            _ = try OutgoingClipboardBridge.sendCurrentPasteboard()
            refreshActivity()
            sendState = .sent

            Task {
                try? await Task.sleep(nanoseconds: 1_400_000_000)
                await MainActor.run {
                    if self.sendState == .sent {
                        self.sendState = .idle
                    }
                }
            }
        } catch {
            sendState = .idle
            sendErrorMessage = error.localizedDescription
        }
    }
}

private enum WidgetCopyState {
    case fetching
    case copied
}

private struct WidgetCopyToast: View {
    let state: WidgetCopyState?

    var body: some View {
        if let state {
            HStack(spacing: 8) {
                switch state {
                case .fetching:
                    ProgressView()
                    Text("Fetching")
                case .copied:
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                    Text("Copied")
                }
            }
            .font(.callout.weight(.semibold))
            .padding(.horizontal, 18)
            .frame(height: 46)
            .background(.regularMaterial, in: Capsule(style: .continuous))
            .shadow(color: .black.opacity(0.18), radius: 14, y: 8)
            .padding(.top, 8)
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }
}

private enum NetworkIndicatorMode: Sendable {
    case ok
    case searching
    case needsSetup
}

private struct NetworkTrafficState {
    private static let significantByteDelta: UInt64 = 16 * 1024
    private static let activeHoldTime: TimeInterval = 1.2

    private var previousBytesSent: UInt64?
    private var previousBytesReceived: UInt64?
    // Public deadlines — the indicator compares these against its TimelineView's
    // own context.date each frame, so liveness no longer depends on the parent
    // view re-evaluating its body. Snapshot semantics: if the parent doesn't
    // re-render, these stay at their last-set values, and the indicator
    // correctly stops drawing once Date() crosses them.
    var sendingUntil = Date.distantPast
    var receivingUntil = Date.distantPast

    mutating func observe(bytesSent: UInt64, bytesReceived: UInt64, now: Date) {
        defer {
            previousBytesSent = bytesSent
            previousBytesReceived = bytesReceived
        }

        guard let previousBytesSent, let previousBytesReceived else {
            return
        }

        if bytesSent >= previousBytesSent,
           bytesSent - previousBytesSent >= Self.significantByteDelta {
            sendingUntil = now.addingTimeInterval(Self.activeHoldTime)
        }

        if bytesReceived >= previousBytesReceived,
           bytesReceived - previousBytesReceived >= Self.significantByteDelta {
            receivingUntil = now.addingTimeInterval(Self.activeHoldTime)
        }
    }
}

private struct NetworkToolbarIndicator: View {
    let mode: NetworkIndicatorMode
    // The traffic-active deadlines, pushed in from the parent's NetworkTrafficState.
    // We compare them against the outer TimelineView's context.date each tick,
    // independent of whether the parent re-evaluates its body — that's what makes
    // the indicator stop reliably when the deadline expires (and not get stuck
    // waiting for some unrelated state change to wake the view tree).
    let sendingUntil: Date
    let receivingUntil: Date

    // Animation periods (seconds, full cycle).
    private static let sweepPeriod: Double = 1.4   // radar sweep, linear rotation
    private static let badgePeriod: Double = 1.7   // setup-needed badge pulse (autoreverse 0.85s)
    private static let glyphPeriod: Double = 1.12  // send/receive arrow bob (autoreverse 0.56s)

    // Liveness-check cadence. Slow enough to be idle-cheap, fast enough that the
    // visual lag between "deadline expired" and "indicator goes dark" is well
    // under the 1.2 s hold time the deadlines build in anyway.
    private static let livenessTick: Double = 0.25

    var body: some View {
        // Outer schedule runs at a steady 4 Hz, recomputes which sub-views should
        // exist (based on `mode` and the absolute deadline Dates), and otherwise
        // does ~no work. The 60 fps animation cost is paid only by the inner
        // TimelineViews, which exist only while their conditional is true — i.e.,
        // not when the indicator is idle.
        TimelineView(.periodic(from: Date(), by: Self.livenessTick)) { outerContext in
            let now = outerContext.date
            let isSending = sendingUntil > now
            let isReceiving = receivingUntil > now

            ZStack {
                Image(systemName: "antenna.radiowaves.left.and.right")
                    .symbolRenderingMode(.hierarchical)

                if mode == .searching {
                    TimelineView(.animation) { animContext in
                        let t = animContext.date.timeIntervalSinceReferenceDate
                        let angle = t.truncatingRemainder(dividingBy: Self.sweepPeriod) / Self.sweepPeriod * 360.0
                        Circle()
                            .trim(from: 0.08, to: 0.28)
                            .stroke(
                                .secondary,
                                style: StrokeStyle(lineWidth: 1.5, lineCap: .round)
                            )
                            .frame(width: 24, height: 24)
                            .rotationEffect(.degrees(angle))
                    }
                    .transition(.opacity)
                }

                if mode == .needsSetup {
                    TimelineView(.animation) { animContext in
                        let t = animContext.date.timeIntervalSinceReferenceDate
                        let phase = (sin(t * 2.0 * .pi / Self.badgePeriod) + 1.0) / 2.0
                        Image(systemName: "exclamationmark.circle.fill")
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(.white, .orange)
                            .font(.system(size: 12, weight: .semibold))
                            .background(
                                Circle()
                                    .fill(.background)
                                    .frame(width: 13, height: 13)
                            )
                            .scaleEffect(1.0 + phase * 0.18)
                            .offset(x: 9, y: -9)
                    }
                    .transition(.scale.combined(with: .opacity))
                }

                if mode != .needsSetup {
                    if isSending {
                        TimelineView(.animation) { animContext in
                            let t = animContext.date.timeIntervalSinceReferenceDate
                            let phase = (sin(t * 2.0 * .pi / Self.glyphPeriod) + 1.0) / 2.0
                            NetworkTrafficGlyph(
                                symbolName: "arrow.up.circle.fill",
                                color: .blue,
                                yOffset: -8 + CGFloat(phase) * -6,
                                opacity: 1.0 - phase * 0.44
                            )
                        }
                        .transition(.scale.combined(with: .opacity))
                    }

                    if isReceiving {
                        TimelineView(.animation) { animContext in
                            let t = animContext.date.timeIntervalSinceReferenceDate
                            let phase = (sin(t * 2.0 * .pi / Self.glyphPeriod) + 1.0) / 2.0
                            NetworkTrafficGlyph(
                                symbolName: "arrow.down.circle.fill",
                                color: .green,
                                yOffset: 8 + CGFloat(phase) * 6,
                                opacity: 1.0 - phase * 0.44
                            )
                        }
                        .transition(.scale.combined(with: .opacity))
                    }
                }
            }
            .frame(width: 28, height: 28)
        }
    }
}

private struct NetworkTrafficGlyph: View {
    let symbolName: String
    let color: Color
    let yOffset: CGFloat
    let opacity: Double

    var body: some View {
        Image(systemName: symbolName)
            .symbolRenderingMode(.palette)
            .foregroundStyle(.white, color)
            .font(.system(size: 11, weight: .bold))
            .background(
                Circle()
                    .fill(.background)
                    .frame(width: 11, height: 11)
            )
            .offset(x: 10, y: yOffset)
            .opacity(opacity)
    }
}

private struct SendBottomButton: View {
    let state: OutgoingSendState

    var body: some View {
        HStack(spacing: 8) {
            switch state {
            case .idle:
                Image(systemName: "paperplane")
                Text("Send")
            case .sending:
                ProgressView()
                    .tint(.white)
                Text("Sending")
            case .sent:
                Image(systemName: "checkmark")
                Text("Sent")
            }
        }
        .font(.callout.weight(.semibold))
        .foregroundStyle(.white)
        .padding(.horizontal, 18)
        .frame(height: 46)
        .background(
            Capsule(style: .continuous)
                .fill(Color.clippInk)
        )
        .overlay {
            Capsule(style: .continuous)
                .strokeBorder(.white.opacity(0.14))
        }
        .shadow(color: .black.opacity(0.18), radius: 14, y: 8)
    }
}

private enum ClipboardPayload {
    case text(String)
    case privateText(String)
    case privatePlaceholder
    case link(title: String, host: String, url: String)
    case image(Data)
}

private enum StreamDirection {
    case incoming
    case outgoing
}

private struct ClipboardStreamItem: Identifiable {
    let id: String
    let deviceName: String
    let timestamp: Date
    let direction: StreamDirection
    let payload: ClipboardPayload
    // True when the source app set an explicit OS-level privacy marker on this
    // clipboard item (as opposed to the receive-side heuristic catching it).
    let sourceMarked: Bool
    let activitySourceItem: ClipboardActivityItem?

    var isPrivatePlaceholder: Bool {
        if case .privatePlaceholder = payload {
            return true
        }
        return false
    }

    // Can this item become a named register? Private placeholders carry no
    // content; everything else backed by a store item can be promoted.
    var canSaveToRegister: Bool {
        if case .privatePlaceholder = payload {
            return false
        }
        return activitySourceItem != nil
    }

    // Privacy carries from the source item onto the saved register, matching the
    // desktop Save (private = sourceMarked OR a private-text heuristic hit).
    var carriesPrivate: Bool {
        if case .privateText = payload {
            return true
        }
        return sourceMarked
    }

    var time: String {
        timestamp.formatted(date: .omitted, time: .shortened)
    }

    var dayTitle: String {
        if Calendar.current.isDateInToday(timestamp) {
            return "Today"
        }

        return timestamp.formatted(date: .abbreviated, time: .omitted)
    }

    var alignment: HorizontalAlignment {
        direction == .outgoing ? .trailing : .leading
    }

    var secondaryStyle: Color {
        direction == .outgoing ? .white.opacity(0.62) : .secondary
    }

    var frameAlignment: Alignment {
        direction == .outgoing ? .trailing : .leading
    }

    init?(activityItem: ClipboardActivityItem) {
        switch activityItem.kind {
        case .text:
            let text = activityItem.detailText.isEmpty ? activityItem.previewText : activityItem.detailText
            payload = .text(text)

        case .privateText:
            let text = activityItem.detailText.isEmpty ? activityItem.previewText : activityItem.detailText
            payload = .privateText(text)

        case .privatePlaceholder:
            payload = .privatePlaceholder

        case .link:
            let url = activityItem.detailText.isEmpty ? activityItem.previewText : activityItem.detailText
            let host = activityItem.linkHost.isEmpty ? activityItem.previewText : activityItem.linkHost
            payload = .link(title: host, host: host, url: url)

        case .image:
            guard let imageData = activityItem.imageData else {
                return nil
            }
            payload = .image(imageData)

        case .unsupported:
            return nil

        @unknown default:
            return nil
        }

        id = activityItem.identifier
        deviceName = activityItem.deviceName
        timestamp = activityItem.timestamp
        direction = activityItem.isOutgoing ? .outgoing : .incoming
        sourceMarked = activityItem.sourceMarked
        activitySourceItem = activityItem
    }
}

private struct EmptyClipboardActivityView: View {
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "tray")
                .font(.system(size: 34, weight: .regular))
                .foregroundStyle(.secondary)

            VStack(spacing: 4) {
                Text("No clipboard activity yet")
                    .font(.headline)

                Text("Recent clipboard items will appear here for reference.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: 280)
    }
}

private struct ClipActions {
    let isCopied: Bool
    let isSaved: Bool
    let onInspect: () -> Void
    let onCopy: () -> Void
    let onSaveImage: (Data) -> Void
}

// One clip in the list: a chat-style bubble, to the right if it was copied here.
private struct ClipboardGroupView: View {
    let item: ClipboardStreamItem
    let isSelected: Bool
    let actions: ClipActions

    var body: some View {
        HStack(alignment: .top) {
            if item.direction == .outgoing {
                Spacer(minLength: 54)
            }

            VStack(alignment: item.alignment, spacing: 7) {
                Text(item.deviceName)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)

                VStack(alignment: .leading, spacing: 8) {
                    ClipboardPayloadView(item: item, onInspect: actions.onInspect)

                    HStack(spacing: 8) {
                        Text(item.time)
                            .font(.caption2)
                            .foregroundStyle(item.secondaryStyle)

                        Spacer(minLength: 12)

                        ClipActionButtons(item: item, actions: actions)
                    }
                }
                .clipCard(item, isSelected: isSelected)
            }
            .frame(maxWidth: 330, alignment: item.frameAlignment)

            if item.direction == .incoming {
                Spacer(minLength: 54)
            }
        }
    }
}

// One clip in the grid. Every tile is the same height, whatever it holds.
private struct ClipboardTile: View {
    let item: ClipboardStreamItem
    let actions: ClipActions

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("\(Text(item.deviceName).fontWeight(.semibold))  \(item.time)")
                    .font(.caption)
                    .foregroundStyle(item.secondaryStyle)
                    .lineLimit(1)

                Spacer(minLength: 8)

                ClipActionButtons(item: item, actions: actions)
            }

            ClipboardPayloadView(item: item, imageHeight: nil, onInspect: actions.onInspect)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(height: 132)
        .clipCard(item)
    }
}

private struct ClipActionButtons: View {
    let item: ClipboardStreamItem
    let actions: ClipActions

    var body: some View {
        HStack(spacing: 8) {
            if case .image(let data) = item.payload {
                button(actions.isSaved ? "checkmark" : "square.and.arrow.down",
                       label: actions.isSaved ? "Saved to Photos" : "Save to Photos") {
                    actions.onSaveImage(data)
                }
            }

            // Copy is offered in BOTH directions: an older local item isn't
            // the live clipboard anymore, and a PRIVATE local item has no
            // other route back at all (its long-press is peek, and masked
            // text can't be selection-copied). Placeholders carry no content.
            if !item.isPrivatePlaceholder {
                button(actions.isCopied ? "checkmark" : "doc.on.doc",
                       label: actions.isCopied ? "Copied" : "Copy",
                       action: actions.onCopy)
            }
        }
    }

    private func button(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.caption.weight(.semibold))
                .frame(width: 24, height: 24)
        }
        .buttonStyle(.plain)
        .foregroundStyle(item.secondaryStyle)
        .accessibilityLabel(label)
    }
}

private extension View {
    func clipCard(_ item: ClipboardStreamItem, isSelected: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        let isOutgoing = item.direction == .outgoing
        return padding(.vertical, 10)
            .padding(.horizontal, 12)
            .background(shape.fill(isOutgoing ? Color.clippInk : Color(.secondarySystemGroupedBackground)))
            .overlay {
                shape.strokeBorder(isOutgoing ? .white.opacity(0.10) : .black.opacity(0.05))
            }
            .overlay {
                if isSelected {
                    shape.strokeBorder(Color.accentColor, lineWidth: 2)
                }
            }
    }
}

private struct ClipboardPayloadView: View {
    let item: ClipboardStreamItem
    // nil fills the space there is.
    var imageHeight: CGFloat? = 170
    let onInspect: () -> Void

    private var isOutgoing: Bool { item.direction == .outgoing }

    var body: some View {
        // Placeholder rows are informational: there is nothing to open.
        if item.isPrivatePlaceholder {
            PrivatePlaceholderView(isOutgoing: isOutgoing)
        } else {
            payload
                .contentShape(Rectangle())
                .onTapGesture(perform: onInspect)
        }
    }

    @ViewBuilder
    private var payload: some View {
        switch item.payload {
        case .text(let text):
            Text(text)
                .font(.system(.callout, design: .monospaced))
                .foregroundStyle(isOutgoing ? .white : .primary)
                .lineSpacing(3)
                .lineLimit(8)
                .textSelection(.enabled)

        case .privateText(let text):
            PrivateLineView(text: text, isOutgoing: isOutgoing, sourceMarked: item.sourceMarked)

        case .privatePlaceholder:
            EmptyView()

        case .link(let title, let host, let url):
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 7) {
                    Image(systemName: "link")
                        .font(.caption.weight(.bold))
                    Text(host)
                        .font(.caption.weight(.semibold))
                }
                .foregroundStyle(isOutgoing ? .white.opacity(0.72) : .secondary)

                Text(title)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(isOutgoing ? .white : .primary)

                Text(url)
                    .font(.caption)
                    .foregroundStyle(isOutgoing ? .white.opacity(0.72) : .secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .textSelection(.enabled)

        case .image(let data):
            // An overlay, so the image fills the space there is instead of widening it.
            Color.clear
                .frame(height: imageHeight)
                .overlay {
                    ClipImageView(id: item.id, data: data, maxPixelSize: 768, contentMode: .fill)
                }
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
    }
}

// Internal (not private): the registers UI reuses this for masked private
// register values — same ••• mask + long-press peek.
struct PrivateLineView: View {
    let text: String
    let isOutgoing: Bool
    let sourceMarked: Bool

    @State private var isPeeking = false

    private var maskedText: String {
        String(repeating: "•", count: min(max(text.count, 10), 28))
    }

    var body: some View {
        HStack(spacing: 9) {
            Text(isPeeking ? text : maskedText)
                .font(.system(.callout, design: .monospaced))
                .foregroundStyle(isOutgoing ? .white : .primary)
                .lineLimit(1)
                .truncationMode(.middle)

            Image(systemName: isPeeking ? "eye.fill" : "eye")
                .font(.caption.weight(.semibold))
                .foregroundStyle(isOutgoing ? .white.opacity(0.72) : .secondary)

            if sourceMarked {
                Text(CLP_UI_PRIVATE_BADGE)
                    .font(.caption2)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(
                        Capsule().fill(Color.orange.opacity(0.18))
                    )
                    .foregroundStyle(isOutgoing ? .white : .primary)
            }
        }
        .contentShape(Rectangle())
        .onLongPressGesture(
            minimumDuration: 0.28,
            maximumDistance: 50,
            pressing: { isPressing in
                withAnimation(.easeOut(duration: 0.12)) {
                    isPeeking = isPressing
                }
            },
            perform: {}
        )
        .accessibilityLabel(isPeeking ? text : "Hidden one-line clipboard item")
    }
}

private struct PrivatePlaceholderView: View {
    let isOutgoing: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "lock.fill")
                .font(.callout.weight(.semibold))
                .foregroundStyle(isOutgoing ? .white.opacity(0.72) : .secondary)

            VStack(alignment: .leading, spacing: 2) {
                Text(CLP_UI_PRIVATE_PLACEHOLDER_TITLE)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(isOutgoing ? .white : .primary)

                Text(CLP_UI_PRIVATE_PLACEHOLDER_DETAIL)
                    .font(.caption)
                    .foregroundStyle(isOutgoing ? .white.opacity(0.72) : .secondary)
            }
        }
    }
}

// An open item: the right-hand pane on a wide, sideways screen, otherwise a sheet.
private struct ClipboardInspector: View {
    let item: ClipboardStreamItem
    let isSheet: Bool
    let isCopied: Bool
    let onCopy: () -> Void
    // Non-nil when this item can be promoted to a named register. The closure
    // receives the chosen name; privacy carry is decided by the caller.
    let onSaveToRegister: ((String) -> Void)?

    @Environment(\.dismiss) private var dismiss
    @StateObject private var imageSaver = ImageSaver()
    @State private var saving = false
    @State private var saveName = ""

    private var imageData: Data? {
        if case .image(let data) = item.payload {
            return data
        }
        return nil
    }

    var body: some View {
        if isSheet {
            NavigationStack { content }
        } else {
            content
        }
    }

    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // Not the navigation title: iPhone Duo's status icons leave no room for one.
                Text("\(Text(item.deviceName).fontWeight(.semibold))  \(item.time)")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                ClipboardInspectPayloadView(id: item.id, payload: item.payload, sourceMarked: item.sourceMarked)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
        }
        .background(Color(.systemGroupedBackground))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if isSheet {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }

            ToolbarItemGroup(placement: .topBarTrailing) {
                if let imageData {
                    ShareImageButton(data: imageData)
                }
                if onSaveToRegister != nil {
                    Button {
                        saveName = ""
                        saving = true
                    } label: {
                        Label("Save to Register", systemImage: "bookmark")
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            // Both directions, same rationale as the bubble row's
            // Copy button (private local items have no other route).
            if !item.isPrivatePlaceholder {
                InspectorActionBar(
                    isCopied: isCopied,
                    onCopy: onCopy,
                    isSaved: imageSaver.savedID == item.id,
                    onSaveImage: imageData.map { data in { imageSaver.save(data, id: item.id) } }
                )
            }
        }
        .imageSaverAlert(imageSaver)
        .alert("Save to Register", isPresented: $saving) {
            TextField("Register name", text: $saveName)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("Cancel", role: .cancel) {}
            Button("Save") {
                onSaveToRegister?(saveName)
                if isSheet {
                    dismiss()
                }
            }
        } message: {
            Text("Give this clipboard item a name to keep it as a register that syncs to your devices.")
        }
    }
}

private struct ClipboardInspectPayloadView: View {
    let id: String
    let payload: ClipboardPayload
    let sourceMarked: Bool

    var body: some View {
        switch payload {
        case .text(let text):
            Text(text)
                .font(.system(.body, design: .monospaced))
                .lineSpacing(4)
                .textSelection(.enabled)

        case .privateText(let text):
            PrivateLineView(text: text, isOutgoing: false, sourceMarked: sourceMarked)
                .padding(.vertical, 4)

        case .privatePlaceholder:
            PrivatePlaceholderView(isOutgoing: false)
                .padding(.vertical, 4)

        case .link(let title, let host, let url):
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 7) {
                        Image(systemName: "link")
                            .font(.caption.weight(.bold))
                        Text(host)
                            .font(.caption.weight(.semibold))
                    }
                    .foregroundStyle(.secondary)

                    Text(title)
                        .font(.headline)

                    Text(url)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }

                if let destination = URL(string: url) {
                    Link(destination: destination) {
                        Label("Open", systemImage: "safari")
                    }
                    .buttonStyle(.bordered)
                }
            }

        case .image(let data):
            ClipImageView(id: id, data: data, maxPixelSize: 2400, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
    }
}

private struct WelcomeView: View {
    let onContinue: () -> Void

    var body: some View {
        // Scrolls only where it doesn't fit: phones on their side, large text.
        ViewThatFits(in: .vertical) {
            explainer
            ScrollView { explainer }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .safeAreaInset(edge: .bottom) {
            Button(action: onContinue) {
                Text("Set Up Clipp")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: 480)
                    .frame(height: 50)
                    .background(Capsule(style: .continuous).fill(Color.clippInk))
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 20)
        }
        .background(Color(.systemGroupedBackground))
    }

    private var explainer: some View {
        VStack(spacing: 0) {
            Image("ClippAboutArtwork")
                .resizable()
                .scaledToFit()
                .frame(width: 96, height: 96)
                .accessibilityHidden(true)

            Text("Clipp")
                .font(.largeTitle.weight(.bold))
                .padding(.top, 16)

            Text("Sync your clipboard across your own devices.")
                .font(.title3)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.top, 4)

            VStack(alignment: .leading, spacing: 20) {
                WelcomeBullet(
                    symbol: "person.2",
                    title: "Only your devices",
                    detail: "Pair your devices with a shared group name and passphrase. Only devices you set up can connect."
                )
                WelcomeBullet(
                    symbol: "lock.shield",
                    title: "No account, no cloud",
                    detail: "Nothing is uploaded to a server. Clipp has no account and collects no personal data."
                )
                WelcomeBullet(
                    symbol: "wifi",
                    title: "Local network only",
                    detail: "Your devices find each other on the same Wi-Fi and send clipboard items straight to one another."
                )
            }
            .padding(.top, 36)
        }
        .frame(maxWidth: 520)
        .padding(28)
        .frame(maxWidth: .infinity)
    }
}

private struct WelcomeBullet: View {
    let symbol: String
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol)
                .font(.title2)
                .frame(width: 30)
                .foregroundStyle(Color.accentColor)

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.headline)
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

// Dev-only. The classic PreviewProvider (not the #Preview macro) because the app
// floor is iOS 16 and the macro's availability annotation has been 17-only in some
// Xcode releases; the old protocol works everywhere and previews identically.
struct ContentView_Previews: PreviewProvider {
    static var previews: some View {
        ContentView()
    }
}
