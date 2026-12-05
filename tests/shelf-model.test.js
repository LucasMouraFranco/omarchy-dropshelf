// node tests/shelf-model.test.js
const assert = require("assert")
const fs = require("fs")
const path = require("path")

const source = fs.readFileSync(path.join(__dirname, "..", "ShelfModel.js"), "utf8")
  .replace(/^\.pragma library\s*$/m, "")
const M = new Function(source + "\nreturn { isSafePath, sanitizeItems, parseStore, serialize, withAdded, without, pathFromUrl, uriFromPath, uriList, splitUrls, baseName, extension, isImage, glyphFor, clipName, clampText, isInside, screenIndexAt, placement, stackCards, selectClick, selectAll, selectedIn, dragSet, droppedElsewhere, bytesFormat, nameFromFormat, sniffImage, droppedFileName, previewKind, sizeParts, previewList, prunePreview, stepIndex, pdfBody, totalSize, MAX_ITEMS }")()

let passed = 0
function test(name, fn) {
  fn()
  passed++
}

test("paths must be absolute and single-line", () => {
  assert.ok(M.isSafePath("/home/u/a b.txt"))
  assert.ok(!M.isSafePath("relative/x"))
  assert.ok(!M.isSafePath("/"))
  assert.ok(!M.isSafePath("/a\nb"))
  assert.ok(!M.isSafePath("/a\u0000b"))
  assert.ok(!M.isSafePath(42))
  assert.ok(!M.isSafePath("/" + "x".repeat(5000)))
})

test("stored data is sanitized and deduplicated", () => {
  const items = M.parseStore(JSON.stringify({ items: [
    { path: "/a", added: 5 }, { path: "/a" }, "/b", { path: "nope" }, null, { path: "/c", added: "x" }
  ] }))
  assert.deepStrictEqual(items, [{ path: "/a", added: 5 }, { path: "/b", added: 0 }, { path: "/c", added: 0 }])
  assert.deepStrictEqual(M.parseStore("not json"), [])
  assert.deepStrictEqual(M.parseStore(""), [])
  const many = { items: Array.from({ length: 500 }, (_, i) => ({ path: "/f" + i })) }
  assert.strictEqual(M.sanitizeItems(many).length, M.MAX_ITEMS)
})

test("serialize round-trips", () => {
  const items = [{ path: "/a b", added: 1 }]
  assert.deepStrictEqual(M.parseStore(M.serialize(items)), items)
})

test("adding skips duplicates and keeps order", () => {
  const a = M.withAdded([{ path: "/x", added: 1 }], ["/y", "/x", "bad", "/z"], 9)
  assert.deepStrictEqual(a.map(i => i.path), ["/x", "/y", "/z"])
  assert.deepStrictEqual(M.without(a, ["/y"]).map(i => i.path), ["/x", "/z"])
})

test("file URLs become paths; others do not", () => {
  assert.strictEqual(M.pathFromUrl("file:///home/u/a%20b.txt"), "/home/u/a b.txt")
  assert.strictEqual(M.pathFromUrl("file://localhost/tmp/x"), "/tmp/x")
  assert.strictEqual(M.pathFromUrl("file:///tmp/dir/"), "/tmp/dir")
  assert.strictEqual(M.pathFromUrl("file:///tmp/%0Aevil"), "")
  assert.strictEqual(M.pathFromUrl("file:///bad%zz"), "")
  assert.strictEqual(M.pathFromUrl("https://example.com/a"), "")
  assert.strictEqual(M.pathFromUrl("file://otherhost/a"), "")
})

test("uri lists are encoded with CRLF", () => {
  assert.strictEqual(M.uriFromPath("/a b/#c.txt"), "file:///a%20b/%23c.txt")
  assert.strictEqual(M.uriList(["/a", "/b c"]), "file:///a\r\nfile:///b%20c\r\n")
  assert.strictEqual(M.pathFromUrl(M.uriFromPath("/tmp/ü ñ?.txt")), "/tmp/ü ñ?.txt")
})

test("drops split into files and web links", () => {
  const s = M.splitUrls(["file:///a", "https://x.y/z", "javascript:alert(1)", "ftp://q"])
  assert.deepStrictEqual(s, { files: ["/a"], others: ["https://x.y/z"] })
  assert.deepStrictEqual(M.splitUrls(null), { files: [], others: [] })
})

