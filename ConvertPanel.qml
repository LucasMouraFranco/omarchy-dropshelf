import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

import "Convert.js" as Convert
import "EngineInstall.js" as Install
import "ShelfModel.js" as ShelfModel

// The Convert view inside the shelf: what the files can become, six at a
// time, paged with the arrows (or the mouse wheel, or ← →). Before the
// converter is set up it offers the one-time set-up instead.
Column {
  id: panel

  // The ShelfWindow: its service, strings, colours and font.
  property var shelf: null
  readonly property var service: shelf ? shelf.service : null
  readonly property var strings: shelf ? shelf.strings : null
  readonly property var converter: service ? service.converter : null
  readonly property var paths: service ? service.convertPaths : []
  readonly property bool busy: !!converter && converter.busy

  readonly property var conversions: converter && paths.length > 0 ? converter.conversionsFor(paths) : []
  readonly property int pages: Convert.pageCount(conversions.length)
  property int page: 0
  readonly property var pageItems: Convert.pageOf(conversions, page)

  function step(delta) {
    page = Convert.stepPage(page, delta, conversions.length)
  }

  onPathsChanged: page = 0
  onPagesChanged: if (page >= pages) page = pages - 1

  readonly property int gap: Style.space(6)
  readonly property int tileWidth: Math.floor((width - 2 * gap) / 3)
  readonly property int tileHeight: Style.space(50)

  spacing: Style.space(8)

  // ------------------------------------------------------------ title
  Item {
    width: parent.width
    height: Style.spacing.controlHeight

    IconButton {
      id: back
      anchors.left: parent.left
      anchors.verticalCenter: parent.verticalCenter
      visible: !panel.busy
      glyph: Commons.I18n.rightToLeft ? "\u{F0142}" : "\u{F0141}"
      hint: panel.strings ? panel.strings.t("convert.back") : ""
      onActivated: panel.service.closeConvert()
    }

    Text {
      anchors.left: back.right
      anchors.right: parent.right
      anchors.leftMargin: Style.space(4)
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: !panel.strings || panel.paths.length === 0 ? ""
        : panel.paths.length === 1 ? panel.strings.t("convert.titleOne").arg(ShelfModel.baseName(panel.paths[0]))
        : panel.strings.tn("convert.titleMany", panel.paths.length).arg(Commons.I18n.formatNumber(panel.paths.length))
      color: panel.shelf.foreground
      font.family: panel.shelf.fontFamily
      font.pixelSize: Style.font.bodySmall
      font.weight: Font.DemiBold
      elide: Text.ElideMiddle
    }
  }

  // Dropped on the Convert target: the files are not on the shelf.
  Column {
    visible: !!panel.service && panel.service.convertQuick && !panel.busy
    width: parent.width
    spacing: Style.space(2)

    Text {
      width: parent.width
      textFormat: Text.PlainText
      text: panel.strings ? panel.strings.t("convert.quickNote") : ""
      color: panel.shelf.dim
      font.family: panel.shelf.fontFamily
      font.pixelSize: Style.font.caption
      wrapMode: Text.WordWrap
    }

    Text {
      textFormat: Text.PlainText
      text: panel.strings ? panel.strings.t("convert.addInstead") : ""
      color: panel.shelf.accent
      font.family: panel.shelf.fontFamily
      font.pixelSize: Style.font.caption
      font.underline: addHover.hovered
      HoverHandler { id: addHover; cursorShape: Qt.PointingHandCursor }
      TapHandler { onTapped: panel.service.shelveConvertPaths() }
    }
  }

  // ------------------------------------------------------------ set-up
  // Shown until the converter is in place.
  Column {
    id: setup
    readonly property string engine: panel.converter ? panel.converter.engineState : "starting"
    visible: engine !== "ready"
    width: parent.width
    spacing: Style.space(8)

    Text {
      width: parent.width
      horizontalAlignment: Text.AlignHCenter
      textFormat: Text.PlainText
      text: "\u{F01DA}"
      color: setup.engine === "missing" && panel.converter.setupError !== "" ? Commons.Color.urgent : panel.shelf.accent
      font.family: panel.shelf.fontFamily
      font.pixelSize: Style.font.display
    }

    Text {
      width: parent.width
      horizontalAlignment: Text.AlignHCenter
      textFormat: Text.PlainText
      wrapMode: Text.WordWrap
      color: panel.shelf.foreground
      font.family: panel.shelf.fontFamily
      font.pixelSize: Style.font.bodySmall
      text: {
        var s = panel.strings
        var c = panel.converter
        if (!s || !c) return ""
        if (setup.engine === "blocked") return s.t(c.lock ? c.lock.error : "setup.error.lock")
        if (setup.engine === "starting") return s.t("setup.starting")
        if (setup.engine === "setup") {
          if (c.setupStep && c.setupStep.name === "download" && c.downloaded > 0)
            return s.t("setup.progress").arg(Install.megabytes(c.downloaded)).arg(c.downloadMegabytes)
          return s.t(c.setupStep ? Install.describe(c.setupStep) : "setup.starting")
        }
        if (c.setupError !== "") return s.t("setup.failed").arg(s.t(c.setupError))
        return s.t("setup.offer").arg(c.downloadMegabytes)
      }
    }

    ProgressLine {
      visible: setup.engine === "setup"
      value: panel.converter ? panel.converter.setupProgress : 0
    }

    Button {
      anchors.horizontalCenter: parent.horizontalCenter
      visible: setup.engine === "missing" || setup.engine === "setup"
      bordered: true
      fontSize: Style.font.bodySmall
      text: !panel.strings ? ""
        : setup.engine === "setup" ? panel.strings.t("convert.cancel")
        : panel.converter.setupError !== "" ? panel.strings.t("setup.retry")
        : panel.strings.t("setup.button")
      onClicked: setup.engine === "setup" ? panel.converter.cancelSetup() : panel.converter.startSetup()
    }
  }

  // ------------------------------------------------------------ formats
  Text {
    visible: setup.engine === "ready" && panel.conversions.length === 0
    width: parent.width
    horizontalAlignment: Text.AlignHCenter
    textFormat: Text.PlainText
    text: panel.strings ? panel.strings.t("convert.nothing") : ""
    color: panel.shelf.dim
    font.family: panel.shelf.fontFamily
    font.pixelSize: Style.font.bodySmall
    wrapMode: Text.WordWrap
  }

  // Always two rows tall, so the shelf keeps its size from page to page.
  Item {
    id: formats
    visible: setup.engine === "ready" && panel.conversions.length > 0 && !panel.busy
    width: parent.width
    height: panel.tileHeight * 2 + panel.gap

    Grid {
      columns: 3
      spacing: panel.gap

      Repeater {
        model: panel.pageItems
        delegate: FormatTile {}
      }
    }

    // One page per notch of the wheel.
    WheelHandler {
      property real turned: 0
      onWheel: function(event) {
        turned += event.angleDelta.y !== 0 ? event.angleDelta.y : event.angleDelta.x
        if (Math.abs(turned) < 120) return
        panel.step(turned > 0 ? -1 : 1)
        turned = 0
      }
    }
  }

  // ‹ 1 / 14 ›
  Item {
    visible: formats.visible && panel.pages > 1
    width: parent.width
    height: Style.spacing.controlHeight

    Row {
      anchors.centerIn: parent
      spacing: Style.space(10)

      IconButton {
        anchors.verticalCenter: parent.verticalCenter
        glyph: Commons.I18n.rightToLeft ? "\u{F0142}" : "\u{F0141}"
        hint: panel.strings ? panel.strings.t("convert.previous") : ""
        enabled: panel.page > 0
        onActivated: panel.step(-1)
      }

      Text {
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: panel.strings ? panel.strings.t("convert.page")
          .arg(Commons.I18n.formatNumber(panel.page + 1)).arg(Commons.I18n.formatNumber(panel.pages)) : ""
        color: panel.shelf.dim
        font.family: panel.shelf.fontFamily
        font.pixelSize: Style.font.caption
      }

      IconButton {
        anchors.verticalCenter: parent.verticalCenter
        glyph: Commons.I18n.rightToLeft ? "\u{F0141}" : "\u{F0142}"
        hint: panel.strings ? panel.strings.t("convert.next") : ""
        enabled: panel.page < panel.pages - 1
        onActivated: panel.step(1)
      }
    }
  }

  // ------------------------------------------------------------ running
  Column {
    visible: panel.busy
    width: parent.width
    spacing: Style.space(8)

    Text {
      width: parent.width
      horizontalAlignment: Text.AlignHCenter
      textFormat: Text.PlainText
      text: panel.strings ? panel.strings.t("convert.working") : ""
      color: panel.shelf.foreground
      font.family: panel.shelf.fontFamily
      font.pixelSize: Style.font.bodySmall
    }

    ProgressLine {
      value: panel.converter ? panel.converter.progress : 0
    }

    Button {
      anchors.horizontalCenter: parent.horizontalCenter
      bordered: true
      fontSize: Style.font.bodySmall
      text: panel.strings ? panel.strings.t("convert.cancel") : ""
      onClicked: panel.converter.cancel()
    }
  }

  // Why the last run did not go through. The files stay, to try another.
  Text {
    visible: !!panel.service && panel.service.convertError !== "" && !panel.busy
    width: parent.width
    textFormat: Text.PlainText
    text: {
      if (!panel.strings || !panel.service || panel.service.convertError === "") return ""
      var message = panel.strings.t(panel.service.convertError)
      return panel.service.convertErrorArg !== "" ? message.arg(panel.service.convertErrorArg) : message
    }
    color: Commons.Color.urgent
    font.family: panel.shelf.fontFamily
    font.pixelSize: Style.font.caption
    wrapMode: Text.WordWrap
    maximumLineCount: 4
    elide: Text.ElideRight
  }

  // --------------------------------------------------------------- pieces

  component ProgressLine: Rectangle {
    property real value: 0
    width: parent.width
    height: Math.max(3, Style.space(4))
    radius: height / 2
    color: Util.alpha(panel.shelf.foreground, 0.15)

    Rectangle {
      width: Math.max(parent.height, parent.width * Math.max(0, Math.min(1, parent.value)))
      height: parent.height
      radius: parent.radius
      color: panel.shelf.accent
      Behavior on width { NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic } }
    }
  }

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
      color: panel.shelf.foreground
      font.family: panel.shelf.fontFamily
      font.pixelSize: Style.font.icon
    }

    HoverHandler { id: buttonHover; cursorShape: button.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor }
    TapHandler { onTapped: button.activated() }

    PanelToolTip {
      visible: buttonHover.hovered && button.hint !== "" && button.enabled
      text: button.hint
      fontFamily: panel.shelf.fontFamily
    }
  }

  // One conversion. Faded, and not clickable, when it needs a tool that is
  // not installed; the tooltip names it.
  component FormatTile: Item {
    id: tile
    required property var modelData
    readonly property bool ready: modelData.state === "ready"
    readonly property string tools: Convert.toolNames(modelData.missing)
    // What it makes, under the name, when the name doesn't already say it.
    // Some keep the file's own format: their target is "*".
    readonly property string target: {
      var t = String(modelData.target || "")
      return /^[a-z0-9.]+$/i.test(t) && modelData.name.toLowerCase().indexOf(t.toLowerCase()) < 0 ? t.toUpperCase() : ""
    }

    width: panel.tileWidth
    height: panel.tileHeight

    Rectangle {
      anchors.fill: parent
      radius: Style.cornerRadius
      color: tileHover.hovered && tile.ready ? Util.alpha(panel.shelf.accent, 0.18) : Util.alpha(panel.shelf.foreground, 0.05)
      border.width: Math.max(1, Style.space(1))
      border.color: tileHover.hovered && tile.ready ? panel.shelf.accent : Util.alpha(panel.shelf.foreground, 0.18)
    }

    Column {
      anchors.centerIn: parent
      width: parent.width - Style.space(8)
      spacing: Style.space(1)
      opacity: tile.ready ? 1 : 0.45

      Text {
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        textFormat: Text.PlainText
        text: tile.modelData.name
        color: panel.shelf.foreground
        font.family: panel.shelf.fontFamily
        font.pixelSize: Style.font.bodySmall
        font.weight: Font.DemiBold
        elide: Text.ElideRight
      }

      Text {
        width: parent.width
        visible: text !== ""
        horizontalAlignment: Text.AlignHCenter
        textFormat: Text.PlainText
        text: !tile.ready ? (panel.strings ? panel.strings.t("convert.needsShort").arg(tile.tools) : "")
          : tile.target
        color: panel.shelf.dim
        font.family: panel.shelf.fontFamily
        font.pixelSize: Style.font.caption
        elide: Text.ElideRight
      }
    }

    HoverHandler { id: tileHover; cursorShape: tile.ready ? Qt.PointingHandCursor : Qt.ArrowCursor }
    TapHandler { onTapped: if (tile.ready) panel.service.runConversion(tile.modelData.id) }

    PanelToolTip {
      visible: tileHover.hovered && (!tile.ready || nameIsLong)
      readonly property bool nameIsLong: tile.modelData.name.length > 12
      text: !tile.ready && panel.strings ? panel.strings.t("convert.needsTip").arg(tile.modelData.name).arg(tile.tools)
        : tile.modelData.name
      fontFamily: panel.shelf.fontFamily
    }
  }
}
