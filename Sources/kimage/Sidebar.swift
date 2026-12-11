import AppKit

/// Real path with symlinks resolved (keeps /private/... intact, unlike URL.resolvingSymlinksInPath).
func realPath(_ path: String) -> String {
    guard let p = realpath(path, nil) else { return path }
    defer { free(p) }
    return String(cString: p)
}

// MARK: - Folder tree model (children load lazily, on expand)

final class FolderNode {
    let url: URL
    var children: [FolderNode]?

    init(_ url: URL) { self.url = url }

    var name: String { FileManager.default.displayName(atPath: url.path) }

    /// Subfolders, skipping hidden ones and packages, except a hidden folder on the way to `keep`.
    func loadChildren(keep: String?) -> [FolderNode] {
        if let children { return children }
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isPackageKey, .isHiddenKey]
        let items = (try? FileManager.default.contentsOfDirectory(
            at: url, includingPropertiesForKeys: Array(keys), options: [])) ?? []
        let kids = items.filter { u in
            guard let v = try? u.resourceValues(forKeys: keys), v.isDirectory == true, v.isPackage != true else { return false }
            if v.isHidden == true || u.lastPathComponent.hasPrefix(".") {
                guard let keep else { return false }
                return keep == u.path || keep.hasPrefix(u.path + "/")
            }
            return true
        }
        .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        .map(FolderNode.init)
        children = kids
        return kids
    }

    /// List a loaded folder again, keeping the nodes of subfolders that are still there (so their
    /// expanded state survives). Returns whether the list of subfolders changed.
    func relist(keep: String?) -> Bool {
        guard let old = children else { return false }
        children = nil
        let byPath = Dictionary(old.map { ($0.url.path, $0) }, uniquingKeysWith: { a, _ in a })
        let merged = loadChildren(keep: keep).map { byPath[$0.url.path] ?? $0 }
        children = merged
        return merged.map(\.url.path) != old.map(\.url.path)
    }

    /// This node and every loaded folder below it.
    var loadedSubtree: [FolderNode] { [self] + (children ?? []).flatMap(\.loadedSubtree) }
}

// MARK: - Disk watcher: FSEvents reports which folders changed (coalesced, on the main queue)

final class FolderWatcher {
    private var stream: FSEventStreamRef?
    private(set) var path: String?
    /// Changed folders; `rescan` means events were dropped and everything below must be read again.
    var onChange: (([(path: String, rescan: Bool)]) -> Void)?

    func watch(_ path: String) {
        guard path != self.path else { return }
        stop()
        self.path = path
        var ctx = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
                                       retain: nil, release: nil, copyDescription: nil)
        let callback: FSEventStreamCallback = { _, info, count, paths, flags, _ in
            guard let info else { return }
            let me = Unmanaged<FolderWatcher>.fromOpaque(info).takeUnretainedValue()
            let list = unsafeBitCast(paths, to: NSArray.self) as? [String] ?? []
            let rescanMask = FSEventStreamEventFlags(kFSEventStreamEventFlagMustScanSubDirs)
            let events = list.prefix(count).enumerated().map { i, p in
                (path: p.count > 1 && p.hasSuffix("/") ? String(p.dropLast()) : p, rescan: flags[i] & rescanMask != 0)
            }
            me.onChange?(events)
        }
        guard let s = FSEventStreamCreate(nil, callback, &ctx, [path] as CFArray,
                                          FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.5,
                                          FSEventStreamCreateFlags(kFSEventStreamCreateFlagUseCFTypes)) else { return }
        FSEventStreamSetDispatchQueue(s, .main)
        FSEventStreamStart(s)
        stream = s
    }

    func stop() {
        guard let s = stream else { return }
        FSEventStreamStop(s)
        FSEventStreamInvalidate(s)
        FSEventStreamRelease(s)
        stream = nil
        path = nil
    }

    deinit { stop() }
}

// MARK: - Outline with Finder-like arrow keys