test("names, extensions, glyphs", () => {
  assert.strictEqual(M.baseName("/a/b/c.tar.gz"), "c.tar.gz")
  assert.strictEqual(M.baseName("/a/dir/"), "dir")
  assert.strictEqual(M.extension("/a/.bashrc"), "")
  assert.strictEqual(M.extension("/a/X.PNG"), "png")
  assert.ok(M.isImage("/p.jpeg"))
  assert.ok(!M.isImage("/p.pdf"))
  assert.strictEqual(M.glyphFor("/d", true), "")
  assert.strictEqual(M.glyphFor("/d.pdf", false), "")
  assert.strictEqual(M.glyphFor("/d.unknown", false), "")
})

test("markup-shaped names stay plain strings", () => {
  const evil = '/tmp/<img src="tracker.invalid">.png'
  assert.ok(M.isSafePath(evil))
  assert.strictEqual(M.baseName(evil), '<img src="tracker.invalid">.png')
  // Every Text in the plugin that can show a name, path or count is PlainText.
  const qml = ["ShelfWindow.qml", "Panel.qml", "Service.qml"].map(f =>
    fs.readFileSync(path.join(__dirname, "..", f), "utf8")).join("\n")
  const texts = qml.match(/\bText \{[^}]*/g) || []
  assert.ok(texts.length > 5)
  for (const block of texts) assert.ok(/textFormat: Text\.PlainText/.test(block), block)
  // Display goes through Text.PlainText in ShelfWindow.qml; the model never
  // turns names into markup.
  assert.ok(!/&lt;|<b>/.test(M.baseName("/x/<b>bold</b>")))
})

test("clip names and limits", () => {
  const d = new Date(2026, 10, 25, 14, 3, 5, 7)
  assert.strictEqual(M.clipName(d, "clip"), "clip-20261125-140305-007.txt")
  assert.strictEqual(M.clipName(d, "link"), "link-20261125-140305-007.txt")
  assert.strictEqual(M.clampText("x".repeat(2 * 1024 * 1024)).length, 1024 * 1024)
})

test("only files inside the clips dir count as ours", () => {
  assert.ok(M.isInside("/s/clips/a.txt", "/s/clips"))
  assert.ok(M.isInside("/s/clips/a.txt", "/s/clips/"))
  assert.ok(!M.isInside("/s/clipsX/a.txt", "/s/clips"))
  assert.ok(!M.isInside("/s/clips/../etc/passwd", "/s/clips"))
  assert.ok(!M.isInside("/home/u/a.txt", "/s/clips"))
  assert.ok(!M.isInside("/s/clips/a.txt", ""))
})

test("screens and placement", () => {
  const screens = [{ x: 0, y: 0, width: 1920, height: 1080 }, { x: 1920, y: 0, width: 2560, height: 1440 }]
  assert.strictEqual(M.screenIndexAt(screens, 2000, 10), 1)
  assert.strictEqual(M.screenIndexAt(screens, 5, 5), 0)
  assert.strictEqual(M.screenIndexAt(screens, -50, 5), 0)
  assert.strictEqual(M.screenIndexAt([], 0, 0), -1)
  // Right of the cursor when there is room...
  assert.deepStrictEqual(M.placement("cursor", 100, 500, 300, 200, 1920, 1080, 10, 20), { x: 120, y: 440 })
  // ...flipped to the left near the right edge.
  assert.deepStrictEqual(M.placement("cursor", 1900, 500, 300, 200, 1920, 1080, 10, 20), { x: 1580, y: 440 })
  // Under a bar icon, clamped to the screen.
  assert.deepStrictEqual(M.placement("below", 1910, 40, 300, 200, 1920, 1080, 10, 20), { x: 1610, y: 40 })
  assert.deepStrictEqual(M.placement("above", 960, 1040, 300, 200, 1920, 1080, 10, 20), { x: 810, y: 840 })
})

test("a moved shelf stays where it was put, on screen", () => {
  assert.deepStrictEqual(M.placement("free", 400, 300, 200, 150, 1920, 1080, 10, 20), { x: 400, y: 300 })
  assert.deepStrictEqual(M.placement("free", -80, 2000, 200, 150, 1920, 1080, 10, 20), { x: 10, y: 920 })
})

test("the stack shows the latest drops on top, fanned", () => {
  const items = ["/a", "/b", "/c", "/d"].map(path => ({ path }))
  const cards = M.stackCards(items)
  assert.deepStrictEqual(cards.map(c => c.path), ["/d", "/c", "/b"])
  assert.deepStrictEqual(cards.map(c => c.depth), [0, 1, 2])
  assert.strictEqual(cards[0].rotation, 0)
  assert.ok(cards[1].rotation < 0 && cards[2].rotation > 0)
  // A single file sits square.
  assert.deepStrictEqual(M.stackCards([{ path: "/x" }]).map(c => [c.path, c.rotation]), [["/x", 0]])
  assert.deepStrictEqual(M.stackCards([]), [])
})

