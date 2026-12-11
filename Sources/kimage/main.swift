import AppKit
import CoreImage
import ImageIO
import UniformTypeIdentifiers

/// The key list shown by ? and on the start screen: sections of (keys, what they do).
struct HelpSection { let title: String; let rows: [(keys: String, what: String)] }
let keyHelp: [HelpSection] = [
    HelpSection(title: "Browse", rows: [
        ("← →  Q W", "previous / next photo (also ↑ ↓, Space, scrolling, Page Up and Down)"),
        ("Home  End", "first / last photo"),
        ("L  ⇧L", "sort: Name → Date → Size → Ratio → Similarity / reverse"),
        ("\\", "filter: All → Picked → Unflagged → Rejected"),
        ("S", "include photos in subfolders (on/off)"),
    ]),
    HelpSection(title: "Panes", rows: [
        ("E", "folder tree: arrows move, ← → fold, Esc or Return back; other keys act on the photos"),
        ("F", "thumbnails: arrows move, Return back, Esc or F close"),
        ("⇧-arrows  A", "select a range / all (also ⇧-click, ⌘-click)"),
        ("M", "select without ⇧: → adds, ← goes back, Space removes; M stops, Esc cancels"),
    ]),
    HelpSection(title: "Cull", rows: [
        ("P  O  U", "pick / reject (or X) / unflag the photo or the selection"),
        ("Z", "undo the last flag"),
        ("⌫  D", "move to Trash (⌘Z puts it back)"),
        ("⇧⌘⌫", "move all rejected photos to Trash"),
    ]),
    HelpSection(title: "Edit", rows: [
        ("C", "crop: drag a box or its corners, ← → ratio, X portrait/landscape, Return apply"),
        ("H  V", "straighten: drag along a line that should be horizontal / vertical"),
        ("R  ⇧R", "rotate 90° right / left"),
        ("T", "effects: ← → or 0–9 choose, Return apply"),
        ("⌘S", "save"),
        ("⌘Z  ⇧⌘Z", "undo / redo"),
    ]),
    HelpSection(title: "Window", rows: [
        ("⇧⌘R", "Show in Finder (or right-click)"),
        ("⌃⌘F", "full screen (or double-click)"),
        ("B", "blackout: a harmless picture instead (B again to come back)"),
        ("?", "this help (any key closes it)"),
        ("Esc", "cancel the current mode, or quit"),
    ]),
]

/// The filters macOS Photos offers, provided by Core Image (first available name wins).
let photoEffects: [(name: String, filter: String?)] = [
    ("Original", nil),
    ("Vivid", "CIPhotoEffect3DVivid"),
    ("Vivid Warm", "CIPhotoEffect3DVividWarm"),
    ("Vivid Cool", "CIPhotoEffect3DVividCool"),
    ("Dramatic", "CIPhotoEffect3DDramatic"),
    ("Dramatic Warm", "CIPhotoEffect3DDramaticWarm"),
    ("Dramatic Cool", "CIPhotoEffect3DDramaticCool"),
    ("Mono", "CIPhotoEffectMono"),
    ("Silvertone", "CIPhotoEffect3DSilverplate"),
    ("Noir", CIFilter(name: "CIPhotoEffect3DNoir") != nil ? "CIPhotoEffect3DNoir" : "CIPhotoEffectNoir"),
].filter { $0.filter == nil || CIFilter(name: $0.filter!) != nil }

/// Crop aspect ratios (width / height in landscape form). 0 = the image's own ratio.
let cropRatios: [(name: String, value: CGFloat?)] = [
    ("Free", nil), ("Original", 0), ("Square", 1), ("16:9", 16.0 / 9), ("3:2", 1.5),
    ("4:3", 4.0 / 3), ("5:4", 1.25), ("7:5", 1.4),
]

// MARK: - Show in Finder (right-click menus and File → Show in Finder)

final class FinderReveal: NSObject {
    static let shared = FinderReveal()

    static func show(_ urls: [URL]) {
        guard !urls.isEmpty else { return NSSound.beep() }
        NSWorkspace.shared.activateFileViewerSelecting(urls)
    }

    /// A context menu whose one item reveals `urls` (files or folders) in Finder.
    static func menu(for urls: [URL]) -> NSMenu {
        let m = NSMenu()
        let item = NSMenuItem(title: "Show in Finder", action: #selector(reveal(_:)), keyEquivalent: "")
        item.target = shared
        item.representedObject = urls
        m.addItem(item)
        return m
    }

    @objc private func reveal(_ item: NSMenuItem) { Self.show(item.representedObject as? [URL] ?? []) }
}

// MARK: - Overlay (crop box, align line, hints)

final class Overlay: NSView {
    weak var owner: ImageView?
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect: NSRect) { owner?.drawOverlay() }
}

// MARK: - Image view

final class ImageView: NSView {
    enum Mode { case view, crop, alignH, alignV, effect }
    private enum Drag { case none, line, box(anchor: NSPoint), move(offset: NSSize) }

    private(set) var url: URL?
    private(set) var files: [URL] = []
    private(set) var currentFolder: URL?
    var onFolder: ((URL) -> Void)?          // the shown folder changed
    var onToggleSidebar: (() -> Void)?
    var onMouseDown: (() -> Void)?
    var onToggleThumbs: (() -> Void)?
    var onMark: (() -> Void)?               // M: open the thumbnails and start selecting
    var onIndexChanged: ((Int) -> Void)?
    var onFilesChanged: (() -> Void)?
    var onEmpty: (() -> Void)?              // nothing left to show: empty folder, last photo trashed or filtered out
    var onFlagChanged: ((Int) -> Void)?     // index of the thumbnail to redraw
    private(set) var allFiles: [URL] = []    // the whole folder; `files` is what the filter shows
    private var flags: [String: Flag] = [:]  // by file name
    private(set) var filter = PhotoFilter.all
    var autoAdvance = true   // off while the thumbnail pane is open
    private var lastShown: URL?
    func flag(of u: URL) -> Flag { flags[u.path] ?? .none }
    /// Include photos in all subfolders of the current folder (S). Remembered between launches.
    private(set) var recursive = UserDefaults.standard.bool(forKey: "includeSubfolders")
    private var listToken = 0
    private var scanning = false
    private(set) var sortMode = SortMode(rawValue: UserDefaults.standard.integer(forKey: "sortMode")) ?? .name
    private(set) var sortReverse = UserDefaults.standard.bool(forKey: "sortReverse")
    private let sortLatest = LatestToken()
    var onSortChanged: (() -> Void)?
    func count(_ f: PhotoFilter) -> Int { allFiles.reduce(0) { $0 + (f.passes(flag(of: $1)) ? 1 : 0) } }
    var isIdle: Bool { mode == .view }
    /// Width over height of the photo on screen (nil when there is none).
    var photoAspect: CGFloat? { (image ?? placeholder).map { CGFloat($0.width) / CGFloat($0.height) } }
    private(set) var index = 0
    private var image: CGImage? {
        didSet { refreshLayer(); needsLayout = true; overlay.needsDisplay = true }
    }
    /// Shown while the next photo decodes (its thumbnail, or the previous photo).
    private var placeholder: CGImage? {
        didSet { refreshLayer(); needsLayout = true }
    }
    private var isPreview = false   // `image` is a screen-sized decode; full size is decoded before editing
    private let latest = LatestToken()
    private var saved: CGImage?
    private var undoStack: [CGImage] = []
    private var redoStack: [CGImage] = []
    private var lastTrash: [(original: URL, trashed: URL)] = []
    var selectionCount = 1 { didSet { overlay.needsDisplay = true } }   // thumbnails selected in the pane
    private var mode = Mode.view {
        didSet {
            drag = .none
            lineStart = nil
            lineEnd = nil
            if mode != .effect { effectPreview = nil; effectBase = nil }
            refreshLayer()
            overlay.needsDisplay = true
        }
    }
    private var drag = Drag.none
    private var lineStart: NSPoint?
    private var lineEnd: NSPoint?
    private var cropNorm: CGRect?          // crop box as a fraction of the image (bottom-left origin)
    private var ratioIndex = 0
    private var ratioFlip = false
    private var effectIndex = 0
    private var effectBase: CIImage?       // screen-sized copy used for live previews
    private var effectPreview: CGImage?
    private var hud: String?
    /// The ? key list, shown until a key or a click.
    var helpShown = false { didSet { if helpShown != oldValue { overlay.needsDisplay = true } } }
    private var hudToken = 0
    private var discardArmed = false

