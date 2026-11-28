import ImageIO
import SwiftUI
import UIKit

/// Thumbnails: memory + disk cached and decoded at the size they're shown, so long rows scroll
/// smoothly and memory stays low (the Android app does the same with Coil).
final class ImageCache: @unchecked Sendable {
    static let shared = ImageCache()
    private let memory = NSCache<NSString, UIImage>()
    private let session: URLSession
    private var running: [String: Task<UIImage?, Never>] = [:]
    private let lock = NSLock()

    private init() {
        memory.totalCostLimit = 96 << 20
        let config = URLSessionConfiguration.default
        config.urlCache = URLCache(memoryCapacity: 16 << 20, diskCapacity: 256 << 20,
                                   directory: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("images"))
        config.requestCachePolicy = .returnCacheDataElseLoad
        session = URLSession(configuration: config)
    }

    func cached(_ url: URL, maxPixel: CGFloat = 0) -> UIImage? { memory.object(forKey: key(url, maxPixel)) }

    private func key(_ url: URL, _ maxPixel: CGFloat) -> NSString { "\(url.absoluteString)#\(Int(maxPixel))" as NSString }

    func image(_ url: URL, maxPixel: CGFloat = 0) async -> UIImage? {
        let k = key(url, maxPixel)
        if let hit = memory.object(forKey: k) { return hit }
        let session = self.session
        let task: Task<UIImage?, Never> = lock.withLock {
            if let existing = running[k as String] { return existing }
            let created = Task.detached(priority: .utility) { () -> UIImage? in
                guard let result = try? await session.data(from: url) else { return nil }
                return Self.decode(result.0, maxPixel: maxPixel)
            }
            running[k as String] = created
            return created
        }
        let image = await task.value
        lock.withLock { running[k as String] = nil }
        if let image { memory.setObject(image, forKey: k, cost: Int(image.size.width * image.size.height * image.scale * image.scale * 4)) }
        return image
    }

    private static func decode(_ data: Data, maxPixel: CGFloat) -> UIImage? {
        guard maxPixel > 0, let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else {
            return UIImage(data: data)?.preparingForDisplay()
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return UIImage(data: data) }
        return UIImage(cgImage: cg)
    }
}

/// A picture from the web, filling its frame (cropped), with a quiet placeholder.
struct RemoteImage: View {
    let url: String?
    /// Longest side in points it's shown at; decoded at that size.
    var maxPoints: CGFloat = 400
    @State var image: UIImage?
    @Environment(\.displayScale) private var scale

    var body: some View {
        Color.clear
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill().transition(.opacity)
                }
            }
            .clipped()
            .task(id: url) {
                guard let url, let u = URL(string: url) else { image = nil; return }
                let px = maxPoints * scale
                if let hit = ImageCache.shared.cached(u, maxPixel: px) { image = hit; return }
                let loaded = await ImageCache.shared.image(u, maxPixel: px)
                withAnimation(.easeOut(duration: 0.15)) { image = loaded }
            }
    }
}
