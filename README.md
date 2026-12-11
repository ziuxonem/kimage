<p align="center"><img src="pics/icon.png" width="128" height="128" alt="Kimage icon: a tilted photo with crop corners and a level line"></p>

<h1 align="center">Kimage</h1>

<p align="center">A minimal, keyboard-driven photo viewer for macOS, for culling, cropping and straightening.</p>

Kimage opens a photo and shows nothing but the photo: no title bar, toolbar, buttons or status bar. Everything is a key. A folder tree and a thumbnail strip slide in when you ask for them. It is pure Swift/AppKit with no third-party dependencies, and it is built to stay fast on folders of thousands of large photos.

## What makes Kimage different

### Select a run of photos without holding ⇧

Culling often means taking a handful of shots in a row, except the one where someone blinked. Press <kbd>M</kbd> and the arrow keys select as they move, with no finger parked on ⇧. Went one too far? Step back with <kbd>←</kbd> (that changes nothing), tap <kbd>Space</kbd> to take that photo out, and keep going. One <kbd>P</kbd>, <kbd>O</kbd> or <kbd>D</kbd> then handles them all.

<p align="center"><img src="pics/select-m.svg" width="760" alt="M mode step by step: M starts at photo 4, three right arrows add 5, 6 and 7, left arrow steps back to 6, Space takes 6 out, two right arrows add 8, and P picks 4, 5, 7 and 8"></p>

### Culling that keeps moving

<kbd>P</kbd> picks and <kbd>O</kbd> rejects, side by side under one finger, and either moves straight on to the next photo, so a folder becomes one steady run of keystrokes. <kbd>Z</kbd> takes back the last flag and returns to that photo. When you are done, <kbd>⇧⌘⌫</kbd> moves every reject to the Trash in one go. The flags are ordinary Finder tags, not entries in a catalog: they show in Finder, survive renames, and Spotlight can find them. When a folder or filter runs out of photos, the folder tree opens with the keyboard already in it, so the next folder is one arrow key away.

### Look-alikes side by side

Sort by **Similarity** and Apple's Vision framework puts near-duplicates next to each other: the frames of a burst, or the same view taken three times. Keep the best one and reject the rest without hunting for them.

### Straighten by drawing the horizon

Press <kbd>H</kbd> and drag along anything that should be level, such as the horizon or a roofline. Use <kbd>V</kbd> for something that should stand upright, like a wall or a lamppost. Kimage rotates the photo and crops it so that no empty corners show. There is no slider to fiddle with.

### Nothing is lost

Saving an edit moves the original to the Trash instead of overwriting it, so it can always be put back. Photos you delete go to the Trash too, and <kbd>⌘Z</kbd> brings them back.

### Blackout

Someone walks up to your screen? Press <kbd>B</kbd> and the whole window becomes this calm lake. The sidebar, thumbnails, file names and even the window's name in the Dock are gone, and every key except <kbd>B</kbd> is ignored. Press <kbd>B</kbd> again and you are back exactly where you were.

<p align="center"><img src="pics/blackout.jpg" width="360" alt="The blackout picture: a lake at dusk with mountains and pine trees"></p>

## Features

### Viewing
- **Just the photo.** The window has no chrome. Drag anywhere to move it, and double-click (or ⌃⌘F) for full screen.
- **Moving through a folder:** ←/→, ↑/↓, Page Up/Down, Space and ⇧Space, or Q and W. Home and End jump to the first and last photo. Scrolling over the photo (mouse wheel or trackpad) steps back and forth too, stopping at the first and last photo.
- **Fast.** Photos are decoded at screen size, not full size, and the next and previous photos are loaded ahead. Holding an arrow key skips the photos you pass over instead of queueing them.
- **Any format macOS reads:** JPEG, HEIC, PNG, TIFF, WebP, GIF, camera RAW and more. Camera rotation is applied.

### Folder sidebar
- Move the pointer to the left edge, or press **E**, to show the folder tree. It opens at the current folder.
- With **E** the keyboard goes into the tree: ↑/↓ move, → expands (or steps into the first subfolder), ← collapses (or goes to the parent). Return, Esc or E go back to the photo.
- Only the arrows move in the tree; typing a letter doesn't jump to a folder. Every other key acts on the photo right away (or on the thumbnails when their pane is open), so you can pick, reject or trash without leaving the tree. Keys that start crop, straighten and the like close the tree and give the photo the keyboard.
- Drag its edge to change its width.
- When there is nothing left to show (the folder has no photos, its last photo went to the Trash, or the filter leaves none), the sidebar opens with the keyboard in it so you can go straight to another folder. When **Z**, **\\** or **⌘Z** bring photos back, the sidebar closes again.

