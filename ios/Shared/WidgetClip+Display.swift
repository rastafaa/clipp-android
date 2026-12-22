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

    var thumbnailImage: UIImage? { thumbnail.flatMap(UIImage.init(data:)) }
}