final class FolderOutline: NSOutlineView {
    var onDone: (() -> Void)?
    var onPhotoKey: ((NSEvent) -> Void)?   // every key but the arrows acts on the photos, not the tree

    override func keyDown(with e: NSEvent) {
        let plain = e.modifierFlags.intersection([.command, .option, .control]).isEmpty
        let row = selectedRow
        let item = row >= 0 ? self.item(atRow: row) : nil
        switch e.keyCode {
        case 124 where plain:   // →  expand, or step into the first subfolder
            guard let item else { return }
            if !isItemExpanded(item) {
                expandItem(item)
            } else if numberOfChildren(ofItem: item) > 0, let first = child(0, ofItem: item) {
                select(first)
            }
        case 123 where plain:   // ←  collapse, or go to the parent folder
            guard let item else { return }
            if isItemExpanded(item) {
                collapseItem(item)
            } else if let p = parent(forItem: item) {
                select(p)
            }
        case 123...126:         // ↑ ↓ (and ←/→ with modifiers): move in the tree
            super.keyDown(with: e)
        case 53, 36, 76:        // Esc, Return, Enter: back to the image
            onDone?()
        default:
            if plain, e.charactersIgnoringModifiers?.lowercased() == "e" { onDone?() }
            else { onPhotoKey?(e) }   // P, O, Space, ⌫…: act on the photo (or the thumbnails) right away
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let r = row(at: convert(event.locationInWindow, from: nil))
        guard r >= 0, let node = item(atRow: r) as? FolderNode else { return nil }
        return FinderReveal.menu(for: [node.url])
    }

    func select(_ item: Any) {
        let r = row(forItem: item)
        guard r >= 0 else { return }
        selectRowIndexes([r], byExtendingSelection: false)
        scrollRowToVisible(r)
    }
}

// MARK: - Width handle on the sidebar's right edge

final class ResizeHandle: NSView {
    var onDrag: ((NSPoint) -> Void)?
    override func resetCursorRects() { addCursorRect(bounds, cursor: .resizeLeftRight) }
    override func mouseDown(with event: NSEvent) {}
    override func mouseDragged(with e: NSEvent) { onDrag?(e.locationInWindow) }
}

// MARK: - Sidebar

final class Sidebar: NSVisualEffectView, NSOutlineViewDataSource, NSOutlineViewDelegate {
    let outline = FolderOutline()
    private let scroll = NSScrollView()
    let handle = ResizeHandle()
    private var root: FolderNode?
    private var revealPath: String?
    private var suppress = false
    private let folderIcon: NSImage = {
        let i = NSWorkspace.shared.icon(for: .folder)
        i.size = NSSize(width: 16, height: 16)
        return i
    }()
    var onSelect: ((URL) -> Void)?
    private let watcher = FolderWatcher()

    override init(frame: NSRect) {
        super.init(frame: frame)
        watcher.onChange = { [weak self] events in self?.diskChanged(events) }
        material = .sidebar
        blendingMode = .withinWindow
        state = .active

        let col = NSTableColumn(identifier: .init("name"))
        col.resizingMask = .autoresizingMask
        outline.addTableColumn(col)
        outline.outlineTableColumn = col
        outline.headerView = nil
        outline.allowsTypeSelect = false   // typing a letter must not jump to a folder: only the arrows move
        outline.style = .plain
        outline.rowHeight = 20
        outline.intercellSpacing = NSSize(width: 0, height: 0)
        outline.indentationPerLevel = 12
        outline.backgroundColor = .clear
        outline.focusRingType = .none
        outline.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        outline.dataSource = self
        outline.delegate = self

        scroll.documentView = outline
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.automaticallyAdjustsContentInsets = false
        scroll.contentInsets = NSEdgeInsets(top: 6, left: 0, bottom: 6, right: 0)
        scroll.frame = bounds
        scroll.autoresizingMask = [.width, .height]
        addSubview(scroll)

        handle.frame = NSRect(x: bounds.width - 4, y: 0, width: 4, height: bounds.height)
        handle.autoresizingMask = [.minXMargin, .height]
        addSubview(handle)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        outline.sizeLastColumnToFit()   // the column follows the pane; long names truncate
    }

