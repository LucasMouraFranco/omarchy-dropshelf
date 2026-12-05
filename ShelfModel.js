.pragma library

// Pure helpers for the shelf: validating what is stored and dropped, naming
// files, and building the URI lists handed to other apps. No QML in here so
// tests/shelf-model.test.js can run it under node.

var MAX_ITEMS = 200
var MAX_PATH = 4096
var MAX_CLIP_BYTES = 1024 * 1024

function isSafePath(path) {
  if (typeof path !== "string") return false
  if (path.length < 2 || path.length > MAX_PATH) return false
  if (path.charAt(0) !== "/") return false
  if (/[\u0000\n\r]/.test(path)) return false
  return true
}

// What is on disk is untrusted: keep only well-formed absolute paths, once
// each, at most MAX_ITEMS of them.
function sanitizeItems(raw) {
  var list = raw && Array.isArray(raw.items) ? raw.items : (Array.isArray(raw) ? raw : [])
  var seen = {}
  var out = []
  for (var i = 0; i < list.length && out.length < MAX_ITEMS; i++) {
    var entry = list[i]
    var path = entry && typeof entry === "object" ? entry.path : entry
    if (!isSafePath(path) || seen[path]) continue
    seen[path] = true
    var added = entry && typeof entry === "object" ? Number(entry.added) : 0
    out.push({ path: path, added: isFinite(added) && added > 0 ? Math.floor(added) : 0 })
  }
  return out
}

function parseStore(text) {
  if (!text) return []
  try {
    return sanitizeItems(JSON.parse(text))
  } catch (e) {
    return []
  }
}

function serialize(items) {
  return JSON.stringify({ version: 1, items: sanitizeItems(items) }, null, 2) + "\n"
}

// Add paths to the end of the shelf, skipping ones already on it.
function withAdded(items, paths, now) {
  var out = items.slice()
  var seen = {}
  for (var i = 0; i < out.length; i++) seen[out[i].path] = true
  for (var j = 0; j < paths.length && out.length < MAX_ITEMS; j++) {
    var p = paths[j]
    if (!isSafePath(p) || seen[p]) continue
    seen[p] = true
    out.push({ path: p, added: now || 0 })
  }
  return out
}

function without(items, paths) {
  var drop = {}
  for (var i = 0; i < paths.length; i++) drop[paths[i]] = true
  return items.filter(function(item) { return !drop[item.path] })
}

