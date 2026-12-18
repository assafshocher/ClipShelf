# ClipShelf

A visual clipboard for macOS. Copy a screenshot, a line of text, or a group of files. Press **Control–Option–V** to bring up the shelf, click an earlier item, then paste with **⌘V** in the app where you were working.

**[Download ClipShelf 1.1.0 for Mac](https://github.com/assafshocher/ClipShelf/releases/download/v1.1.0/ClipShelf-1.1.0-macOS-arm64.zip)** · Apple silicon · macOS 14 or later

![ClipShelf showing a drawing in the paste box, a note and a cropped detail](ClipShelf.png)

## Install

Unzip the download, drag **ClipShelf.app** into Applications and open it. The build is ad hoc signed and has no Apple notarization. If macOS blocks the download, you can build from source below.

When upgrading, quit the old version first and replace the app in Applications. To carry your current copies across the restart, turn on **Keep history after quitting** before you quit. Save any open note edits separately.

## Using the shelf

- **Copy** normally with ⌘C. The paste box shows the current supported clipboard item. Control–Shift–Command–4 copies a screen selection directly to the clipboard.
- **Switch** by clicking a card or dragging it into the paste box. The next ⌘V pastes your selection. ClipShelf never types into another app for you.
- **Edit** text with the pencil. Save (⌘S) updates the note. If the note is active, the clipboard updates too. Save & use (⌘Return) puts the edited text in the paste box. Edits are plain text.
- **Crop** an image by dragging, clicking opposite corners, or entering exact pixel coordinates. Copy the crop back to the shelf or open it in [Imspect](https://github.com/assafshocher/Imspect), a separate app.
- **Pin** any card in a floating window. Adjust opacity or let clicks pass through to the window behind it. Use the menu bar icon and choose **Unlock all pins** to interact with those pins again.
- **Watch a screen region** with the viewfinder. Choose a still capture or a live pin, then drag to select one area on a display. Freeze a live pin to keep a frame, or close it to stop capture. These viewfinder features request screen recording access. Ordinary clipboard use needs no screen recording or Accessibility access.

Resize the shelf, choose **1**, **2** or **4** cards per page, and scroll or use the arrows to browse. **On top** keeps the shelf visible. The red close button hides it. Quit from the menu bar to stop capture.

## Shortcut and history

Click the item counter at the bottom left to change **Show shelf** (default **⌃⌥V**) or turn the shortcut off. It brings the shelf forward while ClipShelf is running and leaves the **On top** preference unchanged.

By default the shelf holds up to 30 distinct copies in memory, including the paste box. Choose 1–200 items. History is also limited to about 256 MiB. Old copies are removed first. Notes share the same limit. Pins stay open independently.

## Privacy and formats

ClipShelf works locally with no account or network service. It reads the current clipboard on launch and checks for changes while running. It skips items marked concealed or transient, but unmarked secrets can appear. Pause **Auto-copy** before copying sensitive data.

**Keep history after quitting** stores copies and notes under ~/Library/Application Support/ClipShelf/History without additional encryption. Turning it off deletes that saved history. Opening a clipboard image in Imspect uses a temporary PNG, removed on Clear all or normal quit.

**Clear all** asks for confirmation, erases history, and closes all pins and editors. It discards unsaved edits and clears the Mac clipboard if the displayed copy is still current. It leaves original files alone.

ClipShelf supports text, links, common raster images, PDF data, and Finder file groups. It retains public rich-text and HTML representations for ordinary text copies until you edit them. File references can break if the originals move. App-specific formats may lose information. Cropping uses the first frame and has a 96 megapixel decode limit. Copies made less than 120 ms apart may replace one another before capture.

## Build and test

Use Xcode or Command Line Tools with Swift 5.10 or later and a macOS 14.4 or newer SDK. No third-party packages are needed. From the repository root, run the following commands.

```sh
bash test.sh
bash build.sh
open build/ClipShelf.app
```

The build script compiles for the current Mac, generates the icon, signs and verifies the app, and produces a ZIP in the build directory.

Run **bash test.sh --render** for layout previews. The tests use synthetic clips and disposable storage. When the Mac pasteboard service is unavailable, the native pasteboard checks are skipped. After building, **bash Tests/build-preview.sh** creates an isolated test app with a private pasteboard and sample cards.
