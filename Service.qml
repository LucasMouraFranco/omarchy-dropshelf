import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons

import "ShelfModel.js" as ShelfModel
import "Convert.js" as Convert
import "Store.js" as Store

// The shelf, mounted once for the shell.
//
// Omarchy builds a bar per monitor, so the shelf's contents, the shake
// watcher and the floating window live here rather than on the bar widget:
// one shelf, whichever screen it opens on.
Item {
  id: root
  width: 0
  height: 0
  visible: false

  property var shell: null
  property var manifest: null
  property string omarchyPath: ""

  // ------------------------------------------------------------- settings
  // Pushed by the bar widget from its shell.json entry; these are the
  // defaults when the widget is not in the bar.
  property bool shakeToOpen: true
  // 1 (takes a long, wide, fast shake) .. 10 (a short flick will do).
  property int shakeStrength: 4
  property bool ignoreFullscreen: true
  // Only a shake made while holding something on the pointer (the left
  // button down, as in the middle of a drag) opens the shelf.
  property bool onlyWhileDragging: false
  property int autoHideSeconds: 4
  property bool removeAfterDragOut: true
  // The × empties the shelf as well as closing it. Hiding it any other way
  // (the bar icon, Escape, timing out) keeps what is on it.
  property bool clearOnClose: true
  // After converting, the originals stay on the shelf beside the results.
  // Off: only the converted files stay (the originals' files are untouched).
  property bool keepOriginals: false
  // Converted files are saved next to the originals. Off: they are saved in
  // clips/, so they live only on the shelf until dragged somewhere.
  property bool saveNextToOriginals: false

  // ---------------------------------------------------------------- state
  property var items: []
  // path -> { exists, dir, size }, filled in by bin/dropshelf-stat.
  property var meta: ({})
  property bool loaded: false

  // The floating window: where it is, and why it is open.
  property bool shelfShown: false
  property var shelfScreen: null
  property real anchorX: 0
  property real anchorY: 0
  // "cursor", "below"/"above"/"left"/"right" of a bar icon, or "free" once
  // the shelf has been dragged somewhere by its handle (anchor = top-left).
  property string align: "cursor"
  // Stack (false) or every item laid out in a grid (true), as Dropover does.
  property bool expanded: false
  // Set by any drop or drag in this showing; a pinned shelf with something on
  // it stays until closed instead of timing out.
  property bool pinned: false
  // While a file is being dragged out of the shelf its window must stay
  // mapped, or the drag loses its source and is cancelled.
  property int outgoingDrags: 0
  property bool hovered: false
  property bool dragHovering: false
  // A file is open in the Space preview (kept current by ShelfWindow).
  property bool previewing: false

  // The Convert view: the files it converts (empty when it is closed).
  // `convertQuick` is set when they were dropped on the Convert target
  // instead of the shelf: they are not shelved, only what they become.
  property var convertPaths: []
  property bool convertQuick: false
  // A key of i18n/en.json (with convertErrorArg filled in), shown in the
  // Convert view after a run that did not go through.
  property string convertError: ""
  property string convertErrorArg: ""
  // How many files the last run made, shown under the shelf for a moment.
  property int convertedCount: 0
  readonly property bool convertOpen: convertPaths.length > 0
  readonly property var converter: converterItem

  readonly property int count: items.length

  readonly property string stateDir:
    (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/omarchy/lucasmourafranco.dropshelf"
  readonly property string stateFile: stateDir + "/shelf.json"
  readonly property string clipsDir: stateDir + "/clips"

  function scriptPath(name) {
    return decodeURIComponent(Qt.resolvedUrl("bin/" + name).toString().replace(/^file:\/\//, ""))
  }

  Commons.Translations { id: catalog; directory: Qt.resolvedUrl("i18n") }
  readonly property var strings: catalog

  // ------------------------------------------------------------ the shelf

  function showAtCursor(globalX, globalY) {
    var screens = Quickshell.screens
    var index = ShelfModel.screenIndexAt(screens, globalX, globalY)
    if (index < 0) return
    var screen = screens[index]
    // Already open with files on it: leave it where it is rather than chase
    // the pointer, which is what you shook at it to find.
    if (shelfShown && pinned && items.length > 0 && shelfScreen === screen) {
      rearmAutoHide()
      return
    }
    shelfScreen = screen
    anchorX = globalX - screen.x
    anchorY = globalY - screen.y
    align = "cursor"
    pinned = false
    shelfShown = true
    rearmAutoHide()
  }

  // From the bar icon: x/y are screen-local, align says which side of them.
  function toggleAt(screen, x, y, side) {
    if (shelfShown) {
      hide()
      return
    }
    shelfScreen = screen
    anchorX = x
    anchorY = y
    align = side
    pinned = true
    shelfShown = true
  }

  function hide() {
    if (outgoingDrags > 0) return
    shelfShown = false
    pinned = false
    // A run in progress keeps going; its results land on the shelf.
    if (!converterItem.busy) closeConvert()
  }

  // The × on the shelf.
  function close() {
    if (outgoingDrags > 0) return
    converterItem.cancel()
    closeConvert()
    hide()
    // After the fade, so the card does not collapse while it leaves.
    if (clearOnClose) clearAfterClose.restart()
  }

  Timer {
    id: clearAfterClose
    interval: Style.duration(120) + 80
    onTriggered: if (!root.shelfShown) root.clear()
  }

  // The shelf was dragged by its handle: x/y is its new top-left corner,
  // screen-local. It stays there until it is closed.
  function moveTo(x, y) {
    anchorX = x
    anchorY = y
    align = "free"
    noteInteraction()
  }

  function setExpanded(value) {
    expanded = !!value && items.length > 1
    noteInteraction()
  }

  // Nothing to lay out with fewer than two items.
  onCountChanged: if (count < 2) expanded = false

  function noteInteraction() {
    pinned = true
    rearmAutoHide()
  }

  readonly property bool canAutoHide: shelfShown && outgoingDrags === 0 && !hovered && !dragHovering && !previewing
    && !convertOpen && !converterItem.busy && (!pinned || items.length === 0)

  // Driven only from here: a `running` binding would be broken by the first
  // restart(), and hovering would then stop holding the shelf open.
  Timer {
    id: autoHide
    interval: Math.max(2, root.autoHideSeconds) * 1000
    onTriggered: if (root.canAutoHide) root.hide()
  }

  function rearmAutoHide() {
    if (canAutoHide) autoHide.restart()
    else autoHide.stop()
  }

  onCanAutoHideChanged: rearmAutoHide()

  ShelfWindow {
    service: root
  }

  // ------------------------------------------------------------ converting

  Converter {
    id: converterItem
    onFinished: function(result, message) { root.conversionFinished(result, message) }
  }

  // Opens the Convert view for these files. `quick`: they were dropped on
  // the Convert target and are not on the shelf.
  function openConvert(paths, quick) {
    var list = (paths || []).filter(ShelfModel.isSafePath)
    if (list.length === 0 || converterItem.busy) return
    convertPaths = list
    convertQuick = !!quick
    convertError = ""
    convertErrorArg = ""
    convertedCount = 0
    converterItem.refreshTools()
    noteInteraction()
  }

  function closeConvert() {
    if (converterItem.busy) return
    convertPaths = []
    convertQuick = false
    convertError = ""
    convertErrorArg = ""
  }

  // "Add to shelf instead", in the Convert view of dropped files.
  function shelveConvertPaths() {
    addPaths(convertPaths)
    closeConvert()
  }

  function runConversion(presetId) {
    convertError = ""
    convertErrorArg = ""
    var why = converterItem.convert(convertPaths, presetId, saveNextToOriginals ? "" : clipsDir)
    if (why !== "") convertError = why
    noteInteraction()
  }

  function conversionFinished(result, message) {
    if (!result.ok) {
      convertError = "convert.failed"
      convertErrorArg = message
      return
    }
    // What was made goes on the shelf, even when some files failed, in place
    // of the originals that converted unless they are to be kept.
    if (!keepOriginals && !convertQuick) {
      var replaced = result.sources.filter(function(p) { return result.outputs.indexOf(p) < 0 })
      for (var i = 0; i < replaced.length; i++) remove(replaced[i])
    }
    if (result.outputs.length > 0) addPaths(result.outputs)
    if (result.failed > 0 || result.done === 0) {
      convertError = result.needs.length > 0 ? "convert.needs" : "convert.failed"
      convertErrorArg = result.needs.length > 0 ? Convert.toolNames(result.needs) : result.error
      return
    }
    convertPaths = []
    convertQuick = false
    convertedCount = result.outputs.length
    convertedShown.restart()
    noteInteraction()
  }

  Timer {
    id: convertedShown
    interval: 3500
    onTriggered: root.convertedCount = 0
  }

  // ---------------------------------------------------------- the contents

  function addPaths(paths) {
    if (!paths || paths.length === 0) return
    var next = ShelfModel.withAdded(items, paths, Date.now())
    if (next.length === items.length) return
    items = next
    save()
    refreshMeta()
  }

  function addText(text) {
    var body = ShelfModel.clampText(text)
    if (body.trim() === "") return
    var kind = /^https?:\/\/\S+$/i.test(body.trim()) ? "link" : "clip"
    var path = clipsDir + "/" + ShelfModel.clipName(new Date(), kind)
    var writer = clipWriter.createObject(root, { path: path })
    if (!writer) return
    writer.saved.connect(function() {
      root.addPaths([path])
      writer.destroy()
    })
    writer.saveFailed.connect(function(error) {
      console.warn("lucasmourafranco.dropshelf: could not save a text clip:", error)
      writer.destroy()
    })
    writer.setText(body + (body.charAt(body.length - 1) === "\n" ? "" : "\n"))
  }

  // Whatever is on the clipboard: copied files as they are, a copied image
  // saved into clips/, text as a clip (or as the file, if it is a path).
  function paste() {
    if (pasteProc.running) return
    pasteProc.running = true
  }

  Process {
    id: pasteProc
    command: [root.scriptPath("dropshelf-paste"), root.clipsDir]
    stdout: StdioCollector {
      onStreamFinished: {
        var paths = []
        try {
          var data = JSON.parse(text)
          if (data && Array.isArray(data.paths)) paths = data.paths
        } catch (e) {
        }
        paths = paths.filter(ShelfModel.isSafePath)
        console.info("lucasmourafranco.dropshelf: pasted", paths.length, "item(s)")
        if (paths.length === 0) return
        root.addPaths(paths)
        root.noteInteraction()
      }
    }
  }

  // Bytes dropped without a file behind them (a picture dragged out of Slack
  // or a browser): saved into clips/ under a safe name, then shelved.
  function saveBytes(format, buffer) {
    var head = new Uint8Array(buffer, 0, Math.min(16, buffer.byteLength))
    var name = ShelfModel.droppedFileName(ShelfModel.nameFromFormat(format), format, head, new Date())
    var path = clipsDir + "/" + name
    var writer = clipWriter.createObject(root, { path: path })
    if (!writer) return
    writer.saved.connect(function() {
      root.addPaths([path])
      writer.destroy()
    })
    writer.saveFailed.connect(function(error) {
      console.warn("lucasmourafranco.dropshelf: could not save a dropped file:", error)
      writer.destroy()
    })
    writer.setData(buffer)
  }

  // Drop handler shared by the shelf and the bar icon. Best first: real
  // files; then the bytes of a dragged picture; then web links and text,
  // kept as clips.
  function acceptDrop(drop) {
    // The shelf's own items dropped back on it: leave everything where it was
    // (and report the drag as ignored, so nothing is taken off either).
    if (outgoingDrags > 0) return false
    var formats = drop.formats || []
    console.info("lucasmourafranco.dropshelf: drop offered", formats.length, "format(s):", formats.join(" | ").slice(0, 400))
    var handled = false
    var split = drop.hasUrls ? ShelfModel.splitUrls(drop.urls) : { files: [], others: [] }
    if (split.files.length > 0) {
      addPaths(split.files)
      handled = true
    }
    if (!handled) {
      var format = ShelfModel.bytesFormat(formats)
      if (format) {
        var buffer = drop.getDataAsArrayBuffer(format)
        var size = buffer ? buffer.byteLength : 0
        if (size > 0 && size <= ShelfModel.MAX_DROP_BYTES) {
          saveBytes(format, buffer)
          handled = true
        } else {
          console.warn("lucasmourafranco.dropshelf: dropped data was empty or too large:", size, "bytes")
        }
      }
    }
    if (!handled) {
      for (var i = 0; i < split.others.length; i++) {
        addText(split.others[i])
        handled = true
      }
    }
    if (!handled && drop.hasText && drop.text) {
      addText(drop.text)
      handled = true
    }
    if (handled) {
      drop.accept(Qt.CopyAction)
      noteInteraction()
    }
    return handled
  }

  function remove(path) {
    items = ShelfModel.without(items, [path])
    save()
    // Text clips are files this plugin wrote; nothing else is ever deleted.
    if (ShelfModel.isInside(path, clipsDir))
      Quickshell.execDetached(["rm", "-f", "--", path])
  }

  function clear() {
    var paths = items.map(function(item) { return item.path })
    items = []
    save()
    for (var i = 0; i < paths.length; i++)
      if (ShelfModel.isInside(paths[i], clipsDir))
        Quickshell.execDetached(["rm", "-f", "--", paths[i]])
  }

  function openPath(path) {
    if (!ShelfModel.isSafePath(path)) return
    Quickshell.execDetached(["xdg-open", path])
  }

  function revealPath(path) {
    if (!ShelfModel.isSafePath(path)) return
    var dir = path.slice(0, path.lastIndexOf("/")) || "/"
    Quickshell.execDetached(["xdg-open", dir])
  }

  function dragStarted() {
    outgoingDrags += 1
    noteInteraction()
  }

  // Dropover's way: what was dropped somewhere leaves the shelf, and a shelf
  // dragged empty closes. Only the entry goes; text clips stay on disk because
  // the app they were dropped on may read them later (an upload dialog does).
  //
  // Many apps take a drop without ever telling the source which action they
  // performed, and Qt reports those drops as ignored. So an ignored drop is
  // checked against where the pointer ended up: over an app window and off
  // the shelf counts as delivered; back on the shelf, or over nothing, is a
  // cancelled drag and leaves everything where it was.
  function dragFinished(paths, action) {
    outgoingDrags = Math.max(0, outgoingDrags - 1)
    console.info("lucasmourafranco.dropshelf: drag of", paths ? paths.length : 0, "item(s) finished, action", action)
    if (!removeAfterDragOut || !paths || paths.length === 0) return
    if (action !== Qt.IgnoreAction) {
      delivered(paths)
      return
    }
    pendingDelivery = paths.slice()
    if (!targetProc.running) targetProc.running = true
  }

  // The card's rectangle on its screen, kept current by ShelfWindow.
  property rect cardRect: Qt.rect(0, 0, 0, 0)
  property var pendingDelivery: null

  function delivered(paths) {
    items = ShelfModel.without(items, paths)
    save()
    if (items.length === 0) Qt.callLater(hide)
  }

  function resolveDelivery(text) {
    var paths = pendingDelivery
    pendingDelivery = null
    if (!paths) return
    var where = null
    try {
      where = JSON.parse(text)
    } catch (e) {
      return
    }
    var landed = ShelfModel.droppedElsewhere(where, shelfScreen, cardRect)
    console.info("lucasmourafranco.dropshelf: ignored drop at", where.x, where.y,
      where.overWindow ? "over a window" : "over no window", landed ? "-> delivered" : "-> cancelled")
    if (landed) delivered(paths)
  }

  Process {
    id: targetProc
    command: [root.scriptPath("pointer-target")]
    stdout: StdioCollector {
      onStreamFinished: root.resolveDelivery(text)
    }
  }

  // ------------------------------------------------------------- the disk

  function save() {
    if (!loaded) return
    storeFile.setText(ShelfModel.serialize(items))
  }

  function refreshMeta() {
    if (statProc.running) {
      statAgain = true
      return
    }
    var paths = items.map(function(item) { return item.path })
    if (paths.length === 0) {
      meta = ({})
      return
    }
    statProc.command = [scriptPath("dropshelf-stat"), "--"].concat(paths)
    statProc.running = true
  }
  property bool statAgain: false

  Process {
    id: statProc
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          var data = JSON.parse(text)
          if (data && typeof data === "object") root.meta = data
        } catch (e) {
        }
      }
    }
    onExited: if (root.statAgain) {
      root.statAgain = false
      Qt.callLater(root.refreshMeta)
    }
  }

  Process {
    id: mkdirProc
    command: ["mkdir", "-p", "--", root.clipsDir]
    running: true
    onExited: root.loadStore()
  }

  // Read once at startup, synchronously, then only ever written: this service
  // is the file's one writer. Anything shelved before the read finished is
  // kept after what was on disk.
  function loadStore() {
    storeFile.reload()
    var stored = ShelfModel.parseStore(storeFile.text())
    var early = items.map(function(item) { return item.path })
    items = ShelfModel.withAdded(stored, early, Date.now())
    loaded = true
    if (early.length > 0) save()
    refreshMeta()
    pruneProc.running = true
  }

  // Clips (text, links, pasted images) dragged off the shelf are left on disk
  // for whatever app they were dropped on. A day later, any that are not back on the shelf go.
  Process {
    id: pruneProc
    command: ["find", root.clipsDir, "-maxdepth", "1", "-type", "f", "-mmin", "+1440"]
    stdout: StdioCollector {
      onStreamFinished: {
        var onShelf = {}
        for (var i = 0; i < root.items.length; i++) onShelf[root.items[i].path] = true
        var stale = String(text).split("\n").filter(function(path) {
          return path && !onShelf[path] && ShelfModel.isInside(path, root.clipsDir)
        }).slice(0, 500)
        if (stale.length > 0) Quickshell.execDetached(["rm", "-f", "--"].concat(stale))
      }
    }
  }

  FileView {
    id: storeFile
    path: root.stateFile
    printErrors: false
    atomicWrites: true
    blockLoading: true
    preload: false
  }

  Component {
    id: clipWriter
    FileView {
      printErrors: false
      atomicWrites: true
      preload: false
    }
  }

  // Missing files come back when a drive is remounted; look again on open.
  onShelfShownChanged: if (shelfShown) refreshMeta()

  // ------------------------------------------------------------- the shake

  Process {
    id: watchProc
    command: [root.scriptPath("shake-watch"), "--strength", String(root.clampedStrength)]
      .concat(root.ignoreFullscreen ? [] : ["--allow-fullscreen"])
    running: false
    stdout: SplitParser {
      onRead: function(line) {
        var m = /^shake (-?\d+) (-?\d+)(?: (\w+))?$/.exec(String(line).trim())
        if (!m) return
        root.lastShakeAt = Date.now()
        // While the strength is being tried out, a shake is only reported,
        // with or without a drag, so it can be tried with an empty pointer.
        if (root.tuning) { root.shakeDetected(); return }
        if (!root.shakeOpens(m[3] || "unknown")) return
        root.shakeDetected()
        root.showAtCursor(Number(m[1]), Number(m[2]))
      }
    }
    stderr: SplitParser {
      onRead: function(line) { console.warn("lucasmourafranco.dropshelf:", line) }
    }
    onExited: if (root.shakeToOpen) restartWatch.restart()
  }

  // drag: "drag", "nodrag" or "unknown", from shake-watch.
  function shakeOpens(drag) {
    if (!onlyWhileDragging) return true
    // A drag off the shelf itself is a drag too, but not one to open it for.
    if (outgoingDrags > 0) return false
    if (drag === "unknown" && !warnedNoDrag) {
      // Rather open on every shake than never: Hyprland stopped saying.
      warnedNoDrag = true
      console.warn("lucasmourafranco.dropshelf: can't tell whether a drag is under way; opening on any shake")
    }
    return drag !== "nodrag"
  }
  property bool warnedNoDrag: false

  readonly property int clampedStrength: Math.max(1, Math.min(10, Math.round(Number(shakeStrength) || 4)))
  // Set by the bar's shake settings while they are open.
  property bool tuning: false
  property double lastShakeAt: 0
  signal shakeDetected()

  // Backs off after a crash rather than spinning.
  Timer {
    id: restartWatch
    interval: 5000
    onTriggered: root.syncWatcher()
  }

  function syncWatcher() {
    if (!shakeToOpen) {
      watchProc.running = false
      return
    }
    if (watchProc.running) {
      // The sensitivity is a command-line argument; restart to apply it.
      watchProc.running = false
      Qt.callLater(function() { if (root.shakeToOpen) watchProc.running = true })
    } else {
      watchProc.running = true
    }
  }

  onShakeToOpenChanged: syncWatcher()
  onClampedStrengthChanged: syncWatcher()
  onIgnoreFullscreenChanged: syncWatcher()

  // ---------------------------------------------------------------- IPC
  //   omarchy-shell lucasmourafranco.dropshelf toggle | show | hide | clear | state
  //   omarchy-shell lucasmourafranco.dropshelf add /path/to/file
  //   omarchy-shell lucasmourafranco.dropshelf addText "some text or https://link"
  //   omarchy-shell lucasmourafranco.dropshelf remove /path/to/file

  ShellIpc {
    target: "lucasmourafranco.dropshelf"

    function show(): string {
      root.showAtCursor(root.anchorFallbackX(), root.anchorFallbackY())
      root.pinned = true
      return "shown"
    }
    function hide(): string { root.hide(); return "hidden" }
    // Like the × on the shelf: hides it and, with clearOnClose, empties it.
    function close(): string { root.close(); return "closed" }
    function toggle(): string {
      if (root.shelfShown) root.hide()
      else { root.showAtCursor(root.anchorFallbackX(), root.anchorFallbackY()); root.pinned = true }
      return root.shelfShown ? "shown" : "hidden"
    }
    function add(path: string): string {
      if (!ShelfModel.isSafePath(path)) return "error: give an absolute path"
      root.addPaths([path])
      return "added"
    }
    function addText(text: string): string {
      if (String(text).trim() === "") return "error: nothing to add"
      root.addText(text)
      return "added"
    }
    // Shake strength, 1 (hard to set off) .. 10 (easy). Not saved to
    // shell.json; the bar setting wins on the next shell start.
    function strength(value: int): string {
      root.shakeStrength = Math.max(1, Math.min(10, value))
      return "strength " + root.clampedStrength
    }
    function remove(path: string): string { root.remove(path); return "removed" }
    function expand(): string { root.setExpanded(true); return root.expanded ? "expanded" : "nothing to expand" }
    function collapse(): string { root.setExpanded(false); return "collapsed" }
    // Top-left corner of the shelf, in pixels on the screen it is on.
    function move(x: int, y: int): string { root.moveTo(x, y); return "moved" }
    function clear(): string { root.clear(); return "cleared" }
    // Open the Convert view for everything on the shelf.
    function convert(): string {
      if (root.items.length === 0) return "error: the shelf is empty"
      if (!root.shelfShown) {
        root.showAtCursor(root.anchorFallbackX(), root.anchorFallbackY())
        root.pinned = true
      }
      root.openConvert(root.items.map(function(item) { return item.path }), false)
      return "converter " + converterItem.engineState
    }
    // Put the clipboard on the shelf and show it. Bind it to a key in
    // ~/.config/hypr/bindings.lua to paste without clicking the shelf first.
    function paste(): string {
      if (!root.shelfShown) {
        root.showAtCursor(root.anchorFallbackX(), root.anchorFallbackY())
        root.pinned = true
      }
      root.paste()
      return "pasting"
    }
    function state(): string {
      return JSON.stringify({
        items: root.items.map(function(item) { return item.path }),
        shown: root.shelfShown,
        pinned: root.pinned,
        loaded: root.loaded,
        align: root.align,
        expanded: root.expanded,
        hovered: root.hovered,
        dragHovering: root.dragHovering,
        previewing: root.previewing,
        convertOpen: root.convertOpen,
        converter: converterItem.engineState,
        converting: converterItem.busy,
        outgoingDrags: root.outgoingDrags,
        watching: watchProc.running,
        shakeStrength: root.clampedStrength,
        ignoreFullscreen: root.ignoreFullscreen,
        onlyWhileDragging: root.onlyWhileDragging,
        keepOriginals: root.keepOriginals,
        saveNextToOriginals: root.saveNextToOriginals
      })
    }
  }

  // The middle of the focused screen, in global coordinates, for IPC opens.
  function anchorFallbackX() {
    var s = focusedScreen()
    return s ? s.x + s.width / 2 - Style.space(180) : 0
  }
  function anchorFallbackY() {
    var s = focusedScreen()
    return s ? s.y + s.height / 3 : 0
  }
  function focusedScreen() {
    var screens = Quickshell.screens
    var focused = Hyprland.focusedMonitor
    for (var i = 0; i < screens.length; i++)
      if (focused && screens[i].name === focused.name) return screens[i]
    return screens.length > 0 ? screens[0] : null
  }

  Component.onCompleted: {
    Store.set(root)
    syncWatcher()
  }

  Component.onDestruction: {
    watchProc.running = false
    Store.clear(root)
  }
}
