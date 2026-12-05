import QtQuick
import Quickshell
import Quickshell.Io

import "Convert.js" as Convert
import "EngineInstall.js" as Install

// The file converter: Filee's command line, as OmaFilee builds and publishes
// it. Dropshelf sets it up itself, once, when the user asks, into
// ~/.local/share/dropshelf (see EngineInstall.js), so OmaFilee need not be
// installed. Mounted once, by Service.qml.
//
// The set-up and the way processes are run follow OmaFilee's Converter.qml.
Item {
  id: root
  visible: false

  // ------------------------------------------------------------ state

  readonly property string home: Quickshell.env("HOME") || ""
  readonly property string dataHome: Quickshell.env("XDG_DATA_HOME") || (home + "/.local/share")

  property string machine: ""
  property string lockText: ""
  readonly property var lock: machine !== "" && lockText !== "" ? Install.parseLock(lockText, Install.archOf(machine)) : null
  readonly property var paths: lock && lock.ok ? Install.paths(dataHome, lock) : null

  // "starting"  reading the lock and looking for the converter
  // "blocked"   none can be set up on this machine
  // "missing"   not set up yet, or set-up failed (setupError says why)
  // "setup"     set-up running
  // "ready"     catalogue loaded
  property string engineState: "starting"
  property var catalog: null
  property var installedTools: []
  readonly property bool ready: engineState === "ready" && catalog !== null
  readonly property bool available: engineState !== "blocked"

  property var setupSteps: []
  property int setupIndex: -1
  // A key of i18n/en.json: why the last set-up did not finish.
  property string setupError: ""
  property bool setupCancelled: false
  property real downloaded: 0
  readonly property var setupStep: setupIndex >= 0 && setupIndex < setupSteps.length ? setupSteps[setupIndex] : null
  readonly property real setupProgress: setupStep && setupStep.name === "download" && lock ? Math.min(1, downloaded / lock.size) : 0
  readonly property int downloadMegabytes: lock && lock.ok ? Install.megabytes(lock.size) : 0

  property bool busy: false
  property real progress: 0
  property var fractions: ({})
  property int converting: 0
  property string lastErrorLine: ""

  // A run ended. `result` is Convert.parseResult's, or { ok: false } with
  // `message` set when the converter's answer could not be read.
  signal finished(var result, string message)

  // Every conversion that applies to these files (Convert.conversionsFor).
  function conversionsFor(filePaths) {
    return ready ? Convert.conversionsFor(catalog, filePaths, installedTools) : []
  }

  // ------------------------------------------------------------ set-up

  // The catalogue inside the converter folder is the sign that set-up
  // finished: the folder is moved into place whole, after every check passed.
  function catalogLoaded(text) {
    var parsed = Convert.parseCatalog(text)
    if (!parsed.ok) {
      catalog = null
      setupError = "setup.error.catalog"
      engineState = "missing"
      return
    }
    catalog = parsed
    setupError = ""
    engineState = "ready"
    refreshTools()
  }

  function startSetup() {
    if (setupIndex >= 0 || !paths || engineState !== "missing") return
    setupError = ""
    setupCancelled = false
    downloaded = 0
    setupSteps = Install.steps(lock, paths)
    engineState = "setup"
    setupIndex = 0
    runSetupStep()
  }

  function runSetupStep() {
    setupProc.command = setupStep.argv
    setupProc.begin()
  }

  function setupStepExited(exitCode, stdoutText, stderrText) {
    var step = setupStep
    if (!step) return
    var why = setupCancelled ? "cancelled"
      : exitCode !== 0 ? Install.failure(step)
      : Install.verify(step, lock, stdoutText)
    if (why !== "") {
      if (exitCode !== 0 && !setupCancelled)
        console.warn("lucasmourafranco.dropshelf: converter set-up step", step.name, "exited with", exitCode,
          Convert.cap(String(stderrText || "").trim()))
      endSetup(setupCancelled ? "" : why)
      return
    }
    if (setupIndex + 1 < setupSteps.length) {
      setupIndex += 1
      runSetupStep()
      return
    }
    setupIndex = -1
    setupSteps = []
    setupError = "setup.error.catalog"
    engineState = "starting"
    catalogFile.reload()
  }

  // Stopped early: leave nothing half-made behind, and keep any converter
  // that was already in place. "Set up" is offered again only once the
  // partial files are gone, so a quick retry can't have its download
  // deleted under it.
  property string cleanupError: ""

  function endSetup(errorKey) {
    setupIndex = -1
    setupSteps = []
    cleanupError = errorKey
    cleanupProc.command = ["rm", "-rf", "--", paths.staging, paths.archive]
    cleanupProc.running = true
  }

  function cancelSetup() {
    if (setupIndex < 0) return
    setupCancelled = true
    if (setupProc.running) setupProc.signal(15)
  }

  // ------------------------------------------------------------ running

  // Filee's own settings and logs, kept apart from a Filee the user
  // installed themselves.
  readonly property var environment: ({ "FILEE_DATA_DIR": paths ? paths.root + "/filee" : "" })

  // Which optional tools (FFmpeg, LibreOffice, ...) the converter can use now.
  function refreshTools() {
    if (!ready || toolsProc.running) return
    toolsProc.command = [paths.executable, "engines", "--json"]
    toolsProc.running = true
  }

  // Returns "" once started, else the key of why not. `outputDir`: where
  // the results go, or "" for next to the originals.
  function convert(filePaths, presetId, outputDir) {
    if (busy || !ready) return "convert.notReady"
    if (filePaths.some(function(p) { return !Convert.isLiteralPath(p) })) return "convert.rename"
    var args = Convert.convertArgs(filePaths, presetId, catalog.extMap, outputDir)
    var files = Convert.fileCount(args)
    if (files === 0) return "convert.nothing"
    fractions = ({})
    progress = 0
    converting = files
    lastErrorLine = ""
    convertProc.command = [paths.executable].concat(args)
    busy = true
    convertProc.begin()
    return ""
  }

  function cancel() {
    if (convertProc.running) convertProc.signal(15)
  }

  // A line of the converter's stderr: a progress event, or the words of an error.
  function convertLine(line) {
    var event = Convert.parseEvent(line)
    if (!event) {
      if (String(line || "").trim() !== "") lastErrorLine = Convert.cap(String(line).trim())
      return
    }
    var next = ({})
    Object.keys(fractions).forEach(function(source) { next[source] = fractions[source] })
    next[event.source] = event.kind === "file" ? 1 : event.fraction
    fractions = next
    progress = Convert.overallProgress(next, converting)
  }

  function finishConvert(exitCode, stdoutText) {
    busy = false
    var result = Convert.parseResult(stdoutText)
    var message = result.ok ? "" : lastErrorLine !== "" ? lastErrorLine : "exit " + exitCode
    finished(result, message)
    // A run can be what tells us a tool was installed or removed.
    refreshTools()
  }

  // ------------------------------------------------------------ files on disk

  Process {
    command: ["uname", "-m"]
    running: true
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.machine = String(text || "").trim() || "unknown"
    }
  }

  // Shipped with the plugin: the one converter archive this version accepts.
  FileView {
    path: decodeURIComponent(String(Qt.resolvedUrl("engine.lock.json")).replace(/^file:\/\//, ""))
    printErrors: false
    onLoaded: root.lockText = text()
    onLoadFailed: root.lockText = "{}"
  }

  onLockChanged: if (lock && !lock.ok) engineState = "blocked"

  FileView {
    id: catalogFile
    path: root.paths ? root.paths.catalog : ""
    printErrors: false
    onLoaded: root.catalogLoaded(text())
    // No catalogue: not set up yet. (An empty path, before the lock is read, is not an answer.)
    onLoadFailed: if (root.paths && root.engineState !== "setup") {
      root.catalog = null
      root.engineState = "missing"
    }
  }

  // ------------------------------------------------------------ processes

  // A command whose output is read when it ends. A process can exit before
  // its output has all arrived, so the answer comes only once both have
  // happened: the exit, and the end of each collected stream (`streams`).
  component Job: Process {
    property int streams: 1
    property int exitCode: 0
    property int waiting: 0
    signal done(int exitCode)
    function begin() {
      exitCode = 0
      waiting = streams + 1
      running = true
    }
    function step() {
      if (waiting > 0 && --waiting === 0) done(exitCode)
    }
    onExited: function(code) {
      exitCode = code
      step()
    }
  }

  Job {
    id: setupProc
    streams: 2
    stdout: StdioCollector { id: setupOut; waitForEnd: true; onStreamFinished: setupProc.step() }
    stderr: StdioCollector { id: setupErr; waitForEnd: true; onStreamFinished: setupProc.step() }
    onDone: function(exitCode) { root.setupStepExited(exitCode, setupOut.text, setupErr.text) }
  }

  Process {
    id: cleanupProc
    onExited: {
      root.setupError = root.cleanupError
      root.engineState = "missing"
      catalogFile.reload()
    }
  }

  // How much of the archive has arrived, for the progress bar.
  Timer {
    interval: 400
    repeat: true
    running: root.setupStep !== null && root.setupStep.name === "download"
    onTriggered: if (!sizeProc.running) {
      sizeProc.command = ["stat", "--format=%s", "--", root.paths.archive]
      sizeProc.running = true
    }
  }

  Process {
    id: sizeProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var bytes = parseInt(String(text || "").trim(), 10)
        if (bytes > 0 && root.setupStep && root.setupStep.name === "download") root.downloaded = bytes
      }
    }
  }

  Process {
    id: toolsProc
    environment: root.environment
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var tools = Convert.parseTools(text)
        // Only a real change: a new array would rebuild the grid.
        if (tools && JSON.stringify(tools) !== JSON.stringify(root.installedTools)) root.installedTools = tools
      }
    }
  }

  Job {
    id: convertProc
    environment: root.environment
    stdout: StdioCollector { id: convertOut; waitForEnd: true; onStreamFinished: convertProc.step() }
    stderr: SplitParser { onRead: function(line) { root.convertLine(line) } }
    onDone: function(exitCode) { root.finishConvert(exitCode, convertOut.text) }
  }
}
