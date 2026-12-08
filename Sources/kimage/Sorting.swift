import Accelerate
import AppKit
import ImageIO
import Vision

enum SortMode: Int, CaseIterable {
    case name, date, size, ratio, similarity
    var name: String { ["Name", "Date", "Size", "Ratio", "Similarity"][rawValue] }
}

/// Finder order: folder by folder (a folder's own photos before its subfolders), then by name.
func finderOrder(_ a: URL, _ b: URL) -> Bool {
    let fa = a.deletingLastPathComponent().path, fb = b.deletingLastPathComponent().path
    return fa == fb
        ? a.lastPathComponent.localizedStandardCompare(b.lastPathComponent) == .orderedAscending
        : fa.localizedStandardCompare(fb) == .orderedAscending
}

struct PhotoInfo {
    let size: Int64
    let date: Date
    let ratio: Double
}

enum Sorter {
    private static let lock = NSLock()
    private static var infos: [String: PhotoInfo] = [:]
    private static var prints: [String: [Float]] = [:]

    private static let exifDate: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy:MM:dd HH:mm:ss"
        return f
    }()

    static func forget(_ u: URL) {
        lock.lock(); defer { lock.unlock() }
        infos[u.path] = nil
        prints[u.path] = nil
    }

    /// File size, capture date (EXIF, else the file's date) and displayed aspect ratio. Reads only the header.
    static func info(_ u: URL) -> PhotoInfo {
        lock.lock()
        if let i = infos[u.path] { lock.unlock(); return i }
        lock.unlock()
        let rv = try? u.resourceValues(forKeys: [.fileSizeKey, .creationDateKey, .contentModificationDateKey])
        var date = rv?.creationDate ?? rv?.contentModificationDate ?? .distantPast
        var ratio = 1.0
        if let src = CGImageSourceCreateWithURL(u as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
           let p = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] {
            let w = Double(p[kCGImagePropertyPixelWidth] as? Int ?? 0)
            let h = Double(p[kCGImagePropertyPixelHeight] as? Int ?? 0)
            let turned = (p[kCGImagePropertyOrientation] as? Int ?? 1) >= 5   // EXIF orientations 5–8 swap sides
            if w > 0, h > 0 { ratio = turned ? h / w : w / h }
            if let exif = p[kCGImagePropertyExifDictionary] as? [CFString: Any],
               let s = exif[kCGImagePropertyExifDateTimeOriginal] as? String, let d = exifDate.date(from: s) {
                date = d
            }
        }
        let i = PhotoInfo(size: Int64(rv?.fileSize ?? 0), date: date, ratio: ratio)
        lock.lock(); infos[u.path] = i; lock.unlock()
        return i
    }

    /// Vision's image feature print, computed from the thumbnail (fast, and good enough to compare looks).
    static func featurePrint(_ u: URL) -> [Float]? {
        lock.lock()
        if let p = prints[u.path] { lock.unlock(); return p }
        lock.unlock()
        guard let cg = ImageCache.thumbs.object(forKey: u as NSURL) ?? ImageCache.makeThumb(u) else { return nil }
        let request = VNGenerateImageFeaturePrintRequest()
        do { try VNImageRequestHandler(cgImage: cg).perform([request]) } catch { return nil }
        guard let obs = request.results?.first, obs.elementType == .float else { return nil }
        let v = obs.data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        lock.lock(); prints[u.path] = v; lock.unlock()
        return v
    }

    /// `urls` arrive in Finder order; ties keep that order. Returns nil when cancelled.
    static func order(_ urls: [URL], by mode: SortMode, reverse: Bool,
                      cancelled: () -> Bool, progress: (Double) -> Void) -> [URL]? {
        var out: [URL]
        switch mode {
        case .name:
            out = urls
        case .date, .size, .ratio:
            var keys = [Double](repeating: 0, count: urls.count)
            for (k, u) in urls.enumerated() {
                if k % 256 == 0 && cancelled() { return nil }
                let i = info(u)
                keys[k] = mode == .date ? i.date.timeIntervalSince1970 : mode == .size ? Double(i.size) : i.ratio
            }
            out = urls.indices.sorted { keys[$0] == keys[$1] ? $0 < $1 : keys[$0] < keys[$1] }.map { urls[$0] }
        case .similarity:
            var vecs = [[Float]?](repeating: nil, count: urls.count)
            let counter = NSLock()
            var done = 0, reported = 0
            vecs.withUnsafeMutableBufferPointer { buf in
                DispatchQueue.concurrentPerform(iterations: urls.count) { k in
                    guard !cancelled() else { return }
                    buf[k] = featurePrint(urls[k])
                    counter.lock()
                    done += 1
                    let pct = done * 100 / max(urls.count, 1)
                    let report = pct >= reported + 5
                    if report { reported = pct }
                    counter.unlock()
                    if report { progress(Double(pct) / 100) }
                }
            }
            if cancelled() { return nil }
            out = chain(urls, vecs, cancelled: cancelled) ?? urls
            if cancelled() { return nil }
        }
        return reverse ? out.reversed() : out
    }

    /// Start at the first photo and keep hopping to the most similar photo not yet used,
    /// so look-alikes end up next to each other. Photos Vision could not read go last.
    private static func chain(_ urls: [URL], _ vecs: [[Float]?], cancelled: () -> Bool) -> [URL]? {
        let have = vecs.indices.filter { vecs[$0] != nil }
        guard var cur = have.first, let dim = vecs[cur]?.count else { return urls }
        var left = Array(have.dropFirst())
        var order = [cur]
        while !left.isEmpty {
            if order.count % 64 == 0 && cancelled() { return nil }
            let a = vecs[cur]!
            var bestPos = 0
            var bestD = Float.infinity
            for (pos, j) in left.enumerated() {
                var d: Float = 0
                vDSP_distancesq(a, 1, vecs[j]!, 1, &d, vDSP_Length(dim))
                if d < bestD { bestD = d; bestPos = pos }
            }
            cur = left.remove(at: bestPos)
            order.append(cur)
        }
        return (order + vecs.indices.filter { vecs[$0] == nil }).map { urls[$0] }
    }
}
