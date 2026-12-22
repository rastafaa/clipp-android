//
//  ImageActions.swift
//  Clipp
//
//  Showing, saving and sharing clipboard images. Used by both the clipboard stream
//  and the registers.
//

import Combine
import CoreTransferable
import Photos
import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - Saving

@MainActor
final class ImageSaver: ObservableObject {
    enum Failure {
        case notAllowed
        case failed(String)
    }

    // The image just saved, for a brief checkmark.
    @Published private(set) var savedID: String?
    @Published var failure: Failure?

    func save(_ data: Data, id: String) {
        Task {
            guard await PHPhotoLibrary.requestAuthorization(for: .addOnly) == .authorized else {
                failure = .notAllowed
                return
            }
            do {
                try await Self.addToPhotos(data)
            } catch {
                failure = .failed(error.localizedDescription)
                return
            }
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            savedID = id
            try? await Task.sleep(nanoseconds: 1_400_000_000)
            if savedID == id {
                savedID = nil
            }
        }
    }

    // Stores the original file, so nothing is recompressed. Photos runs the change
    // block on its own queue, hence nonisolated.
    nonisolated private static func addToPhotos(_ data: Data) async throws {
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetCreationRequest.forAsset().addResource(with: .photo, data: data, options: nil)
        }
    }
}

extension View {
    // Goes on whatever is frontmost: an alert can't appear from beneath a sheet.
    func imageSaverAlert(_ saver: ImageSaver) -> some View {
        modifier(ImageSaverAlert(saver: saver))
    }
}

private struct ImageSaverAlert: ViewModifier {
    @ObservedObject var saver: ImageSaver
    @Environment(\.openURL) private var openURL

    func body(content: Content) -> some View {
        content.alert("Couldn't Save Image", isPresented: isPresented, presenting: saver.failure) { failure in
            if case .notAllowed = failure {
                Button("Open Settings") {
                    openURL(URL(string: UIApplication.openSettingsURLString)!)
                }
                Button("Cancel", role: .cancel) {}
            } else {
                Button("OK", role: .cancel) {}
            }
        } message: { failure in
            switch failure {
            case .notAllowed:
                Text("Allow Clipp to add photos in Settings, then try again.")
            case .failed(let reason):
                Text(reason)
            }
        }
    }

    private var isPresented: Binding<Bool> {
        Binding(
            get: { saver.failure != nil },
            set: { if !$0 { saver.failure = nil } }
        )
    }
}

// MARK: - Sharing

// Clipp carries images as PNG or JPEG; each keeps its own type so the receiving app
// gets the original file.
struct ShareImageButton: View {
    let data: Data

    var body: some View {
        if data.first == 0xFF {
            ShareLink(item: SharedJPEG(data: data), preview: SharePreview("Image")) { label }
        } else {
            ShareLink(item: SharedPNG(data: data), preview: SharePreview("Image")) { label }
        }
    }

    private var label: some View {
        Label("Share", systemImage: "square.and.arrow.up")
    }
}

nonisolated private struct SharedPNG: Transferable {
    let data: Data

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { $0.data }
    }
}

nonisolated private struct SharedJPEG: Transferable {
    let data: Data

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .jpeg) { $0.data }
    }
}

// MARK: - Display

// Decodes off the main thread at the size needed, and remembers the result so scrolling
// back or folding the phone doesn't decode again.
struct ClipImageView: View {
    let id: String
    let data: Data
    let maxPixelSize: CGFloat
    let contentMode: ContentMode

    @State private var decoded: UIImage?
    @State private var isUnreadable = false

    private static let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.totalCostLimit = 64 * 1024 * 1024
        return cache
    }()

    private var cacheKey: NSString { "\(id)@\(Int(maxPixelSize))" as NSString }

    var body: some View {
        Group {
            if let image = Self.cache.object(forKey: cacheKey) ?? decoded {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
            } else if isUnreadable {
                Label("Image preview unavailable", systemImage: "photo")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                Rectangle()
                    .fill(.quaternary)
                    .aspectRatio(1.5, contentMode: contentMode)
            }
        }
        .task(id: cacheKey) {
            await decode()
        }
    }

    private func decode() async {
        guard Self.cache.object(forKey: cacheKey) == nil else { return }
        let data = data, maxPixelSize = maxPixelSize
        let image = await Task.detached(priority: .userInitiated) {
            ImageThumbnail.make(from: data, maxPixelSize: maxPixelSize)
        }.value
        guard !Task.isCancelled else { return }
        if let image {
            let result = UIImage(cgImage: image)
            Self.cache.setObject(result, forKey: cacheKey, cost: image.bytesPerRow * image.height)
            decoded = result
        } else {
            isUnreadable = true
        }
    }
}

// MARK: - Inspector actions

// The bar under an open item: Copy, plus Save when it's an image.
struct InspectorActionBar: View {
    let isCopied: Bool
    let onCopy: () -> Void
    var isSaved = false
    var onSaveImage: (() -> Void)?

    var body: some View {
        HStack(spacing: 12) {
            if let onSaveImage {
                Button(action: onSaveImage) {
                    label(isSaved ? "Saved" : "Save", symbol: isSaved ? "checkmark" : "square.and.arrow.down")
                        .foregroundStyle(.primary)
                        .background(Capsule(style: .continuous).fill(Color(.tertiarySystemFill)))
                }
                .accessibilityLabel(isSaved ? "Saved to Photos" : "Save to Photos")
            }
            Button(action: onCopy) {
                label(isCopied ? "Copied" : "Copy", symbol: isCopied ? "checkmark" : "doc.on.doc")
                    .foregroundStyle(.white)
                    .background(Capsule(style: .continuous).fill(Color.clippInk))
                    .overlay(Capsule(style: .continuous).strokeBorder(.white.opacity(0.14)))
            }
        }
        .buttonStyle(.plain)
        .frame(maxWidth: 480)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .background(.bar)
    }

    private func label(_ title: String, symbol: String) -> some View {
        Label(title, systemImage: symbol)
            .font(.callout.weight(.semibold))
            .frame(maxWidth: .infinity)
            .frame(height: 48)
            .contentShape(Capsule())
    }
}

extension Color {
    static let clippInk = Color(red: 0.0, green: 15.0 / 255.0, blue: 54.0 / 255.0)
}
