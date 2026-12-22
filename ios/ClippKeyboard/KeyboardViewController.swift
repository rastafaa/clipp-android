import Combine
import SwiftUI
import UIKit

// A panel of recent clips. Tapping one types it into the current app; images can't be
// typed, so those go to the clipboard instead.
final class KeyboardViewController: UIInputViewController {
    private let model = KeyboardModel()
    private var following: Task<Void, Never>?
    private lazy var height = view.heightAnchor.constraint(equalToConstant: 0)

    override func viewDidLoad() {
        super.viewDidLoad()
        let host = UIHostingController(rootView: KeyboardRoot(
            model: model,
            onClip: { [weak self] in self?.use($0) },
            onKey: { [weak self] in self?.press($0) }
        ))
        host.view.backgroundColor = .clear
        host.view.translatesAutoresizingMaskIntoConstraints = false
        addChild(host)
        view.addSubview(host.view)
        // Below required: iOS sets a height of its own while the keyboard slides in.
        height.priority = .required - 1
        NSLayoutConstraint.activate([
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
        host.didMove(toParent: self)
        registerForTraitChanges([UITraitVerticalSizeClass.self]) { (self: Self, _: UITraitCollection) in
            self.updateHeight()
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        model.hasFullAccess = hasFullAccess
        updateHeight()
        following?.cancel()
        // Without Full Access there is neither shared storage nor network.
        guard hasFullAccess else { return }
        model.clips = WidgetSnapshot.load().clips
        following = Task { [model] in await model.follow() }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        following?.cancel()
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        // Only known once the keyboard is on screen.
        if model.showsNextKeyboard != needsInputModeSwitchKey {
            model.showsNextKeyboard = needsInputModeSwitchKey
        }
    }

    private func updateHeight() {
        // Compact: an iPhone on its side, where a full-height panel would hide the text.
        height.constant = traitCollection.verticalSizeClass == .compact ? 200 : 290
        height.isActive = true
    }

    private func use(_ clip: WidgetClip) {
        if clip.kind == .image {
            model.show(PeerClipFetcher.copyImage(for: clip.id) ? .copied(clip.id) : .missing(clip.id))
        } else if let text = PeerClipFetcher.text(for: clip.id), !text.isEmpty {
            textDocumentProxy.insertText(text)
        } else {
            model.show(.missing(clip.id))
        }
    }

    private func press(_ key: ClipsKeyboardView.Key) {
        switch key {
        case .nextKeyboard: advanceToNextInputMode()
        case .space: textDocumentProxy.insertText(" ")
        case .delete: textDocumentProxy.deleteBackward()
        case .enter: textDocumentProxy.insertText("\n")
        }
    }
}

private struct KeyboardRoot: View {
    @ObservedObject var model: KeyboardModel
    let onClip: (WidgetClip) -> Void
    let onKey: (ClipsKeyboardView.Key) -> Void

    var body: some View {
        ClipsKeyboardView(
            clips: model.clips,
            hasFullAccess: model.hasFullAccess,
            showsNextKeyboard: model.showsNextKeyboard,
            feedback: model.feedback,
            onClip: onClip,
            onKey: onKey
        )
    }
}

@MainActor
private final class KeyboardModel: ObservableObject {
    @Published var clips: [WidgetClip] = []
    @Published var hasFullAccess = true
    @Published var showsNextKeyboard = false
    @Published private(set) var feedback: ClipsKeyboardView.Feedback?

    // iOS keeps the process around between appearances, but not the controller.
    private static var lastFullFetch = Date.distantPast

    // Keeps the list current while the keyboard is up, so what was just copied on a
    // computer shows by itself. A few clips at a time: every fetch transfers them whole.
    func follow() async {
        var round = 0
        while !Task.isCancelled {
            let newest = await fetch(3)
            let reachable = newest.synced != nil && newest.synced == newest.checked
            if round == 0, reachable, !Task.isCancelled, Self.lastFullFetch.timeIntervalSinceNow < -60 {
                Self.lastFullFetch = Date()
                _ = await fetch(WidgetSnapshot.limit)
            }
            round += 1
            try? await Task.sleep(for: .seconds(reachable && round < 12 ? 5 : 30))
        }
    }

    func show(_ feedback: ClipsKeyboardView.Feedback) {
        self.feedback = feedback
        Task {
            try? await Task.sleep(for: .seconds(2))
            if self.feedback == feedback { self.feedback = nil }
        }
    }

    private func fetch(_ limit: Int) async -> WidgetSnapshot {
        let snapshot = await ClipRefresher.refresh(limit: limit)
        if clips != snapshot.clips {
            withAnimation(.snappy) { clips = snapshot.clips }
        }
        return snapshot
    }
}
