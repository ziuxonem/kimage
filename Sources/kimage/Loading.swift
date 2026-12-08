import AppKit
import ImageIO

/// A decoded image for the main view: screen-sized unless the original is smaller.
final class Decoded {
    let image: CGImage
    let isFull: Bool
    init(_ image: CGImage, isFull: Bool) { self.image = image; self.isFull = isFull }
}

/// Thread-safe "latest request" counter, so background work can skip requests the user already moved past.
final class LatestToken {
    private let lock = NSLock()
    private var value = 0
    func next() -> Int { lock.lock(); defer { lock.unlock() }; value += 1; return value }
    var current: Int { lock.lock(); defer { lock.unlock() }; return value }
}

enum ImageCache {
    /// Screen-sized decodes of recently shown and neighboring photos.
    static let display: NSCache<NSURL, Decoded> = {
        let c = NSCache<NSURL, Decoded>()
        c.countLimit = 4
        c.totalCostLimit = 256 << 20
        return c
    }()

    static let thumbs: NSCache<NSURL, CGImage> = {
        let c = NSCache<NSURL, CGImage>()
        c.countLimit = 5000
        c.totalCostLimit = 256 << 20
        return c
    }()

    /// One large decode at a time; stale requests are skipped before they start.
    static let decodeQueue = DispatchQueue(label: "kimage.decode", qos: .userInitiated)
    static let prefetchQueue = DispatchQueue(label: "kimage.prefetch", qos: .utility)
    static let thumbQueue: OperationQueue = {
        let q = OperationQueue()
        q.maxConcurrentOperationCount = max(2, ProcessInfo.processInfo.activeProcessorCount / 2)
        q.qualityOfService = .userInitiated
        return q
    }()

    /// Largest screen side in pixels: decoding beyond this only costs time.
    static let screenSide: Int = {
        let sides = NSScreen.screens.map { max($0.frame.width, $0.frame.height) * $0.backingScaleFactor }
        return Int(sides.max() ?? 3000)
    }()

    static let thumbSide = 256

    static func cost(_ cg: CGImage) -> Int { cg.bytesPerRow * cg.height }

    static func forget(_ u: URL) {
        display.removeObject(forKey: u as NSURL)
        thumbs.removeObject(forKey: u as NSURL)
    }

    private static func source(_ u: URL) -> CGImageSource? {
        CGImageSourceCreateWithURL(u as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary)
    }

    static func decodeDisplay(_ u: URL, maxSide: Int) -> Decoded? {
        guard let src = source(u) else { return nil }
        let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] ?? [:]
        let side = max(props[kCGImagePropertyPixelWidth] as? Int ?? 0, props[kCGImagePropertyPixelHeight] as? Int ?? 0)
        guard side > 0 else { return CGImageSourceCreateImageAtIndex(src, 0, nil).map { Decoded($0, isFull: true) } }
        // Halve while the result still covers the screen: JPEG/HEIC decode fast at 1/2, 1/4, 1/8 size,
        // but resampling to an arbitrary size is slower than a full decode.
        var target = side
        while target / 2 >= maxSide { target /= 2 }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: target,
        ]
        return CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary).map { Decoded($0, isFull: target >= side) }
    }

    /// Uses the preview embedded in the file when there is one (fast); decodes otherwise.
    static func makeThumb(_ u: URL) -> CGImage? {
        guard let src = source(u) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageIfAbsent: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: thumbSide,
        ]
        return CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary)
    }

    /// Makes a thumbnail in the background; cancel the returned operation when the cell scrolls away.
    static func requestThumb(_ u: URL, done: @escaping (CGImage?) -> Void) -> Operation {
        let op = BlockOperation()
        op.addExecutionBlock { [weak op] in
            guard let op, !op.isCancelled else { return }
            let cg = makeThumb(u)
            if let cg { thumbs.setObject(cg, forKey: u as NSURL, cost: cost(cg)) }
            DispatchQueue.main.async { done(cg) }
        }
        thumbQueue.addOperation(op)
        return op
    }
}
