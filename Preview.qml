import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

import "ShelfModel.js" as ShelfModel

// Quick Look for the shelf: Space shows the selected file in a card in the
// middle of the screen. Pictures, PDFs, video, sound, text and folders are
// shown as they are; anything else gets its icon, size and date.
//
// PDFs and media come from Qt modules Omarchy does not install itself
// (qt6-webengine, qt6-multimedia), so they load through a Loader and fall
// back to the plain card when the module is missing.
BorderSurface {
  id: root

  property var service: null
  readonly property var strings: service ? service.strings : null
  // What to show; "" while closed. The last one stays up through the fade.
  property string path: ""
  property int position: 0
  property int total: 0
  // The largest the card may get, from the screen it is on.
  property real maxWidth: Style.space(900)
  property real maxHeight: Style.space(680)
  // PDFs may be taller, so a whole page is big enough to read.
  property real tallMaxHeight: maxHeight

  signal closeRequested()
  signal stepRequested(int delta)
  signal openRequested()
  signal pressed()
  // A key pressed while something in here has focus (the PDF view, say).
  signal keyPressed(var event)

  readonly property bool open: path !== ""
  property string shownPath: ""
  property int shownPosition: 0
  property int shownTotal: 0
  onPathChanged: if (path !== "") {
    shownPath = path
    requestPeek(path)
  }
  onPositionChanged: if (open) shownPosition = position
  onTotalChanged: if (open) shownTotal = total
  onOpenChanged: {
    if (open) {
      shownPosition = position
      shownTotal = total
    } else {
      // Look again next time: the file may have changed by then.
      peeks = ({})
    }
  }

  readonly property color foreground: Commons.Color.popups.text
  readonly property color dim: Util.alpha(foreground, 0.6)
  readonly property color accent: Commons.Color.accent
  readonly property string fontFamily: Style.font.family
  readonly property int padding: Style.spacing.popupPadding
  readonly property int gap: Style.space(8)

  // ------------------------------------------------------------ the peek
  // path -> what bin/dropshelf-peek said, for as long as the preview is open.
  property var peeks: ({})
  readonly property var peek: peeks[shownPath]
  readonly property string kind: shownPath ? ShelfModel.previewKind(shownPath, peek) : "loading"
  property string queued: ""

  function requestPeek(p) {
    if (peeks[p] !== undefined) return
    if (peekProc.running) {
      queued = p
      return
    }
    peekProc.target = p
    peekProc.command = [service.scriptPath("dropshelf-peek"), "--", p]
    peekProc.running = true
  }

  Process {
    id: peekProc
    property string target: ""
    stdout: StdioCollector {
      onStreamFinished: {
        var data = null
        try {
          data = JSON.parse(text)
        } catch (e) {
        }
        var next = Object.assign({}, root.peeks)
        next[peekProc.target] = data && typeof data === "object" ? data : { error: "unreadable" }
        root.peeks = next
      }
    }
    onExited: if (root.queued !== "") {
      var p = root.queued
      root.queued = ""
      Qt.callLater(function() { root.requestPeek(p) })
    }
  }

  // ------------------------------------------------------------ the kind
  // What is actually drawn: a kind whose viewer failed shows the plain card.
  readonly property string view: {
    if (kind === "image" && (picture.status === Image.Error
        || (animation.item && animation.item.status === Image.Error))) return "other"
    if ((kind === "pdf" || kind === "video" || kind === "audio")
        && (extra.status === Loader.Error || (extra.item && extra.item.failed === true))) return "other"
    return kind
  }

  // The body's size: pictures and videos take their own shape, fitted to
  // the screen; documents, text and folders get the full box; the rest a
  // small card.
  readonly property real boxWidth: Math.max(Style.space(320), maxWidth - padding * 2)
  readonly property real boxHeight: Math.max(Style.space(200),
    (view === "pdf" ? tallMaxHeight : maxHeight) - padding * 2 - header.height - info.height - gap * 2)
  readonly property var pdfSize: view === "pdf" && extra.item && extra.item.pageAspect > 0
    ? ShelfModel.pdfBody(extra.item.pageAspect, extra.item.sidebarWidth, boxWidth, boxHeight) : null
  readonly property real minWidth: Style.space(340)
  readonly property size natural: view === "image" && !scalable && picture.status === Image.Ready
      ? Qt.size(picture.implicitWidth, picture.implicitHeight)
    : view === "image" && animation.item && animation.item.status === Image.Ready
      ? Qt.size(animation.item.implicitWidth, animation.item.implicitHeight)
    : view === "video" && extra.item && extra.item.naturalWidth > 0
      ? Qt.size(extra.item.naturalWidth, extra.item.naturalHeight)
    : Qt.size(0, 0)
  readonly property real fit: natural.width > 0 && natural.height > 0
    ? Math.min(boxWidth / natural.width, boxHeight / natural.height, view === "video" ? 99 : 1) : 1
  readonly property real folderRow: Style.space(26)
  readonly property int folderRows: peek && Array.isArray(peek.entries) ? peek.entries.length : 0
  readonly property real bodyWidth: pdfSize ? pdfSize.width
    : natural.width > 0 ? Math.round(natural.width * fit)
    : view === "folder" ? Math.min(boxWidth, Style.space(520))
    : view === "text" || view === "pdf" || view === "video" || scalable ? boxWidth
    : view === "image" ? Style.space(320)
    : Style.space(380)
  // A tiny picture stays tiny, in a card that is not.
  readonly property real bodyHeight: pdfSize ? pdfSize.height
    : natural.width > 0 ? Math.max(Math.round(natural.height * fit), view === "image" ? Style.space(140) : 0)
    : view === "folder" ? Math.min(boxHeight, Math.max(Style.space(140), folderRows * folderRow + Style.space(8)))
    : view === "text" || view === "pdf" || scalable ? boxHeight
    : view === "video" ? Math.round(boxWidth * 9 / 16)
    : view === "image" ? Style.space(240)
    : Style.space(200)
  readonly property bool scalable: view === "image" && /^svgz?$/.test(ShelfModel.extension(shownPath))

  // ------------------------------------------------------------ the card
  width: Math.max(minWidth, bodyWidth) + padding * 2
  height: padding * 2 + header.height + gap + bodyHeight + gap + info.height
  radius: Style.cornerRadius
  // Opaque even on themes with see-through popups: the shelf is often
  // right behind it.
  color: Qt.rgba(Commons.Color.popups.background.r, Commons.Color.popups.background.g,
                 Commons.Color.popups.background.b, 1)
  borderSpec: Border.localOrSurfaceSpec("popups", "border", Commons.Color.popups.border,
    Commons.Color.popups.border, Math.max(1, Style.space(2)))

  Behavior on width { enabled: root.open && root.shownAmount === 1; NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
  Behavior on height { enabled: root.open && root.shownAmount === 1; NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }

  property real shownAmount: open ? 1 : 0
  Behavior on shownAmount {
    id: showing
    NumberAnimation {
      duration: Style.duration(showing.targetValue > 0 ? 160 : 110)
      easing.type: Easing.Bezier
      easing.bezierCurve: Style.easeOut
    }
  }
  opacity: shownAmount
  scale: 0.94 + 0.06 * shownAmount
  visible: shownAmount > 0

  // Keys bubble up to here from whatever in the card has focus; the shelf
  // handles them the same as its own.
  Keys.onPressed: function(event) { root.keyPressed(event) }

  TapHandler {
    gesturePolicy: TapHandler.DragThreshold
    onPressedChanged: if (pressed) root.pressed()
  }

  // Page Up/Down and Home/End page through a PDF.
  function pageKey(key) {
    return view === "pdf" && !!extra.item && extra.item.pageKey(key)
  }

  // The selected text of a text preview, for Ctrl+C.
  function copySelection() {
    if (textLoader.item && textLoader.item.selectedText !== "") {
      textLoader.item.copy()
      return true
    }
    return false
  }

  // --------------------------------------------------------------- header
  //   [×]        name.pdf        [‹ 2 of 5 ›] [open]
  Item {
    id: header
    x: root.padding
    y: root.padding
    width: root.width - root.padding * 2
    height: Style.spacing.controlHeight

    IconButton {
      id: closeButton
      anchors.left: parent.left
      anchors.verticalCenter: parent.verticalCenter
      glyph: "\uf00d"
      hint: root.strings ? root.strings.t("preview.close") : ""
      onActivated: root.closeRequested()
    }

    Text {
      anchors.verticalCenter: parent.verticalCenter
      anchors.left: closeButton.right
      anchors.right: controls.left
      anchors.leftMargin: Style.space(6)
      anchors.rightMargin: Style.space(6)
      horizontalAlignment: Text.AlignHCenter
      textFormat: Text.PlainText
      text: ShelfModel.baseName(root.shownPath)
      color: root.foreground
      font.family: root.fontFamily
      font.pixelSize: Style.font.body
      font.weight: Font.DemiBold
      elide: Text.ElideMiddle
    }

    Row {
      id: controls
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(2)

      IconButton {
        visible: root.shownTotal > 1
        glyph: "\uf053"
        enabled: root.shownPosition > 1
        hint: root.strings ? root.strings.t("preview.previous") : ""
        onActivated: root.stepRequested(-1)
      }

      Text {
        visible: root.shownTotal > 1
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: !root.strings ? "" : root.strings.t("preview.position")
          .arg(Commons.I18n.formatNumber(root.shownPosition))
          .arg(Commons.I18n.formatNumber(root.shownTotal))
        color: root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
      }

      IconButton {
        visible: root.shownTotal > 1
        glyph: "\uf054"
        enabled: root.shownPosition < root.shownTotal
        hint: root.strings ? root.strings.t("preview.next") : ""
        onActivated: root.stepRequested(1)
      }

      IconButton {
        glyph: "\uf08e"
        enabled: root.kind !== "missing"
        hint: root.strings ? root.strings.t("preview.open") : ""
        onActivated: root.openRequested()
      }
    }
  }

  // ----------------------------------------------------------------- body
  Item {
    id: body
    x: Math.round((root.width - width) / 2)
    y: header.y + header.height + root.gap
    width: root.bodyWidth
    height: root.bodyHeight
    clip: true

    // ---- pictures
    Image {
      id: picture
      readonly property bool animated: /^(gif|webp)$/.test(ShelfModel.extension(root.shownPath))
      anchors.centerIn: parent
      width: root.scalable ? parent.width : Math.round(root.natural.width * root.fit)
      height: root.scalable ? parent.height : Math.round(root.natural.height * root.fit)
      visible: root.view === "image" && !animated && status === Image.Ready
      source: root.kind === "image" && !animated ? Util.fileUrl(root.shownPath) : ""
      // Not a preserving fill mode, so this is a bound the decode only ever
      // shrinks to (see qs.Ui SizedImage) and a huge photo is not held at
      // full size. An SVG is rendered at it instead, so it keeps its shape.
      sourceSize: Qt.size(Math.round(root.boxWidth * 2), Math.round(root.boxHeight * 2))
      fillMode: root.scalable ? Image.PreserveAspectFit : Image.Stretch
      autoTransform: true
      asynchronous: true
      cache: false
      smooth: true
      mipmap: true
    }

    // GIFs and WebPs move, as they do in Quick Look.
    // The Loader sets the size; the image's own (implicit) size stays the
    // file's, which is what `natural` reads.
    Loader {
      id: animation
      anchors.centerIn: parent
      width: Math.round(root.natural.width * root.fit)
      height: Math.round(root.natural.height * root.fit)
      active: root.kind === "image" && picture.animated
      sourceComponent: AnimatedImage {
        source: Util.fileUrl(root.shownPath)
        asynchronous: true
        cache: false
        playing: root.open
      }
    }

    // ---- PDFs, video and sound
    Loader {
      id: extra
      anchors.fill: parent
      readonly property string want: root.kind === "pdf" ? "PreviewPdf.qml"
        : root.kind === "video" || root.kind === "audio" ? "PreviewMedia.qml" : ""
      source: want !== "" && root.open ? Qt.resolvedUrl(want) : ""
      onLoaded: syncExtra()
      function syncExtra() {
        if (!item) return
        item.path = root.shownPath
        if (item.video !== undefined) item.video = root.kind === "video"
        item.foreground = root.foreground
        item.accent = root.accent
        item.fontFamily = root.fontFamily
      }
      Connections {
        target: root
        function onShownPathChanged() { extra.syncExtra() }
        function onKindChanged() { extra.syncExtra() }
      }
    }

    // ---- text
    Loader {
      id: textLoader
      anchors.fill: parent
      active: root.view === "text"
      sourceComponent: ScrollView {
        id: scroller
        property alias selectedText: textView.selectedText
        function copy() { textView.copy() }
        clip: true
        contentWidth: availableWidth
        ScrollBar.horizontal.policy: ScrollBar.AlwaysOff

        background: Rectangle {
          radius: Style.cornerRadius
          color: Util.alpha(root.foreground, 0.04)
        }

        TextEdit {
          id: textView
          width: scroller.availableWidth
          padding: Style.space(10)
          readOnly: true
          selectByMouse: true
          // Focus stays with the shelf, so Space still closes the preview.
          activeFocusOnPress: false
          persistentSelection: true
          textFormat: TextEdit.PlainText
          wrapMode: TextEdit.Wrap
          text: root.peek && typeof root.peek.text === "string" ? root.peek.text : ""
          color: root.foreground
          selectionColor: Util.alpha(root.accent, 0.5)
          selectedTextColor: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.bodySmall
        }
      }
    }

    // ---- folders
    ListView {
      id: entries
      anchors.fill: parent
      visible: root.view === "folder"
      clip: true
      boundsBehavior: Flickable.StopAtBounds
      model: visible && root.peek && Array.isArray(root.peek.entries) ? root.peek.entries : []
      ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

      delegate: Item {
        required property var modelData
        width: entries.width
        height: root.folderRow

        Text {
          id: entryGlyph
          x: Style.space(8)
          width: Style.space(20)
          anchors.verticalCenter: parent.verticalCenter
          horizontalAlignment: Text.AlignHCenter
          textFormat: Text.PlainText
          text: ShelfModel.glyphFor(modelData.name, modelData.dir === true)
          color: modelData.dir ? root.accent : root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
        }
        Text {
          anchors.left: entryGlyph.right
          anchors.leftMargin: Style.space(8)
          anchors.right: parent.right
          anchors.rightMargin: Style.space(8)
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: modelData.name
          color: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.bodySmall
          elide: Text.ElideMiddle
        }
      }

      Text {
        anchors.centerIn: parent
        visible: entries.count === 0
        textFormat: Text.PlainText
        text: root.strings ? root.strings.t("preview.emptyFolder") : ""
        color: root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.body
      }
    }

    // ---- everything else: the icon, big
    Column {
      anchors.centerIn: parent
      visible: root.view === "other" || root.view === "missing"
      spacing: Style.space(8)
      opacity: root.view === "missing" ? 0.5 : 1

      Text {
        anchors.horizontalCenter: parent.horizontalCenter
        textFormat: Text.PlainText
        text: ShelfModel.glyphFor(root.shownPath, false)
        color: root.foreground
        font.family: root.fontFamily
        font.pixelSize: Style.font.displayLarge * 2
      }
      Text {
        anchors.horizontalCenter: parent.horizontalCenter
        visible: text !== ""
        textFormat: Text.PlainText
        text: root.view === "missing" && root.strings ? root.strings.t("preview.missing")
          : root.view === "other" && root.strings ? root.strings.t("preview.noPreview") : ""
        color: root.view === "missing" ? Commons.Color.urgent : root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.bodySmall
      }
    }
  }

  // ----------------------------------------------------------------- info
  //   PDF · 2.3 MB · 25/11/2026 14:03      or      12 items · ...
  Text {
    id: info
    x: root.padding
    y: body.y + body.height + root.gap
    width: root.width - root.padding * 2
    horizontalAlignment: Text.AlignHCenter
    textFormat: Text.PlainText
    text: root.infoLine()
    color: root.dim
    font.family: root.fontFamily
    font.pixelSize: Style.font.caption
    elide: Text.ElideMiddle
  }

  function infoLine() {
    var s = strings
    var p = peek
    if (!s || !p || p.exists === false || p.error) return ""
    var parts = []
    if (p.dir) {
      var n = Number(p.total) || 0
      parts.push(s.tn("preview.items", n).arg(Commons.I18n.formatNumber(n)))
    } else {
      var ext = ShelfModel.extension(shownPath)
      if (ext) parts.push(ext.toUpperCase())
      if (view === "pdf" && extra.item && extra.item.pageCount > 0)
        parts.push(s.tn("preview.pages", extra.item.pageCount).arg(Commons.I18n.formatNumber(extra.item.pageCount)))
      var size = ShelfModel.sizeParts(p.size)
      parts.push(s.t("preview.size." + size.unit).arg(Commons.I18n.formatNumber(size.value, size.decimals)))
    }
    if (p.mtime > 0) {
      var locale = Qt.locale(String(Commons.I18n.formatLocale).replace("-", "_"))
      parts.push(locale.toString(new Date(p.mtime * 1000), Locale.ShortFormat))
    }
    if (p.truncated) {
      var cap = ShelfModel.sizeParts(String(p.text || "").length)
      parts.push(s.t("preview.truncated").arg(s.t("preview.size." + cap.unit).arg(Commons.I18n.formatNumber(cap.value, 0))))
    }
    if (p.dir && Array.isArray(p.entries) && p.total > p.entries.length)
      parts.push(s.t("preview.firstEntries").arg(Commons.I18n.formatNumber(p.entries.length)))
    return parts.join("  ·  ")
  }

  // ---------------------------------------------------------------- pieces
  component IconButton: Item {
    id: button
    property string glyph: ""
    property string hint: ""
    signal activated()

    width: Style.spacing.controlHeight
    height: Style.spacing.controlHeight
    opacity: enabled ? 1 : 0.35

    Rectangle {
      anchors.fill: parent
      radius: Style.cornerRadius
      color: buttonHover.hovered && button.enabled ? Style.hoverFill : "transparent"
    }

    Text {
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: button.glyph
      color: root.foreground
      font.family: root.fontFamily
      font.pixelSize: Style.font.icon
    }

    HoverHandler { id: buttonHover; cursorShape: button.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor }
    TapHandler { onTapped: if (button.enabled) button.activated() }

    PanelToolTip {
      visible: buttonHover.hovered && button.hint !== ""
      text: button.hint
      fontFamily: root.fontFamily
    }
  }
}
