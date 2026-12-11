import AppKit

// MARK: - Cell: a single layer showing the thumbnail (cheaper than an image view)

final class ThumbItem: NSCollectionViewItem {
    static let id = NSUserInterfaceItemIdentifier("thumb")
    let pic = CALayer()
    let badge = CALayer()
    var url: URL?
    var op: Operation?
    var flag = Flag.none {
        didSet {
            pic.opacity = flag == .reject ? 0.35 : 1   // rejected photos are dimmed, like Lightroom
            badge.contents = flag.badge
            badge.isHidden = flag == .none
        }
    }

    override func loadView() {
        let v = NSView()
        v.wantsLayer = true
        v.layer?.cornerRadius = 5
        v.layer?.borderColor = NSColor.controlAccentColor.cgColor
        pic.contentsGravity = .resizeAspect
        pic.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull()]
        v.layer?.addSublayer(pic)
        badge.backgroundColor = NSColor(white: 0, alpha: 0.6).cgColor
        badge.cornerRadius = 4
        badge.contentsGravity = .center
        badge.contentsScale = 2
        badge.isHidden = true
        badge.actions = ["contents": NSNull(), "hidden": NSNull(), "position": NSNull(), "bounds": NSNull()]
        v.layer?.addSublayer(badge)
        view = v
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        pic.frame = view.bounds.insetBy(dx: 5, dy: 5)
        badge.frame = NSRect(x: 8, y: view.bounds.height - 26, width: 18, height: 18)
        CATransaction.commit()
    }

    override var isSelected: Bool { didSet { refreshLook() } }
    /// The shown photo. Normally also selected; in M mode a skipped one gets only the outline.
    var isCursor = false { didSet { refreshLook() } }

    private func refreshLook() {
        view.layer?.borderWidth = isSelected || isCursor ? 2 : 0
        view.layer?.backgroundColor = isSelected ? NSColor.controlAccentColor.withAlphaComponent(0.25).cgColor : nil
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        op?.cancel()
        op = nil
        url = nil
        pic.contents = nil
        flag = .none
        isCursor = false
    }
}

final class ThumbGrid: NSCollectionView {
    var onKey: ((NSEvent) -> Bool)?
    var onClick: ((Int, NSEvent.ModifierFlags) -> Void)?
    var onSelectAll: (() -> Void)?
    var onRightClick: ((Int, NSEvent) -> Void)?
    override var acceptsFirstResponder: Bool { true }
    override func keyDown(with e: NSEvent) {
        if onKey?(e) != true { super.keyDown(with: e) }
    }
    // Clicks are handled here (plain, ⇧ range, ⌘/⌃ toggle) instead of by NSCollectionView.
    override func mouseDown(with e: NSEvent) {
        window?.makeFirstResponder(self)
        if let ip = indexPathForItem(at: convert(e.locationInWindow, from: nil)) { onClick?(ip.item, e.modifierFlags) }
    }
    // ⌃-click toggles the selection (above); a right-click opens the context menu.
    override func rightMouseDown(with e: NSEvent) {
        if let ip = indexPathForItem(at: convert(e.locationInWindow, from: nil)) { onRightClick?(ip.item, e) }
    }
    override func selectAll(_ sender: Any?) { onSelectAll?() }
}

// MARK: - Filter bar: All · Picked · Unflagged · Rejected, with counts (click, or press \\)

final class FilterBar: NSView {
    var counts: [Int] = [0, 0, 0, 0] { didSet { needsDisplay = true } }
    var selected = PhotoFilter.all { didSet { needsDisplay = true } }
    var onSelect: ((PhotoFilter) -> Void)?
    private var segments: [NSRect] = []

