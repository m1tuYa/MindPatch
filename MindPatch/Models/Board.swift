import Foundation
import SwiftUI

// Simple loader that can read images from Documents/ path or asset catalog and caches them
final class BoardIconLoader {
    static let shared = BoardIconLoader()
    private var cache: [String: Image] = [:]

    func image(from iconUrl: String?) -> Image {
        guard let iconUrl, !iconUrl.isEmpty else {
            return Image(systemName: "folder")
        }
        if let cached = cache[iconUrl] { return cached }

        let fm = FileManager.default
        let docs = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let absolute = docs.appendingPathComponent(iconUrl)

        if let uiImage = UIImage(contentsOfFile: absolute.path) {
            let img = Image(uiImage: uiImage)
            cache[iconUrl] = img
            return img
        }

        // Fallback to bundled asset name stored in iconUrl
        if let uiImage = UIImage(named: iconUrl) {
            let img = Image(uiImage: uiImage)
            cache[iconUrl] = img
            return img
        }

        return Image(systemName: "folder")
    }

    func invalidate(for iconUrl: String) {
        cache.removeValue(forKey: iconUrl)
    }
}

struct Board: Identifiable, Hashable {
    let block: Block

    var id: UUID { block.id }
    var title: String { block.content }

    var iconUrl: String? {
        if let any = block.props?["iconUrl"] as? AnyCodable {
            return any.value as? String
        }
        return nil
    }

    var iconImage: Image {
        BoardIconLoader.shared.image(from: iconUrl)
    }
}
