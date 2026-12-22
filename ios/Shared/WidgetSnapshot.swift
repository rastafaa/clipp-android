//
//  WidgetSnapshot.swift
//  Clipp
//
//  What the widget shows: a small list both the app and the widget extension write
//  to the app group. The app publishes its history as it changes; the extension
//  merges in what it fetches from nearby devices when the app isn't running.
//

import Foundation

nonisolated enum AppGroup {
    // Keep in step with clipp::AppGroupIdentifier (src/platform/ios/AppGroup.h).
    static let identifier: String = {
        let info = Bundle.main.infoDictionary
        return (info?["ALTAppGroups"] as? [String])?.first
            ?? info?["ClippAppGroup"] as? String
            ?? "group.net.clipp.ios"
    }()

    static var container: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: identifier)
    }
}

nonisolated struct WidgetClip: Codable, Identifiable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable {
        case text, privateText, link, image
    }

    let id: String          // the item's mesh-wide event GUID, in hex
    let kind: Kind
    let device: String
    let date: Date
    let preview: String     // masked for private text, empty for images
    let fromThisDevice: Bool
    var thumbnail: Data?

    static let previewLimit = 200
    static let thumbnailPixels: CGFloat = 320

    var copyURL: URL { URL(string: "clipp://copy/\(id)")! }

    static func eventGuid(fromCopyURL url: URL) -> String? {
        guard url.scheme == "clipp", url.host == "copy" else { return nil }
        let guid = url.lastPathComponent
        return guid.count == 32 && guid.allSatisfy(\.isHexDigit) ? guid : nil
    }
}

nonisolated struct WidgetSnapshot: Codable, Sendable {
    enum Source {
        // The app's full history, in touch with other devices.
        case complete
        // A peer's newest items: what falls inside their time span but isn't among
        // them was deleted there.
        case peerBatch
        // Some items; says nothing about the rest.
        case partial
    }

    static let limit = 8

    var clips: [WidgetClip] = []
    // Last time the list was confirmed against the app or a nearby device.
    var synced: Date?
    // Last attempt, successful or not. Several widgets ask at once; one fetch serves all.
    var checked: Date?

    mutating func merge(_ incoming: [WidgetClip], from source: Source, maxAge: TimeInterval = 0, now: Date = Date()) {
        let incomingIDs = Set(incoming.map(\.id))
        let oldestIncoming = incoming.map(\.date).min()
        let kept = clips.filter { clip in
            if incomingIDs.contains(clip.id) { return false }
            switch source {
            case .complete:
                return false
            case .partial:
                return true
            case .peerBatch:
                // Peers leave out big images, and may never have had this device's items.
                guard clip.kind != .image, !clip.fromThisDevice, let oldestIncoming else { return true }
                return clip.date < oldestIncoming
            }
        }
        clips = (incoming + kept)
            .filter { maxAge <= 0 || now.timeIntervalSince($0.date) < maxAge }
            .sorted { $0.date > $1.date }
        clips = Array(clips.prefix(Self.limit))
    }

    // MARK: Storage

    private static var fileURL: URL? {
        AppGroup.container?.appendingPathComponent("widget-snapshot.json")
    }

    static func load() -> WidgetSnapshot {
        guard let fileURL, let data = try? Data(contentsOf: fileURL),
              let snapshot = try? JSONDecoder().decode(WidgetSnapshot.self, from: data) else {
            return WidgetSnapshot()
        }
        return snapshot
    }

    func save() {
        guard let fileURL = Self.fileURL, let data = try? JSONEncoder().encode(self) else { return }
        // Widgets refresh while the phone is locked, so not .completeFileProtection.
        try? data.write(to: fileURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}