    private func titles() -> [NSAttributedString] {
        let symbols = ["", "flag.fill", "circle", "xmark"]
        return PhotoFilter.allCases.map { f in
            let s = NSMutableAttributedString()
            let color: NSColor = f == selected ? .white : .secondaryLabelColor
            let font = NSFont.systemFont(ofSize: 11, weight: f == selected ? .semibold : .regular)
            if !symbols[f.rawValue].isEmpty,
               let img = NSImage(systemSymbolName: symbols[f.rawValue], accessibilityDescription: f.name)?
                .withSymbolConfiguration(.init(pointSize: 9, weight: .semibold).applying(.init(paletteColors: [color]))) {
                let a = NSTextAttachment()
                a.image = img
                s.append(NSAttributedString(attachment: a))
            } else {
                s.append(NSAttributedString(string: f.name, attributes: [.font: font, .foregroundColor: color]))
            }
            s.append(NSAttributedString(string: " \(counts[f.rawValue])", attributes: [.font: font, .foregroundColor: color]))
            return s
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let t = titles()
        let w = (bounds.width - 12) / CGFloat(t.count)
        segments = (0..<t.count).map { NSRect(x: 6 + CGFloat($0) * w, y: 3, width: w, height: bounds.height - 6) }
        for (i, r) in segments.enumerated() {
            if i == selected.rawValue {
                NSColor.controlAccentColor.setFill()
                NSBezierPath(roundedRect: r.insetBy(dx: 1, dy: 0), xRadius: 5, yRadius: 5).fill()
            }
            let sz = t[i].size()
            t[i].draw(at: NSPoint(x: r.midX - sz.width / 2, y: r.midY - sz.height / 2))
        }
    }

    override func mouseDown(with e: NSEvent) {
        let p = convert(e.locationInWindow, from: nil)
        if let i = segments.firstIndex(where: { $0.contains(p) }), let f = PhotoFilter(rawValue: i) { onSelect?(f) }
    }
}

// MARK: - Sort line: "Sort: Date ↑", click for the menu (or press L / ⇧L)

final class SortBar: NSView {
    var mode = SortMode.name { didSet { needsDisplay = true } }
    var reverse = false { didSet { needsDisplay = true } }
    var note: String? { didSet { needsDisplay = true } }   // "Selecting" while M mode is on
    var onPick: ((SortMode, Bool) -> Void)?

    override func draw(_ dirtyRect: NSRect) {
        let str = NSMutableAttributedString(string: "Sort: ", attributes: [
            .font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor])
        str.append(NSAttributedString(string: "\(mode.name) \(reverse ? "↓" : "↑")  ▾", attributes: [
            .font: NSFont.systemFont(ofSize: 11, weight: .medium), .foregroundColor: NSColor.labelColor]))
        str.draw(at: NSPoint(x: 10, y: (bounds.height - str.size().height) / 2))
        if let note {
            let n = NSAttributedString(string: note, attributes: [
                .font: NSFont.systemFont(ofSize: 11, weight: .semibold), .foregroundColor: NSColor.controlAccentColor])
            n.draw(at: NSPoint(x: bounds.width - n.size().width - 10, y: (bounds.height - n.size().height) / 2))
        }
    }