// file:///home/a%20b/c.txt -> /home/a b/c.txt; anything that is not a local
// file URL yields "".
function pathFromUrl(url) {
  var s = String(url || "")
  var m = /^file:\/\/(localhost)?(\/[^?#]*)$/i.exec(s)
  if (!m) return ""
  var path
  try {
    path = decodeURIComponent(m[2])
  } catch (e) {
    return ""
  }
  if (path.length > 1 && path.charAt(path.length - 1) === "/") path = path.slice(0, -1)
  return isSafePath(path) ? path : ""
}

function uriFromPath(path) {
  return "file://" + String(path).split("/").map(encodeURIComponent).join("/")
}

// RFC 2483 text/uri-list: CRLF after every entry.
function uriList(paths) {
  var out = ""
  for (var i = 0; i < paths.length; i++) out += uriFromPath(paths[i]) + "\r\n"
  return out
}

// Split what a drop carried into local files and everything else (web links),
// which the shelf keeps as a text clip.
function splitUrls(urls) {
  var files = []
  var others = []
  for (var i = 0; i < (urls ? urls.length : 0); i++) {
    var u = String(urls[i])
    var p = pathFromUrl(u)
    if (p) files.push(p)
    else if (/^https?:\/\//i.test(u) && u.length <= 8192) others.push(u)
  }
  return { files: files, others: others }
}

function baseName(path) {
  var s = String(path || "")
  if (s.length > 1 && s.charAt(s.length - 1) === "/") s = s.slice(0, -1)
  var i = s.lastIndexOf("/")
  return i >= 0 ? s.slice(i + 1) : s
}

function extension(path) {
  var name = baseName(path)
  var i = name.lastIndexOf(".")
  return i > 0 ? name.slice(i + 1).toLowerCase() : ""
}

var IMAGE = ["png", "jpg", "jpeg", "gif", "webp", "bmp", "svg", "avif", "tif", "tiff", "ico"]
var VIDEO = ["mp4", "m4v", "mov", "webm", "mkv", "avi"]
var AUDIO = ["mp3", "flac", "wav", "ogg", "opus", "m4a", "aac"]
var ARCHIVE = ["zip", "tar", "gz", "tgz", "xz", "zst", "bz2", "7z", "rar"]
var CODE = ["js", "ts", "tsx", "jsx", "qml", "py", "rb", "go", "rs", "c", "h", "cpp", "hpp",
            "java", "kt", "swift", "sh", "lua", "json", "toml", "yaml", "yml", "html", "css", "xml"]
var TEXT = ["txt", "md", "rst", "log", "csv", "org"]

function isImage(path) {
  return IMAGE.indexOf(extension(path)) !== -1
}

// Font Awesome codepoints, which every Nerd Font carries. Escapes rather than
// literal private-use characters so editors cannot mangle them.
function glyphFor(path, isDir) {
  if (isDir) return ""
  var ext = extension(path)
  if (IMAGE.indexOf(ext) !== -1) return ""
  if (VIDEO.indexOf(ext) !== -1) return ""
  if (AUDIO.indexOf(ext) !== -1) return ""
  if (ARCHIVE.indexOf(ext) !== -1) return ""
  if (ext === "pdf") return ""
  if (["doc", "docx", "odt"].indexOf(ext) !== -1) return ""
  if (["xls", "xlsx", "ods"].indexOf(ext) !== -1) return ""
  if (["ppt", "pptx", "odp"].indexOf(ext) !== -1) return ""
  if (CODE.indexOf(ext) !== -1) return ""
  if (TEXT.indexOf(ext) !== -1) return ""
  return ""
}

// The few items drawn as the stack, top card first: the most recent drops.
// Each gets the turn and offset that fans the pile out behind the top card.
var STACK_FAN = [
  { rotation: 0, dx: 0, dy: 0 },
  { rotation: -9, dx: -9, dy: 3 },
  { rotation: 8, dx: 9, dy: 4 }
]

function stackCards(items, max) {
  var n = Math.min(items.length, max || STACK_FAN.length, STACK_FAN.length)
  var out = []
  for (var i = 0; i < n; i++) {
    var fan = n === 1 ? STACK_FAN[0] : STACK_FAN[i]
    out.push({ path: items[items.length - 1 - i].path, depth: i, rotation: fan.rotation, dx: fan.dx, dy: fan.dy })
  }
  return out
}

// ------------------------------------------------------ dropped image bytes
// Chromium-based apps (Slack, Chrome, Brave, Discord) drag a picture out of a
// page as its bytes, offered on Wayland as
//   application/octet-stream;name="photo.webp"
// next to its web address. Others offer image/png and the like. Both are
// saved as a real file, rather than keeping only the address.

var MAX_DROP_BYTES = 64 * 1024 * 1024

var IMAGE_MIME_EXT = {
  "image/png": "png", "image/jpeg": "jpg", "image/jpg": "jpg", "image/webp": "webp",
  "image/gif": "gif", "image/avif": "avif", "image/bmp": "bmp", "image/tiff": "tiff"
}

// The drop format carrying file bytes, best first: Chromium's named file
// contents, then a real image type. "" when there is none.
function bytesFormat(formats) {
  var list = formats || []
  var i
  for (i = 0; i < list.length; i++)
    if (/^application\/octet-stream\s*;\s*name=/i.test(String(list[i]))) return String(list[i])
  var order = Object.keys(IMAGE_MIME_EXT)
  for (var j = 0; j < order.length; j++)
    for (i = 0; i < list.length; i++)
      if (String(list[i]).toLowerCase().split(";")[0].trim() === order[j]) return String(list[i])
  return ""
}

// The name="..." of a Chromium file-contents format, unescaped; "" if none.
function nameFromFormat(format) {
  var m = /;\s*name="((?:[^"\\]|\\.)*)"/i.exec(String(format || ""))
  return m ? m[1].replace(/\\(.)/g, "$1") : ""
}