    /// Expand the tree down to `folder` and select it, without opening it again.
    func reveal(_ folder: URL) {
        let path = realPath(folder.path)
        revealPath = path
        let home = realPath(FileManager.default.homeDirectoryForCurrentUser.path)
        let rootPath = path == home || path.hasPrefix(home + "/") ? home : "/"
        if root?.url.path != rootPath {
            root = FolderNode(URL(fileURLWithPath: rootPath))
            outline.reloadData()
            watcher.watch(rootPath)
        }
        guard var node = root else { return }
        suppress = true
        defer { suppress = false }
        let rest = path == rootPath ? "" : String(path.dropFirst(rootPath == "/" ? 1 : rootPath.count + 1))
        for comp in rest.split(separator: "/").map(String.init) {
            outline.expandItem(node)
            var next = node.loadChildren(keep: path).first { $0.url.lastPathComponent == comp }
            if next == nil {   // e.g. a hidden folder skipped earlier: list again
                node.children = nil
                outline.reloadItem(node, reloadChildren: true)
                outline.expandItem(node)
                next = node.loadChildren(keep: path).first { $0.url.lastPathComponent == comp }
            }
            guard let n = next else { break }
            node = n
        }
        outline.select(node)
        let r = outline.row(forItem: node)
        if r >= 0 {   // center the current folder in view
            let h = scroll.contentView.bounds.height
            outline.scroll(NSPoint(x: 0, y: max(0, outline.rect(ofRow: r).midY - h / 2)))
        }
    }

    /// Folders were added, removed or renamed on disk: list the affected folders that are loaded again,
    /// keeping what is expanded and selected (without opening anything).
    private func diskChanged(_ events: [(path: String, rescan: Bool)]) {
        var changed: [FolderNode] = []
        for e in events {
            guard let node = loadedNode(at: e.path) else { continue }
            for n in e.rescan ? node.loadedSubtree : [node] where n.relist(keep: revealPath) && !changed.contains(where: { $0 === n }) {
                changed.append(n)
            }
        }
        guard !changed.isEmpty else { return }
        let selected = outline.item(atRow: outline.selectedRow) as? FolderNode
        suppress = true
        defer { suppress = false }
        for n in changed where n === root || outline.row(forItem: n) >= 0 {
            outline.reloadItem(n, reloadChildren: true)
        }
        if let selected, case let r = outline.row(forItem: selected), r >= 0 {
            outline.selectRowIndexes([r], byExtendingSelection: false)
        }
    }

    /// The node for `path` if it and all folders above it are loaded.
    private func loadedNode(at path: String) -> FolderNode? {
        guard let root else { return nil }
        let rootPath = root.url.path
        if path == rootPath { return root }
        let prefix = rootPath == "/" ? "/" : rootPath + "/"
        guard path.hasPrefix(prefix) else { return nil }
        var node = root
        for comp in path.dropFirst(prefix.count).split(separator: "/") {
            guard let next = node.children?.first(where: { $0.url.lastPathComponent == comp }) else { return nil }
            node = next
        }
        return node
    }

    // Data source
    func outlineView(_ ov: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        guard let node = item as? FolderNode else { return root == nil ? 0 : 1 }
        return node.loadChildren(keep: revealPath).count
    }

    func outlineView(_ ov: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        guard let node = item as? FolderNode else { return root! }
        return node.loadChildren(keep: revealPath)[index]
    }

    // Listing a folder only on expand keeps this fast and avoids touching protected folders early.
    func outlineView(_ ov: NSOutlineView, isItemExpandable item: Any) -> Bool {
        (item as? FolderNode)?.children.map { !$0.isEmpty } ?? true
    }

