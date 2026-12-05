// node tests/convert.test.js
const assert = require("assert")
const fs = require("fs")
const path = require("path")

function load(file, names) {
  const source = fs.readFileSync(path.join(__dirname, "..", file), "utf8").replace(/^\.pragma library\s*$/m, "")
  return new Function(source + "\nreturn { " + names.join(", ") + " }")()
}

const C = load("Convert.js", ["parseCatalog", "conversionsFor", "pageCount", "stepPage", "pageOf", "convertArgs",
  "parseEvent", "overallProgress", "parseResult", "parseTools", "missingTools", "formatForPath", "fileCount", "PER_PAGE"])
const I = load("EngineInstall.js", ["parseLock", "archOf", "paths", "steps", "verify", "checkListing"])

let passed = 0
function test(name, fn) {
  fn()
  passed++
}

// A small catalogue in the converter's format (schema 2).
const catalogText = JSON.stringify({
  schema: 2,
  formats: [
    { id: "png", name: "PNG", category: "image", extensions: ["png"] },
    { id: "jpg", name: "JPG", category: "image", extensions: ["jpg", "jpeg"] },
    { id: "pdf", name: "PDF", category: "pdf", extensions: ["pdf"] },
    { id: "mp4", name: "MP4", category: "video", extensions: ["mp4"] },
    { id: "tar.gz", name: "TAR.GZ", category: "archive", extensions: ["tar.gz", "tgz"] }
  ],
  presets: [
    { id: "to-jpg", name: "JPG", target: "jpg", uses: { "": ["png"] } },
    { id: "to-png", name: "PNG", target: "png", uses: { "": ["jpg", "pdf"] } },
    { id: "to-pdf", name: "PDF", target: "pdf", uses: { "": ["png", "jpg"] } },
    { id: "rotate-left", name: "Rotate left", target: "", uses: { "": ["png", "jpg"] } },
    { id: "searchable-pdf", name: "Searchable PDF", target: "pdf", uses: { "tesseract": ["png", "pdf"] } },
    { id: "to-gif", name: "GIF", target: "gif", uses: { "ffmpeg": ["mp4"] } },
    { id: "zip-all", name: "One ZIP", target: "zip", any: true }
  ],
  wheels: [
    { id: "images", name: "Images", extensions: ["png", "jpg", "jpeg"], front: ["to-pdf"], back: [] },
    { id: "mixed", name: "Mixed", extensions: [], mixed: true, front: ["zip-all"], back: [] }
  ]
})
const catalog = C.parseCatalog(catalogText)

test("a catalogue that isn't schema 2 is refused", () => {
  assert.strictEqual(C.parseCatalog("nope").ok, false)
  assert.strictEqual(C.parseCatalog(JSON.stringify({ schema: 1, formats: [], presets: [], wheels: [] })).ok, false)
  assert.strictEqual(catalog.ok, true)
  assert.strictEqual(C.formatForPath("/a/b.TAR.GZ", catalog.extMap), "tar.gz")
})

test("conversions: the file type's picks first, tool-needing ones last", () => {
  const list = C.conversionsFor(catalog, ["/a/photo.png"], [])
  const ids = list.map(c => c.id)
  // PICKS.images starts to-jpg, ..., to-pdf, ..., rotate-left.
  assert.deepStrictEqual(ids, ["to-jpg", "to-pdf", "rotate-left", "zip-all", "searchable-pdf"])
  const last = list[list.length - 1]
  assert.strictEqual(last.state, "needs")
  assert.deepStrictEqual(last.missing, ["tesseract"])
})

test("an installed tool turns its conversions on", () => {
  const list = C.conversionsFor(catalog, ["/a/photo.png"], ["tesseract"])
  assert.ok(list.every(c => c.state === "ready"))
})

test("files the converter does not know get nothing", () => {
  assert.deepStrictEqual(C.conversionsFor(catalog, ["/a/notes.xyz"], []), [])
  assert.deepStrictEqual(C.conversionsFor(null, ["/a/photo.png"], []), [])
})

test("mixed files offer what applies to any of them", () => {
  const ids = C.conversionsFor(catalog, ["/a/photo.png", "/a/doc.pdf"], []).map(c => c.id)
  assert.ok(ids.includes("to-png"))   // from the PDF
  assert.ok(ids.includes("to-jpg"))   // from the PNG
  assert.ok(ids.includes("zip-all"))
})

test("paging: six per page, arrows stop at either end", () => {
  const list = Array.from({ length: 14 }, (_, i) => ({ id: "p" + i }))
  assert.strictEqual(C.PER_PAGE, 6)
  assert.strictEqual(C.pageCount(14), 3)
  assert.strictEqual(C.pageCount(0), 1)
  assert.deepStrictEqual(C.pageOf(list, 2).map(c => c.id), ["p12", "p13"])
  assert.strictEqual(C.stepPage(0, -1, 14), 0)
  assert.strictEqual(C.stepPage(2, 1, 14), 2)
  assert.strictEqual(C.stepPage(1, 1, 14), 2)
})

test("convert arguments skip unknown files and wildcard-looking paths", () => {
  const args = C.convertArgs(["/a/x.png", "/a/what?.png", "/a/*.jpg", "/a/notes.xyz", "/a/y.jpg"], "to-pdf", catalog.extMap)
  assert.deepStrictEqual(args, ["convert", "/a/x.png", "/a/y.jpg", "--preset", "to-pdf", "--json"])
  assert.strictEqual(C.fileCount(args), 2)
})