// What the bytes are, from their first few: "png", "jpg", ... or "".
function sniffImage(bytes) {
  var b = bytes
  if (!b || b.length < 12) return ""
  function at(i, s) {
    for (var k = 0; k < s.length; k++) if (b[i + k] !== s.charCodeAt(k)) return false
    return true
  }
  if (b[0] === 0x89 && at(1, "PNG")) return "png"
  if (b[0] === 0xFF && b[1] === 0xD8 && b[2] === 0xFF) return "jpg"
  if (at(0, "GIF8")) return "gif"
  if (at(0, "RIFF") && at(8, "WEBP")) return "webp"
  if (at(4, "ftypavif") || at(4, "ftypavis")) return "avif"
  if (at(0, "BM")) return "bmp"
  if (at(0, "II*\u0000") || at(0, "MM\u0000*")) return "tiff"
  return ""
}

// A file name for dropped bytes, safe to create inside the clips folder:
// the offered name's base (no directories, no odd characters), a time stamp
// so nothing is overwritten, and the extension the bytes really have.
function droppedFileName(offeredName, format, bytes, date) {
  var name = baseName(String(offeredName || "").replace(/\\/g, "/"))
  name = name.replace(/[\u0000-\u001f\u007f]/g, "").replace(/[^\w.\-() ]/g, "_").replace(/^[.\s]+/, "")
  var dot = name.lastIndexOf(".")
  var base = (dot > 0 ? name.slice(0, dot) : name).trim().slice(0, 80)
  var offeredExt = dot > 0 ? name.slice(dot + 1).toLowerCase() : ""
  var sniffed = sniffImage(bytes)
  var mime = String(format || "").toLowerCase().split(";")[0].trim()
  var ext = sniffed || IMAGE_MIME_EXT[mime] || (/^[a-z0-9]{1,5}$/.test(offeredExt) ? offeredExt : "bin")
  // Chromium names pictures by content hash; those say nothing, so drop them.
  if (!base || /^[0-9a-f]{24,}$/i.test(base)) base = sniffed ? "image" : "file"
  var stamp = clipName(date, "clip").replace(/^clip-/, "").replace(/\.txt$/, "")
  return base + "-" + stamp + "." + ext
}

// A drag Qt reported as ignored: did it land in an app? `where` is the
// pointer from bin/pointer-target (global pixels, overWindow); `screen` is
// the shelf's screen (its global x/y) and `card` the shelf's rectangle on it.
// Over a window and off the card counts; anything else was a cancelled drag.
function droppedElsewhere(where, screen, card) {
  if (!where || where.overWindow !== true) return false
  var x = Number(where.x)
  var y = Number(where.y)
  if (!isFinite(x) || !isFinite(y)) return false
  if (!screen || !card) return true
  var left = Number(screen.x) + Number(card.x)
  var top = Number(screen.y) + Number(card.y)
  var onCard = x >= left - 4 && x < left + Number(card.width) + 4
    && y >= top - 4 && y < top + Number(card.height) + 4
  return !onCard
}

// ---------------------------------------------------------------- selection
// Finder's rules. `selected` is a set (path -> true), `anchor` the path the
// next Shift-click extends from.
//   click        just this one; it becomes the anchor
//   Ctrl-click   add it or take it out; it becomes the anchor
//   Shift-click  everything from the anchor to here (anchor stays)
//   Ctrl+Shift   that range added to what was already selected
function selectClick(paths, selected, anchor, index, ctrl, shift) {
  var path = paths[index]
  if (path === undefined) return { selected: selected || {}, anchor: anchor || "" }
  var next = {}
  var key
  var anchorIndex = anchor ? paths.indexOf(anchor) : -1
  if (shift && anchorIndex >= 0) {
    if (ctrl) for (key in selected) if (selected[key]) next[key] = true
    var lo = Math.min(anchorIndex, index)
    var hi = Math.max(anchorIndex, index)
    for (var i = lo; i <= hi; i++) next[paths[i]] = true
    return { selected: next, anchor: anchor }
  }
  if (ctrl) {
    for (key in selected) if (selected[key]) next[key] = true
    if (next[path]) delete next[path]
    else next[path] = true
    return { selected: next, anchor: path }
  }
  next[path] = true
  return { selected: next, anchor: path }
}