    // Delegate
    func outlineView(_ ov: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        let node = item as! FolderNode
        let id = NSUserInterfaceItemIdentifier("cell")
        let cell = (ov.makeView(withIdentifier: id, owner: nil) as? NSTableCellView) ?? makeCell(id)
        cell.textField?.stringValue = node.name
        cell.imageView?.image = folderIcon
        cell.toolTip = node.url.path
        return cell
    }

    private func makeCell(_ id: NSUserInterfaceItemIdentifier) -> NSTableCellView {
        let cell = NSTableCellView()
        cell.identifier = id
        let iv = NSImageView()
        let tf = NSTextField(labelWithString: "")
        tf.font = .systemFont(ofSize: 12)
        tf.lineBreakMode = .byTruncatingTail
        tf.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        for v in [iv, tf] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; cell.addSubview(v) }
        cell.imageView = iv
        cell.textField = tf
        NSLayoutConstraint.activate([
            iv.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
            iv.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            iv.widthAnchor.constraint(equalToConstant: 16),
            iv.heightAnchor.constraint(equalToConstant: 16),
            tf.leadingAnchor.constraint(equalTo: iv.trailingAnchor, constant: 5),
            tf.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
            tf.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }

    func outlineViewSelectionDidChange(_ notification: Notification) {
        guard !suppress, let node = outline.item(atRow: outline.selectedRow) as? FolderNode else { return }
        onSelect?(node.url)
    }
}

// MARK: - Root: image underneath, sidebar sliding over its left side

final class RootView: NSView {
    let imageView: ImageView
    let sidebar = Sidebar(frame: NSRect(x: 0, y: 0, width: 220, height: 600))
    private var width: CGFloat = {
        let w = UserDefaults.standard.double(forKey: "sidebarWidth")
        return w > 0 ? w : 220
    }()
    private(set) var shown = false
    private var openedByKey = false
    let thumbs = ThumbPane(frame: NSRect(x: 0, y: 0, width: 236, height: 600))
    private var thumbWidth: CGFloat = 236   // set to fit the photo each time the pane opens; dragging changes it until then
    private(set) var thumbsShown = false