    private let imageLayer = CALayer()
    private let overlay = Overlay()
    private let ciContext = CIContext()

    var dirty: Bool { image != nil && image !== saved }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        imageLayer.contentsGravity = .resize
        imageLayer.minificationFilter = .trilinear
        imageLayer.zPosition = -1
        layer?.addSublayer(imageLayer)
        overlay.owner = self
        overlay.frame = bounds
        overlay.autoresizingMask = [.width, .height]
        addSubview(overlay)
        registerForDraggedTypes([.fileURL])
    }

    required init?(coder: NSCoder) { fatalError() }

    override var acceptsFirstResponder: Bool { true }

    private func refreshLayer() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        imageLayer.contents = (mode == .effect ? effectPreview : nil) ?? image ?? placeholder
        CATransaction.commit()
    }

    // Image rect in view coordinates (aspect fit, centered).
    private var imageRect: NSRect {
        guard let img = image ?? placeholder else { return .zero }
        let w = CGFloat(img.width), h = CGFloat(img.height)
        let s = min(bounds.width / w, bounds.height / h)
        let size = NSSize(width: w * s, height: h * s)
        return NSRect(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2,
                      width: size.width, height: size.height)
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        imageLayer.frame = imageRect
        CATransaction.commit()
        overlay.needsDisplay = true
    }

    // MARK: Opening and navigation

    func open(_ u: URL) {
        guard confirmDiscard() else { return }
        mode = .view
        if currentFolder != u.deletingLastPathComponent() { flagHistory = [] }
        currentFolder = u.deletingLastPathComponent()
        list(u.deletingLastPathComponent()) { [weak self] in
            guard let self else { return }
            if !self.files.contains(where: { $0.path == u.path }), self.allFiles.contains(where: { $0.path == u.path }) {
                self.filter = .all   // the opened photo is hidden by the filter: show everything
                self.files = self.allFiles
                self.onFilesChanged?()
            }
            if let i = self.files.firstIndex(where: { $0.path == u.path }) {
                self.load(i, fit: true)
            } else {
                self.allFiles = [u]
                self.files = [u]
                self.onFilesChanged?()
                self.load(0, fit: true)
            }
        }
    }

    /// Read the folder (and its subfolders when `recursive`) with flags, apply the filter, then `done`.
    /// A single folder is read at once; a recursive scan runs in the background so big trees never freeze the window.
    /// Set while a folder just opened is being sorted: show the first photo of the sorted list.
    private var showFirstAfterSort = false

    private func list(_ dir: URL, showFirst: Bool = false, then done: @escaping () -> Void = {}) {
        listToken += 1
        let token = listToken
        let apply: ([(url: URL, flag: Flag)]) -> Void = { [weak self] scan in
            guard let self, token == self.listToken else { return }
            self.scanning = false
            self.allFiles = scan.map(\.url)
            self.flags = Dictionary(scan.map { ($0.url.path, $0.flag) }, uniquingKeysWith: { a, _ in a })
            self.files = self.allFiles.filter { self.filter.passes(self.flag(of: $0)) }
            self.onFilesChanged?()
            self.overlay.needsDisplay = true
            done()
            if self.files.isEmpty { self.onEmpty?() }
            if self.sortMode != .name || self.sortReverse {
                self.showFirstAfterSort = showFirst
                self.resort()
            }
        }
        guard recursive else { return apply(scanImages(in: dir)) }
        scanning = true
        overlay.needsDisplay = true
        DispatchQueue.global(qos: .userInitiated).async {
            let scan = scanImages(in: dir, recursive: true)
            DispatchQueue.main.async { apply(scan) }
        }
    }

    /// S: include or leave out subfolders, keeping the shown photo when it is still in the list.
    func toggleRecursive() {
        guard let dir = currentFolder, confirmDiscard() else { return }
        mode = .view
        recursive.toggle()
        UserDefaults.standard.set(recursive, forKey: "includeSubfolders")
        let current = url ?? lastShown
        list(dir) { [weak self] in
            guard let self else { return }
            if let current, let i = self.files.firstIndex(where: { $0.path == current.path }) {
                if self.url != nil { self.index = i; self.onIndexChanged?(i) } else { self.load(i) }
            } else if self.files.isEmpty {
                self.clearShown()
            } else {
                self.load(0)
            }
            self.flash((self.recursive ? "Including subfolders" : "This folder only") + " (\(self.files.count) photos)")
        }
    }

    // MARK: Sorting

    func setSort(_ m: SortMode, reverse: Bool) {
        sortMode = m
        sortReverse = reverse
        UserDefaults.standard.set(m.rawValue, forKey: "sortMode")
        UserDefaults.standard.set(reverse, forKey: "sortReverse")
        onSortChanged?()
        overlay.needsDisplay = true
        resort(announce: true)
    }

    private var sortLabel: String { "\(sortMode.name) \(sortReverse ? "↓" : "↑")" }

    /// Reorder in the background (metadata and Vision work stay off the main thread); the shown photo stays put.
    private func resort(announce: Bool = false) {
        let token = sortLatest.next()
        if let h = hud, h.hasPrefix("Comparing") || h.hasPrefix("Sorting") { hud = nil; overlay.needsDisplay = true }
        let base = allFiles.sorted(by: finderOrder)
        let mode = sortMode, reverse = sortReverse
        if mode == .name {
            applyOrder(reverse ? base.reversed() : base)
            if announce { flash("Sorted by \(sortLabel)", seconds: 1.2) }
            return
        }
        if announce { flash("Sorting by \(mode.name.lowercased())…", seconds: 60) }
        let latest = sortLatest
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Sorter.order(base, by: mode, reverse: reverse,
                cancelled: { latest.current != token },
                progress: { p in
                    DispatchQueue.main.async { [weak self] in
                        guard let self, latest.current == token else { return }
                        self.flash("Comparing photos… \(Int(p * 100))%", seconds: 60)
                    }
                })
            DispatchQueue.main.async { [weak self] in
                guard let self, let result, latest.current == token else { return }
                self.applyOrder(result)
                if announce || mode == .similarity { self.flash("Sorted by \(self.sortLabel)", seconds: 1.2) }
            }
        }
    }

    private func applyOrder(_ order: [URL]) {
        // The list may have changed meanwhile (trash, put back): keep exactly the current photos.
        let present = Set(allFiles.map(\.path))
        var all = order.filter { present.contains($0.path) }
        let placed = Set(all.map(\.path))
        all += allFiles.filter { !placed.contains($0.path) }
        let current = files.indices.contains(index) ? files[index] : nil
        allFiles = all
        files = all.filter { filter.passes(flag(of: $0)) }
        if let current, let i = files.firstIndex(where: { $0.path == current.path }) { index = i }
        onFilesChanged?()
        if showFirstAfterSort {
            showFirstAfterSort = false
            if !files.isEmpty, index != 0 { return load(0) }
        }
        onIndexChanged?(index)
    }

    private func clearShown() {
        _ = latest.next()
        url = nil
        image = nil
        placeholder = nil
        saved = nil
        undoStack = []
        redoStack = []
    }

    // MARK: Flags and filter

    func setFlag(_ f: Flag) {
        guard files.indices.contains(index) else { return }
        setFlag(f, on: [files[index]])
    }

    /// Flag several photos (the pane's selection, or just the shown one).
    func setFlag(_ f: Flag, on urls: [URL]) {
        var failed = 0
        var changed: [(url: URL, old: Flag)] = []
        for u in urls {
            let old = flag(of: u)
            do { try Flag.write(f, to: u); flags[u.path] = f; if old != f { changed.append((u, old)) } } catch { failed += 1 }
        }
        if !changed.isEmpty {
            flagHistory.append(changed)
            if flagHistory.count > 200 { flagHistory.removeFirst() }
        }
        overlay.needsDisplay = true
        let names = Set(urls.map(\.path))
        if !filter.passes(f) && !dirty {   // they no longer match the filter: drop them and move on, like Lightroom
            let current = files.indices.contains(index) ? files[index] : nil
            let firstGone = files.firstIndex { names.contains($0.path) } ?? index
            files.removeAll { names.contains($0.path) }
            onFilesChanged?()
            if let current, !names.contains(current.path),
               let i = files.firstIndex(where: { $0.path == current.path }) {
                index = i
                onIndexChanged?(i)
            } else if files.isEmpty {
                clearShown()
                onEmpty?()
            } else {
                load(min(firstGone, files.count - 1))
            }
        } else {
            for (i, u) in files.enumerated() where names.contains(u.path) { onFlagChanged?(i) }
            if urls.count == 1, autoAdvance, f != .none, index + 1 < files.count {
                go(to: index + 1)   // culling in the main view: pick/reject moves on (stops at the last photo)
            }
        }
        let what = urls.count == 1 ? f.label : "\(f.label) \(urls.count - failed) photos"
        flash(failed == 0 ? what : "\(what) — \(failed) couldn't be changed", seconds: 1.2)
    }

    /// Flag changes Z takes back, newest last: each file with the flag it had before. Cleared when another folder opens.
    private var flagHistory: [[(url: URL, old: Flag)]] = []

    /// Z: put back the flags the last P / O / X / U changed, and show that photo again.
    func undoFlag() {
        guard let batch = flagHistory.popLast() else { return flash("No flag change to undo", seconds: 1.2) }
        var failed = 0
        for (u, old) in batch {
            do { try Flag.write(old, to: u); flags[u.path] = old } catch { failed += 1 }
        }
        let names = Set(batch.map(\.url.path))
        if filter != .all {
            // Photos the change had filtered out come back (and ones it let in go away again).
            let current = files.indices.contains(index) ? files[index] : nil
            files = allFiles.filter { filter.passes(flag(of: $0)) }
            if let current, let i = files.firstIndex(where: { $0.path == current.path }) { index = i }
            onFilesChanged?()
        } else {
            for (i, u) in files.enumerated() where names.contains(u.path) { onFlagChanged?(i) }
        }
        if let i = files.firstIndex(where: { $0.path == batch[0].url.path }) {
            if url == nil || !files.indices.contains(index) { load(i) }
            else if i != index { go(to: i) }
            else { onIndexChanged?(i) }
        } else if files.isEmpty {
            clearShown()
        } else if url == nil || !files.indices.contains(index) {
            load(min(index, files.count - 1))
        } else {
            onIndexChanged?(index)
        }
        overlay.needsDisplay = true
        let what = batch.count == 1 ? "back to \(batch[0].old.label.lowercased())" : "\(batch.count) photos"
        flash("Undid flag: \(what)" + (failed > 0 ? " — \(failed) couldn't be changed" : ""), seconds: 1.2)
    }

    func setFilter(_ f: PhotoFilter) {
        guard f != filter else { return }
        guard confirmDiscard() else { return }
        mode = .view
        filter = f
        let current = url ?? lastShown
        files = allFiles.filter { filter.passes(flag(of: $0)) }
        onFilesChanged?()
        if let current, let i = files.firstIndex(where: { $0.path == current.path }) {
            if url != nil { index = i; onIndexChanged?(i) } else { load(i) }
        } else if files.isEmpty {
            clearShown()
            onEmpty?()
        } else {
            load(0)
        }
        flash("Showing \(f.name.lowercased()) (\(files.count))", seconds: 1.2)
        overlay.needsDisplay = true
    }

    static func decode(_ u: URL) -> CGImage? {
        guard let src = CGImageSourceCreateWithURL(u as CFURL, nil) else { return nil }
        let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] ?? [:]
        let side = max(props[kCGImagePropertyPixelWidth] as? Int ?? 0, props[kCGImagePropertyPixelHeight] as? Int ?? 0)
        guard side > 0 else { return CGImageSourceCreateImageAtIndex(src, 0, nil) }
        // Full-size "thumbnail" = decoded image with EXIF orientation applied.
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: side,
        ]
        return CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary)
    }

    func load(_ i: Int, fit: Bool = false) {
        index = i
        onIndexChanged?(i)
        let u = files[i]
        let token = latest.next()
        window?.title = u.lastPathComponent
        if let d = ImageCache.display.object(forKey: u as NSURL) {
            return finishLoad(u, d, fit: fit)
        }
        // Show something at once: the thumbnail if we have it, else keep the previous picture.
        placeholder = ImageCache.thumbs.object(forKey: u as NSURL) ?? image ?? placeholder
        url = nil
        image = nil
        saved = nil
        mode = .view
        let side = ImageCache.screenSide
        ImageCache.decodeQueue.async { [latest] in
            guard latest.current == token else { return }   // the user already moved on
            let d = ImageCache.decodeDisplay(u, maxSide: side)
            if let d { ImageCache.display.setObject(d, forKey: u as NSURL, cost: ImageCache.cost(d.image)) }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.latest.current == token else { return }
                guard let d else { self.placeholder = nil; self.flash("Can't open \(u.lastPathComponent)"); return }
                self.finishLoad(u, d, fit: fit)
            }
        }
    }

    private func finishLoad(_ u: URL, _ d: Decoded, fit: Bool) {
        let firstPhoto = lastShown == nil
        url = u
        lastShown = u
        placeholder = nil
        image = d.image
        saved = d.image
        isPreview = !d.isFull
        undoStack = []
        redoStack = []
        mode = .view
        window?.title = u.lastPathComponent
        if !recursive || currentFolder == nil { currentFolder = u.deletingLastPathComponent() }
        onFolder?(currentFolder ?? u.deletingLastPathComponent())
        if fit && firstPhoto { fitWindow() }   // size to the photo only once: after that the window keeps the size the user gave it
        prefetch(around: index)
    }

    /// Decode the neighbors in the background so the next arrow press is instant.
    private func prefetch(around i: Int) {
        guard files.count > 1 else { return }
        let token = latest.current
        let side = ImageCache.screenSide
        for j in [i + 1, i - 1] {
            let u = files[(j + files.count) % files.count]
            guard ImageCache.display.object(forKey: u as NSURL) == nil else { continue }
            ImageCache.prefetchQueue.async { [latest] in
                guard latest.current == token, ImageCache.display.object(forKey: u as NSURL) == nil,
                      let d = ImageCache.decodeDisplay(u, maxSide: side) else { return }
                ImageCache.display.setObject(d, forKey: u as NSURL, cost: ImageCache.cost(d.image))
            }
        }
    }

    /// Swap the screen-sized decode for the full-size image before an edit.
    private func ensureFull() -> Bool {
        guard image != nil else { return false }
        guard isPreview, !dirty, let u = url else { return true }
        guard let full = Self.decode(u) else { flash("Can't read the full image"); return false }
        image = full
        saved = full
        isPreview = false
        return true
    }

    /// Show the first image of a folder (chosen in the sidebar).
    func openFolder(_ dir: URL) {
        guard dir.path != currentFolder?.path else { return }
        guard confirmDiscard() else {
            if let c = currentFolder { onFolder?(c) }   // put the sidebar selection back
            return
        }
        mode = .view
        if currentFolder != dir { flagHistory = [] }
        currentFolder = dir
        clearShown()
        allFiles = []
        files = []
        onFilesChanged?()
        window?.title = dir.lastPathComponent
        // Show the first photo of the list as sorted (until sorting finishes, the first by name).
        list(dir, showFirst: true) { [weak self] in
            guard let self, !self.files.isEmpty else { return }
            self.load(0)
        }
    }

    func go(to i: Int) {
        guard files.indices.contains(i), i != index else { return }
        showFirstAfterSort = false   // the user moved on: keep their photo when sorting finishes
        guard confirmDiscard() else { onIndexChanged?(index); return }
        load(i)
    }

    func step(_ d: Int) {
        guard !files.isEmpty else { return }
        go(to: (index + d + files.count) % files.count)
    }

    /// Scrolling over the photo steps through the folder, the way the same gesture moves through
    /// the thumbnails: content up (wheel down, or two fingers up with natural scrolling) is the next photo.
    /// A wheel steps once per notch; a trackpad once per `scrollStep` points, ignoring momentum,
    /// and it stops at the first and last photo instead of wrapping around.
    private var scrollSum: CGFloat = 0
    private let scrollStep: CGFloat = 40
    override func scrollWheel(with e: NSEvent) {
        guard isIdle, !files.isEmpty else { return }
        let dy = e.scrollingDeltaY, dx = e.scrollingDeltaX
        let d = abs(dy) >= abs(dx) ? dy : dx
        if !e.hasPreciseScrollingDeltas {
            if d != 0 { go(to: min(max(index + (d < 0 ? 1 : -1), 0), files.count - 1)) }
            return
        }
        if e.phase == .began { scrollSum = 0 }
        guard e.momentumPhase.isEmpty else { return }
        scrollSum += d
        while abs(scrollSum) >= scrollStep {
            let forward = scrollSum < 0
            scrollSum += forward ? scrollStep : -scrollStep
            go(to: min(max(index + (forward ? 1 : -1), 0), files.count - 1))
        }
    }

    private func fitWindow() {
        guard let w = window, let img = image, !w.styleMask.contains(.fullScreen),
              let vf = (w.screen ?? NSScreen.main)?.visibleFrame else { return }
        let s = min(vf.width * 0.85 / CGFloat(img.width), vf.height * 0.85 / CGFloat(img.height), 1)
        let size = NSSize(width: max(CGFloat(img.width) * s, 240), height: max(CGFloat(img.height) * s, 160))
        w.setFrame(NSRect(x: vf.midX - size.width / 2, y: vf.midY - size.height / 2,
                          width: size.width, height: size.height), display: true)
    }

    /// True if it's fine to drop the current edits. First call with unsaved edits warns; a repeat discards.
    func confirmDiscard() -> Bool {
        if !dirty || discardArmed { discardArmed = false; return true }
        discardArmed = true
        flash("Unsaved edits — ⌘S to save, repeat to discard")
        return false
    }

    // MARK: Trash

    private func trashCurrent() {
        guard let u = url else { return }
        trash([u])
    }

    /// Move photos to the Trash; ⌘Z puts the whole batch back.
    func trash(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        mode = .view
        var done: [(original: URL, trashed: URL)] = []
        var failure: String?
        for u in urls {
            var resulting: NSURL?
            do {
                try FileManager.default.trashItem(at: u, resultingItemURL: &resulting)
                if let r = resulting as URL? { done.append((u, r)) }
                ImageCache.forget(u)
            } catch {
                failure = error.localizedDescription
            }
        }
        guard !done.isEmpty else { return flash("Can't move to Trash: \(failure ?? "unknown error")") }
        lastTrash = done
        let names = Set(done.map { $0.original.path })
        let current = files.indices.contains(index) ? files[index] : nil
        let firstGone = files.firstIndex { names.contains($0.path) } ?? index
        files.removeAll { names.contains($0.path) }
        allFiles.removeAll { names.contains($0.path) }
        onFilesChanged?()
        if let current, !names.contains(current.path),
           let i = files.firstIndex(where: { $0.path == current.path }) {
            index = i
            onIndexChanged?(i)
        } else {
            url = nil
            saved = image   // edits go with the file; no unsaved-edits warning
            if files.isEmpty {
                clearShown()
                window?.title = "Kimage"
                onEmpty?()
            } else {
                load(min(firstGone, files.count - 1))
            }
        }
        let what = done.count == 1 ? done[0].original.lastPathComponent : "\(done.count) photos"
        flash("Moved \(what) to Trash — ⌘Z to put back" + (failure == nil ? "" : " (some couldn't be moved)"))
    }

    private func restoreTrash() -> Bool {
        guard !lastTrash.isEmpty else { return false }
        let batch = lastTrash
        lastTrash = []
        var restored: [URL] = []
        for t in batch where (try? FileManager.default.moveItem(at: t.trashed, to: t.original)) != nil {
            restored.append(t.original)
        }
        guard let first = restored.first else {
            flash("Can't put back — use Put Back in the Finder's Trash")
            return true
        }
        mode = .view
        list(currentFolder ?? first.deletingLastPathComponent()) { [weak self] in
            guard let self, let i = self.files.firstIndex(where: { $0.path == first.path }) else { return }
            self.load(i)
        }
        let what = restored.count == 1 ? first.lastPathComponent : "\(restored.count) photos"
        flash("Put back \(what)" + (restored.count < batch.count ? " — some couldn't be put back" : ""))
        return true
    }

    // MARK: Keyboard

    override func keyDown(with e: NSEvent) {
        guard e.modifierFlags.intersection([.command, .option, .control]).isEmpty else {
            return super.keyDown(with: e)
        }
        let shift = e.modifierFlags.contains(.shift)
        let ch = e.charactersIgnoringModifiers ?? ""
        let key = ch == "R" ? "R" : ch.lowercased()
        // Any key closes the help; Esc only closes it, other keys then do their job.
        if helpShown, key != "?", key != "/" {
            helpShown = false
            if e.keyCode == 53 { return }
        }

        // Previous / next: photos normally, options inside crop and effect modes.
        var dir = 0
        switch e.keyCode {
        case 123, 126, 116: dir = -1                  // ← ↑ PageUp
        case 124, 125, 121: dir = 1                   // → ↓ PageDown
        case 49: dir = shift ? -1 : 1                 // Space
        default: dir = key == "q" ? -1 : key == "w" ? 1 : 0
        }
        if dir != 0 {
            switch mode {
            case .crop: setRatio(ratioIndex + dir)
            case .effect: setEffect(effectIndex + dir)
            default: mode = .view; step(dir)
            }
            return
        }

        switch e.keyCode {
        case 51, 117: return trashCurrent()           // ⌫ ⌦
        case 115: mode = .view; return go(to: 0)      // Home
        case 119: mode = .view; return go(to: files.count - 1) // End
        case 36, 76:                                  // Return / Enter
            if mode == .crop { applyCrop() } else if mode == .effect { applyEffect() }
            return
        case 53:                                      // Esc
            if mode != .view { mode = .view; hud = nil } else { NSApp.terminate(nil) }
            return
        default: break
        }

        if mode == .effect, let d = Int(ch), d < photoEffects.count { return setEffect(d) }

        switch key {
        case "d": trashCurrent()
        case "c": toggle(.crop)
        case "h": toggle(.alignH)
        case "v": toggle(.alignV)
        case "e": mode = .view; onToggleSidebar?()
        case "t": toggle(.effect)
        case "s": toggleRecursive()
        case "l":
            if shift { setSort(sortMode, reverse: !sortReverse) }
            else { setSort(SortMode(rawValue: (sortMode.rawValue + 1) % SortMode.allCases.count)!, reverse: sortReverse) }
        case "p": setFlag(.pick)
        case "u": setFlag(.none)
        case "z": mode = .view; undoFlag()
        case "x": if mode == .crop { ratioFlip.toggle(); fitCropToRatio() } else { setFlag(.reject) }
        case "o": setFlag(.reject)                    // next to P, so picking and rejecting stay under one hand
        case "\\": setFilter(PhotoFilter(rawValue: (filter.rawValue + 1) % PhotoFilter.allCases.count)!)
        case "r": rotate(clockwise: !shift)
        case "R": rotate(clockwise: false)
        case "f": mode = .view; onToggleThumbs?()
        case "m": mode = .view; onMark?()
        case "?", "/": hud = nil; helpShown.toggle()
        default: super.keyDown(with: e)
        }
    }

    private func toggle(_ m: Mode) {
        guard image != nil else { return }
        mode = mode == m ? .view : m
        hud = nil
        if mode == .crop { cropNorm = nil; fitCropToRatio() }
        if mode == .effect { prepareEffects() }
        overlay.needsDisplay = true
    }

    private var modeHint: String? {
        switch mode {
        case .view: return nil
        case .crop: return "Crop · \(ratioName) — drag a box or its corners · ←/→ ratio · X portrait/landscape · Return apply · Esc cancel"
        case .alignH: return "Straighten — drag along a line that should be horizontal · Esc cancel"
        case .alignV: return "Straighten — drag along a line that should be vertical · Esc cancel"
        case .effect: return "Effect · \(photoEffects[effectIndex].name) (\(effectIndex)) — ←/→ or 0–\(photoEffects.count - 1) choose · Return apply · Esc cancel"
        }
    }

    // MARK: Crop box

    private func toView(_ n: CGRect) -> NSRect {
        let ir = imageRect
        return NSRect(x: ir.minX + n.minX * ir.width, y: ir.minY + n.minY * ir.height,
                      width: n.width * ir.width, height: n.height * ir.height)
    }

    private func toNorm(_ r: NSRect) -> CGRect {
        let ir = imageRect
        return CGRect(x: (r.minX - ir.minX) / ir.width, y: (r.minY - ir.minY) / ir.height,
                      width: r.width / ir.width, height: r.height / ir.height)
    }

    private var cropRect: NSRect? { cropNorm.map(toView) }

    /// Width / height of the chosen ratio, oriented like the image unless flipped with X.
    private var cropRatio: CGFloat? {
        guard let img = image, let base = cropRatios[ratioIndex].value else { return nil }
        let landscape = img.width >= img.height
        let r = base == 0 ? CGFloat(img.width) / CGFloat(img.height) : (landscape ? base : 1 / base)
        return ratioFlip ? 1 / r : r
    }

    private var ratioName: String {
        let name = cropRatios[ratioIndex].name
        guard let r = cropRatio, name.contains(":") else {
            return name == "Original" && ratioFlip ? "Original (turned)" : name
        }
        let parts = name.split(separator: ":")
        return r < 1 ? "\(parts[1]):\(parts[0])" : name
    }

    private func setRatio(_ i: Int) {
        ratioIndex = (i + cropRatios.count) % cropRatios.count
        fitCropToRatio()
    }

    /// Largest box of the current ratio, centered where the box was.
    private func fitCropToRatio() {
        defer { overlay.needsDisplay = true }
        guard let r = cropRatio else { return }
        let ir = imageRect
        let size = ir.width / ir.height > r ? NSSize(width: ir.height * r, height: ir.height)
                                            : NSSize(width: ir.width, height: ir.width / r)
        let c = cropRect.map { NSPoint(x: $0.midX, y: $0.midY) } ?? NSPoint(x: ir.midX, y: ir.midY)
        let x = min(max(c.x - size.width / 2, ir.minX), ir.maxX - size.width)
        let y = min(max(c.y - size.height / 2, ir.minY), ir.maxY - size.height)
        cropNorm = toNorm(NSRect(origin: NSPoint(x: x, y: y), size: size))
    }

    /// Box from a fixed corner to the pointer, honoring the ratio and the image bounds.
    private func box(from a: NSPoint, to p: NSPoint) -> NSRect {
        let ir = imageRect
        let sx: CGFloat = p.x >= a.x ? 1 : -1, sy: CGFloat = p.y >= a.y ? 1 : -1
        var w = abs(p.x - a.x), h = abs(p.y - a.y)
        if let r = cropRatio {
            if w / max(h, 0.001) > r { w = h * r } else { h = w / r }
            let maxW = sx > 0 ? ir.maxX - a.x : a.x - ir.minX
            let maxH = sy > 0 ? ir.maxY - a.y : a.y - ir.minY
            if w > maxW { w = maxW; h = w / r }
            if h > maxH { h = maxH; w = h * r }
        }
        return NSRect(x: sx > 0 ? a.x : a.x - w, y: sy > 0 ? a.y : a.y - h, width: w, height: h)
    }

    // MARK: Mouse

    private func clamp(_ p: NSPoint) -> NSPoint {
        let r = imageRect
        return NSPoint(x: min(max(p.x, r.minX), r.maxX), y: min(max(p.y, r.minY), r.maxY))
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        url.map { FinderReveal.menu(for: [$0]) }
    }

    override func mouseDown(with e: NSEvent) {
        helpShown = false
        onMouseDown?()
        let p = convert(e.locationInWindow, from: nil)
        switch mode {
        case .view, .effect:
            if e.clickCount == 2 { window?.toggleFullScreen(nil) } else { window?.performDrag(with: e) }
        case .alignH, .alignV:
            drag = .line
            lineStart = clamp(p)
            lineEnd = lineStart
        case .crop:
            if let r = cropRect {
                let corners = [(NSPoint(x: r.minX, y: r.minY), NSPoint(x: r.maxX, y: r.maxY)),
                               (NSPoint(x: r.maxX, y: r.minY), NSPoint(x: r.minX, y: r.maxY)),
                               (NSPoint(x: r.minX, y: r.maxY), NSPoint(x: r.maxX, y: r.minY)),
                               (NSPoint(x: r.maxX, y: r.maxY), NSPoint(x: r.minX, y: r.minY))]
                if let c = corners.first(where: { hypot($0.0.x - p.x, $0.0.y - p.y) < 18 }) {
                    drag = .box(anchor: c.1)
                    return
                }
                if r.contains(p) {
                    drag = .move(offset: NSSize(width: p.x - r.minX, height: p.y - r.minY))
                    return
                }
            }
            drag = .box(anchor: clamp(p))
            cropNorm = nil
        }
        overlay.needsDisplay = true
    }

    override func mouseDragged(with e: NSEvent) {
        let p = convert(e.locationInWindow, from: nil)
        switch drag {
        case .none: return
        case .line: lineEnd = clamp(p)
        case .box(let a): cropNorm = toNorm(box(from: a, to: clamp(p)))
        case .move(let off):
            guard let r = cropRect else { return }
            let ir = imageRect
            let x = min(max(p.x - off.width, ir.minX), ir.maxX - r.width)
            let y = min(max(p.y - off.height, ir.minY), ir.maxY - r.height)
            cropNorm = toNorm(NSRect(origin: NSPoint(x: x, y: y), size: r.size))
        }
        overlay.needsDisplay = true
    }

    override func mouseUp(with e: NSEvent) {
        defer { drag = .none; overlay.needsDisplay = true }
        if mode == .crop, let r = cropRect, r.width < 4 || r.height < 4 { cropNorm = nil }
        guard case .line = drag, let a = lineStart, let b = lineEnd else { return }
        guard hypot(b.x - a.x, b.y - a.y) > 10 else { lineStart = nil; lineEnd = nil; return }
        var err = atan2(b.y - a.y, b.x - a.x) - (mode == .alignV ? .pi / 2 : 0)
        while err > .pi / 2 { err -= .pi }
        while err <= -.pi / 2 { err += .pi }
        if abs(err) < 0.0005 { mode = .view; flash("Already level"); return }
        straighten(by: -err)
        flash(String(format: "Rotated %.2f°", -err * 180 / .pi))
    }

    // MARK: Edits

    private func commit(_ new: CGImage?) {
        guard let new, let cur = image else { flash("Edit failed"); return }
        undoStack.append(cur)
        if undoStack.count > 20 { undoStack.removeFirst() }
        redoStack.removeAll()
        image = new
        mode = .view
        hud = nil
    }

    private func render(_ ci: CIImage, _ rect: CGRect, like img: CGImage) -> CGImage? {
        let cs = img.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!
        return ciContext.createCGImage(ci, from: rect, format: .RGBA8, colorSpace: cs)
    }

    private func applyCrop() {
        guard ensureFull(), let img = image, let r = cropRect, r.width >= 4, r.height >= 4 else { return }
        let ir = imageRect
        let k = CGFloat(img.width) / ir.width
        // CGImage cropping uses a top-left origin.
        let px = CGRect(x: (r.minX - ir.minX) * k, y: (ir.maxY - r.maxY) * k,
                        width: r.width * k, height: r.height * k).integral
        commit(img.cropping(to: px))
    }

    private func rotate(clockwise: Bool) {
        guard ensureFull(), let img = image else { return }
        let ci = CIImage(cgImage: img).oriented(clockwise ? .right : .left)
        commit(render(ci, ci.extent, like: img))
    }

    /// Rotate around the center (radians, counter-clockwise) and crop to the largest
    /// same-aspect rectangle that has no empty corners.
    private func straighten(by angle: CGFloat) {
        guard ensureFull(), let img = image else { return }
        let W = CGFloat(img.width), H = CGFloat(img.height)
        let c = abs(cos(angle)), s = abs(sin(angle))
        let k = min(W / (W * c + H * s), H / (W * s + H * c))
        let t = CGAffineTransform(translationX: W / 2, y: H / 2).rotated(by: angle).translatedBy(x: -W / 2, y: -H / 2)
        let rotated = CIImage(cgImage: img).transformed(by: t)
        let cw = floor(W * k) - 2, ch = floor(H * k) - 2
        let rect = CGRect(x: ceil((W - cw) / 2), y: ceil((H - ch) / 2), width: cw, height: ch)
        commit(render(rotated, rect, like: img))
    }

    // MARK: Effects

    private static func filtered(_ ci: CIImage, effect i: Int) -> CIImage {
        guard let name = photoEffects[i].filter, let f = CIFilter(name: name) else { return ci }
        f.setValue(ci, forKey: kCIInputImageKey)
        return f.outputImage?.cropped(to: ci.extent) ?? ci
    }

    private func prepareEffects() {
        guard let img = image else { return }
        let target = max(bounds.width, bounds.height) * (window?.backingScaleFactor ?? 2)
        let s = min(1, target / CGFloat(max(img.width, img.height)))
        let small = CIImage(cgImage: img).transformed(by: CGAffineTransform(scaleX: s, y: s))
        let rect = CGRect(x: 0, y: 0, width: floor(small.extent.width), height: floor(small.extent.height))
        effectBase = render(small, rect, like: img).map { CIImage(cgImage: $0) }
        setEffect(0)
    }

    private func setEffect(_ i: Int) {
        effectIndex = (i + photoEffects.count) % photoEffects.count
        if let base = effectBase, let img = image, effectIndex > 0 {
            effectPreview = render(Self.filtered(base, effect: effectIndex), base.extent, like: img)
        } else {
            effectPreview = nil
        }
        refreshLayer()
        overlay.needsDisplay = true
    }

    private func applyEffect() {
        guard effectIndex > 0 else { mode = .view; return }
        guard ensureFull(), let img = image else { return }
        let ci = CIImage(cgImage: img)
        commit(render(Self.filtered(ci, effect: effectIndex), ci.extent, like: img))
    }

    // MARK: Undo

    @objc func toggleSubfolders(_ sender: Any?) { toggleRecursive() }

    /// File → Move Rejected to Trash (⇧⌘⌫): every rejected photo in the folder (and subfolders when S is on),
    /// whatever the filter shows. Asks first; ⌘Z puts them all back.
    @objc func trashRejected(_ sender: Any?) {
        let rejected = allFiles.filter { flag(of: $0) == .reject }
        guard !rejected.isEmpty else { return flash("No rejected photos here", seconds: 1.2) }
        let alert = NSAlert()
        let n = rejected.count
        alert.messageText = "Move \(n) rejected photo\(n == 1 ? "" : "s") to the Trash?"
        alert.informativeText = (recursive ? "In this folder and its subfolders. " : "") + "⌘Z puts them back."
        alert.addButton(withTitle: "Move to Trash")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        trash(rejected)
    }

    @objc func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(toggleSubfolders(_:)) { item.state = recursive ? .on : .off }
        if item.action == #selector(trashRejected(_:)) { return allFiles.contains { flag(of: $0) == .reject } }
        return true
    }

    @objc func undoEdit(_ sender: Any?) {
        guard let prev = undoStack.popLast(), let cur = image else {
            if !restoreTrash() { NSSound.beep() }
            return
        }
        redoStack.append(cur)
        image = prev
        mode = .view
    }

    @objc func redoEdit(_ sender: Any?) {
        guard let next = redoStack.popLast(), let cur = image else { return NSSound.beep() }
        undoStack.append(cur)
        image = next
        mode = .view
    }

    // MARK: Saving

    struct SaveError: LocalizedError { var errorDescription: String? }

    /// Writes the edited image. Same format when ImageIO can write it (the original goes to the Trash);
    /// otherwise (e.g. RAW) a new .jpg next to it, leaving the original alone.
    @objc func saveImage(_ sender: Any?) {
        guard let img = image, let url else { return }
        guard dirty else { return flash("No changes") }
        let fm = FileManager.default
        do {
            guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { throw SaveError(errorDescription: "can't read original") }
            let type = (CGImageSourceGetType(src) as String?) ?? UTType.jpeg.identifier
            let writable = (CGImageDestinationCopyTypeIdentifiers() as? [String]) ?? []
            let inPlace = writable.contains(type)
            let outType = inPlace ? type : UTType.jpeg.identifier
            let dest = inPlace ? url : Self.unique(url.deletingPathExtension().appendingPathExtension("jpg"))

            var props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [String: Any] ?? [:]
            props.removeValue(forKey: kCGImagePropertyPixelWidth as String)
            props.removeValue(forKey: kCGImagePropertyPixelHeight as String)
            props[kCGImagePropertyOrientation as String] = 1
            if var tiff = props[kCGImagePropertyTIFFDictionary as String] as? [String: Any] {
                tiff[kCGImagePropertyTIFFOrientation as String] = 1
                props[kCGImagePropertyTIFFDictionary as String] = tiff
            }
            if var exif = props[kCGImagePropertyExifDictionary as String] as? [String: Any] {
                exif[kCGImagePropertyExifPixelXDimension as String] = img.width
                exif[kCGImagePropertyExifPixelYDimension as String] = img.height
                props[kCGImagePropertyExifDictionary as String] = exif
            }
            props[kCGImageDestinationLossyCompressionQuality as String] = 0.95

            let tmpDir = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: url, create: true)
            defer { try? fm.removeItem(at: tmpDir) }
            let tmp = tmpDir.appendingPathComponent(dest.lastPathComponent)
            guard let d = CGImageDestinationCreateWithURL(tmp as CFURL, outType as CFString, 1, nil) else {
                throw SaveError(errorDescription: "can't write \(outType)")
            }
            CGImageDestinationAddImage(d, img, props as CFDictionary)
            guard CGImageDestinationFinalize(d) else { throw SaveError(errorDescription: "encoding failed") }
            if inPlace { try fm.trashItem(at: url, resultingItemURL: nil) }
            try fm.moveItem(at: tmp, to: dest)
            if flag(of: url) != .none { try? Flag.write(flag(of: url), to: dest) }   // new file: keep the flag

            saved = img
            ImageCache.forget(url)
            Sorter.forget(url)
            if inPlace {
                onFilesChanged?()
                flash("Saved — original moved to Trash")
            } else {
                self.url = dest
                list(currentFolder ?? dest.deletingLastPathComponent()) { [weak self] in
                    guard let self else { return }
                    self.index = self.files.firstIndex { $0.path == dest.path } ?? self.index
                    self.onIndexChanged?(self.index)
                }
                window?.title = dest.lastPathComponent
                flash("Saved as \(dest.lastPathComponent)")
            }
        } catch {
            flash("Save failed: \(error.localizedDescription)")
        }
    }

    private static func unique(_ u: URL) -> URL {
        var candidate = u
        var n = 2
        let base = u.deletingPathExtension().lastPathComponent
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = u.deletingLastPathComponent().appendingPathComponent("\(base) \(n).\(u.pathExtension)")
            n += 1
        }
        return candidate
    }

    // MARK: Drag and drop

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { .copy }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let u = (sender.draggingPasteboard.readObjects(
            forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL])?.first else { return false }
        open(u)
        return true
    }

    // MARK: Drawing

    func flash(_ s: String, seconds: Double = 2.5) {
        hud = s
        hudToken += 1
        let token = hudToken
        overlay.needsDisplay = true
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
            guard let self, self.hudToken == token else { return }
            self.hud = nil
            self.discardArmed = false
            self.overlay.needsDisplay = true
        }
    }

    private func drawPill(_ s: String) {
        let para = NSMutableParagraphStyle()
        para.alignment = s.contains("\n") ? .left : .center
        let str = NSAttributedString(string: s, attributes: [
            .font: NSFont.systemFont(ofSize: 12, weight: .medium),
            .foregroundColor: NSColor.white,
            .paragraphStyle: para,
        ])
        let maxW = max(bounds.width - 40, 100)
        var sz = str.boundingRect(with: NSSize(width: maxW, height: 10_000), options: [.usesLineFragmentOrigin]).size
        sz.width = ceil(sz.width); sz.height = ceil(sz.height)
        let box = NSRect(x: bounds.midX - sz.width / 2 - 12, y: 20, width: sz.width + 24, height: sz.height + 10)
        NSColor(white: 0.12, alpha: 0.8).setFill()
        NSBezierPath(roundedRect: box, xRadius: min(box.height / 2, 10), yRadius: min(box.height / 2, 10)).fill()
        str.draw(with: box.insetBy(dx: 12, dy: 5), options: [.usesLineFragmentOrigin])
    }

    /// Top-left: the photo's flag, and the filter when one is on.
    private func drawStatus() {
        var x: CGFloat = 12
        let y = bounds.height - 30
        if files.indices.contains(index), image != nil || placeholder != nil,
           let badge = flag(of: files[index]).badge {
            let box = NSRect(x: x, y: y, width: 20, height: 20)
            NSColor(white: 0, alpha: 0.55).setFill()
            NSBezierPath(roundedRect: box, xRadius: 5, yRadius: 5).fill()
            badge.draw(in: NSRect(x: box.midX - badge.size.width / 2, y: box.midY - badge.size.height / 2,
                                  width: badge.size.width, height: badge.size.height))
            x += 26
        }
        var labels: [String] = []
        if selectionCount > 1 { labels.append("\(selectionCount) selected") }
        if recursive { labels.append("+ subfolders") }
        if sortMode != .name || sortReverse { labels.append("by \(sortLabel)") }
        if filter != .all { labels.append("\(filter.name) only") }
        for label in labels {
            let str = NSAttributedString(string: label, attributes: [
                .font: NSFont.systemFont(ofSize: 11, weight: .medium), .foregroundColor: NSColor.white])
            let sz = str.size()
            let box = NSRect(x: x, y: y, width: sz.width + 14, height: 20)
            NSColor(white: 0, alpha: 0.55).setFill()
            NSBezierPath(roundedRect: box, xRadius: 5, yRadius: 5).fill()
            str.draw(at: NSPoint(x: box.minX + 7, y: box.midY - sz.height / 2))
            x += box.width + 6
        }
    }

    func drawOverlay() {
        let ir = imageRect
        if image == nil && files.isEmpty {
            let para = NSMutableParagraphStyle()
            para.alignment = .center
            var text = ""
            if scanning {
                text = "Looking for photos in subfolders…"
            } else if let dir = currentFolder {
                text = filter == .all || allFiles.isEmpty
                    ? "No images in “\(dir.lastPathComponent)”" + (recursive ? " or its subfolders" : "")
                    : "No \(filter.name.lowercased()) photos in “\(dir.lastPathComponent)” — press \\ to change the filter"
            } else {
                drawHelp(card: false, heading: "Drop an image here or press ⌘O")
            }
            let str = NSAttributedString(string: text, attributes: [
                .font: NSFont.systemFont(ofSize: 12, weight: .medium),
                .foregroundColor: NSColor(white: 1, alpha: 0.45),
                .paragraphStyle: para,
            ])
            let r = str.boundingRect(with: NSSize(width: bounds.width - 40, height: 10_000), options: [.usesLineFragmentOrigin])
            str.draw(with: NSRect(x: 20, y: bounds.midY - r.height / 2, width: bounds.width - 40, height: r.height),
                     options: [.usesLineFragmentOrigin])
        }
        switch mode {
        case .view, .effect:
            break
        case .crop:
            guard let r = cropRect, r.width > 1, r.height > 1 else { break }
            let dim = NSBezierPath(rect: ir)
            dim.append(NSBezierPath(rect: r))
            dim.windingRule = .evenOdd
            NSColor(white: 0, alpha: 0.55).setFill()
            dim.fill()
            let thirds = NSBezierPath()
            for f in [1.0 / 3, 2.0 / 3] {
                thirds.move(to: NSPoint(x: r.minX + r.width * f, y: r.minY)); thirds.line(to: NSPoint(x: r.minX + r.width * f, y: r.maxY))
                thirds.move(to: NSPoint(x: r.minX, y: r.minY + r.height * f)); thirds.line(to: NSPoint(x: r.maxX, y: r.minY + r.height * f))
            }
            NSColor(white: 1, alpha: 0.35).setStroke()
            thirds.lineWidth = 1
            thirds.stroke()
            NSColor.white.setStroke()
            NSBezierPath(rect: r.insetBy(dx: 0.5, dy: 0.5)).stroke()
            // Corner handles
            let L = min(18, r.width / 3, r.height / 3)
            let handles = NSBezierPath()
            for (x, y, dx, dy) in [(r.minX, r.minY, 1.0, 1.0), (r.maxX, r.minY, -1.0, 1.0),
                                   (r.minX, r.maxY, 1.0, -1.0), (r.maxX, r.maxY, -1.0, -1.0)] {
                handles.move(to: NSPoint(x: x, y: y + dy * L))
                handles.line(to: NSPoint(x: x, y: y))
                handles.line(to: NSPoint(x: x + dx * L, y: y))
            }
            handles.lineWidth = 4
            handles.stroke()
        case .alignH, .alignV:
            let grid = NSBezierPath()
            let n = 8
            for i in 1..<n {
                let x = ir.minX + ir.width * CGFloat(i) / CGFloat(n)
                let y = ir.minY + ir.height * CGFloat(i) / CGFloat(n)
                grid.move(to: NSPoint(x: x, y: ir.minY)); grid.line(to: NSPoint(x: x, y: ir.maxY))
                grid.move(to: NSPoint(x: ir.minX, y: y)); grid.line(to: NSPoint(x: ir.maxX, y: y))
            }
            NSColor(white: 1, alpha: 0.22).setStroke()
            grid.lineWidth = 1
            grid.stroke()
            if let a = lineStart, let b = lineEnd {
                let line = NSBezierPath()
                line.move(to: a)
                line.line(to: b)
                line.lineWidth = 2
                NSColor.systemYellow.setStroke()
                line.stroke()
            }
        }
        drawStatus()
        if let text = hud ?? modeHint { drawPill(text) }
        if helpShown { drawHelp(card: true) }
    }

    /// The key list as aligned tables (keys right-aligned, then what they do), one per section,
    /// flowed into as many columns as fit. On a dark card for ?, plain and dimmer on the start screen.
    private func drawHelp(card: Bool, heading: String? = nil) {
        let alpha: CGFloat = card ? 1 : 0.55
        let pad: CGFloat = card ? 22 : 0, gap: CGFloat = 32
        let headingStr = heading.map {
            NSAttributedString(string: $0, attributes: [.font: NSFont.systemFont(ofSize: 15, weight: .semibold),
                                                        .foregroundColor: NSColor(white: 1, alpha: 0.75 * alpha)])
        }
        let headingH: CGFloat = headingStr.map { ceil($0.size().height) + 18 } ?? 0
        let availW = bounds.width - 40 - 2 * pad
        let availH = bounds.height - 40 - 2 * pad - headingH

        var chosen: (cols: [NSAttributedString], colW: CGFloat, tableH: CGFloat)?
        for fs: CGFloat in [12.5, 11.5, 10.5, 9.5] {
            let keyFont = NSFont.systemFont(ofSize: fs, weight: .semibold)
            let keyW = ceil(keyHelp.flatMap(\.rows).map {
                NSAttributedString(string: $0.keys, attributes: [.font: keyFont]).size().width
            }.max() ?? 0)
            let colW = keyW + 14 + fs * 22
            let n = max(1, min(3, Int((availW + gap) / (colW + gap))))
            let sections = keyHelp.map { helpTable($0, first: true, fontSize: fs, keyWidth: keyW, alpha: alpha) }
            let heights = sections.map {
                ceil($0.boundingRect(with: NSSize(width: colW, height: 10_000),
                                     options: [.usesLineFragmentOrigin, .usesFontLeading]).height)
            }
            // Fill columns in order, moving on once a column passes its share of the total.
            let target = heights.reduce(0, +) / CGFloat(n)
            var groups: [[Int]] = [[]], used: CGFloat = 0
            for (i, h) in heights.enumerated() {
                if !groups[groups.count - 1].isEmpty, groups.count < n, used + h / 2 > target { groups.append([]); used = 0 }
                groups[groups.count - 1].append(i); used += h
            }
            // Each column is one text, so the space above a section title applies (it doesn't at the top).
            let cols = groups.map { g -> NSAttributedString in
                let col = NSMutableAttributedString()
                for (k, i) in g.enumerated() {
                    if k > 0 { col.append(NSAttributedString(string: "\n", attributes: [.font: NSFont.systemFont(ofSize: fs)])) }
                    col.append(helpTable(keyHelp[i], first: k == 0, fontSize: fs, keyWidth: keyW, alpha: alpha))
                }
                return col
            }
            let tableH = cols.map {
                ceil($0.boundingRect(with: NSSize(width: colW, height: 10_000),
                                     options: [.usesLineFragmentOrigin, .usesFontLeading]).height)
            }.max() ?? 0
            chosen = (cols, colW, tableH)
            if tableH <= availH { break }
        }
        guard let c = chosen else { return }
        let tableW = CGFloat(c.cols.count) * c.colW + CGFloat(c.cols.count - 1) * gap
        let totalH = headingH + c.tableH
        var top = bounds.midY + totalH / 2
        if card {
            let box = NSRect(x: bounds.midX - tableW / 2 - pad, y: top - totalH - pad,
                             width: tableW + 2 * pad, height: totalH + 2 * pad)
            NSColor(white: 0.08, alpha: 0.9).setFill()
            NSBezierPath(roundedRect: box, xRadius: 12, yRadius: 12).fill()
        }
        if let h = headingStr {
            let sz = h.size()
            h.draw(at: NSPoint(x: bounds.midX - sz.width / 2, y: top - sz.height))
            top -= headingH
        }
        for (i, col) in c.cols.enumerated() {
            let x = bounds.midX - tableW / 2 + CGFloat(i) * (c.colW + gap)
            // Text starts at the rect's top; the slack below keeps a measuring rounding from clipping the last line.
            col.draw(with: NSRect(x: x, y: top - c.tableH - 40, width: c.colW, height: c.tableH + 40),
                     options: [.usesLineFragmentOrigin, .usesFontLeading])
        }
    }

    private func helpTable(_ sec: HelpSection, first: Bool, fontSize fs: CGFloat, keyWidth keyW: CGFloat,
                           alpha: CGFloat) -> NSAttributedString {
        let out = NSMutableAttributedString()
        let title = NSMutableParagraphStyle()
        title.paragraphSpacingBefore = first ? 0 : fs * 1.1
        title.paragraphSpacing = fs * 0.35
        out.append(NSAttributedString(string: sec.title.uppercased() + "\n", attributes: [
            .font: NSFont.systemFont(ofSize: fs - 1.5, weight: .bold), .kern: 0.8,
            .foregroundColor: NSColor.controlAccentColor.withAlphaComponent(0.9 * alpha), .paragraphStyle: title,
        ]))
        let row = NSMutableParagraphStyle()
        row.tabStops = [NSTextTab(textAlignment: .right, location: keyW), NSTextTab(textAlignment: .left, location: keyW + 14)]
        row.headIndent = keyW + 14   // wrapped descriptions stay in their column
        row.paragraphSpacing = fs * 0.3
        row.lineBreakMode = .byWordWrapping
        for (i, r) in sec.rows.enumerated() {
            let end = i == sec.rows.count - 1 ? "" : "\n"
            out.append(NSAttributedString(string: "\t" + r.keys, attributes: [
                .font: NSFont.systemFont(ofSize: fs, weight: .semibold),
                .foregroundColor: NSColor(white: 1, alpha: alpha), .paragraphStyle: row,
            ]))
            out.append(NSAttributedString(string: "\t" + r.what + end, attributes: [
                .font: NSFont.systemFont(ofSize: fs),
                .foregroundColor: NSColor(white: 1, alpha: 0.72 * alpha), .paragraphStyle: row,
            ]))
        }
        return out
    }
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    var window: NSWindow!
    let view = ImageView(frame: NSRect(x: 0, y: 0, width: 900, height: 600))
    lazy var root = RootView(imageView: view)
    private var blackout: Blackout!

    func applicationWillFinishLaunching(_ notification: Notification) {
        buildMenu()
        window = NSWindow(contentRect: view.frame,
                          styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                          backing: .buffered, defer: false)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.titlebarSeparatorStyle = .none
        window.toolbar = nil
        for b in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            window.standardWindowButton(b)?.isHidden = true
        }
        // Hide the (invisible) title bar container so clicks at the top edge reach the image.
        window.standardWindowButton(.closeButton)?.superview?.superview?.isHidden = true
        window.backgroundColor = .black
        window.contentView = root
        window.minSize = NSSize(width: 200, height: 150)
        window.collectionBehavior = [.fullScreenPrimary]
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        blackout = Blackout(window: window)
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            guard let self else { return e }
            return self.blackout.handle(e)     // nil = swallowed
        }
    }

    @objc func toggleBlackout(_ sender: Any?) { blackout.toggle() }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if view.files.isEmpty,
           let arg = CommandLine.arguments.dropFirst().first(where: { FileManager.default.fileExists(atPath: $0) }) {
            view.open(URL(fileURLWithPath: arg))
        }
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(view)
        NSApp.activate(ignoringOtherApps: true)
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        if let u = urls.first { view.open(u) }
        window?.makeKeyAndOrderFront(nil)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        view.confirmDiscard() ? .terminateNow : .terminateCancel
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool { view.confirmDiscard() }

    @objc func openDocument(_ sender: Any?) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        if panel.runModal() == .OK, let u = panel.url { view.open(u) }
    }

    private func buildMenu() {
        let main = NSMenu()
        func item(_ title: String, _ action: Selector, _ key: String,
                  _ mods: NSEvent.ModifierFlags = .command) -> NSMenuItem {
            let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
            i.keyEquivalentModifierMask = mods
            return i
        }
        func menu(_ title: String, _ items: [NSMenuItem]) {
            let m = NSMenu(title: title)
            items.forEach(m.addItem)
            let holder = NSMenuItem()
            holder.submenu = m
            main.addItem(holder)
        }
        menu("Kimage", [
            item("Hide Kimage", #selector(NSApplication.hide(_:)), "h"),
            item("Quit Kimage", #selector(NSApplication.terminate(_:)), "q"),
        ])
        menu("File", [
            item("Open…", #selector(AppDelegate.openDocument(_:)), "o"),
            item("Save", #selector(ImageView.saveImage(_:)), "s"),
            item("Show in Finder", #selector(RootView.showInFinder(_:)), "r", [.command, .shift]),
            item("Move Rejected to Trash…", #selector(ImageView.trashRejected(_:)), "\u{8}", [.command, .shift]),
            item("Close", #selector(NSWindow.performClose(_:)), "w"),
        ])
        menu("Edit", [
            item("Undo", #selector(ImageView.undoEdit(_:)), "z"),
            item("Redo", #selector(ImageView.redoEdit(_:)), "z", [.command, .shift]),
            item("Select All", #selector(NSResponder.selectAll(_:)), "a"),
        ])
        menu("View", [
            item("Toggle Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control]),
            item("Include Subfolders", #selector(ImageView.toggleSubfolders(_:)), ""),
            item("Select (M) When Thumbnails Open", #selector(RootView.toggleAutoMark(_:)), ""),
            item("Blackout", #selector(AppDelegate.toggleBlackout(_:)), "b", []),
        ])
        NSApp.mainMenu = main
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
