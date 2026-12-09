<p align="center"><img src="pics/icon.png" width="128" height="128" alt="Kimage icon: a tilted photo with crop corners and a level line"></p>

<h1 align="center">Kimage</h1>

<p align="center">A minimal, keyboard-driven photo viewer for macOS, for culling, cropping and straightening.</p>

Kimage opens a photo and shows nothing but the photo: no title bar, toolbar, buttons or status bar. Everything is a key. A folder tree and a thumbnail strip slide in when you ask for them. It is pure Swift/AppKit with no third-party dependencies, and it is built to stay fast on folders of thousands of large photos.

## Features

### Viewing
- **Just the photo.** The window has no chrome. Drag anywhere to move it, and double-click (or ⌃⌘F) for full screen.
- **Moving through a folder:** ←/→, ↑/↓, Page Up/Down, Space and ⇧Space, or Q and W. Home and End jump to the first and last photo.
- **Fast.** Photos are decoded at screen size, not full size, and the next and previous photos are loaded ahead. Holding an arrow key skips the photos you pass over instead of queueing them.
- **Any format macOS reads:** JPEG, HEIC, PNG, TIFF, WebP, GIF, camera RAW and more. Camera rotation is applied.

### Folder sidebar
- Move the pointer to the left edge, or press **E**, to show the folder tree. It opens at the current folder.
- With **E** the keyboard goes into the tree: ↑/↓ move, → expands (or steps into the first subfolder), ← collapses (or goes to the parent). Return, Esc or E go back to the photo.
- Drag its edge to change its width.

### Thumbnails pane
- **F** opens a thumbnail pane on the right and moves the keyboard into it. The arrows move through the thumbnails while the main view shows the photo large; every other key works as usual. Return goes back to the photo, and Esc or F close the pane.
- Thumbnails come from the preview stored in each file when there is one, and are made only for the cells on screen.
- **Selecting several photos:** ⇧ with the arrow keys or ⇧-click selects a range, ⌘-click or ⌃-click adds or removes one, and A (or ⌘A) selects all. Pick, reject, unflag and Trash then act on the whole selection.
- Drag its left edge to change its width, and hover a thumbnail to see its path.

### Picks and rejects
- **P** picks, **X** rejects and **U** unflags, as in Lightroom. Without the thumbnail pane, Kimage moves on to the next photo after P or X.
- Flags are saved as Finder tags ("Pick" and "Reject"), so they show in Finder, survive renames and are kept when you edit a photo.
- **Filter** with the bar at the top of the thumbnail pane, or **\\** to cycle: All → Picked → Unflagged → Rejected. Each shows its count.

### Subfolders and sorting
- **S** (or View → Include Subfolders) shows the photos in the folder and all its subfolders as one list. Large trees are read in the background.
- **Sort** from the line under the filter bar, or with **O** to cycle and **⇧O** to reverse:
  - **Name:** like Finder, folder by folder.
  - **Date:** when the photo was taken (from its camera data), or else the file's date.
  - **Size:** file size.
  - **Ratio:** tallest portrait to widest landscape.
  - **Similarity:** look-alike photos next to each other, compared with Apple's Vision framework.

  Sorting runs in the background, and the photo you're looking at stays on screen.

### Editing
- **Crop (C):** drag a box or its corners. ←/→ choose a ratio (Free, Original, Square, 16:9, 3:2, 4:3, 5:4, 7:5), and X switches between portrait and landscape. Return applies.
- **Straighten (H or V):** drag along a line that should be horizontal (H) or vertical (V). The photo is rotated and cropped so no empty corners show.
- **Rotate:** R turns it 90° clockwise, ⇧R counter-clockwise.
- **Effects (T):** the filters from Apple Photos (Vivid, Dramatic, Mono, Silvertone, Noir and their warm and cool versions), provided by macOS itself. ←/→ or 0–9 choose one, and Return applies it.
- **Undo and redo** (⌘Z and ⇧⌘Z), 20 steps.
- **Save (⌘S)** writes the photo in its own format. The original goes to the Trash, so it can be put back. Formats macOS can't write, such as RAW, are saved as a new JPEG next to the original.
- Leaving a photo with unsaved edits asks you to press the key again.

### Trash
- **⌫, ⌦ or D** moves the photo (or the selected photos) to the Trash. ⌘Z puts them back.

### Show in Finder
- Right-click the photo, a thumbnail or a folder in the sidebar and choose **Show in Finder**. A right-click inside a selection of several thumbnails shows them all.
- **⇧⌘R** does the same from the keyboard: for the folder selected in the sidebar while it has the keyboard, else the selected thumbnails, else the photo.

## Keyboard shortcuts

| Action | Keys |
|---|---|
| Previous / next | ← / → or Q / W (also ↑ ↓, Page Up/Down, Space) |
| First / last | Home / End |
| Move to Trash / put back | ⌫, ⌦ or D / ⌘Z |
| Folder sidebar | E |
| Thumbnails pane | F |
| Select several (thumbnails) | ⇧-arrows, ⇧-click, ⌘- or ⌃-click, A |
| Pick / reject / unflag | P / X / U |
| Filter by flag | \\ |
| Include subfolders | S |
| Sort / reverse | O / ⇧O |
| Crop / straighten | C / H or V |
| Rotate | R / ⇧R |
| Effects | T |
| Apply | Return |
| Save / undo / redo | ⌘S / ⌘Z / ⇧⌘Z |
| Show in Finder | ⇧⌘R or right-click |
| Full screen | double-click or ⌃⌘F |
| Help | ? |
| Cancel, or quit | Esc |

## Download

Get the latest `Kimage-<version>.zip` from [Releases](https://github.com/ziuxonem/kimage/releases), unzip it and move `Kimage.app` to Applications. Kimage isn't notarized by Apple, so macOS blocks the first launch. To allow it, open System Settings → Privacy & Security and click **Open Anyway**. Or run `xattr -dr com.apple.quarantine /Applications/Kimage.app` once.

To open photos with Kimage from Finder, use Open With, or Get Info → Open with → Change All.

## Requirements

- macOS 13 or later
- Xcode command line tools (Swift 5.9 or later)

## Build

```sh
./build.sh
```

This builds Kimage, installs it to `/Applications` (quitting the running copy first) and launches it. No app bundle is left in the project folder.

The build uses a shared Swift module cache at `~/may/app/swift-module-cache`, which is created if missing. Edit `build.sh` to put it somewhere else.

To make a release build, run `scripts/release.sh`. It builds one universal app for Apple silicon and Intel, signs it ad hoc and zips it to `.build/dist/Kimage-<version>.zip`. The version comes from `Resources/Info.plist`.

The icon is drawn in code by `scripts/make_icon.swift`, which writes `Resources/AppIcon.icns` and `pics/icon.png`.

## License

[PolyForm Noncommercial 1.0.0](LICENSE.md). You may use, change and share Kimage for any non-commercial purpose. Commercial use is not permitted.
