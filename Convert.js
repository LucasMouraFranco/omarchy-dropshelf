.pragma library

// Pure logic for converting shelf files with Filee's command line: reading
// the converter's catalogue, choosing what to offer for a set of files, and
// reading what the converter prints. No QML here, so tests/convert.test.js
// can run it under node.
//
// Ported from OmaFilee's FileeModel.js (MIT, Copyright (c) 2026 Daniel Marr,
// https://github.com/daniel-marr/omarchy-plugin-omafilee). The catalogue and
// conversions are Filee's. See NOTICE.md.

var MAX_TEXT = 4000
// Bounds on what a catalogue may make us hold.
var MAX_FORMATS = 2000
var MAX_PRESETS = 1000
var MAX_WHEELS = 100
var MAX_IDS = 400
// How many conversions one page of the Convert grid shows (2 rows of 3).
var PER_PAGE = 6

// The optional tools some conversions need. Dropshelf never installs them; a
// conversion that needs a missing one is shown faded and names it.
var TOOL_NAMES = ({
  "libreoffice": "LibreOffice", "pandoc": "Pandoc", "ghostscript": "Ghostscript", "ffmpeg": "FFmpeg",
  "calibre": "calibre", "tesseract": "Tesseract", "exiftool": "ExifTool", "upscayl-bin": "Upscayl"
})

var ID = /^[A-Za-z0-9][A-Za-z0-9._+-]{0,63}$/

function isId(value) {
  return typeof value === "string" && ID.test(value)
}

function idList(value) {
  return (Array.isArray(value) ? value : []).filter(isId).slice(0, MAX_IDS)
}

function label(value, fallback) {
  var s = typeof value === "string" ? value.trim() : ""
  return s === "" ? fallback : s.slice(0, 80)
}

// ---------------------------------------------------------- catalogue

// catalog.json, shipped inside the converter. Returns { ok, formats, extMap,
// presets, presetById, wheels }. Each preset carries `uses`: { formatId: need }
// for every format it applies to, where need is "" for nothing extra, else the
// tools ("a|b" either, "a+b" both); or `any` when it takes any file. Anything
// malformed is dropped rather than trusted.
function parseCatalog(text) {
  var bad = { ok: false, formats: ({}), extMap: ({}), presets: [], presetById: ({}), wheels: [] }
  var data
  try { data = JSON.parse(String(text || "")) } catch (e) { return bad }
  if (!data || data.schema !== 2 || !Array.isArray(data.formats) || !Array.isArray(data.presets) || !Array.isArray(data.wheels))
    return bad

  var formats = ({})
  var extMap = ({})
  data.formats.slice(0, MAX_FORMATS).forEach(function(f) {
    if (!f || !isId(f.id)) return
    formats[f.id] = { id: f.id, name: label(f.name, f.id.toUpperCase()), category: isId(f.category) ? f.category : "" }
    idList(f.extensions).forEach(function(e) {
      var ext = e.toLowerCase()
      if (!(ext in extMap)) extMap[ext] = f.id
    })
    if (!(f.id in extMap)) extMap[f.id] = f.id
  })

  var presets = []
  var presetById = ({})
  data.presets.slice(0, MAX_PRESETS).forEach(function(p) {
    if (!p || !isId(p.id) || p.id in presetById) return
    var uses = ({})
    var given = p.uses && typeof p.uses === "object" && !Array.isArray(p.uses) ? p.uses : ({})
    Object.keys(given).slice(0, 64).forEach(function(need) {
      if (need !== "" && !/^[a-z0-9-]+([|+][a-z0-9-]+)*$/.test(need)) return
      (Array.isArray(given[need]) ? given[need].slice(0, MAX_FORMATS) : []).forEach(function(format) {
        if (typeof format === "string" && format in formats && !(format in uses)) uses[format] = need
      })
    })
    var preset = { id: p.id, name: label(p.name, p.id), target: typeof p.target === "string" ? p.target.slice(0, 32) : "",
      any: p.any === true, uses: uses }
    presets.push(preset)
    presetById[p.id] = preset
  })

  function known(ids) { return idList(ids).filter(function(id) { return id in presetById }) }
  var wheels = data.wheels.slice(0, MAX_WHEELS).filter(function(w) { return w && isId(w.id) }).map(function(w) {
    var front = known(w.front)
    return {
      id: w.id,
      extensions: idList(w.extensions).map(function(e) { return e.toLowerCase() }),
      mixed: w.mixed === true,
      front: front,
      back: known(w.back).filter(function(id) { return front.indexOf(id) < 0 })
    }
  })

  if (presets.length === 0 || wheels.length === 0) return bad
  return { ok: true, formats: formats, extMap: extMap, presets: presets, presetById: presetById, wheels: wheels }
}