test("selection follows Finder", () => {
  const P = ["/a", "/b", "/c", "/d", "/e"]
  const keys = s => Object.keys(s).sort()
  let r = M.selectClick(P, {}, "", 1, false, false)
  assert.deepStrictEqual([keys(r.selected), r.anchor], [["/b"], "/b"])
  // Ctrl adds, and Ctrl again takes out.
  r = M.selectClick(P, r.selected, r.anchor, 3, true, false)
  assert.deepStrictEqual([keys(r.selected), r.anchor], [["/b", "/d"], "/d"])
  r = M.selectClick(P, r.selected, r.anchor, 1, true, false)
  assert.deepStrictEqual(keys(r.selected), ["/d"])
  // Shift selects the range from the anchor, either direction, replacing.
  r = M.selectClick(P, { "/a": true, "/d": true }, "/d", 1, false, true)
  assert.deepStrictEqual([keys(r.selected), r.anchor], [["/b", "/c", "/d"], "/d"])
  r = M.selectClick(P, r.selected, r.anchor, 4, false, true)
  assert.deepStrictEqual(keys(r.selected), ["/d", "/e"])
  // Ctrl+Shift adds the range to what was there.
  r = M.selectClick(P, { "/a": true }, "/c", 4, true, true)
  assert.deepStrictEqual(keys(r.selected), ["/a", "/c", "/d", "/e"])
  // Shift with no anchor (or one that left the shelf) is a plain click.
  r = M.selectClick(P, {}, "/gone", 2, false, true)
  assert.deepStrictEqual([keys(r.selected), r.anchor], [["/c"], "/c"])
  // Out of range changes nothing.
  r = M.selectClick(P, { "/a": true }, "/a", 9, false, false)
  assert.deepStrictEqual(keys(r.selected), ["/a"])
  // Plain click does not mutate the set it was given.
  const before = { "/a": true }
  M.selectClick(P, before, "/a", 2, true, false)
  assert.deepStrictEqual(before, { "/a": true })
})

test("select all, order, and what a drag carries", () => {
  const P = ["/a", "/b", "/c"]
  assert.deepStrictEqual(Object.keys(M.selectAll(P)), P)
  assert.deepStrictEqual(M.selectedIn(P, { "/c": true, "/a": true, "/gone": true }), ["/a", "/c"])
  assert.deepStrictEqual(M.dragSet(P, { "/a": true, "/c": true }, "/c"), ["/a", "/c"])
  assert.deepStrictEqual(M.dragSet(P, { "/a": true, "/c": true }, "/b"), ["/b"])
  assert.deepStrictEqual(M.dragSet(P, {}, "/b"), ["/b"])
})

test("an ignored drop counts when it landed on an app, off the shelf", () => {
  const screen = { x: 2400, y: 0 }
  const card = { x: 100, y: 100, width: 200, height: 150 }
  // Over a window on the shelf's screen, away from the card: delivered.
  assert.ok(M.droppedElsewhere({ x: 3000, y: 600, overWindow: true }, screen, card))
  // Let go back on the card (global = screen + card): cancelled.
  assert.ok(!M.droppedElsewhere({ x: 2550, y: 180, overWindow: true }, screen, card))
  // Just outside the card's edge still counts as on it.
  assert.ok(!M.droppedElsewhere({ x: 2502, y: 180, overWindow: true }, screen, card))
  // Over no window (bar, empty desktop): cancelled.
  assert.ok(!M.droppedElsewhere({ x: 3000, y: 600, overWindow: false }, screen, card))
  // Helper failed or sent junk: leave everything.
  assert.ok(!M.droppedElsewhere({}, screen, card))
  assert.ok(!M.droppedElsewhere(null, screen, card))
  assert.ok(!M.droppedElsewhere({ x: "a", y: 1, overWindow: true }, screen, card))
})

test("dropped image bytes: which format, what name", () => {
  // Chromium (Slack) on Wayland: named file contents beside the address.
  const chromium = ["text/x-moz-url", "text/html", "text/plain;charset=utf-8", "text/plain",
    'application/octet-stream;name="f18d83e4b0fb731a91840bbd9e1ac51d.webp"']
  assert.strictEqual(M.bytesFormat(chromium), chromium[4])
  assert.strictEqual(M.nameFromFormat(chromium[4]), "f18d83e4b0fb731a91840bbd9e1ac51d.webp")
  assert.strictEqual(M.nameFromFormat('application/octet-stream;name="a \\"b\\".png"'), 'a "b".png')
  assert.strictEqual(M.bytesFormat(["text/plain", "image/jpeg", "image/png"]), "image/png")
  assert.strictEqual(M.bytesFormat(["text/uri-list", "text/plain"]), "")
  assert.strictEqual(M.bytesFormat(null), "")
})