test("results can be kept off the originals' folder", () => {
  const args = C.convertArgs(["/home/u/Downloads/x.png"], "to-jpg", catalog.extMap, "/home/u/.local/state/shelf/clips")
  assert.deepStrictEqual(args.slice(-2), ["--output", "/home/u/.local/state/shelf/clips"])
  assert.strictEqual(C.fileCount(args), 1)
  assert.strictEqual(C.fileCount(C.convertArgs(["/a/notes.xyz"], "to-jpg", catalog.extMap, "/o")), 0)
})

test("progress lines are read, anything else ignored", () => {
  assert.deepStrictEqual(C.parseEvent('{"event":"progress","source":"/a","fraction":1.7}'), { kind: "progress", source: "/a", fraction: 1 })
  assert.deepStrictEqual(C.parseEvent('{"event":"file","source":"/a","state":"done"}'), { kind: "file", source: "/a" })
  assert.strictEqual(C.parseEvent("Unhandled exception"), null)
  assert.strictEqual(C.overallProgress({ "/a": 1, "/b": 0.5 }, 3), 0.5)
})

test("results: outputs of finished files, the first failure's words", () => {
  const r = C.parseResult(JSON.stringify({ files: [
    { source: "/a/x.png", state: "done", outputs: ["/a/x.jpg", "relative.jpg"] },
    { source: "/a/y.png", state: "skipped" },
    { source: "/a/z.mp4", state: "failed", error: "FFmpeg is not installed", needsEngines: ["ffmpeg"] }
  ] }))
  assert.strictEqual(r.ok, true)
  assert.strictEqual(r.done, 1)
  assert.strictEqual(r.failed, 1)
  assert.deepStrictEqual(r.outputs, ["/a/x.jpg"])
  // Only the files that converted can be swapped for their results.
  assert.deepStrictEqual(r.sources, ["/a/x.png"])
  assert.strictEqual(r.error, "FFmpeg is not installed")
  assert.deepStrictEqual(r.needs, ["ffmpeg"])
  assert.strictEqual(C.parseResult("").ok, false)
})

test("tools: installed ones, and which a conversion still needs", () => {
  const tools = C.parseTools(JSON.stringify({ engines: [{ id: "ffmpeg", status: "owncopy" }, { id: "pandoc", status: "notinstalled" }] }))
  assert.deepStrictEqual(tools, ["ffmpeg"])
  assert.strictEqual(C.parseTools("garbage"), null)
  assert.deepStrictEqual(C.missingTools("libreoffice|pandoc", ["pandoc"]), [])
  assert.deepStrictEqual(C.missingTools("ffmpeg+exiftool", ["ffmpeg"]), ["exiftool"])
})

// ------------------------------------------------------------ set-up

const lockText = fs.readFileSync(path.join(__dirname, "..", "engine.lock.json"), "utf8")

test("the shipped lock is valid for x86_64 and names OmaFilee's release", () => {
  const lock = I.parseLock(lockText, I.archOf("x86_64"))
  assert.strictEqual(lock.ok, true)
  assert.ok(lock.url.startsWith("https://github.com/daniel-marr/omarchy-plugin-omafilee/releases/download/"))
  assert.strictEqual(I.parseLock(lockText, I.archOf("riscv64")).error, "setup.error.processor")
})

test("a lock pointing anywhere else is refused", () => {
  const data = JSON.parse(lockText)
  data.archives.x64.url = "https://example.com/engine.tar.zst"
  assert.strictEqual(I.parseLock(JSON.stringify(data), "x64").ok, false)
})

test("the converter lives in Dropshelf's own data folder", () => {
  const lock = I.parseLock(lockText, "x64")
  const p = I.paths("/home/u/.local/share/", lock)
  assert.ok(p.engine.startsWith("/home/u/.local/share/dropshelf/engine-"))
  assert.strictEqual(p.executable, p.engine + "/filee-cli")
})

test("downloads are checked before anything is unpacked", () => {
  const lock = I.parseLock(lockText, "x64")
  const steps = I.steps(lock, I.paths("/d", lock))
  const names = steps.map(s => s.name)
  assert.ok(names.indexOf("checksum") < names.indexOf("unpack"))
  assert.ok(names.indexOf("inspect") < names.indexOf("unpack"))
  const sum = steps.find(s => s.name === "checksum")
  assert.strictEqual(I.verify(sum, lock, lock.sha256 + "  /d/x\n"), "")
  assert.strictEqual(I.verify(sum, lock, "0".repeat(64) + "  /d/x\n"), "setup.error.checksum")
})

test("an archive with links or paths outside its folder is refused", () => {
  const top = "omafilee-engine-1"
  const ok = "drwxr-xr-x u/u 0 2025-12-31 00:00 " + top + "/\n-rw-r--r-- u/u 5 2025-12-31 00:00 " + top + "/filee-cli\n"
  assert.strictEqual(I.checkListing(ok, top), "")
  assert.strictEqual(I.checkListing("lrwxrwxrwx u/u 0 2025-12-31 00:00 " + top + "/x -> /etc/passwd\n", top), "setup.error.contents")
  assert.strictEqual(I.checkListing("-rw-r--r-- u/u 5 2025-12-31 00:00 elsewhere/x\n", top), "setup.error.contents")
  assert.strictEqual(I.checkListing("-rw-r--r-- u/u 5 2025-12-31 00:00 " + top + "/../x\n", top), "setup.error.contents")
})

console.log("convert: " + passed + " passed")