    init(imageView: ImageView) {
        self.imageView = imageView
        super.init(frame: imageView.frame)
        imageView.frame = bounds
        addSubview(imageView)
        thumbs.isHidden = true
        thumbs.imageView = imageView
        addSubview(thumbs)
        sidebar.isHidden = true
        addSubview(sidebar)

        imageView.onToggleThumbs = { [weak self] in self?.toggleThumbs() }
        imageView.onMark = { [weak self] in
            guard let self, !self.imageView.files.isEmpty else { return }
            self.showThumbs()
            if !self.thumbs.marking { self.thumbs.startMarking() }   // opening may already have started it
        }
        imageView.onIndexChanged = { [weak self] i in if self?.thumbsShown == true { self?.thumbs.select(i) } }
        imageView.onFilesChanged = { [weak self] in
            guard let self, self.thumbsShown else { return }
            self.thumbs.reload(self.imageView.files)
        }
        imageView.onFlagChanged = { [weak self] i in if self?.thumbsShown == true { self?.thumbs.flagChanged(at: i) } }
        imageView.onSortChanged = { [weak self] in self?.thumbs.refreshBar() }
        thumbs.onClose = { [weak self] in self?.hideThumbs() }
        thumbs.onDone = { [weak self] in guard let self else { return }; self.window?.makeFirstResponder(self.imageView) }
        thumbs.handle.onDrag = { [weak self] p in
            guard let self else { return }
            self.thumbWidth = min(max(self.bounds.width - self.convert(p, from: nil).x, 120), 640)
            self.needsLayout = true
        }

        imageView.onToggleSidebar = { [weak self] in self?.toggleFromKey() }
        imageView.onEmpty = { [weak self] in   // nothing to look at: pick another folder
            self?.openedForEmpty = true
            self?.show(focus: true)
        }
        sidebar.outline.onPhotoKey = { [weak self] e in
            guard let self else { return }
            if self.thumbsShown { self.thumbs.handle(e) } else { self.imageView.keyDown(with: e) }
            self.leaveIfRefilled()
            // Crop, straighten and the like need the keyboard (the arrows above all): give it to the photo.
            if self.treeFocused, !self.imageView.isIdle { self.hide() }
        }
        imageView.onMouseDown = { [weak self] in if self?.openedByKey == true { self?.hide() } }
        imageView.onFolder = { [weak self] dir in if self?.shown == true { self?.sidebar.reveal(dir) } }
        sidebar.onSelect = { [weak self] dir in
            self?.openedForEmpty = false   // the user chose a folder: keep the tree open for them
            self?.imageView.openFolder(dir)
        }
        sidebar.outline.onDone = { [weak self] in self?.hide() }
        sidebar.handle.onDrag = { [weak self] p in
            guard let self else { return }
            self.width = min(max(self.convert(p, from: nil).x, 150), 520)
            UserDefaults.standard.set(Double(self.width), forKey: "sidebarWidth")
            self.needsLayout = true
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        let paneWidth = min(thumbWidth, floor(bounds.width / 2))   // never squeeze the photo below half the window
        let right = thumbsShown ? paneWidth : 0
        imageView.frame = NSRect(x: 0, y: 0, width: bounds.width - right, height: bounds.height)
        thumbs.frame = NSRect(x: bounds.width - paneWidth, y: 0, width: paneWidth, height: bounds.height)
        sidebar.frame = NSRect(x: shown ? 0 : -width, y: 0, width: width, height: bounds.height)
    }

    // MARK: Thumbnail pane (takes space on the right, so the photo stays fully visible)

    private var thumbsFocused: Bool { window?.firstResponder === thumbs.grid }

    func toggleThumbs() {
        if thumbsShown && thumbsFocused { hideThumbs() } else { showThumbs() }
    }

    func showThumbs() {
        if !thumbsShown {
            thumbsShown = true
            thumbWidth = fittingThumbWidth()
            imageView.autoAdvance = false
            thumbs.isHidden = false
            needsLayout = true
            layoutSubtreeIfNeeded()
            thumbs.reload(imageView.files)
            if Self.autoMark { thumbs.startMarking() }
        }
        window?.makeFirstResponder(thumbs.grid)
    }

    /// View → Select (M) When Thumbnails Open: start M mode every time the pane opens.
    static var autoMark: Bool {
        get { UserDefaults.standard.bool(forKey: "autoMark") }
        set { UserDefaults.standard.set(newValue, forKey: "autoMark") }
    }
    @objc func toggleAutoMark(_ sender: Any?) {
        Self.autoMark.toggle()
        imageView.flash(Self.autoMark ? "Thumbnails open in M mode" : "Thumbnails open without M mode", seconds: 1.2)
    }

    /// Pane width when it opens: the room the photo leaves when shown at full height, in whole columns
    /// (at least two, at most half the window). A tall photo leaves room for many; a wide one, two.
    private func fittingThumbWidth() -> CGFloat {
        let step = ThumbPane.cell + ThumbPane.gap
        func width(_ n: Int) -> CGFloat { CGFloat(n) * step - ThumbPane.gap + 2 * ThumbPane.inset + 2 }
        let free = imageView.photoAspect.map { bounds.width - bounds.height * $0 } ?? 0
        var n = 2
        while width(n + 1) <= free, width(n + 1) <= floor(bounds.width / 2) { n += 1 }
        return width(n)
    }

    func hideThumbs() {
        guard thumbsShown else { return }
        if thumbs.marking { thumbs.select(imageView.index) }   // ends M mode
        thumbsShown = false
        imageView.autoAdvance = true
        thumbs.isHidden = true
        needsLayout = true
        if !treeFocused { window?.makeFirstResponder(imageView) }   // F from the tree: the tree keeps the keyboard
    }

    // Menu commands reach the photo even while the tree or thumbnails have the keyboard.
    @objc func undoEdit(_ sender: Any?) { imageView.undoEdit(sender); leaveIfRefilled() }

    /// Set when the tree opened by itself because nothing was left to show.
    private var openedForEmpty = false

    /// Z, \ or ⌘Z brought photos back after the tree opened by itself: go back to them.
    private func leaveIfRefilled() {
        if openedForEmpty, shown, !imageView.files.isEmpty { hide() }
    }
    @objc func redoEdit(_ sender: Any?) { imageView.redoEdit(sender) }
    @objc func saveImage(_ sender: Any?) { imageView.saveImage(sender) }
    @objc func toggleSubfolders(_ sender: Any?) { imageView.toggleSubfolders(sender) }
    @objc func trashRejected(_ sender: Any?) { imageView.trashRejected(sender) }
    @objc func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(showInFinder(_:)) { return !finderTargets.isEmpty }
        if item.action == #selector(toggleAutoMark(_:)) { item.state = Self.autoMark ? .on : .off; return true }
        return imageView.validateMenuItem(item)
    }