test("sniffing image bytes", () => {
  const bytes = s => Uint8Array.from(Array.from(s).map(c => c.charCodeAt(0)))
  assert.strictEqual(M.sniffImage(bytes("\x89PNG\r\n\x1a\n0000")), "png")
  assert.strictEqual(M.sniffImage(Uint8Array.from([0xFF, 0xD8, 0xFF, 0xE0, 0, 0, 0, 0, 0, 0, 0, 0])), "jpg")
  assert.strictEqual(M.sniffImage(bytes("RIFF\0\0\0\0WEBPVP8 ")), "webp")
  assert.strictEqual(M.sniffImage(bytes("GIF89a000000")), "gif")
  assert.strictEqual(M.sniffImage(bytes("\0\0\0\x1cftypavif0000")), "avif")
  assert.strictEqual(M.sniffImage(bytes("<html>hello</html>")), "")
  assert.strictEqual(M.sniffImage(bytes("short")), "")
})

test("names for dropped bytes are safe and honest", () => {
  const d = new Date(2026, 10, 25, 14, 3, 5, 7)
  const png = Uint8Array.from([0x89, 0x50, 0x4E, 0x47, 13, 10, 26, 10, 0, 0, 0, 0])
  // Real names are kept; the extension follows the bytes, not the name.
  assert.strictEqual(M.droppedFileName("Screenshot 2026.jpg", "", png, d), "Screenshot 2026-20261125-140305-007.png")
  // Content-hash names are not worth keeping.
  assert.strictEqual(M.droppedFileName("f18d83e4b0fb731a91840bbd9e1ac51d.webp", "", png, d), "image-20261125-140305-007.png")
  // No directories, no hidden files, no odd characters.
  assert.strictEqual(M.droppedFileName("../../.bashrc", "", png, d), "bashrc-20261125-140305-007.png")
  assert.strictEqual(M.droppedFileName("..\\..\\evil;rm -rf$.png", "", png, d), "evil_rm -rf_-20261125-140305-007.png")
  assert.strictEqual(M.droppedFileName("a\nb.png", "", png, d), "ab-20261125-140305-007.png")
  // Without a name, from the image type; unknown bytes keep a plain extension.
  assert.strictEqual(M.droppedFileName("", "image/webp", new Uint8Array(4), d), "file-20261125-140305-007.webp")
  assert.strictEqual(M.droppedFileName("notes.md", "", new Uint8Array(20), d), "notes-20261125-140305-007.md")
  assert.strictEqual(M.droppedFileName("x.<script>", "", new Uint8Array(20), d), "x-20261125-140305-007.bin")
  for (const n of ["../../.bashrc", "a/b/c.png", "\u0000.png"]) {
    const out = M.droppedFileName(n, "", png, d)
    assert.ok(!out.includes("/") && !out.startsWith("."), out)
  }
})

test("preview kind comes from the extension and what peek found", () => {
  assert.strictEqual(M.previewKind("/a.txt", undefined), "loading")
  assert.strictEqual(M.previewKind("/a.png", undefined), "image")
  assert.strictEqual(M.previewKind("/a.png", { exists: false }), "missing")
  assert.strictEqual(M.previewKind("/a", { exists: true, dir: true }), "folder")
  assert.strictEqual(M.previewKind("/a.PNG", { exists: true, mime: "image/png" }), "image")
  assert.strictEqual(M.previewKind("/shot", { exists: true, mime: "image/jpeg" }), "image")
  // A format Qt cannot draw is not an image preview.
  assert.strictEqual(M.previewKind("/a.heic", { exists: true, mime: "image/heic" }), "other")
  assert.strictEqual(M.previewKind("/doc", { exists: true, mime: "application/pdf" }), "pdf")
  assert.strictEqual(M.previewKind("/clip.mp4", { exists: true, mime: "video/mp4" }), "video")
  assert.strictEqual(M.previewKind("/song.mp3", { exists: true, mime: "audio/mpeg" }), "audio")
  // An .mp4 holding only sound is audio.
  assert.strictEqual(M.previewKind("/voice.mp4", { exists: true, mime: "audio/mp4" }), "audio")
  assert.strictEqual(M.previewKind("/notes", { exists: true, mime: "text/plain", text: "hi" }), "text")
  assert.strictEqual(M.previewKind("/empty.txt", { exists: true, mime: "inode/x-empty", text: "" }), "text")
  assert.strictEqual(M.previewKind("/a.docx", { exists: true, mime: "application/zip" }), "other")
})

