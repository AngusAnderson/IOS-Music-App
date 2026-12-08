import CarPlay
import MusicKit
import UIKit

@MainActor
final class CarPlayArtworkLoader {
    static let shared = CarPlayArtworkLoader()

    private let cache = NSCache<NSString, UIImage>()
    private var inFlight: [String: Task<UIImage?, Never>] = [:]

    private var side: Int {
        let size = max(
            CPListItem.maximumImageSize.width,
            CPListImageRowItemElement.maximumImageSize.width
        )
        return Int(size * 2)
    }

    private func url(for artwork: Artwork) -> URL? {
        guard
            let url = artwork.url(width: side, height: side),
            url.scheme?.hasPrefix("http") == true
        else {
            return nil
        }

        return url
    }

    func cachedImage(for artwork: Artwork) -> UIImage? {
        guard let url = url(for: artwork) else { return nil }
        return cache.object(forKey: url.absoluteString as NSString)
    }

    func image(for artwork: Artwork) async -> UIImage? {
        guard let url = url(for: artwork) else { return nil }

        let key = url.absoluteString

        if let hit = cache.object(forKey: key as NSString) {
            return hit
        }

        if let running = inFlight[key] {
            return await running.value
        }

        let task = Task<UIImage?, Never> {
            guard
                let (data, _) = try? await URLSession.shared.data(from: url),
                let image = UIImage(data: data)
            else {
                return nil
            }

            return image
        }

        inFlight[key] = task
        let image = await task.value
        inFlight[key] = nil

        if let image {
            cache.setObject(image, forKey: key as NSString)
        }

        return image
    }
}