    override func mouseDown(with e: NSEvent) {
        let menu = NSMenu()
        for m in SortMode.allCases {
            let item = NSMenuItem(title: m.name, action: #selector(pick(_:)), keyEquivalent: "")
            item.tag = m.rawValue
            item.state = m == mode ? .on : .off
            item.target = self
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let rev = NSMenuItem(title: "Reverse Order", action: #selector(pick(_:)), keyEquivalent: "")
        rev.tag = -1
        rev.state = reverse ? .on : .off
        rev.target = self
        menu.addItem(rev)
        menu.popUp(positioning: nil, at: NSPoint(x: 6, y: 0), in: self)
    }

    @objc private func pick(_ item: NSMenuItem) {
        if item.tag < 0 { onPick?(mode, !reverse) } else if let m = SortMode(rawValue: item.tag) { onPick?(m, reverse) }
    }
}

// MARK: - Pane

final class ThumbPane: NSVisualEffectView, NSCollectionViewDataSource, NSCollectionViewDelegate {
    static let cell: CGFloat = 104, gap: CGFloat = 4, inset: CGFloat = 6

    let grid = ThumbGrid()
    let handle = ResizeHandle()
    let filterBar = FilterBar()
    let sortBar = SortBar()
    static let barHeight: CGFloat = 28
    static let sortHeight: CGFloat = 20
    private let scroll = NSScrollView()
    private var files: [URL] = []
    weak var imageView: ImageView?
    var onClose: (() -> Void)?   // Esc or F
    var onDone: (() -> Void)?    // Return: back to the photo, pane stays

    override init(frame: NSRect) {
        super.init(frame: frame)
        material = .sidebar
        blendingMode = .behindWindow
        state = .active

        let layout = NSCollectionViewFlowLayout()
        layout.itemSize = NSSize(width: Self.cell, height: Self.cell)
        layout.minimumInteritemSpacing = Self.gap
        layout.minimumLineSpacing = Self.gap
        layout.sectionInset = NSEdgeInsets(top: Self.inset, left: Self.inset, bottom: Self.inset, right: Self.inset)
        grid.collectionViewLayout = layout
        grid.dataSource = self
        grid.delegate = self
        grid.isSelectable = true
        grid.allowsMultipleSelection = true
        grid.backgroundColors = [.clear]
        grid.register(ThumbItem.self, forItemWithIdentifier: ThumbItem.id)
        grid.onKey = { [weak self] e in self?.handleKey(e) ?? false }
        grid.onClick = { [weak self] i, mods in self?.click(i, mods) }
        grid.onRightClick = { [weak self] i, e in
            guard let self, files.indices.contains(i) else { return }
            // A right-click inside a multi-selection acts on all of it, like Finder.
            let urls = selection.count > 1 && selection.contains(i) ? selectedURLs : [files[i]]
            NSMenu.popUpContextMenu(FinderReveal.menu(for: urls), with: e, for: grid)
        }
        grid.onSelectAll = { [weak self] in self?.selectAll() }

        scroll.documentView = grid
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.automaticallyAdjustsContentInsets = false
        scroll.frame = NSRect(x: 0, y: 0, width: bounds.width, height: bounds.height - Self.barHeight - Self.sortHeight)
        scroll.autoresizingMask = [.width, .height]
        addSubview(scroll)

        filterBar.frame = NSRect(x: 0, y: bounds.height - Self.barHeight, width: bounds.width, height: Self.barHeight)
        filterBar.autoresizingMask = [.width, .minYMargin]
        filterBar.onSelect = { [weak self] f in
            guard let self else { return }
            self.imageView?.setFilter(f)
            self.window?.makeFirstResponder(self.grid)
        }
        addSubview(filterBar)

        sortBar.frame = NSRect(x: 0, y: bounds.height - Self.barHeight - Self.sortHeight,
                               width: bounds.width, height: Self.sortHeight)
        sortBar.autoresizingMask = [.width, .minYMargin]
        sortBar.onPick = { [weak self] m, rev in
            guard let self else { return }
            self.imageView?.setSort(m, reverse: rev)
            self.window?.makeFirstResponder(self.grid)
        }
        addSubview(sortBar)

        handle.frame = NSRect(x: 0, y: 0, width: 4, height: bounds.height)
        handle.autoresizingMask = [.maxXMargin, .height]
        addSubview(handle)
    }

    required init?(coder: NSCoder) { fatalError() }

    func reload(_ files: [URL]) {
        self.files = files
        grid.reloadData()
        refreshBar()
        if let i = imageView?.index { select(i) }
    }

    func refreshBar() {
        guard let iv = imageView else { return }
        filterBar.counts = PhotoFilter.allCases.map { iv.count($0) }
        filterBar.selected = iv.filter
        sortBar.mode = iv.sortMode
        sortBar.reverse = iv.sortReverse
    }

    /// A flag changed: redraw that cell (if it is on screen) and the counts.
    func flagChanged(at i: Int) {
        refreshBar()
        guard files.indices.contains(i), let iv = imageView,
              let item = grid.item(at: IndexPath(item: i, section: 0)) as? ThumbItem else { return }
        item.flag = iv.flag(of: files[i])
    }

    // MARK: Selection — the shown photo is always selected; ⇧/⌘/⌃/A select more.

    private var anchor: Int?               // where a ⇧ range starts

    /// M: moving forward adds each photo the arrows move onto (no ⇧ needed); moving back changes nothing;
    /// Space takes the shown photo out of the selection (or puts it back). Ends with M again, Esc, or an action.
    private(set) var marking = false {
        didSet { sortBar.note = marking ? "Selecting · M stops" : nil }
    }

    func startMarking() {
        guard let iv = imageView, files.indices.contains(iv.index) else { return }
        select(iv.index)       // start fresh from the shown photo
        anchor = iv.index
        marking = true
        iv.flash("Selecting: → adds · ← goes back · Space removes · P/O/U/D act on it · M stops · Esc cancels", seconds: 2.5)
    }
    private var keepSelection = false      // set while we move the shown photo inside a multi-selection

    private var selection: Set<Int> { Set(grid.selectionIndexPaths.map(\.item)) }
    var selectedURLs: [URL] { selection.sorted().compactMap { files.indices.contains($0) ? files[$0] : nil } }

    /// The shown photo changed: select just it, unless we are the ones moving it within a selection.
    func select(_ i: Int) {
        guard files.indices.contains(i) else { setSelection([], shown: nil); return }
        let ip = IndexPath(item: i, section: 0)
        if !keepSelection {
            grid.selectionIndexPaths = [ip]
            anchor = i
            imageView?.selectionCount = 1
            marking = false        // a plain move or click ends M mode
        }
        moveCursor(to: i)
        grid.scrollToItems(at: [ip], scrollPosition: .nearestHorizontalEdge)
    }

    private var cursor: Int?
    private func moveCursor(to i: Int?) {
        func cell(_ j: Int?) -> ThumbItem? { j.flatMap { grid.item(at: IndexPath(item: $0, section: 0)) as? ThumbItem } }
        cell(cursor)?.isCursor = false
        cursor = i
        cell(i)?.isCursor = true
    }

    /// M mode: move to `j`. Going forward adds the photos moved onto; going back only moves
    /// (to a photo to take out with Space, then carry on).
    private func walk(to j: Int) {
        guard let iv = imageView, files.indices.contains(j), j != iv.index else { return }
        let i = iv.index
        setSelection(j > i ? selection.union(i + 1...j) : selection, shown: j)
    }

    /// M mode, Space: take the shown photo out of the selection, or put it back.
    private func toggleShown() {
        guard let iv = imageView, files.indices.contains(iv.index) else { return }
        setSelection(selection.symmetricDifference([iv.index]), shown: iv.index)
    }

    private func setSelection(_ items: Set<Int>, shown: Int?) {
        grid.selectionIndexPaths = Set(items.map { IndexPath(item: $0, section: 0) })
        imageView?.selectionCount = max(items.count, 1)
        guard let shown, let iv = imageView else { return }
        keepSelection = true
        if shown != iv.index { iv.go(to: shown) }
        keepSelection = false
        moveCursor(to: iv.index)
        grid.scrollToItems(at: [IndexPath(item: shown, section: 0)], scrollPosition: .nearestHorizontalEdge)
    }

    /// ⇧: select from the anchor to `j`, and show `j`.
    private func extend(to j: Int) {
        guard let iv = imageView, files.indices.contains(j) else { return }
        let a = anchor ?? iv.index
        setSelection(Set(min(a, j)...max(a, j)), shown: j)
    }

    /// ⌘/⌃-click: add or remove one photo.
    private func toggle(_ i: Int) {
        guard let iv = imageView else { return }
        var s = selection
        if s.contains(i) {
            guard s.count > 1 else { return }   // keep at least the shown photo
            s.remove(i)
            setSelection(s, shown: i == iv.index ? s.min() : iv.index)
        } else {
            s.insert(i)
            setSelection(s, shown: i)
        }
        anchor = i
    }

    private func selectAll() {
        guard let iv = imageView, !files.isEmpty else { return }
        setSelection(Set(files.indices), shown: iv.index)
    }

    private func click(_ i: Int, _ mods: NSEvent.ModifierFlags) {
        if mods.contains(.shift) { extend(to: i) }
        else if mods.contains(.command) || mods.contains(.control) { toggle(i) }
        else if i == imageView?.index { select(i) }
        else { imageView?.go(to: i) }
    }

    private var columns: Int {
        let usable = grid.bounds.width - 2 * Self.inset + Self.gap
        return max(1, Int(usable / (Self.cell + Self.gap)))
    }

    /// ↑/↓ move by a row, ⇧ extends (or M, without holding ⇧), A selects all; P/O/X/U and D/⌫ act on the whole selection;
    /// Esc first drops a multi-selection, then closes; Return goes back to the photo; other keys work as on the photo.
    /// A key typed while the folder tree has the keyboard: act as if the thumbnails had it.
    func handle(_ e: NSEvent) {
        if !handleKey(e) { imageView?.keyDown(with: e) }
    }

    private func handleKey(_ e: NSEvent) -> Bool {
        guard let iv = imageView,
              e.modifierFlags.intersection([.command, .option, .control]).isEmpty else { return false }
        if !iv.isIdle { iv.keyDown(with: e); return true }   // crop/straighten/effect keys
        let shift = e.modifierFlags.contains(.shift)
        let key = e.charactersIgnoringModifiers?.lowercased() ?? ""
        if iv.helpShown, key != "?", key != "/" {   // any key closes the help; Esc only that
            iv.helpShown = false
            if e.keyCode == 53 { return true }
        }
        let multi = selection.count > 1
            || (!selection.isEmpty && !selection.contains(iv.index))   // after M skips: act on the selection, not the shown photo
        // Anything that acts on the selection, or leaves the pane, ends M mode.
        if marking, [36, 76, 51, 117].contains(e.keyCode) || ["p", "o", "x", "u", "d", "f"].contains(key) { marking = false }
        switch e.keyCode {
        case 123 where marking: walk(to: iv.index - 1)
        case 124 where marking: walk(to: iv.index + 1)
        case 126 where marking: walk(to: max(iv.index - columns, 0))
        case 125 where marking: walk(to: min(iv.index + columns, files.count - 1))
        case 49 where marking: toggleShown()               // Space
        case 123 where shift: extend(to: iv.index - 1)
        case 124 where shift: extend(to: iv.index + 1)
        case 126: shift ? extend(to: iv.index - columns) : move(-columns)
        case 125: shift ? extend(to: iv.index + columns) : move(columns)
        case 53:
            if marking || multi { select(iv.index) } else { onClose?() }   // select() also ends M mode
        case 36, 76: onDone?()
        case 51 where multi, 117 where multi: iv.trash(selectedURLs)
        default:
            switch key {
            case "a": selectAll()
            case "f": onClose?()
            case "m":
                if marking { marking = false; iv.flash("Selection kept (\(selection.count))", seconds: 1) }
                else { startMarking() }
            case "q" where marking: walk(to: iv.index - 1)
            case "w" where marking: walk(to: iv.index + 1)
            case "p" where multi: iv.setFlag(.pick, on: selectedURLs)
            case "x" where multi, "o" where multi: iv.setFlag(.reject, on: selectedURLs)
            case "u" where multi: iv.setFlag(.none, on: selectedURLs)
            case "d" where multi: iv.trash(selectedURLs)
            default: iv.keyDown(with: e)
            }
        }
        return true
    }

    private func move(_ d: Int) {
        guard let iv = imageView else { return }
        let j = iv.index + d
        if files.indices.contains(j) { iv.go(to: j) }
    }

    // Data source: thumbnails only for cells being shown; cached, made in the background.
    func collectionView(_ cv: NSCollectionView, numberOfItemsInSection section: Int) -> Int { files.count }

    func collectionView(_ cv: NSCollectionView, itemForRepresentedObjectAt ip: IndexPath) -> NSCollectionViewItem {
        let item = cv.makeItem(withIdentifier: ThumbItem.id, for: ip) as! ThumbItem
        let u = files[ip.item]
        item.url = u
        item.flag = imageView?.flag(of: u) ?? .none
        item.isCursor = ip.item == imageView?.index
        item.view.toolTip = (u.path as NSString).abbreviatingWithTildeInPath
        if let cg = ImageCache.thumbs.object(forKey: u as NSURL) {
            item.pic.contents = cg
        } else {
            item.op = ImageCache.requestThumb(u) { [weak item] cg in
                guard let item, item.url == u else { return }
                item.pic.contents = cg
            }
        }
        return item
    }

    func collectionView(_ cv: NSCollectionView, didEndDisplaying item: NSCollectionViewItem,
                        forRepresentedObjectAt ip: IndexPath) {
        (item as? ThumbItem)?.op?.cancel()
    }

    func collectionView(_ cv: NSCollectionView, didSelectItemsAt ips: Set<IndexPath>) {}
}