### Thumbnails pane
- **F** opens a thumbnail pane on the right and moves the keyboard into it. The arrows move through the thumbnails while the main view shows the photo large; every other key works as usual. Return goes back to the photo, and Esc or F close the pane.
- The pane opens as wide as the room the photo leaves when shown at full height, in whole columns: a tall photo makes room for several, a wide one gets two (never more than half the window). Drag its edge to change it while it's open.
- Thumbnails come from the preview stored in each file when there is one, and are made only for the cells on screen.
- **Selecting several photos:** ⇧ with the arrow keys or ⇧-click selects a range, ⌘-click or ⌃-click adds or removes one, and A (or ⌘A) selects all. Pick, reject, unflag and Trash then act on the whole selection.
- **M** selects without holding ⇧, starting from the current photo ("Selecting" shows under the filter bar). Moving forward (→, ↓) adds each photo you move onto; moving back (←, ↑) changes nothing. **Space** takes the photo you're on out of the selection (or puts it back). So to leave one out, go past it, step back onto it, press Space, and carry on. A photo that isn't selected shows only an outline. P, O, U or D act on the selection and end it; M again stops but keeps the selection; Esc drops it. M also works from the photo view, opening the pane first. Turn on **View → Select (M) When Thumbnails Open** to start M mode every time the pane opens.
- Drag its left edge to change its width, and hover a thumbnail to see its path.

### Picks and rejects
- **P** picks, **O** rejects and **U** unflags. P and O sit next to each other, so one hand does the culling; **X** also rejects, as in Lightroom. Without the thumbnail pane, Kimage moves on to the next photo after a pick or reject.
- **Z** undoes the last flag change, even one made to a whole selection, and goes back to that photo. Press it again to go further back. The history is cleared when you open another folder.
- Flags are saved as Finder tags ("Pick" and "Reject"), so they show in Finder, survive renames and are kept when you edit a photo.
- **Filter** with the bar at the top of the thumbnail pane, or **\\** to cycle: All → Picked → Unflagged → Rejected. Each shows its count.

### Subfolders and sorting
- **S** (or View → Include Subfolders) shows the photos in the folder and all its subfolders as one list. Large trees are read in the background.
- **Sort** from the line under the filter bar, or with **L** to cycle and **⇧L** to reverse:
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
- **⇧⌘⌫** (File → Move Rejected to Trash) moves every rejected photo in the folder to the Trash at once, whatever the filter shows, and includes subfolders when S is on. It asks first, and ⌘Z puts them all back.

### Show in Finder
- Right-click the photo, a thumbnail or a folder in the sidebar and choose **Show in Finder**. A right-click inside a selection of several thumbnails shows them all.
- **⇧⌘R** does the same from the keyboard: for the folder selected in the sidebar while it has the keyboard, else the selected thumbnails, else the photo.

### Blackout
- Press **B** to hide everything at once: the window shows only a plain landscape picture, so it looks like an ordinary photo is open. The sidebar, thumbnails, file names and the window title are all hidden, and other keys do nothing. Press **B** again to come back exactly where you were.

## Keyboard shortcuts

| Action | Keys |
|---|---|
| Previous / next | ← / → or Q / W (also ↑ ↓, Page Up/Down, Space, or scroll over the photo) |
| First / last | Home / End |
| Move to Trash / put back | ⌫, ⌦ or D / ⌘Z |
| Move all rejected to Trash | ⇧⌘⌫ |
| Folder sidebar | E |
| Thumbnails pane | F |
| Select several (thumbnails) | ⇧-arrows, ⇧-click, ⌘- or ⌃-click, A |
| Select without ⇧ / stop | M, then → adds, ← goes back, Space removes / M (Esc cancels) |
| Pick / reject / unflag | P / O (or X) / U |
| Undo the last flag | Z |
| Filter by flag | \\ |
| Include subfolders | S |
| Sort / reverse | L / ⇧L |
| Crop / straighten | C / H or V |
| Rotate | R / ⇧R |
| Effects | T |
| Apply | Return |
| Save / undo / redo | ⌘S / ⌘Z / ⇧⌘Z |
| Show in Finder | ⇧⌘R or right-click |
| Blackout / back | B |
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

The icon is drawn in code by `scripts/make_icon.swift`, which writes `Resources/AppIcon.icns` and `pics/icon.png`. The selection diagram comes from `python3 scripts/select_diagram.py pics/select-m.svg`.

## License

[PolyForm Noncommercial 1.0.0](LICENSE.md). You may use, change and share Kimage for any non-commercial purpose. Commercial use is not permitted.