// ---------------------------------------------------------- files

function basename(path) {
  var s = String(path || "").replace(/\/+$/, "")
  return s.slice(s.lastIndexOf("/") + 1)
}

function extensionOf(path) {
  var name = basename(path).toLowerCase()
  var dot = name.lastIndexOf(".")
  return dot > 0 ? name.slice(dot + 1) : ""
}

// "archive.tar.gz" should resolve to tar.gz before gz.
function formatForPath(path, extMap) {
  var parts = basename(path).toLowerCase().split(".")
  for (var n = Math.min(3, parts.length - 1); n >= 1; n--) {
    var ext = parts.slice(parts.length - n).join(".")
    if (extMap && ext in extMap) return extMap[ext]
  }
  return ""
}

// Absolute, de-duplicated paths as file records.
function toFiles(paths, extMap) {
  var seen = ({})
  var out = []
  paths.forEach(function(p) {
    var path = String(p || "")
    if (path.charAt(0) !== "/" || seen[path]) return
    seen[path] = true
    out.push({ path: path, format: formatForPath(path, extMap) })
  })
  return out
}

// Filee's CLI expands any input containing * or ? as a wildcard and has no
// way to escape it, so such a path could convert other files in its folder.
function isLiteralPath(path) {
  return !/[*?]/.test(String(path || ""))
}

// ---------------------------------------------------------- tools

// `filee-cli engines --json`: the ids of the optional tools Filee can use
// now. Returns null when the output can't be read, so the caller keeps what
// it knew.
function parseTools(text) {
  var data
  try { data = JSON.parse(String(text || "")) } catch (e) { return null }
  if (!data || !Array.isArray(data.engines)) return null
  return data.engines.filter(function(e) { return e && isId(e.id) && typeof e.status === "string" && e.status !== "notinstalled" })
    .map(function(e) { return e.id })
}

// A route's need: "" for none, "a|b" when either tool is enough, "a+b" when
// both are needed. Returns the tools still missing; empty means it can run.
function missingTools(need, installed) {
  if (!need) return []
  var have = installed || []
  var options = need.split("|").map(function(option) {
    return option.split("+").filter(function(tool) { return have.indexOf(tool) < 0 })
  })
  options.sort(function(a, b) { return a.length - b.length })
  return options[0]
}

function toolNames(ids) {
  return ids.map(function(id) { return id in TOOL_NAMES ? TOOL_NAMES[id] : id }).join(", ")
}

// ---------------------------------------------------------- what to offer

// Filee's ProfileSelector: the first wheel holding every file's extension,
// then the first mixed wheel whose extensions cover them, then the catch-all.
function selectWheel(wheels, files) {
  var exts = []
  files.forEach(function(f) { var e = extensionOf(f.path); if (exts.indexOf(e) < 0) exts.push(e) })
  function covers(w) { return exts.every(function(e) { return w.extensions.indexOf(e) >= 0 }) }
  var match = null
  if (exts.length > 0) {
    match = wheels.find(function(w) { return !w.mixed && w.extensions.length > 0 && covers(w) })
      || wheels.find(function(w) { return w.mixed && w.extensions.length > 0 && covers(w) })
  }
  return match
    || wheels.find(function(w) { return w.mixed && w.extensions.length === 0 })
    || wheels.find(function(w) { return w.mixed })
    || null
}

// What a preset needs for files of these formats: usable when it can convert
// at least one of them.
//   { state: "ready" }                     works now
//   { state: "needs", missing: [tools] }   works once those tools are installed
//   { state: "none" }                      Filee has no way from these files
function availability(formatIds, preset, installed) {
  if (preset.any) return { state: "ready", missing: [] }
  var best = null
  for (var i = 0; i < formatIds.length; i++) {
    if (!(formatIds[i] in preset.uses)) continue
    var missing = missingTools(preset.uses[formatIds[i]], installed)
    if (missing.length === 0) return { state: "ready", missing: [] }
    if (best === null || missing.length < best.length) best = missing
  }
  return best ? { state: "needs", missing: best } : { state: "none", missing: [] }
}