    /// File → Show in Finder: the folder selected in the tree while it has the keyboard,
    /// else the selected thumbnails, else the shown photo.
    @objc func showInFinder(_ sender: Any?) { FinderReveal.show(finderTargets) }

    private var finderTargets: [URL] {
        if treeFocused, let node = sidebar.outline.item(atRow: sidebar.outline.selectedRow) as? FolderNode { return [node.url] }
        if thumbsShown, thumbs.selectedURLs.count > 1 { return thumbs.selectedURLs }
        return imageView.url.map { [$0] } ?? []
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect],
                                       owner: self))
    }

    // Slides out when the pointer touches the left edge; slides back when it leaves (unless opened with E).
    override func mouseMoved(with e: NSEvent) {
        let x = convert(e.locationInWindow, from: nil).x
        if !shown, x <= 4, imageView.isIdle {
            show(focus: false)
        } else if shown, !openedByKey, x > width + 30 {
            hide()
        }
    }

    private var treeFocused: Bool { window?.firstResponder === sidebar.outline }
    /// Where the keyboard was before E moved it into the tree (the photo or the thumbnails).
    private var focusBeforeTree: NSResponder?

    func toggleFromKey() {
        if shown && treeFocused { hide() } else { show(focus: true) }
    }

    func show(focus: Bool) {
        openedByKey = focus
        if !shown {
            shown = true
            if let dir = imageView.currentFolder { sidebar.reveal(dir) }
            sidebar.isHidden = false
            sidebar.frame = NSRect(x: -width, y: 0, width: width, height: bounds.height)
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.15
                sidebar.animator().setFrameOrigin(.zero)
            }
        }
        if focus {
            if !treeFocused { focusBeforeTree = window?.firstResponder }
            window?.makeFirstResponder(sidebar.outline)
            if sidebar.outline.selectedRow < 0, sidebar.outline.numberOfRows > 0 { sidebar.outline.select(sidebar.outline.item(atRow: 0)!) }
        }
    }

    func hide() {
        guard shown else { return }
        shown = false
        openedByKey = false
        openedForEmpty = false
        if treeFocused {
            // Back to where the keyboard was: the thumbnails if they had it and are still open, else the photo.
            let back: NSResponder = thumbsShown && focusBeforeTree === thumbs.grid ? thumbs.grid : imageView
            window?.makeFirstResponder(back)
        }
        focusBeforeTree = nil
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.15
            sidebar.animator().setFrameOrigin(NSPoint(x: -width, y: 0))
        }, completionHandler: { [weak self] in
            guard let self, !self.shown else { return }
            self.sidebar.isHidden = true
        })
    }
}