test("sizes read like a file manager's", () => {
  assert.deepStrictEqual(M.sizeParts(0), { value: 0, unit: "B", decimals: 0 })
  assert.deepStrictEqual(M.sizeParts(1023), { value: 1023, unit: "B", decimals: 0 })
  assert.deepStrictEqual(M.sizeParts(1536), { value: 1.5, unit: "KB", decimals: 1 })
  assert.deepStrictEqual(M.sizeParts(15 * 1024 * 1024), { value: 15, unit: "MB", decimals: 0 })
  assert.deepStrictEqual(M.sizeParts(1024 * 1024 - 1), { value: 1, unit: "MB", decimals: 1 })
  assert.deepStrictEqual(M.sizeParts("junk"), { value: 0, unit: "B", decimals: 0 })
})

test("space previews the selection, or the whole shelf", () => {
  const paths = ["/a", "/b", "/c", "/d"]
  assert.deepStrictEqual(M.previewList(paths, {}, ""), { paths, index: 3, follow: true })
  assert.deepStrictEqual(M.previewList(paths, { "/b": true }, "/b"), { paths, index: 1, follow: true })
  assert.deepStrictEqual(M.previewList(paths, { "/d": true, "/b": true }, "/d"),
    { paths: ["/b", "/d"], index: 1, follow: false })
  assert.deepStrictEqual(M.previewList(paths, { "/d": true, "/b": true }, "/zz"),
    { paths: ["/b", "/d"], index: 0, follow: false })
})

test("the preview keeps its place as files leave the shelf", () => {
  const list = ["/a", "/b", "/c"]
  assert.deepStrictEqual(M.prunePreview(list, 2, ["/a", "/c"]), { paths: ["/a", "/c"], index: 1 })
  assert.deepStrictEqual(M.prunePreview(list, 1, ["/a", "/c"]), { paths: ["/a", "/c"], index: 1 })
  assert.deepStrictEqual(M.prunePreview(list, 2, ["/a", "/b"]), { paths: ["/a", "/b"], index: 1 })
  assert.deepStrictEqual(M.prunePreview(list, 0, []), { paths: [], index: -1 })
})

test("arrow keys walk the grid", () => {
  assert.strictEqual(M.stepIndex(-1, 6, 4, "right"), 0)
  assert.strictEqual(M.stepIndex(-1, 6, 4, "left"), 5)
  assert.strictEqual(M.stepIndex(0, 6, 4, "left"), 0)
  assert.strictEqual(M.stepIndex(5, 6, 4, "right"), 5)
  assert.strictEqual(M.stepIndex(1, 6, 4, "down"), 5)
  assert.strictEqual(M.stepIndex(2, 6, 4, "down"), 2)
  assert.strictEqual(M.stepIndex(5, 6, 4, "up"), 1)
  assert.strictEqual(M.stepIndex(0, 0, 4, "up"), -1)
})

test("a PDF page is shown whole, beside its thumbnails", () => {
  // A4 portrait in a wide box: the height decides.
  assert.deepStrictEqual(M.pdfBody(595 / 842, 90, 900, 700), { width: Math.round(700 * 595 / 842 + 90), height: 700 })
  // Landscape in a narrow box: the width decides.
  assert.deepStrictEqual(M.pdfBody(842 / 595, 0, 600, 700), { width: 600, height: Math.round(600 * 595 / 842) })
  // Not known yet: the whole box.
  assert.deepStrictEqual(M.pdfBody(0, 90, 900, 700), { width: 900, height: 700 })
})

test("sizes add up files only, never folders or missing ones", () => {
  const meta = {
    "/a.png": { exists: true, dir: false, size: 1000 },
    "/b.jpg": { exists: true, dir: false, size: 24 },
    "/dir": { exists: true, dir: true, size: 4096 },
    "/gone": { exists: false, dir: false, size: 0 }
  }
  assert.deepStrictEqual(M.totalSize(["/a.png", "/b.jpg", "/dir", "/gone"], meta), { bytes: 1024, known: true })
  assert.deepStrictEqual(M.totalSize(["/dir"], meta), { bytes: 0, known: false })
  assert.deepStrictEqual(M.totalSize(["/new"], {}), { bytes: 0, known: false })
})

console.log("shelf-model: " + passed + " passed")