// The conversions most people want for each file type, first in the grid.
// OmaFilee's picks, so both plugins lead with the same ones.
var PICKS = ({
  "images": ["to-jpg", "to-png", "to-webp", "to-pdf", "merge-pdf", "compress-image", "half-size", "rotate-left", "rotate-right", "remove-background"],
  "pdf": ["to-docx", "to-xlsx", "to-png", "to-jpg", "to-txt", "merge-pdf", "pdf-split", "compress-pdf", "pdf-rotate-left", "pdf-rotate-right"],
  "office": ["to-pdf", "to-docx", "to-odt", "to-rtf", "to-txt", "to-md", "to-html", "to-epub", "to-png", "merge-pdf"],
  "spreadsheets": ["to-xlsx", "to-csv", "to-pdf", "to-ods", "to-json", "to-html", "to-md", "to-png", "merge-pdf"],
  "presentations": ["to-pdf", "to-pptx", "to-png", "to-jpg", "to-odp", "pdf-long-image", "to-docx", "to-md", "to-txt", "merge-pdf"],
  "text": ["to-pdf", "to-docx", "to-html", "to-md", "to-txt", "to-epub", "to-odt", "to-rtf", "merge-pdf"],
  "ebooks": ["to-epub", "to-pdf", "to-azw3", "to-mobi", "to-kepub", "to-docx", "to-txt", "to-md", "to-html", "to-fb2"],
  "video": ["to-mp4", "mp4-720", "compress-video", "to-webm", "to-mov", "to-mkv", "to-gif", "to-mp3", "extract-audio", "merge-videos"],
  "audio": ["to-mp3", "mp3-128", "to-m4a", "to-wav", "to-flac", "to-ogg", "to-opus", "to-aac", "compress-audio", "merge-audio"],
  "subtitles": ["to-srt", "to-vtt", "to-ass", "to-smi", "to-lrc", "to-ttml"],
  "vector": ["to-png", "to-jpg", "to-webp", "to-pdf", "to-svg", "to-eps", "to-ico", "to-icns", "to-tiff", "to-dxf"],
  "archives": ["extract", "to-zip", "to-7z", "to-tgz", "to-tar", "zip-all"],
  "cad": ["to-pdf", "to-png", "to-jpg", "to-svg", "to-dxf", "to-dwg"],
  "fonts": ["to-woff2", "to-woff", "to-ttf", "to-otf", "to-eot"],
  "data": ["to-json", "to-csv", "to-xlsx", "to-yaml", "to-xml", "to-toml", "to-html", "to-md"],
  "models": ["to-glb", "to-gltf", "to-stl", "to-obj", "to-3mf", "to-ply", "to-png"],
  "geo": ["to-geojson", "to-kml", "to-kmz", "to-gpx", "to-shp", "to-csv"]
})

// What kind of conversion a preset is, for keeping related ones together:
// turning, cropping, combining and splitting, other edits that keep the
// format, else the category of what it makes.
function kindOf(catalog, preset) {
  var id = preset.id
  if (/^(pdf-)?rotate-|^flip-/.test(id)) return "turn"
  if (/^crop-/.test(id)) return "crop"
  if (/^merge-|^pdf-split$|^pdf-nup-|^zip-all$|^video-from-images$|^extract($|-frames|-motion)/.test(id)) return "combine"
  var format = catalog.formats[preset.target]
  return format ? format.category : "edit"
}

var KIND_ORDER = ["edit", "turn", "crop", "combine", "image", "vector", "pdf", "document", "spreadsheet", "presentation",
  "text", "hwp", "ebook", "video", "audio", "subtitle", "data", "archive", "font", "cad", "model3d", "geo"]

function compareNames(a, b) {
  return a.localeCompare(b, undefined, { numeric: true, sensitivity: "base" })
}

// Every conversion that applies to these files, as { id, name, target,
// state, missing }: the wheel's picks first, then the rest grouped by kind
// (the files' own kind first) and by name, so Rotate left sits by Rotate
// right. Conversions that need a missing tool go last, after everything that
// works now.
function conversionsFor(catalog, paths, installed) {
  if (!catalog || !catalog.ok) return []
  var files = toFiles(paths, catalog.extMap).filter(function(f) { return f.format !== "" })
  if (files.length === 0) return []
  var sources = []
  files.forEach(function(f) { if (sources.indexOf(f.format) < 0) sources.push(f.format) })
  var wheel = selectWheel(catalog.wheels, files)
  var picks = wheel ? (PICKS[wheel.id] || []).concat(wheel.front, wheel.back) : []
  var own = catalog.formats[sources[0]] ? catalog.formats[sources[0]].category : ""

  function rank(preset) {
    var p = picks.indexOf(preset.id)
    if (p >= 0) return p - picks.length
    var kind = kindOf(catalog, preset)
    if (kind === own) return 0
    var i = KIND_ORDER.indexOf(kind)
    return 1 + (i < 0 ? KIND_ORDER.length : i)
  }

  var list = []
  catalog.presets.forEach(function(preset) {
    var a = availability(sources, preset, installed)
    if (a.state !== "none") list.push({ preset: preset, a: a, rank: rank(preset) })
  })
  list.sort(function(x, y) {
    return (x.a.state === "ready" ? 0 : 1) - (y.a.state === "ready" ? 0 : 1)
      || x.rank - y.rank || compareNames(x.preset.name, y.preset.name)
  })
  return list.map(function(e) {
    return { id: e.preset.id, name: e.preset.name, target: e.preset.target, state: e.a.state, missing: e.a.missing }
  })
}