function selectAll(paths) {
  var next = {}
  for (var i = 0; i < paths.length; i++) next[paths[i]] = true
  return next
}

// The selected paths in shelf order; paths no longer on the shelf drop out.
function selectedIn(paths, selected) {
  return paths.filter(function(path) { return !!(selected && selected[path]) })
}

// Drag the whole selection when the grabbed tile is part of it, otherwise
// just the grabbed tile, as Finder does.
function dragSet(paths, selected, path) {
  if (selected && selected[path]) return selectedIn(paths, selected)
  return [path]
}

function pad(n) {
  return n < 10 ? "0" + n : String(n)
}

// clip-20261125-143005-123.txt
function clipName(date, kind) {
  var d = date || new Date()
  return (kind === "link" ? "link-" : "clip-")
    + d.getFullYear() + pad(d.getMonth() + 1) + pad(d.getDate())
    + "-" + pad(d.getHours()) + pad(d.getMinutes()) + pad(d.getSeconds())
    + "-" + ("00" + d.getMilliseconds()).slice(-3) + ".txt"
}

function clampText(text) {
  var s = String(text || "")
  return s.length > MAX_CLIP_BYTES ? s.slice(0, MAX_CLIP_BYTES) : s
}

function isInside(path, dir) {
  var d = String(dir || "").replace(/\/+$/, "")
  return !!d && isSafePath(path) && path.indexOf(d + "/") === 0 && path.indexOf("/../") === -1
}

// Screen whose global rectangle holds the point, or the first one.
function screenIndexAt(screens, x, y) {
  for (var i = 0; i < screens.length; i++) {
    var s = screens[i]
    if (x >= s.x && x < s.x + s.width && y >= s.y && y < s.y + s.height) return i
  }
  return screens.length > 0 ? 0 : -1
}

// Top-left of the shelf window, in screen-local pixels.
//   align "free": where it was dragged to (ax, ay is the top-left), kept on screen
//   align "cursor": beside the pointer, flipping left near the right edge
//   align "below"/"above": centered under/over a bar icon
function placement(align, ax, ay, w, h, sw, sh, margin, gap) {
  var x, y
  if (align === "free") { x = ax; y = ay }
  else if (align === "below") { x = ax - w / 2; y = ay }
  else if (align === "above") { x = ax - w / 2; y = ay - h }
  else if (align === "right") { x = ax; y = ay - h / 2 }
  else if (align === "left") { x = ax - w; y = ay - h / 2 }
  else {
    x = ax + gap + w <= sw - margin ? ax + gap : ax - gap - w
    y = ay - Math.min(h / 2, gap * 3)
  }
  x = Math.max(margin, Math.min(x, sw - w - margin))
  y = Math.max(margin, Math.min(y, sh - h - margin))
  return { x: Math.round(x), y: Math.round(y) }
}

// ------------------------------------------------------------------ preview
// Space shows a file the way Finder's Quick Look does. `peek` is what
// bin/dropshelf-peek said about it (undefined while that is still running).

// Formats Qt's image plugins read on a stock install.
var PREVIEW_IMAGE = ["png", "jpg", "jpeg", "gif", "webp", "bmp", "svg", "svgz", "tif", "tiff", "ico", "avif"]

// "loading" | "missing" | "folder" | "image" | "pdf" | "video" | "audio" | "text" | "other"
// A picture is shown straight away, before peek has answered.
function previewKind(path, peek) {
  var ext = extension(path)
  if (!peek) return PREVIEW_IMAGE.indexOf(ext) !== -1 ? "image" : "loading"
  if (peek.exists === false || peek.error) return "missing"
  if (peek.dir) return "folder"
  var mime = String(peek.mime || "").toLowerCase()
  if (PREVIEW_IMAGE.indexOf(ext) !== -1 || /^image\/(png|jpeg|gif|webp|bmp|svg\+xml|tiff|x-icon|vnd\.microsoft\.icon|avif)$/.test(mime))
    return "image"
  if (ext === "pdf" || mime === "application/pdf") return "pdf"
  if (mime.indexOf("video/") === 0 || (VIDEO.indexOf(ext) !== -1 && mime.indexOf("audio/") !== 0)) return "video"
  if (mime.indexOf("audio/") === 0 || AUDIO.indexOf(ext) !== -1) return "audio"
  if (typeof peek.text === "string") return "text"
  return "other"
}

