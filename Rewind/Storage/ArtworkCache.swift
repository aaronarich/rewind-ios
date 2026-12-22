import CryptoKit
import Foundation
import ImageIO
import UIKit

/// One cover at one size: where it comes from, how large to decode it, and how finely to dither it.
struct CoverRequest: Hashable, Sendable {
    let url: String
    let pixels: Int
    let maxPixelSize: Int
    var palette: DitherPalette = .colour
}

/// Two-tier in-memory (`NSCache`) + persistent disk cache for album artwork,
/// deduplicating concurrent requests for the same cover URL.
///
/// All disk reads, network fetches, and bitmap decoding run off the actor on detached tasks,
/// and images are downsampled to the size they are displayed at, so scrolling lists never
/// decode a 640px cover on the main thread for a 42pt thumbnail.
actor ArtworkCache {
    /// `NSCache` is internally thread-safe, which lets views peek synchronously for warm images.
    nonisolated(unsafe) private let memoryCache = NSCache<NSString, UIImage>()
    private let directoryURL: URL
    private let session: URLSession
    private var inFlight: [String: Task<UIImage?, Never>] = [:]
    private var ditherInFlight: [String: Task<UIImage?, Never>] = [:]

    init(directoryName: String = "RewindArtworkCache", session: URLSession = .shared) {
        self.session = session
        memoryCache.countLimit = 600
        memoryCache.totalCostLimit = 64 * 1024 * 1024 // 64 MB of decoded bitmaps

        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        self.directoryURL = caches.appendingPathComponent(directoryName, isDirectory: true)
        try? FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
    }

    // MARK: - Synchronous warm-cache peek

    /// Returns the decoded cover and its dithered overlay only when both are already in memory.
    /// Safe to call from a SwiftUI `body` so revisited rows render without a placeholder flash.
    nonisolated func cachedPair(
        for request: CoverRequest
    ) -> (original: UIImage, dithered: UIImage)? {
        guard let original = memoryCache.object(forKey: Self.imageKey(request.url, request.maxPixelSize)),
              let dithered = cachedDither(for: request)
        else { return nil }
        return (original, dithered)
    }

    /// Just the dithered overlay, if it is already in memory.
    nonisolated func cachedDither(for request: CoverRequest) -> UIImage? {
        memoryCache.object(forKey: Self.ditherKey(request))
    }

    // MARK: - Async loading

    /// Loads a cover, downsampled so its longest edge is at most `maxPixelSize` (0 = full size).
    func image(for urlString: String, maxPixelSize: Int = 0) async -> UIImage? {
        let key = Self.imageKey(urlString, maxPixelSize)
        if let cached = memoryCache.object(forKey: key) {
            return cached
        }
        let flightKey = key as String
        if let existingTask = inFlight[flightKey] {
            return await existingTask.value
        }

        let fileURL = diskURL(for: urlString)
        let task = Task.detached(priority: .userInitiated) { [session] () -> UIImage? in
            if let diskData = try? Data(contentsOf: fileURL),
               let image = Self.decode(diskData, maxPixelSize: maxPixelSize)
            {
                return image
            }
            guard let url = URL(string: urlString) else { return nil }
            do {
                let (data, response) = try await session.data(from: url)
                guard let http = response as? HTTPURLResponse,
                      (200..<300).contains(http.statusCode),
                      let image = Self.decode(data, maxPixelSize: maxPixelSize)
                else { return nil }
                try? data.write(to: fileURL, options: .atomic)
                return image
            } catch {
                return nil
            }
        }
        inFlight[flightKey] = task
        let result = await task.value
        inFlight[flightKey] = nil
        if let result {
            memoryCache.setObject(result, forKey: key, cost: Self.cost(of: result))
        }
        return result
    }

    func ditheredImage(
        for request: CoverRequest
    ) async -> (original: UIImage, dithered: UIImage?)? {
        guard let original = await image(for: request.url, maxPixelSize: request.maxPixelSize) else { return nil }
        let ditherKey = Self.ditherKey(request)
        if let cached = memoryCache.object(forKey: ditherKey) {
            return (original, cached)
        }
        let flightKey = ditherKey as String
        if let existing = ditherInFlight[flightKey] {
            return (original, await existing.value)
        }
        let task = Task.detached(priority: .userInitiated) {
            BayerDitherRenderer.dither(original, pixels: request.pixels, palette: request.palette)
        }
        ditherInFlight[flightKey] = task
        let dithered = await task.value
        ditherInFlight[flightKey] = nil
        if let dithered {
            memoryCache.setObject(dithered, forKey: ditherKey, cost: Self.cost(of: dithered))
        }
        return (original, dithered)
    }

    // MARK: - Maintenance

    /// Bounded LRU disk cache pruning (~150 MB default) executed lazily off the main thread.
    func pruneDiskCacheIfNeeded(maxBytes: Int64 = 150 * 1024 * 1024) async {
        let directoryURL = directoryURL
        await Task.detached(priority: .utility) {
            let keys: Set<URLResourceKey> = [.fileSizeKey, .contentAccessDateKey, .contentModificationDateKey]
            guard let urls = try? FileManager.default.contentsOfDirectory(
                at: directoryURL,
                includingPropertiesForKeys: Array(keys),
                options: [.skipsHiddenFiles]
            ) else { return }

            var entries: [(url: URL, size: Int64, date: Date)] = []
            entries.reserveCapacity(urls.count)
            var totalSize: Int64 = 0
            for url in urls {
                guard let vals = try? url.resourceValues(forKeys: keys),
                      let size = vals.fileSize
                else { continue }
                let date = vals.contentAccessDate ?? vals.contentModificationDate ?? .distantPast
                entries.append((url, Int64(size), date))
                totalSize += Int64(size)
            }
            guard totalSize > maxBytes else { return }

            let targetBytes = Int64(Double(maxBytes) * 0.8)
            entries.sort { $0.date < $1.date }
            for entry in entries {
                guard totalSize > targetBytes else { break }
                try? FileManager.default.removeItem(at: entry.url)
                totalSize -= entry.size
            }
        }.value
    }

    func clearCache() {
        memoryCache.removeAllObjects()
        try? FileManager.default.removeItem(at: directoryURL)
        try? FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
    }

    func diskSizeBytes() async -> Int64 {
        let directoryURL = directoryURL
        return await Task.detached(priority: .utility) {
            guard let enumerator = FileManager.default.enumerator(
                at: directoryURL,
                includingPropertiesForKeys: [.fileSizeKey]
            ) else { return 0 }
            var total: Int64 = 0
            while let fileURL = enumerator.nextObject() as? URL {
                if let size = try? fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize {
                    total += Int64(size)
                }
            }
            return total
        }.value
    }

    // MARK: - Helpers

    private func diskURL(for urlString: String) -> URL {
        let digest = SHA256.hash(data: Data(urlString.utf8))
        let name = digest.map { String(format: "%02x", $0) }.joined()
        return directoryURL.appendingPathComponent(name)
    }

    private static func imageKey(_ urlString: String, _ maxPixelSize: Int) -> NSString {
        (maxPixelSize > 0 ? "\(urlString)#max-\(maxPixelSize)" : urlString) as NSString
    }

    private static func ditherKey(_ request: CoverRequest) -> NSString {
        "\(request.url)#max-\(request.maxPixelSize)#\(request.palette.rawValue)-\(request.pixels)" as NSString
    }

    private static func cost(of image: UIImage) -> Int {
        guard let cg = image.cgImage else { return 0 }
        return cg.bytesPerRow * cg.height
    }

    /// Decodes (and optionally downsamples) entirely off the main thread via ImageIO so the
    /// returned bitmap is ready to draw without a lazy decode hitch during scrolling.
    private static func decode(_ data: Data, maxPixelSize: Int) -> UIImage? {
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions) else {
            return UIImage(data: data)
        }
        var options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        // Never upscale: ImageIO clamps to the source size when the limit is larger.
        options[kCGImageSourceThumbnailMaxPixelSize] = maxPixelSize > 0 ? maxPixelSize : 2048
        if let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
            return UIImage(cgImage: cgImage)
        }
        return UIImage(data: data)
    }
}
