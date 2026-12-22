import UIKit

extension WidgetClip {
    var symbolName: String {
        switch kind {
        case .text: "text.alignleft"
        case .privateText: "lock.fill"
        case .link: "link"
        case .image: "photo"
        }
    }

    // Links go without their scheme: there's little room.
    var title: String {
        switch kind {
        case .image: "Image"
        case .link: preview.replacing(#/^https?://(www\.)?/#, with: "")
        case .text, .privateText: preview
        }
    }

    var thumbnailImage: UIImage? { thumbnail.flatMap(UIImage.init(data:)) }
}
