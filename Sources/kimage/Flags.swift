import AppKit
import UniformTypeIdentifiers

/// Lightroom-style flags, stored as Finder tags so they persist, show in Finder and survive renames.
enum Flag {
    case none, pick, reject

    static let pickTag = "Pick"
    static let rejectTag = "Reject"

    init(tags: [String]?) {
        let t = tags ?? []
        self = t.contains(Flag.rejectTag) ? .reject : t.contains(Flag.pickTag) ? .pick : .none
    }

    var label: String {
        switch self {
        case .none: return "Unflagged"
        case .pick: return "Picked"
        case .reject: return "Rejected"
        }
    }

    /// Replace this file's Pick/Reject tag, keeping its other tags.
    static func write(_ flag: Flag, to u: URL) throws {
        let current = (try? u.resourceValues(forKeys: [.tagNamesKey]))?.tagNames ?? []
        var tags = current.filter { $0 != pickTag && $0 != rejectTag }
        if flag == .pick { tags.append(pickTag) }
        if flag == .reject { tags.append(rejectTag) }
        try (u as NSURL).setResourceValue(tags, forKey: .tagNamesKey)
    }

    /// Small white symbol for badges, or nil for unflagged.
    var badge: NSImage? {
        switch self {
        case .none: return nil
        case .pick: return Flag.pickBadge
        case .reject: return Flag.rejectBadge
        }
    }

    private static func symbol(_ name: String) -> NSImage? {
        let config = NSImage.SymbolConfiguration(pointSize: 10, weight: .bold)
            .applying(NSImage.SymbolConfiguration(paletteColors: [.white]))
        return NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config)
    }
    private static let pickBadge = symbol("flag.fill")
    private static let rejectBadge = symbol("xmark")
}

enum PhotoFilter: Int, CaseIterable {
    case all, picked, unflagged, rejected

    var name: String { ["All", "Picked", "Unflagged", "Rejected"][rawValue] }

    func passes(_ f: Flag) -> Bool {
        switch self {
        case .all: return true
        case .picked: return f == .pick
        case .unflagged: return f == .none
        case .rejected: return f == .reject
        }
    }
}

/// Images in a folder, optionally with all its subfolders, with their flags (one directory pass).
/// Sorted folder by folder (the folder's own photos first), then by name like Finder.
func scanImages(in dir: URL, recursive: Bool = false) -> [(url: URL, flag: Flag)] {
    let fm = FileManager.default
    let urls: [URL]
    if recursive {
        let e = fm.enumerator(at: dir, includingPropertiesForKeys: [],
                              options: [.skipsHiddenFiles, .skipsPackageDescendants])
        urls = (e?.allObjects as? [URL]) ?? []
    } else {
        urls = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [], options: [.skipsHiddenFiles])) ?? []
    }
    // Decide "is it an image" from the extension (cached per extension): far cheaper than asking the file system
    // for each file's type; then read tags only for the images.
    var isImageExt: [String: Bool] = [:]
    let found = urls.compactMap { u -> (url: URL, flag: Flag, folder: String)? in
        let ext = u.pathExtension.lowercased()
        guard !ext.isEmpty else { return nil }
        let image = isImageExt[ext] ?? {
            let v = UTType(filenameExtension: ext)?.conforms(to: .image) == true
            isImageExt[ext] = v
            return v
        }()
        guard image else { return nil }
        let tags = (try? u.resourceValues(forKeys: [.tagNamesKey]))?.tagNames
        return (u, Flag(tags: tags), u.deletingLastPathComponent().path)
    }
    return found
        .sorted { a, b in
            a.folder == b.folder
                ? a.url.lastPathComponent.localizedStandardCompare(b.url.lastPathComponent) == .orderedAscending
                : a.folder.localizedStandardCompare(b.folder) == .orderedAscending
        }
        .map { ($0.url, $0.flag) }
}
