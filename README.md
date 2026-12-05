# Dropshelf

A Dropover-style shelf for the [Omarchy](https://omarchy.org) shell. Shake the
mouse and a small shelf pops up next to the pointer. Drop files on it, go find
the folder, app or chat where they belong, then drag the whole stack back out
in one go.

## Install

```bash
omarchy plugin add https://github.com/LucasMouraFranco/omarchy-dropshelf.git --enable
```

Needs Hyprland and `python3`, both of which Omarchy already has.

## Using it

- **Shake the mouse** quickly back and forth (horizontally, vertically, or
  diagonally) to open the shelf beside the pointer. This works mid-drag: grab a
  file, shake, drop it on the shelf.
- **Drop** files, folders, web links or selected text on it. Links and text
  are saved as small `.txt` clips so they can be dragged out as files later.
- **Drop pictures from apps and browsers.** A picture dragged out of Slack,
  Chrome or another app arrives as its image data, not a file. The shelf saves
  it as a real image file, keeping the picture's name where it has a useful
  one and taking the format from the image itself.
- **Paste** with Ctrl+V once you've clicked the shelf. Copied files (from
  Nautilus, say) go on as they are, and a copied image (a screenshot, or "Copy
  image" in a browser) is saved as an image file. Text becomes a clip, unless
  it is the path of a file, in which case that file goes on.
- **The stack.** Everything you drop piles up as one stack, newest on top.
  Drag the stack to take every file at once. Once they land somewhere they
  leave the shelf, and an emptied shelf closes, as in Dropover.
- **Open the stack.** Click it, or the "3 items ›" label under it, to lay the
  files out in a grid. Click the label again to fold them back into a stack.
- **Select like in Finder.** In the grid, click a file to select it,
  Ctrl-click to add or remove one, and Shift-click to select everything
  between. Ctrl+Shift-click adds a range. Clicking between files clears the
  selection. Drag any selected file to take the whole selection; drag an
  unselected one to take just that file.
- **Preview with Space**, like Quick Look. Select a file and press Space to see
  it in a card in the middle of the screen; Space or Escape closes it. Arrow
  keys step to the next file, and the selection follows. With several files
  selected, the arrows step through just those. With nothing selected, Space
  starts from the top of the stack. Enter (or the ↗ button) opens the file in
  its app.
  - Pictures (animated GIFs and WebPs play), text and code, and folders (their
    contents) are shown by the shelf itself.
  - PDFs open with the whole first page in view, sharp on scaled screens, and
    scroll page after page. A strip of thumbnails down the side jumps to any
    page, and Page Up/Down and Home/End page through.
  - Video and sound play straight away; click to pause, click the bar to seek.
  - PDFs need `qt6-webengine` and video and sound need `qt6-multimedia`.
    Without them, those files get the plain card.
  - Anything else shows its icon, kind, size and date.
- **Keys**, once you've clicked the shelf: Space previews, the arrow keys move
  the selection in the grid, Ctrl+V pastes, Ctrl+A selects all, Delete or
  Backspace takes the selection off the shelf, Enter opens it, and Escape
  closes the preview, then deselects, then hides the shelf.
- Double-click a file to open it, middle-click to open its folder, or hover
  and click × to take it off the shelf.
- **Move the shelf** by dragging its top row, the grab handle. It stays where
  you put it until you close it.
- **The bar icon** shows how many items are on the shelf. Click it for the
  settings menu; right-click opens or closes the shelf under it. Drop files on
  the icon to shelve them without opening anything.

**Closing empties it.** The × closes the shelf and takes everything off it.
Hiding it with the bar icon or Escape keeps what's on it, and so does a shelf
opened by a shake that you never touch, which hides itself after a few seconds.
Once you drop or drag something, the shelf stays until you close it. The shelf
only remembers *where* files are; it never moves, copies or deletes your files.
The only files it deletes are the text clips it wrote itself, when you remove
them.

## Converting files

The shelf can convert files to other formats: pictures, PDFs, documents,
spreadsheets, video, audio, ebooks, archives and more, with the same
converter as [OmaFilee](https://github.com/daniel-marr/omarchy-plugin-omafilee).
OmaFilee itself is not needed.

- **Convert** under the stack opens a grid of what the files can become,
  six at a time. In the grid view it converts the selection, or everything
  when nothing is selected. Page with the ‹ › arrows, the mouse wheel or
  ← →, and go back with Escape.
- **Drop to convert.** While you drag something over the shelf, a small
  Convert spot lights up in the top-right corner of its header. Files dropped
  there go straight to the grid without being shelved; only the result is.
  *Add to shelf instead* shelves them after all.
- The converted files go on the shelf **in place of their originals**. Only
  the shelf entry of an original goes; the file itself is never touched. Turn
  on *Keep the originals after converting* to keep both.
- Converted files live **only on the shelf**, in its `clips/` folder, until you
  drag them where you want them, and are cleaned up like clips. Turn on *Save
  converted files next to the originals* to save them in the original's
  folder instead (never over it: a number is added).
- Conversions that need a tool you don't have (FFmpeg, LibreOffice, Pandoc,
  ...) are listed last and faded, with the tool's name. Install it and they
  turn on.
- **First use** asks to set up the converter: a one-time download of about
  67 MB from OmaFilee's GitHub releases into `~/.local/share/dropshelf`. It is
  checked against the exact size and SHA-256 in `engine.lock.json` before
  anything is unpacked. To remove it, delete that folder.

## Shake sensitivity

If the shelf opens when you don't want it, **click the bar icon**. The
settings menu has:

- **Shake the mouse to open**: on or off.
- **Sensitivity** from 1 to 10. Lower needs a longer, wider, faster shake;
  higher opens on a short flick. The default is 4.
- **Try it**: while the menu is open, shakes are counted there instead of
  opening the shelf, so you can find the lowest setting that still catches
  your shake.
- **Only while dragging a file**: a shake opens the shelf only while you are
  dragging something (a file, a picture, a link). Shaking an empty pointer does
  nothing. Off by default.
- **Ignore shakes over fullscreen windows**, for games and videos. On by default.

The same menu also sets how long an untouched shelf stays open, whether files
leave the shelf once dragged out, whether closing empties it, and whether the
bar shows the count. It also has a button to open the shelf.

At every setting, a shake has to be fast and linear: each back-and-forth leg
must stay along one line and be covered in a fraction of a second, and a pause
starts the count over. Circular or looping movements, as well as slow
back-and-forth movement like scrubbing a timeline or pointing at things, never
count.

## Settings

All of these can be changed from the bar icon's menu, or under the
`lucasmourafranco.dropshelf` entry in `~/.config/omarchy/shell.json`:

| Setting | Default | |
| --- | --- | --- |
| `shakeToOpen` | `true` | Watch for a mouse shake. |
| `shakeStrength` | `4` | 1 (hard to set off) to 10 (easy). |
| `onlyWhileDragging` | `false` | Only a shake mid-drag opens the shelf. |
| `ignoreFullscreen` | `true` | No shakes over fullscreen windows. |
| `autoHideSeconds` | `4` | How long an untouched shelf stays open. |
| `removeAfterDragOut` | `true` | Items leave the shelf once dropped elsewhere. |
| `clearOnClose` | `true` | The × empties the shelf as well as closing it. |
| `keepOriginals` | `false` | After converting, keep the originals on the shelf beside the results. |
| `saveNextToOriginals` | `false` | Save converted files in the original's folder instead of only on the shelf. |
| `showCount` | `true` | Number next to the bar icon. |

## Scripting

```bash
omarchy-shell lucasmourafranco.dropshelf toggle          # show | hide | toggle
omarchy-shell lucasmourafranco.dropshelf close           # like the ×: hide and empty
omarchy-shell lucasmourafranco.dropshelf add ~/file.pdf    # absolute paths
omarchy-shell lucasmourafranco.dropshelf addText "note or https://link"
omarchy-shell lucasmourafranco.dropshelf remove ~/file.pdf
omarchy-shell lucasmourafranco.dropshelf clear
omarchy-shell lucasmourafranco.dropshelf paste           # clipboard onto the shelf, and show it
omarchy-shell lucasmourafranco.dropshelf expand           # expand | collapse
omarchy-shell lucasmourafranco.dropshelf convert          # open the Convert view for everything
omarchy-shell lucasmourafranco.dropshelf move 1200 300    # top-left, screen pixels
omarchy-shell lucasmourafranco.dropshelf strength 3       # until the next shell start
omarchy-shell lucasmourafranco.dropshelf state
```

To paste onto the shelf from anywhere, bind the `paste` command to a key in
`~/.config/hypr/bindings.lua`.

## How it works

- `Service.qml` is one shelf for the whole shell, shared by every monitor's bar.
  It stores the list in `~/.local/state/omarchy/lucasmourafranco.dropshelf/shelf.json`
  and clips (text, links, pasted images) in `clips/` next to it. Clips that
  were dragged off the shelf stay on disk for the app they went to, and are
  deleted a day later.
- `bin/dropshelf-paste` reads the clipboard with `wl-paste`. Every read is
  capped in size, nothing from the clipboard is run, and it only ever writes
  new files inside `clips/`.
- `bin/shake-watch` asks Hyprland for the pointer position over its socket:
  about 60 times a second while the mouse moves and 10 times a second when it
  is still. On Wayland no app can see the global pointer or another app's drag,
  so when a shake fires it asks Hyprland's monitor list, which marks a drag in
  progress as `DND` (in `solitaryBlockedBy`). *Only while dragging a file* uses
  that. If Hyprland stops reporting it, the setting falls back to opening on
  any shake and logs a warning.
- `bin/pointer-target` runs when a drag off the shelf ends. Many apps accept
  a drop without telling the source what they did with it, so Qt reports the
  drop as ignored. The shelf then checks where the pointer ended up: over an
  app window and off the shelf counts as delivered; back on the shelf or over
  nothing is a cancelled drag. Each finished drag is logged to the shell's
  journal (`journalctl --user -g dropshelf`).
- `bin/dropshelf-stat` checks which shelved files still exist, so a file on an
  unplugged drive shows as *Missing* instead of failing when you drag it.
- `ShelfWindow.qml` is the shelf: a transparent overlay covering the screen
  where only the card takes input or drops, so it can be moved smoothly. It
  takes the keyboard only when clicked, because Wayland tells a window about
  Ctrl and Shift only while it has the keyboard. `Panel.qml` is the bar icon and its settings card.
- `Converter.qml` sets up and runs the converter (Filee's command line, as
  OmaFilee builds it), following OmaFilee's own set-up: download, check size,
  checksum and contents, then unpack. `Convert.js` and `EngineInstall.js` hold
  the logic and are ported from OmaFilee. `ConvertPanel.qml` is the grid.

## Development

```bash
git clone https://github.com/LucasMouraFranco/omarchy-dropshelf.git
ln -s "$PWD/omarchy-dropshelf" ~/.config/omarchy/plugins/lucasmourafranco.dropshelf
omarchy plugin enable lucasmourafranco.dropshelf --section right

node tests/shelf-model.test.js
node tests/convert.test.js
python3 -I tests/test_shake.py
python3 -I tests/test_pointer_target.py
python3 -I tests/test_paste.py
python3 -I tests/test_peek.py
omarchy plugin validate .
```

Changes to `Service.qml` or `ShelfWindow.qml` need `omarchy restart shell`,
because the shell caches service code. Bar icon changes reload on save.

## License

MIT. File conversion is ported from OmaFilee and done by Filee; see
[NOTICE.md](NOTICE.md).
