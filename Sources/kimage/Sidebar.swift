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
}

// MARK: - Outline with Finder-like arrow keys

final class FolderOutline: NSOutlineView {
    var onDone: (() -> Void)?
    var onPhotoKey: ((NSEvent) -> Void)?   // Z and \ still reach the photos from the tree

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
        case 53, 36, 76:        // Esc, Return, Enter: back to the image
            onDone?()
        default:
            let key = plain ? e.charactersIgnoringModifiers?.lowercased() : nil
            if key == "e" { onDone?() }
            else if key == "z" || key == "\\" { onPhotoKey?(e) }
            else { super.keyDown(with: e) }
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

    override init(frame: NSRect) {
        super.init(frame: frame)
        material = .sidebar
        blendingMode = .withinWindow
        state = .active

        let col = NSTableColumn(identifier: .init("name"))
        col.resizingMask = .autoresizingMask
        outline.addTableColumn(col)
        outline.outlineTableColumn = col
        outline.headerView = nil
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
    private var thumbWidth: CGFloat = {
        let w = UserDefaults.standard.double(forKey: "thumbWidth")
        return w > 0 ? w : 236
    }()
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
            self.thumbs.startMarking()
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
            UserDefaults.standard.set(Double(self.thumbWidth), forKey: "thumbWidth")
            self.needsLayout = true
        }

        imageView.onToggleSidebar = { [weak self] in self?.toggleFromKey() }
        imageView.onEmpty = { [weak self] in   // nothing to look at: pick another folder
            self?.openedForEmpty = true
            self?.show(focus: true)
        }
        sidebar.outline.onPhotoKey = { [weak self] e in
            self?.imageView.keyDown(with: e)
            self?.leaveIfRefilled()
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
            imageView.autoAdvance = false
            thumbs.isHidden = false
            needsLayout = true
            layoutSubtreeIfNeeded()
            thumbs.reload(imageView.files)
        }
        window?.makeFirstResponder(thumbs.grid)
    }

    func hideThumbs() {
        guard thumbsShown else { return }
        if thumbs.marking { thumbs.select(imageView.index) }   // ends M mode
        thumbsShown = false
        imageView.autoAdvance = true
        thumbs.isHidden = true
        needsLayout = true
        window?.makeFirstResponder(imageView)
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
    @objc func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(showInFinder(_:)) { return !finderTargets.isEmpty }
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