// 1536 -> { value: 1.5, unit: "KB" }. Decimal places only below 10.
// What the files on the shelf (or a selection) add up to, from the stat
// meta: { bytes, known }. Folders and missing files don't count (a folder's
// own size says nothing about what is in it); `known` is false when no file
// has been measured yet.
function totalSize(paths, meta) {
  var bytes = 0
  var known = false
  for (var i = 0; i < paths.length; i++) {
    var m = meta ? meta[paths[i]] : null
    if (!m || m.exists === false || m.dir === true) continue
    var size = Number(m.size)
    if (!isFinite(size) || size < 0) continue
    bytes += size
    known = true
  }
  return { bytes: bytes, known: known }
}

var SIZE_UNITS = ["B", "KB", "MB", "GB", "TB"]
function sizeParts(bytes) {
  var n = Math.max(0, Number(bytes) || 0)
  var i = 0
  while (n >= 1024 && i < SIZE_UNITS.length - 1) {
    n /= 1024
    i++
  }
  var decimals = i === 0 || n >= 10 ? 0 : 1
  var f = Math.pow(10, decimals)
  var value = Math.round(n * f) / f
  // 1023.6 KB rounds up to the next unit rather than reading "1024 KB".
  if (value >= 1024 && i < SIZE_UNITS.length - 1) {
    value = 1
    i++
    decimals = 1
  }
  return { value: value, unit: SIZE_UNITS[i], decimals: decimals }
}

// What Space previews, and from where. Like Quick Look:
//   several selected  -> just those, from the first
//   one selected      -> everything, from that one (arrows walk the shelf)
//   none selected     -> everything, from the newest (the top of the stack)
// `follow` says whether stepping should move the selection along too.
function previewList(paths, selected, anchor) {
  var chosen = selectedIn(paths, selected)
  if (chosen.length > 1) return { paths: chosen, index: Math.max(0, chosen.indexOf(anchor)), follow: false }
  if (chosen.length === 1) return { paths: paths.slice(), index: paths.indexOf(chosen[0]), follow: true }
  return { paths: paths.slice(), index: paths.length - 1, follow: true }
}

// The preview's list after the shelf changed: what left the shelf drops out,
// and the index stays on the same file, or the one that took its place.
function prunePreview(list, index, paths) {
  var on = {}
  for (var i = 0; i < paths.length; i++) on[paths[i]] = true
  var current = list[index]
  var kept = list.filter(function(p) { return !!on[p] })
  if (kept.length === 0) return { paths: [], index: -1 }
  var at = kept.indexOf(current)
  if (at < 0) {
    // The file being shown went: show the next one that is left.
    var before = 0
    for (var j = 0; j < index && j < list.length; j++) if (on[list[j]]) before++
    at = Math.min(before, kept.length - 1)
  }
  return { paths: kept, index: at }
}

// Arrow keys in the grid: left/right one tile, up/down one row, clamped.
function stepIndex(index, count, columns, key) {
  if (count <= 0) return -1
  if (index < 0) return key === "left" || key === "up" ? count - 1 : 0
  var step = key === "left" ? -1 : key === "right" ? 1 : key === "up" ? -columns : key === "down" ? columns : 0
  var next = index + step
  if (next < 0 || next >= count) return (key === "up" || key === "down") ? index : Math.max(0, Math.min(count - 1, next))
  return next
}

// A PDF's body in the preview: the first page whole, as large as the box
// allows, plus the thumbnail strip beside it. `aspect` is the page's width
// over its height.
function pdfBody(aspect, sidebar, boxWidth, boxHeight) {
  var a = Number(aspect)
  if (!(a > 0)) return { width: Math.round(boxWidth), height: Math.round(boxHeight) }
  var pageWidth = Math.max(1, Math.min(boxWidth - sidebar, boxHeight * a))
  return { width: Math.round(pageWidth + sidebar), height: Math.round(pageWidth / a) }
}