function pageCount(total) {
  return Math.max(1, Math.ceil(total / PER_PAGE))
}

// The page shown after paging by `step` (+1 or -1), kept in range. No
// wrapping: the arrows grey out at either end.
function stepPage(page, step, total) {
  return Math.max(0, Math.min(pageCount(total) - 1, page + step))
}

function pageOf(list, page) {
  var p = Math.max(0, Math.min(pageCount(list.length) - 1, page))
  return list.slice(p * PER_PAGE, p * PER_PAGE + PER_PAGE)
}

// ---------------------------------------------------------- running

// The arguments for one run: the files the converter knows, never one that
// it would read as a wildcard. With `outputDir` the results are saved there
// instead of next to the originals.
function convertArgs(paths, presetId, extMap, outputDir) {
  var args = ["convert"]
  toFiles(paths, extMap).forEach(function(f) { if (f.format !== "" && isLiteralPath(f.path)) args.push(f.path) })
  args.push("--preset", presetId, "--json")
  if (outputDir) args.push("--output", outputDir)
  return args
}

// How many of convertArgs' arguments are files.
function fileCount(args) {
  var n = 0
  for (var i = 1; i < args.length && args[i] !== "--preset"; i++) n++
  return n
}

function cap(text) {
  var s = String(text || "")
  return s.length > MAX_TEXT ? s.slice(0, MAX_TEXT) + "…" : s
}

// One line of the converter's progress stream (stderr of `convert --json`):
// { kind: "progress", source, fraction } or { kind: "file", source }, else null.
function parseEvent(line) {
  var data
  try { data = JSON.parse(String(line || "")) } catch (e) { return null }
  if (!data || typeof data.source !== "string") return null
  if (data.event === "progress" && typeof data.fraction === "number")
    return { kind: "progress", source: data.source, fraction: Math.max(0, Math.min(1, data.fraction)) }
  if (data.event === "file") return { kind: "file", source: data.source }
  return null
}

// Overall fraction of a run of `total` files, from the per-file fractions
// seen so far ({ source: fraction }, 1 once a file is final).
function overallProgress(fractions, total) {
  if (total <= 0) return 0
  var sum = 0
  Object.keys(fractions).forEach(function(source) { sum += fractions[source] })
  return Math.max(0, Math.min(1, sum / total))
}

// `filee-cli convert --json` on stdout, summed up:
// { ok, done, failed, outputs[], sources[], error, needs[] }, where `sources`
// are the files that converted. `ok` is false when nothing
// could be read; `error` is the first failure's own words.
function parseResult(text) {
  var data
  try { data = JSON.parse(String(text || "")) } catch (e) { data = null }
  if (!data || !Array.isArray(data.files))
    return { ok: false, done: 0, failed: 0, outputs: [], sources: [], error: "", needs: [] }
  var done = 0
  var failed = []
  var outputs = []
  var sources = []
  data.files.slice(0, 500).forEach(function(f) {
    if (!f) return
    var state = String(f.state || "")
    if (state === "done") {
      done++
      if (typeof f.source === "string" && f.source.charAt(0) === "/") sources.push(f.source)
      ;(Array.isArray(f.outputs) ? f.outputs : []).forEach(function(o) {
        if (typeof o === "string" && o.charAt(0) === "/" && outputs.indexOf(o) < 0) outputs.push(o)
      })
    } else if (state !== "skipped") {
      failed.push(f)
    }
  })
  var first = failed.length > 0 ? failed[0] : null
  return {
    ok: true,
    done: done,
    failed: failed.length,
    outputs: outputs,
    sources: sources,
    error: first ? cap(first.error || first.notice || first.state || "failed") : "",
    needs: first ? idList(first.needsEngines) : []
  }
}
